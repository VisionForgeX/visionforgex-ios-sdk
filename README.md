# VisionForgeX SDK for iOS

The SDK for iOS apps monetized with [VisionForgeX](https://apps.visionforgex.com): Google Ad Manager demand
(Google Ad Exchange) through the app's VisionForgeX account, with every decision made on the platform, not in the app.

- **One line to start.** The app's settings come from the platform, are cached, and change without an app update:
  what each placement requests, banner refresh, pacing and caps, preloading, price floors, consent, experiments.
- **Formats.** Anchored adaptive and collapsible banners, interstitial, rewarded, rewarded interstitial, app open and
  native (1.8.0: the "small" and "medium" layouts, as on Android).
- **More shown, less waiting.** Full-screen ads are loaded in advance and replaced before Google's expiry; a failed
  load is retried after a growing wait; banners refresh only while seen.
- **Floors**, **pacing**, **consent** (Google's User Messaging Platform), **live revenue** (Google's paid event) and
  **experiments**, as on Android.

[docs/PROTOCOL.md](docs/PROTOCOL.md) describes everything the SDK and the platform say to each other.

## Add it

Xcode → File → Add Package Dependencies → `https://github.com/VisionForgeX/visionforgex-ios-sdk` → add the
**VisionForgeX** library to your app target. It brings Google Mobile Ads 13 and Google's consent SDK; remove your own
Google Mobile Ads package if you have one.

`Info.plist`: the App ID shown on your app's page on VisionForgeX, and Google's SKAdNetwork identifiers (list on
Google's site).

```xml
<key>GADApplicationIdentifier</key>
<string>ca-app-pub-…~…</string>
```

## Start it

```swift
import VisionForgeX

@main struct MyApp: App {
    init() { VisionForgeX.initialize(appKey: "vfx_…your app key…") }
    var body: some Scene { WindowGroup { ContentView() } }
}
```

UIKit: call it in `application(_:didFinishLaunchingWithOptions:)`. The key is on your app's page on VisionForgeX
(VisionForgeX SDK panel).

## Show ads, by placement name

```swift
// at a natural pause: call at every one; the platform decides whether an ad shows now
VisionForgeX.interstitial("level_complete").show(from: self)

// rewarded
VisionForgeX.rewarded("extra_life").show(from: self) { type, amount in giveReward() }

// know what happened
VisionForgeX.interstitial("level_complete").show(from: self, callbacks: VfxShowCallbacks(
    onDismissed: { goOn() }, onNotShown: { reason in goOn() }))

// a banner (UIKit; in SwiftUI wrap it in a UIViewRepresentable)
let banner = VfxBannerView(placement: "home_banner")

// a native ad (1.8.0): give it a width, its height follows the layout the platform names ("small" or "medium")
let native = VfxNativeView(placement: "feed_native")
```

App open ads show by themselves on return to the app when the platform turns that on.

## Test before you have an account

```swift
VisionForgeX.initialize(appKey: "demo", options: .googleDemoAds())   // Google's demo units; nothing is sent anywhere
```

Placements: `banner`, `collapsible_banner`, `interstitial`, `rewarded`, `rewarded_interstitial`, `app_open`, `native`,
`native_small`.

## Privacy options and revenue

```swift
if VisionForgeX.isPrivacyOptionsRequired { VisionForgeX.showPrivacyOptions(from: self) }
VisionForgeX.revenueListener = { r in /* r.valueMicros, r.currency, r.precision → your analytics */ }
```

Ad revenue in **AppsFlyer** (6.15 or newer) or **Adjust**: when VisionForgeX switches it on for the app, the SDK sends
each impression's revenue to them itself (AppsFlyer `logAdRevenue` as Google AdMob mediation, with the serving network,
ad unit, format and placement; Adjust `trackAdRevenue` with source `admob_sdk`). The app adds and starts the tool as
its own guide says; VisionForgeX finds it and never sets it up. Not in the app: nothing is sent. Demo ads are never
sent. Do not also forward Google's paid events to the same tool yourself, or each impression counts twice.

## The ad-free pass (1.4.0)

When the platform switches it on for the app, users are offered a break from ads: watch a short video, or buy "remove
ads" in the app. When the offer appears, how long a pass lasts, what it removes and its words are set on
apps.visionforgex.com. Watching needs nothing from you. Buying needs one listener, because the SDK does not include
StoreKit code:

```swift
final class PassSeller: VfxPassListener {
    func onPurchaseRequested(productId: String, hours: Int) {
        // Sell productId with StoreKit, as the app sells anything else. When the purchase succeeds:
        VisionForgeX.grantAdFree(hours: hours)      // 0 hours: for good
    }
    func onPassChanged(active: Bool, untilMs: Int64) { /* hide your "Remove ads" button while active */ }
}
VisionForgeX.passListener = PassSeller()
```

A "Remove ads" button of your own can open the same offer: `VisionForgeX.showPassOffer(from: viewController)`.
`VisionForgeX.isAdFree` says whether a pass lasts; `clearAdFree()` ends one (a refund). Rewarded ads are never removed.

## Ad revenue to Google Ads, Meta and TikTok (1.4.0)

Nothing to code: switched on per app on apps.visionforgex.com. Each impression's revenue goes to Google Analytics for
Firebase as `ad_impression` (link Firebase to Google Ads), to the Facebook SDK as `AdImpression`, and to the TikTok
Business SDK, when the app has them; or VisionForgeX sends it to Meta and TikTok itself. The IDFA goes only after the
user allowed tracking: show Apple's App Tracking Transparency prompt (`NSUserTrackingUsageDescription`) if the app wants
it to; the SDK never asks.

## Web pages in the app (1.4.0)

If the app shows a website's pages in a `WKWebView` and that website runs the VisionForgeX tag, the two can share
full-screen ad pacing: the page's interstitial waits for the app's gap, never shows over the app's own, and stops
during an ad-free pass, and the app's next full-screen ad waits after the page's. Hand the web view to the SDK once,
before it loads its first page:

```swift
VisionForgeX.attachWebView(webView)
```

Nothing changes until shared pacing is switched on for the app on apps.visionforgex.com (and for the site, In-app).
The page then sees `window.VisionForgeXApp`, which answers pacing questions only. `detachWebView(_:)` stops it.

## Rewarded ad verification (1.5.0)

For games where a reward is worth something (coins, lives, a level): Google itself confirms each rewarded ad that was
watched to the end, and VisionForgeX passes the reward on to your game's server, signed, so a player cannot fake one.
Name the player once they are known:

```swift
VisionForgeX.setRewardUser("player-42")
VisionForgeX.setRewardUser("player-42", "level=7")   // with data of your own, sent back to your server
VisionForgeX.setRewardUser(nil)                      // on sign-out
```

Use an ID of your own, never an email address. Keep rewarding the player in `onReward` at once, as before; your server
checks each reward against the one VisionForgeX sends. Nothing changes until rewarded ad verification is switched on for
the app on apps.visionforgex.com, where its page shows the address to give Ad Manager and how your server checks the
signature.

## Lifetime value (1.6.0)

VisionForgeX shows what a new user is worth from ads, day by day after install (D0 to D90), by country, app version and
traffic source. Nothing to code for it to count. To know each install's traffic source, tell the SDK what your
attribution tool found:

```swift
VisionForgeX.setTrafficSource("meta", "summer_sale")   // e.g. from AppsFlyer's or Adjust's attribution callback
```

It starts once lifetime value is switched on for the app on apps.visionforgex.com.

## Status

Version 1.8.0 is built on Google Mobile Ads 13.x (Xcode 16 or later); GitHub's Macs build and test it on every push.
What stays private is the platform; this repository holds only what runs in the app.
