import XCTest
@testable import VfxCore

/// The ad-free pass (PROTOCOL.md, "pass"): the settings' block, the pass on the device, when to offer, and the slots it
/// stops. The same cases as the Android SDK's PassTest.
final class PassTests: XCTestCase {
    private let block = """
    {"id":"p3","removes":["interstitial","app_open","banner","rewarded","video"],
     "watch":{"placement":"pass_reward","ads":2,"hours":24},"buy":{"product":"remove_ads_week","hours":168},
     "prompt":{"afterFull":3,"graceSessions":1,"everyHours":24,"maxPerDay":1,"title":"Play without ads","body":"Watch two short videos.","watchLabel":"Watch","buyLabel":"Remove ads","laterLabel":"Not now"}}
    """
    private func obj(_ s: String) -> [String: Any] { (try! JSONSerialization.jsonObject(with: s.data(using: .utf8)!)) as! [String: Any] }
    private func settings(_ s: String? = nil) -> PassSettings? { PassParser.parse(obj(s ?? block)) }
    private var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func testReadsTheBlock() {
        let s = settings()!
        XCTAssertEqual(s.id, "p3")
        XCTAssertEqual(s.removes, [.interstitial, .appOpen, .banner], "rewarded and unknown formats are never removed")
        XCTAssertEqual(s.watch, PassWatch(placement: "pass_reward", ads: 2, hours: 24))
        XCTAssertEqual(s.buy, PassBuy(product: "remove_ads_week", hours: 168))
        XCTAssertEqual(s.prompt.afterFull, 3); XCTAssertEqual(s.prompt.title, "Play without ads")
    }

    func testAnUnusableBlockIsNone() {
        XCTAssertNil(PassParser.parse(nil), "absent")
        XCTAssertNil(settings(#"{"removes":["banner"],"watch":{"placement":"r"}}"#), "no id")
        XCTAssertNil(settings(#"{"id":"p1","removes":["rewarded"],"watch":{"placement":"r"}}"#), "nothing removed")
        XCTAssertNil(settings(#"{"id":"p1","removes":["banner"],"watch":{"placement":"Bad Name"},"buy":{"product":"has space"}}"#), "no way to get it")
        let s = settings(#"{"id":"p1","removes":["banner"],"watch":{"placement":"r","ads":99,"hours":0},"prompt":{"afterFull":-4,"title":"   "}}"#)!
        XCTAssertEqual(s.watch, PassWatch(placement: "r", ads: 5, hours: 1), "kept within bounds")
        XCTAssertEqual(s.prompt.afterFull, 0); XCTAssertEqual(s.prompt.title, "Enjoy the app without ads")
    }

    func testTheConfigCarriesIt() {
        let base = #"{"v":1,"app":{"enabled":true},"placements":{}"#
        XCTAssertNil(ConfigParser.parse(base + "}")!.pass)
        XCTAssertEqual(ConfigParser.parse(base + ",\"pass\":" + block + "}")!.pass?.id, "p3")
    }

    func testAPassLastsItsHoursAndRemovesWhatItSaid() {
        var t: Int64 = 1_800_000_000_000
        let st = PassState(store: MapStore(), clock: { t })
        let s = settings()
        XCTAssertFalse(st.active()); XCTAssertFalse(st.removes(.interstitial, s))
        let end = st.grant(hours: 24, settings: s)
        XCTAssertEqual(end, t + 24 * 3_600_000)
        XCTAssertTrue(st.removes(.interstitial, s)); XCTAssertTrue(st.removes(.banner, s))
        XCTAssertFalse(st.removes(.native, s), "not a format the settings named")
        XCTAssertFalse(st.removes(.rewarded, s), "rewarded never")
        XCTAssertTrue(st.removes(.appOpen, nil), "the formats it began with, even when the platform switches the offer off")
        XCTAssertEqual(st.grant(hours: 2, settings: s), end + 2 * 3_600_000, "granted again: longer, from its end")
        t = end + 2 * 3_600_000 + 1
        XCTAssertFalse(st.active())
        XCTAssertTrue(st.takeEnded()); XCTAssertFalse(st.takeEnded(), "\"ended\" once")
        st.grant(hours: 0, settings: s)
        XCTAssertEqual(st.until(), PassState.forever, "0 hours: for good")
        st.clear(); XCTAssertFalse(st.active())
    }

    func testOffersOnlyWhenTheTimingSays() {
        var t: Int64 = 1_800_000_000_000
        let cal = utc
        let st = PassState(store: MapStore(), clock: { t }, calendar: { cal })
        let s = settings()!
        st.follow(s)
        XCTAssertEqual(st.shouldOffer(s, sessionNumber: 5, fullShownThisSession: 2, offeredThisSession: false, canWatch: true), "count")
        XCTAssertEqual(st.shouldOffer(s, sessionNumber: 1, fullShownThisSession: 3, offeredThisSession: false, canWatch: true), "grace")
        XCTAssertNil(st.shouldOffer(s, sessionNumber: 5, fullShownThisSession: 3, offeredThisSession: false, canWatch: true))
        st.recordOffer()
        XCTAssertEqual(st.shouldOffer(s, sessionNumber: 5, fullShownThisSession: 9, offeredThisSession: true, canWatch: true), "session")
        t += 3_600_000
        XCTAssertEqual(st.shouldOffer(s, sessionNumber: 6, fullShownThisSession: 3, offeredThisSession: false, canWatch: true), "every")
        t += 24 * 3_600_000
        XCTAssertNil(st.shouldOffer(s, sessionNumber: 7, fullShownThisSession: 3, offeredThisSession: false, canWatch: true))
        var watchOnly = s; watchOnly.buy = nil
        XCTAssertEqual(st.shouldOffer(watchOnly, sessionNumber: 7, fullShownThisSession: 3, offeredThisSession: false, canWatch: false), "no_way")
        XCTAssertNil(st.shouldOffer(s, sessionNumber: 7, fullShownThisSession: 3, offeredThisSession: false, canWatch: false), "buying needs no video")
        st.grant(hours: 24, settings: s)
        XCTAssertEqual(st.shouldOffer(s, sessionNumber: 7, fullShownThisSession: 3, offeredThisSession: false, canWatch: true), "active")
        var appOnly = s; appOnly.prompt.afterFull = 0
        XCTAssertEqual(PassState(store: MapStore(), clock: { t }).shouldOffer(appOnly, sessionNumber: 9, fullShownThisSession: 9, offeredThisSession: false, canWatch: true), "app_only")
        XCTAssertEqual(st.shouldOffer(nil, sessionNumber: 9, fullShownThisSession: 9, offeredThisSession: false, canWatch: true), "none")
    }

    func testANewOfferStartsTheCountsAgain() {
        let t: Int64 = 1_800_000_000_000
        let st = PassState(store: MapStore(), clock: { t })
        let s = settings()!
        st.follow(s); st.recordOffer(); st.addWatched()
        XCTAssertEqual(st.watched(), 1)
        var next = s; next.id = "p4"
        st.follow(next)
        XCTAssertEqual(st.watched(), 0)
        XCTAssertNil(st.shouldOffer(next, sessionNumber: 5, fullShownThisSession: 3, offeredThisSession: false, canWatch: true))
    }

    func testTheSlotShowsNothingButRewardedWhileAPassLasts() {
        let engine = FakeEngine()
        let p = Placement(name: "lv", format: .interstitial, on: true, unit: "/1/int", preload: true, expiryMin: 55, refreshSec: 0, cap: Cap(), retry: Retry(maxAttempts: 3, baseSec: 2, maxSec: 64),
                          floors: Floors(), collapsible: "", template: "", autoShow: false)
        let env = FakeEnv(engine: engine, cfg: Config(ttlSec: 3600, enabled: true, test: false, reason: "", fullGapSec: 0, sessionTimeoutSec: 1800, log: "warn", ump: false, child: false, underAge: false, rating: "",
                                                      eventsOn: true, eventsUrl: "https://x/e", sample: 1.0, batch: 20, flushSec: 30, kv: [:], ab: "", placements: [p.name: p]))
        env.pacer.startSession(number: 5, at: env.t - 3_600_000)
        let s = FullScreenSlot(name: "lv", env: env)
        s.load(); engine.requests[0].cb(.success(engine.ad()))
        env.blocked = [.interstitial]
        var why = ""
        s.show(presenter: NSObject(), callbacks: VfxShowCallbacks(onNotShown: { why = $0 }))
        XCTAssertEqual(why, "pass")
        XCTAssertEqual(env.events.last?.0, "capped"); XCTAssertEqual(env.events.last?.1["why"] as? String, "pass")
        XCTAssertTrue(s.isReady(), "the ad waits for the pass to end")
        env.blocked = []
        s.show(presenter: NSObject(), callbacks: VfxShowCallbacks())
        engine.lastListener!.onShown(); engine.lastListener!.onDismissed()
        XCTAssertEqual(env.closed, [.interstitial], "closing tells the SDK which format closed (the offer counts full-screen ads)")
    }
}
