# The VisionForgeX SDK protocol (version 1)

What an app running the VisionForgeX SDK says to `apps.visionforgex.com`, and what it is told back.
The SDK carries out what the platform decides; it holds no decision of its own. Every value here
comes from the platform, per app, and can change without an app update.

All bodies are JSON in UTF-8. Every time is milliseconds since 1970 (UTC) unless the name says
otherwise. Money is in **micros** (1,000,000 = one unit of the currency).

## 1. The settings: `GET /sdk/v1/config.php`

| Query | What |
|---|---|
| `k` | The app's key (shown on the app's page on the platform). Public: it is in the app. |
| `i` | The install ID: a random UUID the SDK makes once per install. Not an advertising ID. |
| `sv` | SDK version, e.g. `1.0.0` |
| `p` | `android` or `ios` |
| `b` | The app's package name (Android) or bundle ID (iOS), as installed |
| `av` | The app's version name |

Headers: `If-None-Match` with the last `ETag`. Answer `304` when nothing changed.

`200`:

```json
{
  "v": 1,
  "ttl": 3600,
  "app": { "enabled": true, "test": false, "reason": "" },
  "global": { "fullGapSec": 30, "sessionTimeoutSec": 1800, "log": "warn" },
  "consent": { "ump": true, "child": false, "underAge": false, "rating": "" },
  "events": { "on": true, "url": "https://apps.visionforgex.com/sdk/v1/events.php", "sample": 1.0, "batch": 20, "flushSec": 30 },
  "kv": { "vfx_app": "com.example.game" },
  "ab": "e1:b",
  "placements": {
    "level_complete": {
      "format": "interstitial", "on": true,
      "unit": "/21000000001,22000000002/vfxa-and-com-example-game-interstitial",
      "preload": true, "expiryMin": 55, "refreshSec": 0,
      "cap": { "minIntervalSec": 60, "maxPerSession": 0, "maxPerHour": 0, "maxPerDay": 0, "graceSec": 30, "graceSessions": 0, "everyNth": 1 },
      "retry": { "maxAttempts": 6, "baseSec": 2, "maxSec": 64 },
      "floors": { "key": "vfx_fl", "tiers": ["300", "150"], "timeoutMs": 2500 },
      "collapsible": "", "template": "", "autoShow": false
    }
  }
}
```

- `app.enabled` false: show no ads at all (the app is paused, not approved, or the SDK is off for it).
  `reason` says why, for the log.
- `app.test`: use Google's demo ad units instead of `unit` (the platform already put them in `unit`).
- `global.fullGapSec`: the least time between any two full-screen ads that are not rewarded.
- `global.sessionTimeoutSec`: a session ends after this long in the background.
- `consent.ump`: ask Google's User Messaging Platform for consent where the law needs it, before any
  ad request. `child` / `underAge`: Google's child-directed and under-age-of-consent tags. `rating`:
  the highest ad content rating (`G`, `PG`, `T`, `MA`, or empty for none).
- `prebid` (optional, absent unless the platform has Prebid on for this app): `{ "url": "<Prebid Server auction address>",
  "request": "<stored request id>", "timeoutMs": 800, "breaker": { "failures": 3, "pauseSec": 600 } }` (and, when the
  platform has a Prebid native format in Ad Manager, `"nativeFormat": "<custom native format ID>"`, which SDKs up to 1.7.x
  ignore). A placement may carry `"prebid": { "imp": "<stored imp id>" }`: SDKs 1.1.0–1.6.x use it for `banner` and
  `interstitial` only; 1.7.x for every format but `native` (rewarded, rewarded interstitial, app open too; a
  video win is a VAST creative Google's SDK plays itself); 1.8.0 and later for `native` too, and only when the block
  carries `nativeFormat`. **Native (1.8.0):** the Google request then also accepts that custom native format. When Ad
  Manager returns it and its text variable `isPrebid` is `"1"`, the SDK draws the winning bid's markup itself (OpenRTB
  Native 1.2, the asset ids of the platform's native request: 1 title, 2 main image, 3 icon, 4 description, 5 sponsored
  by, 6 call to action; a bid without a title and an https main image is not drawn and counts as `nofill` with `err`
  `prebid-native`), in the placement's `template`. Its impression is counted once half the ad has been on screen for one
  second: the bid's impression trackers (and image event trackers) are called and Ad Manager is told (`recordImpression`).
  A tap opens the bid's link (http or https, or a store link: market: on Android, itms-apps: on iOS), calls its click trackers and tells Ad Manager
  (`performClick("isPrebid")`). A waiting native ad from a bid is kept no longer than the bid's `exp` (30 minutes when the
  bid gives none, never past an hour). Events: `fill` with `src` `Prebid (<bidder>)`, and `paid` with the bid's price per
  impression (`prec` `ESTIMATED`). Where both are present the
  SDK, before each ad request, POSTs a small OpenRTB request (the stored ids, plus what the device says about itself and
  the IAB consent strings it finds in the app's preferences; never an advertising ID or a location) to `url`, waits at
  most `timeoutMs` (clamped 100–3000), and adds the winning bid's `ext.prebid.targeting` keys (`hb_*` only) to the Google
  request's key-values on every floor tier. No bid, an error or a timeout: Google alone, as without the block.
  The SDK sends no request when GDPR applies and there is no consent string, and after `failures` errors or timeouts
  in a row it stops asking for `pauseSec`. Never present for child-directed or under-age apps or in test mode.
- `mmp` (optional, absent unless the platform switched it on for this app): `{ "appsflyer": true, "adjust": false }`.
  For each `true`, the SDK also gives every impression's revenue from Google's paid event to that attribution tool,
  when the app has it (AppsFlyer 6.15 or newer: `logAdRevenue` with mediation network Google AdMob, the serving
  network's name, and `ad_unit`, `ad_type`, `placement`; Adjust: `trackAdRevenue` with source `admob_sdk`, the unit
  and the placement). The SDK finds the tool in the app by name and never starts or configures it; a tool that is not
  there is skipped. Never in test mode, never a value of 0. The `paid` event to the platform is sent as before.
  SDK 1.4.0 adds the ad networks themselves, through their own SDKs in the app (each key absent unless on):
  `"firebase": true` (Google's `ad_impression` to Google Analytics for Firebase: `value`, `currency`, `ad_platform`
  "Google Ad Manager", `ad_source` the serving network, `ad_format`, `ad_unit_name`; Firebase linked to Google Ads
  makes it a conversion value), `"meta": true` (the Facebook SDK's `AdImpression` with `valueToSum` and `fb_currency`,
  `ad_type`), `"tiktok": "InAppADImpr"` or `"ImpressionLevelAdRevenue"` (that event through the TikTok Business SDK,
  with `value`, `currency`, `content_type`). Found by name, never started by the SDK, skipped when absent.
- `adid` (optional, SDK 1.4.0 on; only when the platform sends ad revenue to Meta or TikTok itself, never for a
  child-directed app): `{"send": true}`. Each events batch then carries the device's advertising ID (`adid`), only where
  the user allows it: not for an under-age user, not when the device limits ad tracking or gives the all-zero ID, where
  the GDPR applies only with TCF purpose 1 consent (`IABTCF_PurposeConsents` starting with 1), and on iOS only after the
  user allowed tracking (App Tracking Transparency; the SDK never asks). iOS batches also carry `idfv` (the ID for
  vendor) and `att` (`authorized`, `denied`, `restricted`, `notDetermined`).
- `pass` (optional, SDK 1.4.0 on; absent unless the platform switched the ad-free pass on for this app, never for a
  child-directed app): `{ "id": "p3", "removes": ["interstitial", "app_open", "banner", "native"], "watch": { "placement":
  "pass_reward", "ads": 1, "hours": 24 }, "buy": { "product": "remove_ads_week", "hours": 168 }, "prompt": { "afterFull": 3,
  "graceSessions": 1, "everyHours": 24, "maxPerDay": 1, "title": "…", "body": "…", "watchLabel": "…", "buyLabel": "…",
  "laterLabel": "…" } }`. `watch` and `buy` are each optional (at least one is there). While a pass lasts, the formats in
  `removes` are not shown (`show()` answers `pass`; banners and native views stay empty; a `capped` event with `why` =
  `pass`); rewarded formats are never removed. The SDK offers the pass by itself after the `afterFull`-th full-screen ad
  (not rewarded) of a session closes (0: only when the app calls `showPassOffer`), never in the first `graceSessions`
  sessions, at most once a session, `everyHours` apart and `maxPerDay` a day, never while a pass lasts, and only with a
  way to get it (the watch placement's video ready, or `buy`). Watching: after `ads` rewards from the watch placement
  the pass lasts `hours`. Buying: the SDK asks the app to sell `product` (the app's own store; the SDK links no billing
  library); the app calls `grantAdFree(hours)` when the purchase succeeds (`hours` 0 = for good). A pass granted while
  one lasts adds its hours to the end. A pass is kept on the device with the formats it removed then, so it ends at
  its time even if the platform switches the offer off. A new `id` (the offer changed) starts the offer's own counts
  again; a pass already running is kept.
- `web` (SDK 1.4.0; absent unless the platform switched shared pacing on for the app): `{"pace": true}`. The app's
  WebViews passed to `attachWebView` then get a JavaScript bridge, `window.VisionForgeXApp`, from the next page they
  load: `mayShowFullScreen(kind)` (true when no full-screen ad is showing, no ad-free pass removes interstitials, and
  the global `fullGapSec` has passed since the last full-screen ad, the app's or a page's; false is counted as a `web`
  event `held`), `didShowFullScreen(kind)` (the page's full-screen ad was seen: it becomes the last full-screen ad, so
  the app's next one waits the gap, reported as `capped` with `why` = `web`; counted as `web` `shown`), `store()` (the
  app's package or bundle ID) and `version()`. `kind` is `[a-z_]{1,20}`, else `interstitial`. The bridge answers only
  these; without the block no bridge is added (one added earlier answers true until its page is reloaded).
- `ssv` (SDK 1.5.0; absent unless the platform switched rewarded ad verification on for the app, never in test mode):
  `{"on": true, "tag": "a123"}`. Before a rewarded or rewarded interstitial ad is shown, the SDK sets Google's
  server-side verification options on it: the user ID the app gave with `setRewardUser(userId, customData)` (empty
  when none; trimmed, at most 128 characters) and the custom data `vfx1|<tag>|<placement>|<customData as base64url
  without padding, empty when none>` (the app's data at most 256 characters). Google then calls the platform's postback
  URL (set on the ad unit in Ad Manager) for every reward it verifies; the platform checks Google's signature and passes
  the reward on to the game's server, signed. Without the block no options are set, as before. `tag` is `a` and 1–11
  digits; anything else is treated as no block.
- `ltv` (SDK 1.6.0; absent unless the platform switched lifetime value on for the app): `{"on": true}`. Each events
  batch's header then carries `it` (the app's own first install time, unix milliseconds: Android's `firstInstallTime`,
  on iOS the creation date of the app's Documents folder) and, when known, `src` and `cmp`: the install's traffic source
  and campaign (letters, digits and ` _.-()/|:+`, at most 40 characters each; `cmp` only with `src`). The app's own
  answer wins (`setTrafficSource(source, campaign)`, kept on the device); otherwise, on Android, Google Play's install
  referrer (`utm_source`, `utm_campaign`; a Google Ads click, `gclid`/`gbraid`/`wbraid`, is `google`; never a click ID),
  read once when the app has Google's Install Referrer library, found by name. Without the block, none of these is sent.
- `events`: where to send events (section 2). `sample` (0–1) applies to every event but `ses` and
  `paid`, which are always sent (users and revenue are never estimated). The install is in or out of
  the sample once per install (FNV-1a of the install ID), not per event; the platform scales the
  sampled counts back up.
- `kv`: key-values added to every ad request.
- `ab`: the experiment and variant this install is in (`experiment:variant`), or empty. The platform
  has already applied the variant's settings to `placements`; the SDK only reports the tag.
- A placement:
  - `format`: `banner`, `interstitial`, `rewarded`, `rewarded_interstitial`, `app_open`, `native`.
  - `unit`: the Google Ad Manager ad unit path to request.
  - `preload`: keep one ad loaded and waiting; load the next as soon as one is shown.
  - `expiryMin`: a loaded ad older than this is thrown away and loaded again.
  - `refreshSec`: banners only; 0 = never; otherwise at least 30. Paused while not on screen.
  - `cap`: full-screen pacing. `minIntervalSec` between two shows of this placement; `maxPerSession`,
    `maxPerHour`, `maxPerDay` (0 = no limit); `graceSec`: none in the first seconds of a session;
    `graceSessions`: none in the first sessions after install; `everyNth`: show on every Nth call of
    `show()` (1 = every call).
  - `retry`: after a failed load, wait `baseSec × 2^(attempt-1)` seconds (at most `maxSec`), up to
    `maxAttempts`; after that, the next `show()` or a return to the app starts again.
  - `floors`: price tiers, highest first. Each tier is one request with the key-value
    `key=tier`; the first to fill wins; a tier that has not answered within `timeoutMs` counts as
    no fill. After the last tier, one request without the key. Empty `tiers`: one request.
  - `collapsible`: banners only, `top`, `bottom` or empty.
  - `template`: native only, `small` or `medium` (native views: Android since 1.0, iOS since 1.8.0).
  - `autoShow`: app open only; show it when the app comes back to the front (and at a cold start
    when an ad is ready).

- `tv` (SDK 1.9.0, the vfx-tv module for Android TV and Fire TV; absent unless the platform switched TV ads on for the
  app): video ad breaks, played through Google's IMA SDK in the SDK's TV player.

  ```json
  "tv": {
    "vast": "https://pubads.g.doubleclick.net/gampad/ads",
    "msid": "com.example.tv", "an": "Example TV", "url": "https://play.google.com/store/apps/details?id=com.example.tv",
    "placements": {
      "tv_movie": { "type": "instream", "on": true, "unit": "/21000000001/vfxa-and-com-example-tv-tv", "size": "640x480",
                    "rules": false, "preroll": true, "midEverySec": 600, "postroll": false, "ads": 2, "adMaxSec": 30 },
      "tv_news": { "type": "instream", "on": true, "unit": "/21000000001/vfxa-and-com-example-tv-tv", "rules": true, "cmsid": "2548831" },
      "between_shows": { "type": "break", "on": true, "unit": "/21000000001/vfxa-and-com-example-tv-tvbreak", "ads": 1, "adMaxSec": 30,
                         "cap": { "minIntervalSec": 600, "maxPerHour": 3 } }
    }
  }
  ```

  - `vast`: Ad Manager's VAST address (https). `msid`, `an`, `url`: the app as Ad Manager knows it (store ID, name, store
    page), sent as Google's `msid`, `an` and `description_url`.
  - A placement's `type`: `instream` (breaks inside the app's own videos, `VfxTvPlayerView`) or `break` (a break on its
    own between screens, `VfxAdBreak`; Google counts it as non-in-stream, `plcmt=2`). `unit`: the VAST video ad unit;
    `size`: its VAST size without Google's "v".
  - In-stream, **breaks the platform plans** (`rules` false): `preroll`, `midEverySec` (0 = no mid-rolls; else 30 to
    7200; mid-rolls go at that spacing, or at the first of the app's own cue points after each spacing; none in a video's
    first or last 30 seconds; when the app does not give the length, the SDK reads it from the video before planning,
    and only if it cannot be read in time are they planned for six hours, at most 50; none in a live stream),
    `postroll` (not in a live stream). The SDK writes them as an IAB VMAP 1.0 and gives it to Google's IMA SDK as the ads
    response itself. Each break asks for `ads` ads: one ad is one `AdTagURI`; several are a VAST 3 pod of wrappers, one
    Ad Manager request per position (`ppos`, the last with `lip=1`).
  - In-stream, **Ad Manager's ad rules** (`rules` true): the SDK asks Ad Manager for its VMAP (`ad_rule=1`,
    `output=xml_vmap1`); Ad Manager's rules decide the breaks and pods. Needs video switched on for the network. The
    app's cue points go as `allcues` (milliseconds; rules that place mid-rolls at cue points use them).
  - `ads` (1–10) and `adMaxSec` (5–60, Google's `max_ad_duration`): a break never holds more than 120 seconds of ads,
    whatever the settings say (`ads` is lowered to fit).
  - `cap` (a break on its own): as a phone placement's; a break counts as a full-screen ad for the app's gap between them.
  - `kv`: key-values of this placement only (test mode: Google's sample tags' own). `cmsid` (digits) and `vid`: Ad
    Manager's content source and video, for video targeting; the app's own video ID wins over `vid`.
  - Every request carries: `iu`, `sz`, `gdfp_req=1`, `env=vp`, `unviewed_position_start=1`, one `correlator` per video
    played (or per break on its own), `plcmt` (1 in-stream, 2 a break on its own), `dth=5` (connected TV), `vpa=auto`,
    `vpmute` (1 only while the app muted the SDK's ads), `vpos` (`preroll`, `midroll`, `postroll`) with `pod` and, for
    mid-rolls, `mridx`; `vid_d` (the video's length in seconds, when known: Ad Manager's ad rules need it for mid-rolls);
    `url` (`https://<package>.adsenseformobileapps.com/`); `cust_params` (the settings' `kv`, the
    app's own key-values, `vfx_ab`, `vfx_pl`, the placement's `kv`). The device's advertising ID goes as `rdid` with
    `idtype` (`afai` on Fire TV, read from Amazon's settings; `adid` elsewhere, Google's) and `is_lat` (the
    limit-ad-tracking choice): never in an app directed at children (`tfat=1` instead) or for an under-age user (`tfat=2`).
  - Kept in the SDK whatever the settings say: no ad request while the app is not in front (a screensaver or the screen
    going off stops it too: Google's rule for connected TV); an ad that has not started within 9 seconds is skipped and
    the video plays on; IMA's skip button gets the remote's focus; Back closes a break on its own.
  - A placement that is off, unknown or of the other type plays no ads; the video plays on.

The SDK keeps the last settings it got and uses them while offline. Before it has ever had any, it
shows nothing.

## 2. Events: `POST /sdk/v1/events.php`

Body (may be sent with `Content-Encoding: gzip`), at most 512 KB, at most 500 events:

```json
{
  "k": "<app key>", "i": "<install ID>", "s": "<session ID>", "sv": "1.0.0", "p": "android",
  "av": "2.3.1", "os": "14", "dev": "Pixel 8", "c": "PK", "ab": "e1:b", "sr": 1.0, "eng": "ngsdk-1.6.0",
  "e": [
    { "t": "ses", "ts": 1730000000000, "n": 3, "first": false },
    { "t": "req", "pl": "level_complete", "f": "interstitial", "ts": 1730000000123, "tier": 1 },
    { "t": "fill", "pl": "level_complete", "f": "interstitial", "ts": 1730000000923, "ms": 800, "tier": 1, "src": "Google AdMob" },
    { "t": "show", "pl": "level_complete", "f": "interstitial", "ts": 1730000060000 },
    { "t": "paid", "pl": "level_complete", "f": "interstitial", "ts": 1730000060100, "v": 4210, "cur": "USD", "prec": "PRECISE" }
  ]
}
```

| `t` | When |
|---|---|
| `ses` | A session starts. `n`: the session's number on this install; `first`: the first ever. |
| `req` | An ad request (one per floor tier). |
| `fill` / `nofill` | Its answer; `ms` the time it took; `err` Google's error code on `nofill`, `msg` Google's message (up to 100 characters); for banners `sizes`, the sizes asked for and how each answered (`411x64+411x60+320x50=3 → 320x50=filled 320x50`). `msg` and `sizes` are for the app's own logs: the platform ignores them. |
| `show` / `click` / `close` | The ad was shown, clicked, closed. |
| `fail` | A loaded ad could not be shown (`err`). |
| `reward` | Rewarded formats: the user earned the reward. |
| `paid` | Google's paid event: what this one impression earned (`v` micros, `cur`, `prec`). |
| `pb` | A Prebid auction ran (or was skipped): `r` = `bid`, `nobid`, `timeout`, `error` or `skip`; `ms` the time it took; `v` the best bid in micros (on `bid`); `why` on `skip` (`consent`, `breaker`). |
| `capped` | `show()` was called but pacing said no (`why`: interval, session, hour, day, grace, nth, gap; `web` when the gap follows a web page's full-screen ad (shared pacing); `pass` when an ad-free pass kept it, banners and native too). |
| `offer` | The ad-free pass offer (SDK 1.4.0): `r` = `shown`, then what the user chose: `watch`, `buy` or `later`; `id` the offer's id. No `pl` or `f`. |
| `web` | Shared pacing (SDK 1.4.0): a web page in the app asked before its full-screen ad. `r` = `held` (with `why`: `gap`, `showing` or `pass`) or `shown` (the page's ad was seen); `k` its kind. No `pl` or `f`. |
| `brk` | A TV break (SDK 1.9.0): `r` = `start` (with `pos`: `pre`, `mid`, `post`) or `end` (with `n`, the ads it played). The platform does not count it yet. |
| `pass` | An ad-free pass: `r` = `granted` (`via` = `watch`, `buy` (the app granted it within 30 minutes of a buy choice) or `app`; `h` its hours, 0 for good) or `ended`. No `pl` or `f`. |

`it`, `src`, `cmp` (SDK 1.6.0 on): only with the settings' `ltv` block, as said there. The platform counts an install as
new when `it` is at most a day before the first day it saw the install (an existing user updating to an app with the SDK
is not new); without `it`, when it saw the install's first session.

`adid`, `idfv`, `att` (SDK 1.4.0 on): only with the settings' `adid` block, as said there. The platform keeps them only
until the impressions' revenue has reached Meta or TikTok.

`eng` (SDK 1.2.0 on) names the Google SDK under the app: `ngsdk-<version>` for Google's GMA Next-Gen SDK
(Android, `vfx-ads-nextgen`), `gma-25` for Google Mobile Ads 25.x (Android, `vfx-ads`), `gma-ios-<major>` on iOS, `ima-tv` for
a TV-only app (vfx-tv alone, 1.9.0). TV placements' events carry `f` = `tv_instream` or `tv_break`: `req` with each answer
(`fill`, or `nofill` with Google's IMA error code), `show` (with `pos` and `ppos`), `close` (`done` 1 when played to the end,
0 when skipped), `click`, `capped` (a break on its own).
The platform shows it on the app's page so a publisher still on a Google SDK that is being retired can be told.
It changes nothing in what is counted; an SDK that sends none is simply older.

`c` is the country of the device's locale (the platform uses the request's own country when its CDN
gives one). `ab` counts only when it names one of the app's own experiments. Events more than 3 days
old or more than 10 minutes in the future are dropped; one impression's `paid` above 100 units is dropped.
Answer: `200 {"ok": true, "n": <events kept>}`. `4xx` means do not send this batch again; `5xx` or
no answer means keep it and try later.
