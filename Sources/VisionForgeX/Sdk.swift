import UIKit
#if canImport(VfxCore)
import VfxCore
#endif

/// The SDK's state, on the main thread: the settings (cached, refreshed when the app comes back after their
/// time is up), consent, the session, the slots, the events.
final class Sdk: SlotEnv, NativeEnv {
    let key: String
    let options: VfxOptions
    let adEngine: AdEngine
    var engine: FullScreenEngine { adEngine }
    var nativeEngine: NativeEngine { adEngine }
    /// One native ad waiting per native placement (1.8.0).
    lazy var nativeCache = NativeCache(env: self)
    let store: KeyValueStore
    let pacer: Pacer
    private let clock: () -> Int64
    private let io: DispatchQueue
    private(set) var slots: [String: FullScreenSlot] = [:]
    let events: EventLog
    let installId: String
    private(set) var sessionId = ""
    private(set) var sessionNumber = 0
    private var cfg: Config?
    private let revenueForwarder = RevenueForwarder()
    private(set) var configFrom = "none"
    private(set) var configAt: Int64 = 0
    private var engineStarted = false
    private var engineReady = false
    private var consentDone = false
    private var consentAsked = false
    private(set) var consentError: String?
    private var active = false
    private var backgroundAt: Int64 = 0
    private var listeners: [(VfxStatus) -> Void] = []
    private var readyAnnounced = false
    private var flushToken: AnyObject?
    private var skipNextAppOpen = false
    private let coldStartAt: Int64
    private var appKv: [String: String] = [:]
    private var sesSent = false
    private var fetching = false
    var fullScreenShowing = false { didSet { if oldValue != fullScreenShowing { web.push() } } }
    /// Shared pacing with the app's web pages (WebPaceHub.swift).
    lazy var web = WebPaceHub(sdk: self)
    /// The ad-free pass on this device (VfxCore/Pass.swift).
    let pass: PassState
    private var fullThisSession = 0
    private var offeredThisSession = false
    private var pendingBuyAt: Int64 = 0
    private var passEndToken: AnyObject?
    let passViews = NSHashTable<AnyObject>.weakObjects()
    var eventListener: ((VfxEvent) -> Void)?
    var revenueListener: ((VfxRevenue) -> Void)?

    static let kInstall = "vfx.install", kConfig = "vfx.config", kEtag = "vfx.config.etag", kAt = "vfx.config.at", kSessions = "vfx.sessions"

    init(key: String, options: VfxOptions, engine: AdEngine, store: KeyValueStore = DefaultsStore(), clock: @escaping () -> Int64 = { Int64(Date().timeIntervalSince1970 * 1000) }) {
        self.key = key; self.options = options; self.adEngine = engine; self.store = store; self.clock = clock
        self.coldStartAt = clock()
        let q = DispatchQueue(label: "com.visionforgex.io", qos: .utility)
        self.io = q
        self.pacer = Pacer(store: store, clock: clock)
        self.pass = PassState(store: store, clock: clock)
        VLog.level = options.logLevel ?? .warn
        Http.userAgent = "VisionForgeX-iOS/\(vfxVersion) (iOS \(UIDevice.current.systemVersion); \(Bundle.main.bundleIdentifier ?? ""))"
        if let id = store.getString(Sdk.kInstall) { installId = id } else { let id = UUID().uuidString; store.putString(Sdk.kInstall, id); installId = id }
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?.appendingPathComponent("visionforgex")
        events = EventLog(dir: dir, clock: clock, io: { block in q.async(execute: block) })
        events.inSample = true
        if options.settingsForTesting == nil, let text = store.getString(Sdk.kConfig), let c = ConfigParser.parse(text) {
            cfg = c; configFrom = "cache"; configAt = store.getLong(Sdk.kAt, 0)
        }
        if let c = cfg { applyLog(c) }
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(didBecomeActive), name: UIApplication.didBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(didEnterBackground), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    func addListener(_ l: ((VfxStatus) -> Void)?) {
        guard let l = l else { return }
        if readyAnnounced { l(status()) } else { listeners.append(l) }
    }

    // MARK: the settings

    func fetchConfig(_ reason: String) {
        if fetching || options.settingsForTesting != nil { return }
        fetching = true
        let info = Bundle.main.infoDictionary
        let av = (info?["CFBundleShortVersionString"] as? String) ?? ""
        let bundle = Bundle.main.bundleIdentifier ?? ""
        let url = options.baseUrl + "/sdk/v1/config.php?k=" + enc(key) + "&i=" + enc(installId) + "&sv=" + enc(vfxVersion) + "&p=ios&b=" + enc(bundle) + "&av=" + enc(av)
        let etag = cfg != nil ? store.getString(Sdk.kEtag) : nil
        VLog.d("Settings: asking (\(reason))")
        io.async { [weak self] in
            let r = Http.get(url, etag: etag)
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.fetching = false
                switch r.code {
                case 304:
                    self.configAt = self.clock(); self.store.putLong(Sdk.kAt, self.configAt); self.configFrom = "platform (unchanged)"
                case 200:
                    if let c = ConfigParser.parse(r.body) {
                        self.store.putString(Sdk.kConfig, r.body); self.store.putString(Sdk.kEtag, r.etag)
                        self.configAt = self.clock(); self.store.putLong(Sdk.kAt, self.configAt)
                        self.setConfig(c, "platform")
                    } else { VLog.w("Settings: not understood (is the SDK out of date?)") }
                case 404:
                    VLog.e("Settings: the platform does not know the key \"\(self.key)\" (VisionForgeX SDK panel on the app's page).")
                default:
                    VLog.w("Settings: the platform could not be reached (\(r.code)); \(self.cfg != nil ? "using the last ones" : "no ads until it can").")
                }
                self.proceed()
            }
        }
    }

    private func setConfig(_ c: Config, _ from: String) {
        let old = cfg
        cfg = c; configFrom = from
        applyLog(c)
        pass.follow(c.pass)
        events.inSample = Double(fnv1a(installId) % 10000) < c.sample * 10000
        // a placement whose unit or floors changed starts again
        for (n, s) in slots {
            let a = old?.placements[n], b = c.placements[n]
            if a == nil || b == nil || a!.unit != b!.unit || a!.floors != b!.floors || !b!.on { s.reset() }
        }
        if engineStarted { adEngine.apply(settings: engineSettings(c)) }
        if !sessionId.isEmpty && !sesSent { sendSession() }   // the first settings of an install arrive after its session began
        web.sync()
        scheduleFlush()
    }

    private func applyLog(_ c: Config) {
        if options.logLevel != nil { return }
        switch c.log { case "debug": VLog.level = .debug; case "info": VLog.level = .info; case "error": VLog.level = .error; case "none": VLog.level = .none; default: VLog.level = .warn }
    }

    private func engineSettings(_ c: Config?) -> EngineSettings {
        EngineSettings(childDirected: c?.child ?? false, underAge: c?.underAge ?? false, maxRating: c?.rating ?? "", testDeviceIds: options.testDeviceIds)
    }

    /// After settings (or none): start the engine, ask for consent, preload, tell the app.
    private func proceed() {
        guard let c = cfg else { announce(); return }
        if !c.enabled { VLog.w("Ads are off for this app on the platform: \(c.reason)"); announce(); return }
        if !consentDone { askConsent(); if !consentDone { return } }
        if !engineStarted {
            engineStarted = true
            adEngine.initialize(settings: engineSettings(c)) { [weak self] in
                DispatchQueue.main.async { guard let self = self else { return }; self.engineReady = true; VLog.i("Engine \(self.adEngine.name) ready"); self.afterReady() }
            }
            return
        }
        if engineReady { afterReady() }
    }

    private func afterReady() { announce(); if options.autoPreload { preloadAll() } }

    func preloadAll() {
        guard let c = cfg else { return }
        for (n, p) in c.placements where p.on && p.preload {
            if p.format.isFullScreen { slot(n).load() } else if p.format == .native { nativeCache.prefetch(p) }
        }
    }

    private func askConsent() {
        guard let c = cfg else { return }
        if !c.ump { consentDone = true; return }
        if consentAsked || !active { return }   // asked when the app is in front
        guard let vc = Presenter.top() else { return }
        consentAsked = true
        adEngine.consent.gather(from: vc, underAge: c.underAge, debugEea: options.consentDebugEea, hashedIds: options.consentTestDeviceHashedIds) { [weak self] can, err in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.consentDone = true; self.consentError = err
                if let e = err { VLog.w("Consent: \(e)") }
                VLog.i("Consent: ads \(can ? "may" : "may not") be requested")
                self.proceed()
            }
        }
    }

    private func status() -> VfxStatus {
        let ready = cfg != nil && cfg!.enabled && engineReady && canRequest()
        let why: String
        if cfg == nil { why = "no settings yet" }
        else if !cfg!.enabled { why = cfg!.reason.isEmpty ? "off on the platform" : cfg!.reason }
        else if !consentDone { why = "waiting for consent" }
        else if !canRequest() { why = "consent does not allow ads" }
        else if !engineReady { why = "starting" }
        else { why = "" }
        return VfxStatus(ready: ready, reason: why, fromCache: configFrom == "cache")
    }

    /// Tells the app once: ready, or why not (it never waits forever).
    private func announce() {
        if readyAnnounced { return }
        readyAnnounced = true
        let st = status()
        let l = listeners; listeners = []
        l.forEach { $0(st) }
    }

    // MARK: SlotEnv

    func now() -> Int64 { clock() }
    func post(delayMs: Int64, _ block: @escaping () -> Void) -> AnyObject {
        let item = DispatchWorkItem(block: block)
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(Int(delayMs)), execute: item)
        return item
    }
    func cancel(_ token: AnyObject) { (token as? DispatchWorkItem)?.cancel() }
    func config() -> Config? { cfg }
    func canRequest() -> Bool {
        guard let c = cfg, c.enabled, engineReady else { return false }
        return !c.ump || adEngine.consent.canRequestAds()
    }
    func keyValues(_ placement: Placement) -> [String: String] {
        var m = appKv
        if let kv = cfg?.kv { m.merge(kv) { _, new in new } }
        m["vfx_pl"] = placement.name
        if let ab = cfg?.ab, !ab.isEmpty { m["vfx_ab"] = ab.replacingOccurrences(of: ":", with: "_") }
        return m
    }
    func event(_ type: String, _ p: Placement, _ fields: [String: Any?]) {
        var clean: [String: Any] = [:]
        for (k, v) in fields { if let v = v { clean[k] = v } }
        eventListener?(VfxEvent(type: type, placement: p.name, format: p.format, details: clean, time: clock()))
        if type == "paid" {
            revenueListener?(VfxRevenue(placement: p.name, format: p.format, valueMicros: (clean["v"] as? Int64) ?? 0, currency: (clean["cur"] as? String) ?? "", precision: (clean["prec"] as? String) ?? "", source: clean["src"] as? String))
        }
        if type == "paid", let c = cfg, c.mmp.any, !c.test {   // demo ads earn nothing: never sent
            revenueForwarder.forward(c.mmp, placement: p.name, format: p.format, unit: p.unit, micros: (clean["v"] as? Int64) ?? 0, currency: (clean["cur"] as? String) ?? "", source: clean["src"] as? String)
        }
        guard let c = cfg, c.eventsOn else { return }
        var f: [String: Any?] = ["pl": p.name, "f": p.format.wire]
        for (k, v) in clean { f[k] = v }
        events.add(type, f)
        if events.size() >= c.batch { flushNow() }
    }
    func onFullScreenClosed(_ format: VfxFormat) {
        skipNextAppOpen = false
        if !format.isRewarded { fullThisSession += 1; _ = post(delayMs: 450) { [weak self] in self?.maybeOffer() } }
    }
    func passBlocks(_ format: VfxFormat) -> Bool { pass.removes(format, cfg?.pass) }
    func rewardCheck(_ p: Placement) -> (String, String)? { RewardCheck.options(tag: cfg?.ssvTag ?? "", placement: p.name, userId: rewardUser, data: rewardData) }

    // MARK: the ad-free pass (PROTOCOL.md, "pass")

    /// After a full-screen ad: the offer, if the platform's timing says so.
    private func maybeOffer() {
        guard let s = cfg?.pass, active, !fullScreenShowing, let vc = Presenter.top() else { return }
        let canWatch = s.watch.map { slot($0.placement).isReady() } ?? false
        if let why = pass.shouldOffer(s, sessionNumber: sessionNumber, fullShownThisSession: fullThisSession, offeredThisSession: offeredThisSession, canWatch: canWatch) {
            if why == "no_way", let w = s.watch { slot(w.placement).load() }
            VLog.d("Pass offer: not now (\(why))"); return
        }
        _ = showOffer(vc, counted: true)
    }

    /// Shows the offer now (the app's own "Remove ads" button, or after a video when more are needed). False: none to show.
    func showOffer(_ vc: UIViewController, counted: Bool) -> Bool {
        guard let s = cfg?.pass, !pass.active(), !fullScreenShowing else { return false }
        let canWatch = s.watch.map { slot($0.placement).isReady() } ?? false
        if !canWatch && s.buy == nil { if let w = s.watch { slot(w.placement).load() }; return false }
        if counted { pass.recordOffer(); offeredThisSession = true }
        appEvent("offer", ["r": "shown", "id": s.id])
        let left = s.watch.map { max($0.ads - pass.watched(), 1) } ?? 0
        PassDialog.show(on: vc, s, canWatch: canWatch, videosLeft: left,
            onWatch: { [weak self] in self?.appEvent("offer", ["r": "watch", "id": s.id]); self?.watchForPass(vc, s) },
            onBuy: { [weak self] in
                guard let self = self, let b = s.buy else { return }
                self.appEvent("offer", ["r": "buy", "id": s.id])
                self.pendingBuyAt = self.clock()
                if let l = VisionForgeX.passListener { l.onPurchaseRequested(productId: b.product, hours: b.hours) }
                else { VLog.w("Pass: the user chose to buy, but the app set no pass listener (VisionForgeX.setPassListener) to sell \"\(b.product)\".") }
            },
            onLater: { [weak self] in self?.appEvent("offer", ["r": "later", "id": s.id]) })
        return true
    }

    private func watchForPass(_ vc: UIViewController, _ s: PassSettings) {
        guard let w = s.watch else { return }
        slot(w.placement).show(presenter: Presenter.top() ?? vc, callbacks: VfxShowCallbacks(onNotShown: { why in VLog.w("Pass: the video could not be shown (\(why))") }, onReward: { [weak self] _, _ in
            guard let self = self else { return }
            if self.pass.addWatched() >= w.ads { self.grantFrom("watch", w.hours) }
            else { _ = self.post(delayMs: 700) { [weak self] in if let top = Presenter.top() { _ = self?.showOffer(top, counted: false) } } }   // one more to go
        }))
    }

    private func grantFrom(_ via: String, _ hours: Int) {
        let end = pass.grant(hours: hours, settings: cfg?.pass)
        appEvent("pass", ["r": "granted", "via": via, "h": hours])
        passChanged(true, end)
    }

    /// The app's purchase of the pass succeeded (or the app gives one): `hours` 0 = for good.
    func grantAdFree(_ hours: Int) {
        let via = pendingBuyAt > 0 && clock() - pendingBuyAt < 30 * 60_000 ? "buy" : "app"
        pendingBuyAt = 0
        grantFrom(via, min(max(hours, 0), 87600))
    }
    func clearAdFree() {
        guard pass.active() else { return }
        pass.clear()
        appEvent("pass", ["r": "ended"])
        passChanged(false, 0)
    }
    private func checkPassEnded() { if pass.takeEnded() { appEvent("pass", ["r": "ended"]); passChanged(false, 0) } }

    private func passChanged(_ isActive: Bool, _ until: Int64) {
        VisionForgeX.passListener?.onPassChanged(active: isActive, untilMs: until)
        for v in passViews.allObjects { (v as? PassAware)?.passChanged() }
        schedulePassEnd()
        web.push()
    }
    private func schedulePassEnd() {
        if let t = passEndToken { cancel(t) }; passEndToken = nil
        let u = pass.until(), left = u - clock()
        if u != PassState.forever && left > 0 && left < 86_400_000 { passEndToken = post(delayMs: left + 500) { [weak self] in self?.passEndToken = nil; self?.checkPassEnded() } }
    }

    // MARK: shared pacing with web pages (PROTOCOL.md, "web")

    var webPaceOn: Bool { cfg?.webPace == true }
    /// What the page's bridge answers from: the end of the gap, a full-screen ad showing, a pass removing interstitials.
    func webState() -> [String: Any] {
        guard let c = cfg, c.webPace else { return ["on": false] }
        let gap = Int64(c.fullGapSec) * 1000
        return ["on": true, "until": store.getLong(Pacer.lastFull, 0) + gap, "gap": gap, "showing": fullScreenShowing,
                "pass": passBlocks(.interstitial), "store": Bundle.main.bundleIdentifier ?? "", "v": vfxVersion]
    }
    /// A page's message: its full-screen ad was seen ("did") or waited ("held").
    func webMessage(_ body: [String: Any]) {
        guard webPaceOn else { return }
        let kind = WebPaceRules.kind(body["k"] as? String)
        switch body["t"] as? String {
        case "did":
            pacer.recordWeb()
            appEvent("web", ["r": "shown", "k": kind])
            web.push()
        case "held":
            let why = body["why"] as? String ?? ""
            appEvent("web", ["r": "held", "k": kind, "why": ["gap", "showing", "pass"].contains(why) ? why : "gap"])
        default: break
        }
    }

    /// An event of the app's own (offer, pass): no placement (PROTOCOL.md section 2).
    private func appEvent(_ type: String, _ fields: [String: Any?]) {
        guard let c = cfg, c.eventsOn else { return }
        events.add(type, fields)
        if events.size() >= c.batch { flushNow() }
    }

    // MARK: Prebid (bids before Google; PROTOCOL.md, "prebid")

    private lazy var prebidRunner = PrebidRunner(
        post: { [unowned self] d, b in self.post(delayMs: d, b) }, cancel: { [unowned self] t in self.cancel(t) }, now: { [unowned self] in self.clock() },
        io: { [unowned self] b in self.io.async(execute: b) },
        send: { u, body, tmo in Http.postJsonFast(u, body, timeoutMs: tmo) },
        device: { Sdk.prebidDevice() }, signals: { Sdk.prebidSignals() },
        appVersion: { (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "" }, sdkVersion: vfxVersion,
        event: { [unowned self] p, r, why in
            var f: [String: Any?] = ["r": r.result, "ms": r.ms]
            if r.result == "bid" { f["v"] = r.valueMicros }
            if !why.isEmpty { f["why"] = why }
            self.event("pb", p, f)
        })

    func prebid(_ placement: Placement, _ done: @escaping ([String: String]) -> Void) {
        if let c = cfg { prebidRunner.run(c, placement, done) } else { done([:]) }
    }

    /// The same auction with the whole winning bid (1.8.0: native draws it).
    func prebidFull(_ placement: Placement, _ done: @escaping (Prebid.Outcome?) -> Void) {
        if let c = cfg { prebidRunner.runFull(c, placement, done) } else { done(nil) }
    }

    private static func prebidDevice() -> Prebid.Device {
        var sys = utsname(); uname(&sys)
        let machine = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        let scale = UIScreen.main.scale, size = UIScreen.main.bounds.size
        return Prebid.Device(os: "ios", osv: UIDevice.current.systemVersion, make: "Apple", model: String(machine.prefix(40)),
                             tablet: UIDevice.current.userInterfaceIdiom == .pad, language: Locale.current.languageCode ?? "en",
                             w: Int(size.width * scale), h: Int(size.height * scale), pxratio: Double(scale), ua: Http.userAgent)
    }

    /// What Google's consent form left in the app's UserDefaults under the IAB's standard keys.
    private static func prebidSignals() -> Prebid.Signals {
        let d = UserDefaults.standard
        let gdpr = d.object(forKey: "IABTCF_gdprApplies") as? NSNumber
        return Prebid.Signals(gdprApplies: gdpr.map { $0.intValue == 1 }, tcString: d.string(forKey: "IABTCF_TCString") ?? "",
                              usPrivacy: d.string(forKey: "IABUSPrivacy_String") ?? "", gpp: d.string(forKey: "IABGPP_HDR_GppString") ?? "",
                              gppSid: d.string(forKey: "IABGPP_GppSID") ?? "")
    }

    func slot(_ name: String) -> FullScreenSlot {
        if let s = slots[name] { return s }
        let s = FullScreenSlot(name: name, env: self); slots[name] = s; return s
    }

    private var rewardUser = ""
    private var rewardData = ""
    func setRewardUser(_ u: String, _ c: String) { rewardUser = u; rewardData = c }
    func setTrafficSource(_ s: String?, _ c: String?) { TrafficSource.setApp(store, s, c) }
    func setAppKeyValue(_ k: String, _ v: String?) { if let v = v { appKv[k] = v } else { appKv.removeValue(forKey: k) } }

    // MARK: events

    private func header() -> EventLog.Header {
        let info = Bundle.main.infoDictionary
        var sys = utsname(); uname(&sys)
        let machine = withUnsafePointer(to: &sys.machine) { $0.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) } }
        let country = String((Locale.current.regionCode ?? "").prefix(2))
        var h = EventLog.Header(key: key, install: installId, session: sessionId, sdk: vfxVersion, appVersion: (info?["CFBundleShortVersionString"] as? String) ?? "",
                               os: UIDevice.current.systemVersion, device: String(machine.prefix(60)), country: country, ab: cfg?.ab ?? "", sample: cfg?.sample ?? 1.0, engine: adEngine.name)
        if let c = cfg, c.adidSend {   // PROTOCOL.md, "adid": only where the user allows it
            let d = UserDefaults.standard
            let gdpr: Bool? = (d.object(forKey: "IABTCF_gdprApplies") as? NSNumber).map { $0.intValue == 1 } ?? (d.string(forKey: "IABTCF_gdprApplies")).flatMap { Int($0) }.map { $0 == 1 }
            let pc = d.string(forKey: "IABTCF_PurposeConsents") ?? ""
            let att = DeviceIds.attStatus()
            h.adid = AdIdRules.idfa(send: true, child: c.child, underAge: c.underAge, gdprApplies: gdpr, purposeConsents: pc, att: att, id: att == "authorized" ? DeviceIds.idfa() : nil)
            if AdIdRules.vendorAllowed(send: true, child: c.child, underAge: c.underAge, gdprApplies: gdpr, purposeConsents: pc) {
                h.idfv = UIDevice.current.identifierForVendor?.uuidString ?? ""
                h.att = att
            }
        }
        if cfg?.ltvOn == true {   // PROTOCOL.md, "ltv": the app's install time (its Documents folder's creation date) and traffic source
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
               let made = (try? FileManager.default.attributesOfItem(atPath: docs.path))?[.creationDate] as? Date {
                h.installTime = Int64(made.timeIntervalSince1970 * 1000)
            }
            (h.source, h.campaign) = TrafficSource.current(store)
        }
        return h
    }

    func flushNow() {
        guard let c = cfg, c.eventsOn else { return }
        events.flush(url: c.eventsUrl, header: header())
    }

    private func scheduleFlush() {
        if let t = flushToken { cancel(t) }; flushToken = nil
        guard let c = cfg, c.eventsOn else { return }
        flushToken = post(delayMs: Int64(c.flushSec) * 1000) { [weak self] in self?.flushToken = nil; self?.flushNow(); self?.scheduleFlush() }
    }

    // MARK: the app in front, or not

    @objc private func didBecomeActive() {
        if active { return }
        active = true
        onForeground()
        if !consentDone, cfg != nil { proceed() }
        if !coldHandled { coldHandled = true; maybeAppOpen(cold: true) }
    }
    private var coldHandled = false

    @objc private func didEnterBackground() {
        active = false
        backgroundAt = clock()
        if fullScreenShowing { skipNextAppOpen = true }   // the user left from an ad (a click): no app open ad on the way back
        flushNow()
        if let t = flushToken { cancel(t) }; flushToken = nil
    }

    private func onForeground() {
        let now = clock()
        let timeout = Int64(cfg?.sessionTimeoutSec ?? 1800) * 1000
        if sessionId.isEmpty || (backgroundAt > 0 && now - backgroundAt > timeout) { startSession() }
        if options.settingsForTesting == nil, cfg == nil || now - configAt > Int64(cfg!.ttlSec) * 1000 { fetchConfig("foreground") }
        // after a while away, give up on giving up: load again
        slots.values.forEach { $0.load(fresh: $0.state == "gave up") }
        checkPassEnded(); schedulePassEnd()
        if backgroundAt > 0 { maybeAppOpen(cold: false) }
        scheduleFlush()
    }

    private func startSession() {
        sessionNumber = Int(store.getLong(Sdk.kSessions, 0)) + 1
        store.putLong(Sdk.kSessions, Int64(sessionNumber))
        sessionId = UUID().uuidString
        pacer.startSession(number: sessionNumber, at: clock())
        fullThisSession = 0; offeredThisSession = false
        sesSent = false
        if cfg?.eventsOn == true { sendSession() }
    }
    private func sendSession() { sesSent = true; events.add("ses", ["n": sessionNumber, "first": sessionNumber == 1]) }

    /// App open ads: on a return to the app, or at a cold start when one is ready soon enough.
    func maybeAppOpen(cold: Bool) {
        guard let c = cfg else { return }
        if skipNextAppOpen { skipNextAppOpen = false; return }
        guard let p = c.placements.values.first(where: { $0.format == .appOpen && $0.on && $0.autoShow }), active, let vc = Presenter.top() else { return }
        if fullScreenShowing { return }
        let s = slot(p.name)
        if s.isReady() { s.show(presenter: vc, callbacks: VfxShowCallbacks()) }
        else if cold && clock() - coldStartAt < 4000 { _ = post(delayMs: 800) { [weak self] in if let self = self, self.clock() - self.coldStartAt < 4000 { self.maybeAppOpen(cold: true) } } }
        else { s.load() }
    }

    /// The first screen may already be in front when the app initializes late.
    func start() {
        if UIApplication.shared.applicationState == .active && !active { didBecomeActive() }
        if let testing = options.settingsForTesting {   // a demo or a test: these settings, nothing fetched, nothing kept
            guard let c = ConfigParser.parse(testing) else { VLog.e("settingsForTesting: not settings this SDK understands."); announce(); return }
            VLog.w("Using settings given by the app (testing only), not the platform's.")
            configAt = clock()
            setConfig(c, "testing")
            proceed()
            return
        }
        if cfg != nil { proceed() }
        if configFrom != "platform" { fetchConfig("start") }
    }

    func resetConsent() { adEngine.consent.reset(); consentDone = false; consentAsked = false }
    func isEngineReady() -> Bool { engineReady }

    private func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")) ?? "" }
}
