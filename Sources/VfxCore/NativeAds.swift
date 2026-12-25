import Foundation

/// A Prebid native bid (OpenRTB Native 1.2 response), read into what the SDK draws (1.8.0, PROTOCOL.md "prebid").
///
/// The platform's native request asks for these asset ids, and the SDK draws by the same ids:
///   1 title (required) · 2 main image (required) · 3 icon · 4 description · 5 sponsored by · 6 call to action.
/// A bid without a title and a main image over https is not drawn. What the bidder asks to be told: its impression trackers
/// (imptrackers, and the image-pixel event trackers for impressions) and its click trackers.
public struct NativeBid: Equatable {
    public var title: String, image: String, icon: String, body: String, sponsor: String, cta: String
    public var click: String
    public var clickTrackers: [String]
    public var impTrackers: [String]
    public var privacy: String

    private static let maxItems = 20

    public static func parse(_ adm: String) -> NativeBid? {
        guard !adm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, let data = adm.data(using: .utf8),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let n = (root["native"] as? [String: Any]) ?? root   // 1.0 and 1.1 wrap the response in "native"; 1.2 may not
        guard let assets = n["assets"] as? [Any] else { return nil }
        var title = "", image = "", icon = "", body = "", sponsor = "", cta = ""
        for any in assets.prefix(maxItems) {
            guard let a = any as? [String: Any] else { continue }
            switch (a["id"] as? NSNumber)?.intValue ?? -1 {
            case 1: title = ((a["title"] as? [String: Any])?["text"] as? String) ?? ""
            case 2: image = ((a["img"] as? [String: Any])?["url"] as? String) ?? ""
            case 3: icon = ((a["img"] as? [String: Any])?["url"] as? String) ?? ""
            case 4: body = ((a["data"] as? [String: Any])?["value"] as? String) ?? ""
            case 5: sponsor = ((a["data"] as? [String: Any])?["value"] as? String) ?? ""
            case 6: cta = ((a["data"] as? [String: Any])?["value"] as? String) ?? ""
            default: break
            }
        }
        title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90))
        guard !title.isEmpty, https(image) else { return nil }
        let link = (n["link"] as? [String: Any]) ?? [:]
        var imp = urls(n["imptrackers"])
        for any in ((n["eventtrackers"] as? [Any]) ?? []).prefix(maxItems) {
            guard let e = any as? [String: Any] else { continue }
            if (e["event"] as? NSNumber)?.intValue == 1, (e["method"] as? NSNumber)?.intValue == 1, let u = e["url"] as? String, web(u) { imp.append(u) }   // impression, image pixel
        }
        let click = (link["url"] as? String) ?? ""
        let privacy = (n["privacy"] as? String) ?? ""
        return NativeBid(title: title, image: image, icon: https(icon) ? icon : "",
                         body: String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)),
                         sponsor: String(sponsor.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)),
                         cta: String(cta.trimmingCharacters(in: .whitespacesAndNewlines).prefix(25)),
                         click: openable(click) ? click : "", clickTrackers: unique(urls(link["clicktrackers"])), impTrackers: unique(imp),
                         privacy: web(privacy) ? privacy : "")
    }

    private static func urls(_ any: Any?) -> [String] {
        ((any as? [Any]) ?? []).prefix(maxItems).compactMap { $0 as? String }.filter { web($0) }
    }
    private static func unique(_ a: [String]) -> [String] { var seen = Set<String>(); return a.filter { seen.insert($0).inserted } }
    private static func https(_ u: String) -> Bool { u.hasPrefix("https://") && u.count <= 2000 }
    private static func web(_ u: String) -> Bool { (u.hasPrefix("https://") || u.hasPrefix("http://")) && u.count <= 2000 }
    /// Where a tap may go: the web, or the App Store. Nothing else is opened (no other app's links from a bid).
    public static func openable(_ u: String) -> Bool { web(u) || u.hasPrefix("itms-apps://") }
}

/// A Prebid native win: Ad Manager picked the Prebid native line item and returned the Prebid custom format, so the SDK
/// draws the bid itself. This part (no UIKit) counts the impression once and handles the click; the view decides when.
public final class PrebidNativeWin {
    /// The text variable of the Prebid native format; "1" means the ad is Prebid's (the platform's line items set it).
    public static let flagAsset = "isPrebid"
    /// How long a native bid is kept when the bidder says nothing: 30 minutes.
    public static let defaultLifeSec: Int64 = 1800

    public let bid: NativeBid
    public let custom: EngineCustomNativeAd
    public let priceMicros: Int64
    public let bidder: String
    public let expiresAt: Int64
    public private(set) var counted = false
    public private(set) var destroyed = false
    public var source: String { bidder.isEmpty ? "Prebid" : "Prebid (\(bidder))" }

    public init(bid: NativeBid, custom: EngineCustomNativeAd, priceMicros: Int64, bidder: String, expiresAt: Int64) {
        self.bid = bid; self.custom = custom; self.priceMicros = priceMicros; self.bidder = bidder; self.expiresAt = expiresAt
    }

    /// The Prebid ad for this custom native ad, or nil when it is not one (another format, no flag, no usable bid).
    public static func from(_ custom: EngineCustomNativeAd, formatId: String, win: Prebid.Outcome?, now: Int64) -> PrebidNativeWin? {
        guard let win = win, custom.formatId == formatId,
              custom.text(flagAsset)?.trimmingCharacters(in: .whitespaces) == "1",
              let bid = NativeBid.parse(win.adm) else { return nil }
        let life = win.expSec > 0 ? min(win.expSec, 3600) : defaultLifeSec
        return PrebidNativeWin(bid: bid, custom: custom, priceMicros: win.valueMicros, bidder: win.keys["hb_bidder"] ?? "", expiresAt: now + life * 1000)
    }

    /// The ad was seen (half on screen for a second): the bidder's trackers, then Ad Manager. True the first time only.
    @discardableResult
    public func impression(fire: (String) -> Void) -> Bool {
        if counted || destroyed { return false }
        counted = true
        bid.impTrackers.forEach(fire)
        custom.recordImpression()
        return true
    }

    /// A tap: the click trackers, Ad Manager, and the address to open ("" when none may be opened).
    public func click(fire: (String) -> Void) -> String {
        if destroyed { return "" }
        bid.clickTrackers.forEach(fire)
        custom.performClick(PrebidNativeWin.flagAsset)
        return bid.click
    }

    /// The price per impression Ad Manager was given for this line item (the bid is a CPM), for the paid event.
    public var paidMicros: Int64 { priceMicros / 1000 }

    public func destroy() { destroyed = true; custom.destroy() }
}

/// What a native placement shows: Google's own native ad, or a Prebid win the SDK draws.
public enum NativeLoaded {
    case google(EngineNativeAd)
    case prebid(PrebidNativeWin)

    public var source: String? {
        switch self { case .google(let a): return a.source; case .prebid(let w): return w.source }
    }
    public func destroy() {
        switch self { case .google(let a): a.destroy(); case .prebid(let w): w.destroy() }
    }
}

/// What the native cache needs from the SDK. Everything is called on the main thread.
public protocol NativeEnv: AnyObject {
    var nativeEngine: NativeEngine { get }
    func now() -> Int64
    func post(delayMs: Int64, _ block: @escaping () -> Void) -> AnyObject
    func config() -> Config?
    func canRequest() -> Bool
    func keyValues(_ placement: Placement) -> [String: String]
    func event(_ type: String, _ p: Placement, _ fields: [String: Any?])
    /// Asks for bids with the whole winning bid (keys and markup), or nil. Answers exactly once.
    func prebidFull(_ placement: Placement, _ done: @escaping (Prebid.Outcome?) -> Void)
}

/// One native ad waiting per placement (when the platform says preload), handed to the first view that asks.
///
/// Prebid (1.8.0): when the settings give a native placement a stored imp and name the Prebid native format, partners are
/// asked first and the winner's keys go on the Google request, which then also accepts that custom format. If Ad Manager
/// picks the Prebid line item, the custom ad comes back and the SDK draws the winning bid; otherwise Google's native ad is
/// drawn. Without the Prebid block nothing about Prebid happens.
public final class NativeCache {
    private unowned let env: NativeEnv
    private var ready: [String: (ad: NativeLoaded, at: Int64)] = [:]
    private var loading = Set<String>()

    public init(env: NativeEnv) { self.env = env }

    public func prefetch(_ p: Placement) {
        if !p.on || p.unit.isEmpty || !env.canRequest() || loading.contains(p.name) { return }
        if take(p, peek: true) != nil { return }
        load(p) { [weak self] ad in if let ad = ad, let self = self { self.ready[p.name] = (ad, self.env.now()) } }
    }

    /// A fresh one if waiting (and `peek` false: taken, and the next one asked for).
    public func take(_ p: Placement, peek: Bool = false) -> NativeLoaded? {
        guard let e = ready[p.name] else { return nil }
        var expired = env.now() - e.at > Int64(p.expiryMin) * 60_000
        if case .prebid(let w) = e.ad, env.now() >= w.expiresAt { expired = true }
        if expired { e.ad.destroy(); ready[p.name] = nil; return nil }
        if peek { return e.ad }
        ready[p.name] = nil
        if p.preload { _ = env.post(delayMs: 0) { [weak self] in self?.prefetch(p) } }
        return e.ad
    }

    public func load(_ p: Placement, _ done: @escaping (NativeLoaded?) -> Void) {
        loading.insert(p.name)
        let format = env.config()?.prebid?.nativeFormat ?? ""
        if p.prebidImp.isEmpty || format.isEmpty { loadGoogle(p, nil, "", done); return }
        env.prebidFull(p) { [weak self] win in self?.loadGoogle(p, win, format, done) }
    }

    private func loadGoogle(_ p: Placement, _ win: Prebid.Outcome?, _ format: String, _ done: @escaping (NativeLoaded?) -> Void) {
        let started = env.now()
        env.event("req", p, ["tier": 0])
        var kv = env.keyValues(p)
        if let w = win { for (k, v) in w.keys { kv[k] = v } }
        let request = EngineRequest(keyValues: kv, customFormatId: win != nil ? format : "")
        env.nativeEngine.loadNative(unit: p.unit, request: request) { [weak self] result in
            guard let self = self else { return }
            _ = self.env.post(delayMs: 0) { [weak self] in
                guard let self = self else { return }
                self.loading.remove(p.name)
                let ms = self.env.now() - started
                switch result {
                case .google(let ad):
                    self.env.event("fill", p, ["tier": 0, "ms": ms, "src": ad.source])
                    done(.google(ad))
                case .custom(let custom):
                    guard let w = PrebidNativeWin.from(custom, formatId: format, win: win, now: self.env.now()) else {
                        custom.destroy()
                        self.env.event("nofill", p, ["tier": 0, "ms": ms, "err": "prebid-native"])
                        done(nil)
                        return
                    }
                    self.env.event("fill", p, ["tier": 0, "ms": ms, "src": w.source])
                    done(.prebid(w))
                case .failure(let e):
                    self.env.event("nofill", p, ["tier": 0, "ms": ms, "err": String(e.code), "msg": String(e.message.prefix(100))])
                    done(nil)
                }
            }
        }
    }

    public func describe(_ name: String) -> String { ready[name] != nil ? "ready" : (loading.contains(name) ? "loading" : "idle") }
}
