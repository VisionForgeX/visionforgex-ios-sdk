import Foundation

/// The ad-free pass offer (PROTOCOL.md, "pass"); absent unless the platform switched it on for this app.
public struct PassSettings: Equatable {
    public var id: String
    public var removes: Set<VfxFormat>
    public var watch: PassWatch?
    public var buy: PassBuy?
    public var prompt: PassPrompt
}
public struct PassWatch: Equatable { public var placement: String; public var ads: Int; public var hours: Int }
public struct PassBuy: Equatable { public var product: String; public var hours: Int }
public struct PassPrompt: Equatable {
    public var afterFull: Int, graceSessions: Int, everyHours: Int, maxPerDay: Int
    public var title: String, body: String, watchLabel: String, buyLabel: String, laterLabel: String
}

private func pclamp(_ v: Int, _ lo: Int, _ hi: Int) -> Int { min(max(v, lo), hi) }
private func pmatches(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: .regularExpression) != nil }
private func pint(_ o: [String: Any], _ k: String, _ d: Int) -> Int { (o[k] as? NSNumber)?.intValue ?? d }
private func pstr(_ o: [String: Any], _ k: String) -> String { (o[k] as? String) ?? "" }

public enum PassParser {
    static let removable: Set<VfxFormat> = [.interstitial, .appOpen, .banner, .native]

    /// The block, or nil when it is absent or not usable (no way to get a pass, nothing to remove).
    public static func parse(_ o: [String: Any]?) -> PassSettings? {
        guard let o = o else { return nil }
        let id = pstr(o, "id")
        guard pmatches(id, "^p[0-9]{1,6}\\z") else { return nil }
        var removes = Set<VfxFormat>()
        for r in (o["removes"] as? [Any]) ?? [] { if let f = VfxFormat.fromWire((r as? String) ?? ""), removable.contains(f) { removes.insert(f) } }
        if removes.isEmpty { return nil }
        var watch: PassWatch? = nil
        if let w = o["watch"] as? [String: Any], pmatches(pstr(w, "placement"), "^[a-z0-9_]{1,40}\\z") {
            watch = PassWatch(placement: pstr(w, "placement"), ads: pclamp(pint(w, "ads", 1), 1, 5), hours: pclamp(pint(w, "hours", 24), 1, 720))
        }
        var buy: PassBuy? = nil
        if let b = o["buy"] as? [String: Any], pmatches(pstr(b, "product"), "^[A-Za-z0-9][A-Za-z0-9._]{0,99}\\z") {
            buy = PassBuy(product: pstr(b, "product"), hours: pclamp(pint(b, "hours", 0), 0, 8760))
        }
        if watch == nil && buy == nil { return nil }
        let p = (o["prompt"] as? [String: Any]) ?? [:]
        func t(_ k: String, _ def: String, _ max: Int) -> String {
            let v = String(pstr(p, k).trimmingCharacters(in: .whitespacesAndNewlines).prefix(max))
            return v.isEmpty ? def : v
        }
        return PassSettings(id: id, removes: removes, watch: watch, buy: buy, prompt: PassPrompt(
            afterFull: pclamp(pint(p, "afterFull", 3), 0, 20), graceSessions: pclamp(pint(p, "graceSessions", 1), 0, 20),
            everyHours: pclamp(pint(p, "everyHours", 24), 1, 168), maxPerDay: pclamp(pint(p, "maxPerDay", 1), 1, 5),
            title: t("title", "Enjoy the app without ads", 60), body: t("body", "Watch a short video and use the app with no ads for a while.", 160),
            watchLabel: t("watchLabel", "Watch a video", 28), buyLabel: t("buyLabel", "Remove ads", 28), laterLabel: t("laterLabel", "Not now", 20)))
    }
}

/// The pass on this device: until when it lasts (kept across restarts), which formats it removes (those the settings
/// named when it began, so a pass outlives the platform switching the offer off), the videos watched towards one, and
/// when the offer was last shown. It decides nothing about money: the platform's settings say when to offer.
public final class PassState {
    public static let forever = Int64.max
    public static let defaultRemoves: Set<VfxFormat> = [.interstitial, .appOpen, .banner, .native]
    static let kUntil = "vfx.pass.until", kRemoves = "vfx.pass.removes", kEndedSent = "vfx.pass.endedSent", kWatched = "vfx.pass.watched"
    static let kOffer = "vfx.pass.offer", kOffers = "vfx.pass.offers", kLastOffer = "vfx.pass.lastOffer"
    private let store: KeyValueStore
    private let clock: () -> Int64
    private let calendar: () -> Calendar

    public init(store: KeyValueStore, clock: @escaping () -> Int64, calendar: @escaping () -> Calendar = { Calendar.current }) {
        self.store = store; self.clock = clock; self.calendar = calendar
    }

    /// When the pass ends (ms); `forever` for good; 0 or past: none.
    public func until() -> Int64 { store.getLong(Self.kUntil, 0) }
    public func active() -> Bool { until() > clock() }

    private func kept() -> Set<VfxFormat>? {
        guard let s = store.getString(Self.kRemoves) else { return nil }
        return Set(s.split(separator: ",").compactMap { VfxFormat.fromWire(String($0)) })
    }

    /// Whether the pass, now, keeps this format from showing. Rewarded formats never.
    public func removes(_ f: VfxFormat, _ settings: PassSettings?) -> Bool {
        if f.isRewarded || !active() { return false }
        return (kept() ?? settings?.removes ?? Self.defaultRemoves).contains(f)
    }

    /// Starts the pass, or makes it longer (hours from its current end, or from now): 0 hours = for good. Returns its end.
    @discardableResult
    public func grant(hours: Int, settings: PassSettings?) -> Int64 {
        let now = clock()
        let from = max(now, until())
        let end: Int64 = (hours <= 0 || until() == Self.forever) ? Self.forever : from + Int64(hours) * 3_600_000
        let was: Set<VfxFormat> = active() ? (kept() ?? []) : []
        let set = was.union(settings?.removes ?? Self.defaultRemoves)
        store.putString(Self.kRemoves, set.map { $0.wire }.sorted().joined(separator: ","))
        store.putLong(Self.kUntil, end)
        store.putString(Self.kEndedSent, nil)
        store.putLong(Self.kWatched, 0)
        return end
    }

    /// Ends it now (a refund, or the app's own choice).
    public func clear() { store.putLong(Self.kUntil, 0); store.putString(Self.kRemoves, nil) }

    /// True once, the first time it is seen over (so "ended" is sent once).
    public func takeEnded() -> Bool {
        let u = until()
        if u == 0 || u > clock() || store.getString(Self.kEndedSent) == "1" { return false }
        store.putString(Self.kEndedSent, "1")
        return true
    }

    public func watched() -> Int { Int(store.getLong(Self.kWatched, 0)) }
    @discardableResult public func addWatched() -> Int { let n = watched() + 1; store.putLong(Self.kWatched, Int64(n)); return n }

    /// A new offer from the platform (its id changed): its counts start again.
    public func follow(_ s: PassSettings?) {
        guard let s = s, store.getString(Self.kOffer) != s.id else { return }
        store.putString(Self.kOffer, s.id); store.putString(Self.kOffers, nil); store.putLong(Self.kLastOffer, 0); store.putLong(Self.kWatched, 0)
    }

    /// Whether to offer now, by itself, after a full-screen ad: nil when yes, else why not (as on Android).
    public func shouldOffer(_ s: PassSettings?, sessionNumber: Int, fullShownThisSession: Int, offeredThisSession: Bool, canWatch: Bool) -> String? {
        guard let s = s else { return "none" }
        let p = s.prompt
        if active() { return "active" }
        if p.afterFull <= 0 { return "app_only" }
        if offeredThisSession { return "session" }
        if fullShownThisSession < p.afterFull { return "count" }
        if sessionNumber <= p.graceSessions { return "grace" }
        let now = clock()
        if now - store.getLong(Self.kLastOffer, 0) < Int64(p.everyHours) * 3_600_000 { return "every" }
        let day = dayOf(now)
        if offers().filter({ dayOf($0) == day }).count >= p.maxPerDay { return "day" }
        if !canWatch && s.buy == nil { return "no_way" }
        return nil
    }
    public func recordOffer() {
        let now = clock()
        store.putLong(Self.kLastOffer, now)
        let kept = offers().filter { $0 > now - 2 * 86_400_000 }.suffix(20) + [now]
        store.putString(Self.kOffers, kept.map(String.init).joined(separator: ","))
    }

    private func offers() -> [Int64] { (store.getString(Self.kOffers) ?? "").split(separator: ",").compactMap { Int64($0) } }
    private func dayOf(_ t: Int64) -> Int {
        let c = calendar()
        let d = Date(timeIntervalSince1970: TimeInterval(t) / 1000)
        return c.component(.year, from: d) * 1000 + (c.ordinality(of: .day, in: .year, for: d) ?? 0)
    }
}
