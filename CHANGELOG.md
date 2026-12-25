# Changelog

## Unreleased

- `docs/PROTOCOL.md`: the settings' `tv` block and TV events (the Android SDK's vfx-tv, 1.9.0: Android TV and Fire TV).
  This SDK ignores the block; Apple TV comes later (docs/CTV-PLAN.md on the platform). The TV requests carry the video's
  length (`vid_d`, read from the video when the app does not give it) and, under Ad Manager's ad rules, the app's cue
  points (`allcues`).

## 1.8.0 (25 Dec 2026)

- **Native ads on iOS.** New `VfxNativeView(placement:)`: a native ad drawn in the SDK's own layout, "small" (icon,
  headline, advertiser, button) or "medium" (with the media and the description), the one the platform names, with the
  "Ad" badge, in light and dark. Every asset Google gives is registered with its `NativeAdView`, as Google's policy asks.
  A native placement the platform says to preload has one ad waiting, so a view shows at once; the ad-free pass empties
  native views while it lasts. Google's demo settings (`VfxOptions.googleDemoAds()`) gain `native` and `native_small`.
- **Prebid for native** (PROTOCOL.md, "prebid"): a native placement the settings give a stored imp is bid for before
  Google is asked, when the platform's Prebid block names its Prebid native format (`nativeFormat`). The winner's `hb_*`
  keys go on the Google request, which then also accepts that custom native format. If Ad Manager picks the Prebid line
  item, the SDK draws the winning bid itself (OpenRTB Native 1.2) in the same layout, with the bid's privacy link; the
  impression counts once half the ad has been on screen for a second with the app in front (the bid's trackers are
  called and Ad Manager is told), and a tap opens the bid's link (web or App Store only) and calls its click trackers.
  Without the platform's Prebid block, or without its native format, nothing about Prebid happens.
- Core: `NativeCache`, `NativeBid`, `PrebidNativeWin`, `EngineRequest.customFormatId`, the `NativeEngine` protocol and
  `PrebidRunner.runFull` (tested in `NativeAdsTests`).

## 1.7.1 (24 Dec 2026)
- **The podspec says 1.7.1.** 1.7.0's podspec still said 1.6.0, so a Podfile line at `:tag => '1.7.0'` could not satisfy a
  plugin that needs 1.7 (Flutter, React Native, Unity). Same code as 1.7.0; CI now checks that the podspec, the SDK's
  version and this changelog agree.

## 1.7.0 (24 Dec 2026)
- **Prebid for rewarded, rewarded interstitial and app open** (PROTOCOL.md, "prebid"): a placement of these formats that the
  settings give a stored imp is bid for before Google is asked, as banners and interstitials are; the winner's `hb_*` keys
  go to every floor tier. A video win needs nothing from the app: it is a VAST creative Google's SDK plays in the full-screen
  ad. Native is still not bid for (drawing a Prebid native ad comes in a later version). Without the platform's Prebid
  block, nothing changes.

## 1.6.0 (24 Dec 2026)
- **Lifetime value** (off unless the platform's settings carry an `ltv` block, PROTOCOL.md): each events batch's header
  then carries the app's own install time (`it`: the creation date of the app's Documents folder, so the platform tells
  new installs from users updating the app) and the install's traffic source and campaign (`src`, `cmp`) from the new
  `VisionForgeX.setTrafficSource(_:_:)`. Without the block, nothing changes.

## 1.5.0 (24 Dec 2026)
- **Rewarded ad verification** (off unless the platform's settings carry an `ssv` block, PROTOCOL.md): new
  `VisionForgeX.setRewardUser(_:_:)` names the player. Before a rewarded or rewarded interstitial ad is presented, the
  SDK sets Google's `ServerSideVerificationOptions` on it (user identifier, custom reward text `vfx1|tag|placement|data`),
  so Google's verified reward reaches the platform, which passes it on to the game's server, signed. Without the block,
  nothing is set, as before.

## 1.4.1 (24 Dec 2026)
- **Fix for apps that take the SDK through CocoaPods** (Flutter, React Native, Unity and the `pod 'VisionForgeX'` line):
  1.4.0 did not compile there (`no such module 'VfxCore'` in `WebPaceHub.swift`), because CocoaPods builds the two
  source folders as one module. Swift Package Manager apps were not affected. Nothing else changed.
- CI now also builds the SDK the way CocoaPods does (`pod lib lint`) and checks that every `import VfxCore` in the
  `VisionForgeX` folder is guarded, so this cannot reach a release again.

## 1.4.0 (23 Dec 2026)
- **Ad revenue to Google Ads, Meta and TikTok without an attribution tool** (off unless the platform says so,
  docs/PROTOCOL.md `mmp`, `adid`): each impression's revenue to Google Analytics for Firebase as `ad_impression` (for
  Google Ads), to the Facebook SDK as `AdImpression`, and to the TikTok Business SDK (`trackEvent:withProperties:`),
  when the app has them (found by name). For the platform's own sending to Meta and TikTok, the events carry the IDFA
  only after the user allowed tracking (the SDK reads the ATT status, never asks), the ID for vendor and the ATT status,
  never for children or under-age users or without TCF purpose 1 consent where the GDPR applies. Links AdSupport.
- **Shared pacing with the app's web pages** (off unless the platform's settings carry `"web": {"pace": true}`,
  docs/PROTOCOL.md): `VisionForgeX.attachWebView(_:)` (and `detachWebView(_:)`) gives the pages a `WKWebView` shows a
  bridge, `window.VisionForgeXApp` (a document-start script kept up to date by the SDK, and a `vfxApp` message
  handler, main frame only). A page running the VisionForgeX tag with In-app shared pacing on then asks before its
  interstitial and says when one was seen, so the app's and the page's full-screen ads keep one gap, never overlap,
  and both stop during an ad-free pass. A full-screen ad kept back by a page's recent one answers `web` (was `gap`).
  New event `web` (`held` / `shown`). Same behaviour as Android 1.4.0; the app's own user scripts are kept.
- **The ad-free pass and rewarded offers** (off unless the platform's settings carry a `pass` block, docs/PROTOCOL.md):
  "watch a video" or "remove ads" bought with the app's own StoreKit code, with the timing, hours, formats removed and
  words set on the platform. The offer appears by itself after the platform's number of full-screen ads in a session (a
  plain system alert), or from the app's own button with `VisionForgeX.showPassOffer(from:)`. While a pass lasts the
  formats it removes are not shown (`show()` answers `pass`; banners empty at once and fill again when it ends);
  rewarded ads still show. New: `isAdFree`, `adFreeUntil`, `grantAdFree(hours:)` (after the purchase succeeds; 0 = for
  good), `clearAdFree()`, `hasPassOffer`, `showPassOffer(from:)`, `passListener` (`VfxPassListener`:
  `onPurchaseRequested(productId:hours:)`, `onPassChanged(active:untilMs:)`). The SDK links no billing library. Same
  behaviour as Android 1.4.0.

## 1.3.0 (15 Nov 2026)
- **Ad revenue to AppsFlyer and Adjust** (off unless the platform's settings carry an `mmp` block): each impression's
  revenue from Google's paid event goes to AppsFlyer (6.15+, `logAdRevenue`, mediation network Google AdMob, with the
  serving network, ad unit, format and placement) and/or Adjust (`trackAdRevenue`, source `admob_sdk`, with the ad
  unit and placement). Found in the app by name (`NSClassFromString`): the SDK links neither, an app without them is
  unchanged, and one switched on but missing is said once in the log. Never in test mode, never a zero value.
  Same behaviour as Android 1.3.0 (docs/PROTOCOL.md).

## 1.2.0 (15 Nov 2026)
- **Google Mobile Ads 13.x** (was 11.x). Google deprecated 11.x on 4 Feb 2026 and stops serving it in Q2 2027; 13.x is
  supported until Q1 2028. Google's Swift names since 12.0 (`MobileAds.shared`, `AdManagerRequest`, `AdManagerBannerView`,
  `load(with:request:)`, `present(from:)`), the age treatment as one setting (CHILD or TEEN), paid events through the
  delegates. Google has no Next-Gen SDK for iOS: this is the iOS side of the same move. Needs Xcode 16.
- Banners ask for sizes from the largest down, as on Android: Google's large anchored adaptive size, the standard one
  and 320x50 in one request, then the standard alone, then 320x50, in the same load; the size that filled is kept.
- The request agent "VisionForgeX" on every request, as on Android.
- Events carry `eng` (`gma-ios-13`), the Google SDK under the app (docs/PROTOCOL.md).
- Includes 1.1.0.

## 1.1.0 (not released)
- Prebid for apps (off unless the platform's settings carry a `prebid` block): banners and interstitials first ask
  VisionForgeX's own Prebid Server for bids, waiting at most the settings' time, and give the winner's `hb_*` keys to
  Google's request; no bid or a slow server means Google alone, as before. Pauses itself after repeated failures,
  does not ask when GDPR applies without a consent string, sends no advertising ID or location. New event `pb`.
  Same behaviour as Android 1.1.0 (docs/PROTOCOL.md).
- Not yet built on a Mac: the first run of the CI workflow is the first compile.

## 1.0.0 (not released)
- Also as a CocoaPod (`VisionForgeX.podspec`), which the Flutter and React Native wrappers use.
First version for iOS, matching the Android SDK 1.0.x's protocol (docs/PROTOCOL.md version 1).
- Settings from the platform, cached, refreshed by their time; consent through Google's User Messaging Platform.
- Interstitial, rewarded, rewarded interstitial and app open ads: preloaded, expiring before Google's limits, floors asked highest first, retried after a growing wait, paced by the platform's caps.
- Anchored adaptive and collapsible banners, refreshed only while seen (never faster than 30 s).
- Events batched to the platform (a file keeps them over a restart), Google's paid event as live revenue, experiments, key-values.
- Not in 1.0.0: native ads (a placement of that format is ignored), the debug panel, gzip of event batches.
- Written against Google Mobile Ads 11.x. Not yet built on a Mac: the first run of the CI workflow is the first compile.
