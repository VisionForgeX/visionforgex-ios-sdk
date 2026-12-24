import UIKit
import WebKit
#if canImport(VfxCore)
@_exported import VfxCore
#endif

/// The VisionForgeX SDK. Start it once, as early as you can (application(_:didFinishLaunchingWithOptions:) or your App's init):
///
///     VisionForgeX.initialize(appKey: "vfx_…your app key…")
///
/// Then show ads by placement name, as set on apps.visionforgex.com:
///
///     VisionForgeX.interstitial("level_complete").show(from: self)
///     VisionForgeX.rewarded("extra_life").show(from: self) { type, amount in giveReward() }
///
/// Everything else — what each placement requests, how often, when it may show, its floors, consent,
/// experiments — is decided by the platform and arrives as the app's settings.
public enum VisionForgeX {
    /// This SDK's version.
    public static let version = vfxVersion

    static var sdk: Sdk?
    private static var ready = false
    private static var waiting: [() -> Void] = []

    /// Starts the SDK: its settings are fetched (and the last ones used meanwhile), consent asked where the law
    /// needs it (Google's form), and the placements that preload begin loading. Call it once, on the main thread.
    public static func initialize(appKey: String, options: VfxOptions = VfxOptions(), completion: ((VfxStatus) -> Void)? = nil) {
        if let s = sdk { s.addListener(completion); return }
        let s = Sdk(key: appKey.trimmingCharacters(in: .whitespacesAndNewlines), options: options, engine: GmaEngine())
        sdk = s
        if let pr = pendingRewardUser { s.setRewardUser(pr.0, pr.1); pendingRewardUser = nil }
        if let pt = pendingTrafficSource { s.setTrafficSource(pt.0, pt.1); pendingTrafficSource = nil }
        pendingWeb.allObjects.forEach { s.web.attach($0) }; pendingWeb.removeAllObjects()
        s.addListener { st in
            if st.ready { markReady() }
            completion?(st)
        }
        s.start()
    }

    /// True once the SDK has settings that allow ads and consent allows requests.
    public static var isReady: Bool { sdk?.canRequest() == true }

    /// An interstitial placement.
    public static func interstitial(_ placement: String) -> VfxFullScreen { VfxFullScreen(placement, .interstitial) }
    /// A rewarded placement.
    public static func rewarded(_ placement: String) -> VfxFullScreen { VfxFullScreen(placement, .rewarded) }
    /// A rewarded interstitial placement.
    public static func rewardedInterstitial(_ placement: String) -> VfxFullScreen { VfxFullScreen(placement, .rewardedInterstitial) }
    /// An app open placement (shown by itself when the platform turns that on; or call show()).
    public static func appOpen(_ placement: String) -> VfxFullScreen { VfxFullScreen(placement, .appOpen) }

    /// Loads every placement that preloads (only needed with `autoPreload = false`).
    public static func preloadAll() { sdk?.preloadAll() }

    /// A key-value of the app's own added to every request (e.g. "level" → "12"), for targeting and reports in
    /// Ad Manager. Keys: lowercase letters, digits and _, at most 20; "vfx_" is ours. Nil removes it.
    public static func setKeyValue(_ key: String, _ value: String?) {
        if key.range(of: "^[a-z0-9_]{1,20}$", options: .regularExpression) == nil || key.hasPrefix("vfx_") {
            VLog.w("Key-value \"\(key)\" not used: lowercase letters, digits and _, at most 20, not starting with vfx_."); return
        }
        sdk?.setAppKeyValue(key, value.map { String($0.prefix(40)) })
    }

    /// Rewarded ad verification: the app's own name for the player (and, optionally, its own data, up to 256
    /// characters), which Google sends back with every verified reward so the game's server knows whom to reward. Used
    /// only when the platform has rewarded ad verification on for this app; call it when the player signs in, and again
    /// with nil on sign-out. Never an email address or anything personal: an ID of your own.
    public static func setRewardUser(_ userId: String?, _ customData: String? = nil) {
        let (u, c) = RewardCheck.clean(userId, customData)
        if let s = sdk { s.setRewardUser(u, c) } else { pendingRewardUser = (u, c) }
    }
    static var pendingRewardUser: (String, String)?

    /// Lifetime value: where this install came from, when the app knows it (e.g. "meta" and the campaign's name, from
    /// its AppsFlyer or Adjust attribution). Kept on the device; sent only when VisionForgeX has lifetime value on for
    /// the app. Nil removes it.
    public static func setTrafficSource(_ source: String?, _ campaign: String? = nil) {
        if let s = sdk { s.setTrafficSource(source, campaign) } else { pendingTrafficSource = (source, campaign) }
    }
    static var pendingTrafficSource: (String?, String?)?

    /// Whether the app must offer a "Privacy options" button (users in the EEA, UK, Switzerland, some US states).
    public static var isPrivacyOptionsRequired: Bool { sdk?.adEngine.consent.privacyOptionsRequired() == true }

    /// Opens Google's privacy options form, from the app's "Privacy options" button.
    public static func showPrivacyOptions(from viewController: UIViewController, completion: ((String?) -> Void)? = nil) {
        guard let c = sdk?.adEngine.consent else { completion?("no consent engine"); return }
        c.showPrivacyOptions(from: viewController) { err in DispatchQueue.main.async { completion?(err) } }
    }

    /// Mutes video ads (the app's own sound setting).
    public static func setMuted(_ muted: Bool) { sdk?.adEngine.setMuted(muted) }

    /// Google's ad inspector, for checking a live build.
    public static func openAdInspector(from viewController: UIViewController) { sdk?.adEngine.openInspector(from: viewController) }

    /// Every ad event as it happens (nil stops it). Called on the main thread.
    public static var eventListener: ((VfxEvent) -> Void)? {
        get { sdk?.eventListener }
        set { sdk?.eventListener = newValue }
    }

    /// What each impression earned, for the app's own analytics: Firebase, AppsFlyer, Adjust (nil stops it).
    public static var revenueListener: ((VfxRevenue) -> Void)? {
        get { sdk?.revenueListener }
        set { sdk?.revenueListener = newValue }
    }

    /// Where the settings came from: "platform", "cache", "testing", or "none".
    public static func settingsSource() -> String { sdk?.configFrom ?? "none" }

    /// Sends the events waiting now (they are sent by themselves too).
    public static func flush() { sdk?.flushNow() }

    // MARK: the ad-free pass (SDK 1.4.0)

    /// True while the user has an ad-free pass: the formats the platform chose stop (rewarded never).
    public static var isAdFree: Bool { sdk?.pass.active() == true }

    /// When the pass ends (ms since 1970): `Int64.max` for good, 0 when there is none.
    public static var adFreeUntil: Int64 { guard let p = sdk?.pass, p.active() else { return 0 }; return p.until() }

    /// Starts the pass, or makes it longer: call it when the app's own purchase of the pass succeeded (the product
    /// `onPurchaseRequested` named), with its `hours`; 0 = for good. The app may also give a pass itself.
    public static func grantAdFree(hours: Int) {
        guard let s = sdk else { VLog.w("grantAdFree: initialize the SDK first."); return }
        DispatchQueue.main.async { s.grantAdFree(hours) }
    }

    /// Ends the pass now (a refunded purchase, for example).
    public static func clearAdFree() { guard let s = sdk else { return }; DispatchQueue.main.async { s.clearAdFree() } }

    /// True when the platform offers a pass in this app now and the user has none.
    public static var hasPassOffer: Bool { sdk?.config()?.pass != nil && !isAdFree }

    /// Shows the platform's offer now, from the app's own "Remove ads" button (it also appears by itself when the
    /// platform's timing says). False when there is nothing to offer. Call on the main thread.
    @discardableResult
    public static func showPassOffer(from viewController: UIViewController) -> Bool { sdk?.showOffer(viewController, counted: false) == true }

    /// Where the pass tells the app things: buying requested, the pass started or ended (nil stops it). Kept strongly.
    public static var passListener: VfxPassListener?

    /// Shared pacing with the web pages this WKWebView shows (SDK 1.4.0; off unless the platform switches it on for the
    /// app). Pages running the VisionForgeX tag with In-app shared pacing on then wait for the app's gap between
    /// full-screen ads, never show one over the app's, and stop during an ad-free pass; their interstitials count as
    /// the app's last full-screen ad. Call it once per web view, before it loads its first page, on the main thread;
    /// before `initialize` is fine. The page sees `window.VisionForgeXApp`, which only answers pacing questions.
    public static func attachWebView(_ webView: WKWebView) {
        if let s = sdk { s.web.attach(webView) } else { pendingWeb.add(webView) }
    }
    /// Stops sharing pacing with this web view.
    public static func detachWebView(_ webView: WKWebView) { pendingWeb.remove(webView); sdk?.web.detach(webView) }
    private static let pendingWeb = NSHashTable<WKWebView>.weakObjects()

    // MARK: inside

    static func whenReady(_ f: @escaping () -> Void) { DispatchQueue.main.async { if ready { f() } else { waiting.append(f) } } }
    private static func markReady() { DispatchQueue.main.async { ready = true; let w = waiting; waiting = []; w.forEach { $0() } } }
}

/// One full-screen placement: `VisionForgeX.interstitial("level_complete")`.
public final class VfxFullScreen {
    public let placement: String
    public let format: VfxFormat
    init(_ placement: String, _ format: VfxFormat) { self.placement = placement; self.format = format }

    /// An ad is loaded and fresh, so show() will show it (if the pacing allows).
    public func isReady() -> Bool { VisionForgeX.sdk?.slot(placement).isReady() == true }

    /// Loads one if none is waiting (placements that preload do this by themselves).
    public func load() { VisionForgeX.sdk?.slot(placement).load(fresh: true) }

    /// Shows it if one is ready and the pacing allows; otherwise `callbacks.onNotShown` says why, and the app
    /// carries on. Safe to call at every opportunity: the platform's pacing decides.
    public func show(from viewController: UIViewController? = nil, callbacks: VfxShowCallbacks = VfxShowCallbacks()) {
        guard let s = VisionForgeX.sdk else { callbacks.onNotShown?("not_ready"); return }
        if let p = s.config()?.placements[placement], p.format != format {
            VLog.w("\"\(placement)\" is a \(p.format.wire) placement on the platform, not \(format.wire).")
        }
        s.slot(placement).show(presenter: viewController ?? Presenter.top(), callbacks: callbacks)
    }

    /// Rewarded formats: `show(from: self) { type, amount in … }`.
    public func show(from viewController: UIViewController? = nil, onReward: @escaping (String, Int) -> Void) {
        show(from: viewController, callbacks: VfxShowCallbacks(onReward: onReward))
    }
}

/// The ad-free pass (SDK 1.4.0; the platform decides the offer, its timing and words). Set
/// `VisionForgeX.passListener` when the platform may offer buying the pass: the SDK links no store library.
public protocol VfxPassListener: AnyObject {
    /// The user chose to buy the pass: sell `productId` with the app's own StoreKit code. When the purchase succeeds,
    /// call `VisionForgeX.grantAdFree(hours:)` with `hours` (0: for good). If it fails, do nothing.
    func onPurchaseRequested(productId: String, hours: Int)
    /// The pass started, grew, or ended. `untilMs`: when it ends, `Int64.max` for good, 0 when it is over.
    func onPassChanged(active: Bool, untilMs: Int64)
}
public extension VfxPassListener {
    func onPassChanged(active: Bool, untilMs: Int64) {}
}

/// A view the ad-free pass hides while it lasts (banners): told when it starts or ends.
protocol PassAware: AnyObject { func passChanged() }

/// The offer, as a plain system alert: the platform's title and words, "watch" (when a video is ready), "buy" (when the
/// platform offers it) and "later". Nothing here decides anything.
enum PassDialog {
    static func show(on vc: UIViewController, _ s: PassSettings, canWatch: Bool, videosLeft: Int, onWatch: @escaping () -> Void, onBuy: @escaping () -> Void, onLater: @escaping () -> Void) {
        let body = canWatch && s.watch != nil && videosLeft > 1 ? s.prompt.body + "\n\n\(videosLeft) videos to go." : s.prompt.body
        let a = UIAlertController(title: s.prompt.title, message: body, preferredStyle: .alert)
        if canWatch && s.watch != nil { a.addAction(UIAlertAction(title: s.prompt.watchLabel, style: .default) { _ in onWatch() }) }
        if s.buy != nil { a.addAction(UIAlertAction(title: s.prompt.buyLabel, style: .default) { _ in onBuy() }) }
        a.addAction(UIAlertAction(title: s.prompt.laterLabel, style: .cancel) { _ in onLater() })
        let top = Presenter.top() ?? vc
        top.present(a, animated: true)
    }
}

