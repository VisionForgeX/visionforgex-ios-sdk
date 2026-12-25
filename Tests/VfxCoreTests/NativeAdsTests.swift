import XCTest
@testable import VfxCore

/// 1.8.0: Prebid native: the settings, the bid, the request to Google, the custom ad, and what a win reports.
final class NativeAdsTests: XCTestCase {
    private let placements = """
    {"v":1,"ttl":3600,"app":{"enabled":true},"placements":{
      "nat":{"format":"native","on":true,"unit":"/1/n","template":"medium","prebid":{"imp":"vfx-a1-native"}},
      "plain_nat":{"format":"native","on":true,"unit":"/1/pn"}}
    """
    private let block = "\"prebid\":{\"url\":\"https://pbs.example.com/openrtb2/auction\",\"request\":\"vfx-a1\",\"nativeFormat\":\"12583815\"}"
    private func cfg(_ prebid: String?) -> Config { ConfigParser.parse(placements + (prebid.map { "," + $0 + "}" } ?? "}"))! }
    private func cfg() -> Config { cfg(block) }

    private let adm = """
    {"ver":"1.2","assets":[
      {"id":1,"title":{"text":"A game worth playing"}},
      {"id":2,"img":{"url":"https://cdn.example.com/main.jpg","w":1200,"h":627}},
      {"id":3,"img":{"url":"https://cdn.example.com/icon.png","w":100,"h":100}},
      {"id":4,"data":{"value":"Build, trade and win with friends."}},
      {"id":5,"data":{"value":"Example Games"}},
      {"id":6,"data":{"value":"Install"}}],
     "link":{"url":"https://click.example.com/c?x=1","clicktrackers":["https://t.example.com/click"]},
     "imptrackers":["https://t.example.com/imp"],
     "eventtrackers":[{"event":1,"method":1,"url":"https://t.example.com/ev-img"},{"event":1,"method":2,"url":"https://t.example.com/ev.js"}],
     "privacy":"https://privacy.example.com/"}
    """

    private func win(_ markup: String? = nil, exp: Int64 = 0) -> Prebid.Outcome {
        Prebid.Outcome("bid", ["hb_pb": "2.50", "hb_bidder": "appnexus", "hb_format": "native"], 2_500_000, 120, adm: markup ?? adm, expSec: exp)
    }

    final class FakeCustom: EngineCustomNativeAd {
        let formatId: String
        let flag: String?
        var impressions = 0
        var clicks: [String] = []
        var destroyed = false
        init(_ formatId: String, _ flag: String?) { self.formatId = formatId; self.flag = flag }
        func text(_ asset: String) -> String? { asset == "isPrebid" ? flag : nil }
        func recordImpression() { impressions += 1 }
        func performClick(_ asset: String) { clicks.append(asset) }
        func destroy() { destroyed = true }
    }

    final class FakeGoogle: EngineNativeAd {
        let source: String? = "Google AdMob"
        var destroyed = false
        func destroy() { destroyed = true }
    }

    // MARK: the settings

    func testTheFormatIsReadAndOnlyDigitsAreKept() {
        XCTAssertEqual(cfg().prebid!.nativeFormat, "12583815")
        XCTAssertEqual(cfg("\"prebid\":{\"url\":\"https://x/y\",\"request\":\"r\",\"nativeFormat\":\"12 OR 1\"}").prebid!.nativeFormat, "")
        XCTAssertEqual(cfg("\"prebid\":{\"url\":\"https://x/y\",\"request\":\"r\"}").prebid!.nativeFormat, "")
    }

    // MARK: the answer and the bid

    func testTheWinningMarkupAndItsLifeComeWithTheAnswer() throws {
        let quoted = String(data: try JSONSerialization.data(withJSONObject: [adm], options: []), encoding: .utf8)!.dropFirst().dropLast()
        let body = "{\"id\":\"x\",\"seatbid\":[{\"seat\":\"appnexus\",\"bid\":[{\"id\":\"b\",\"impid\":\"1\",\"price\":2.5,\"exp\":900,\"adm\":\(quoted),\"ext\":{\"prebid\":{\"targeting\":{\"hb_pb\":\"2.50\",\"hb_bidder\":\"appnexus\"}}}}]}]}"
        let r = Prebid.response(code: 200, body: body, ms: 80)
        XCTAssertEqual(r.result, "bid"); XCTAssertEqual(r.adm, adm); XCTAssertEqual(r.expSec, 900)
    }

    func testANativeBidIsReadByTheAssetIdsTheRequestAskedFor() {
        let b = NativeBid.parse(adm)!
        XCTAssertEqual(b.title, "A game worth playing"); XCTAssertEqual(b.image, "https://cdn.example.com/main.jpg"); XCTAssertEqual(b.icon, "https://cdn.example.com/icon.png")
        XCTAssertEqual(b.body, "Build, trade and win with friends."); XCTAssertEqual(b.sponsor, "Example Games"); XCTAssertEqual(b.cta, "Install")
        XCTAssertEqual(b.click, "https://click.example.com/c?x=1"); XCTAssertEqual(b.clickTrackers, ["https://t.example.com/click"])
        XCTAssertEqual(b.impTrackers, ["https://t.example.com/imp", "https://t.example.com/ev-img"], "image pixels only, never a script")
        XCTAssertEqual(b.privacy, "https://privacy.example.com/")
    }

    func testTheOlderWrappedFormIsReadToo() {
        XCTAssertEqual(NativeBid.parse("{\"native\":" + adm + "}")?.title, "A game worth playing")
    }

    func testABidWithoutTitleOrMainImageOverHttpsIsNotDrawn() {
        XCTAssertNil(NativeBid.parse(adm.replacingOccurrences(of: "A game worth playing", with: " ")))
        XCTAssertNil(NativeBid.parse(adm.replacingOccurrences(of: "https://cdn.example.com/main.jpg", with: "http://cdn.example.com/main.jpg")))
        XCTAssertNil(NativeBid.parse("{\"assets\":[{\"id\":1,\"title\":{\"text\":\"T\"}}]}"))
        XCTAssertNil(NativeBid.parse("<html>")); XCTAssertNil(NativeBid.parse(""))
    }

    func testATapGoesOnlyToTheWebOrTheAppStore() {
        XCTAssertEqual(NativeBid.parse(adm.replacingOccurrences(of: "https://click.example.com/c?x=1", with: "javascript:alert(1)"))!.click, "")
        XCTAssertEqual(NativeBid.parse(adm.replacingOccurrences(of: "https://click.example.com/c?x=1", with: "otherapp://open"))!.click, "")
        XCTAssertEqual(NativeBid.parse(adm.replacingOccurrences(of: "https://click.example.com/c?x=1", with: "itms-apps://apps.apple.com/app/id1"))!.click, "itms-apps://apps.apple.com/app/id1")
        XCTAssertEqual(NativeBid.parse(adm.replacingOccurrences(of: "https://cdn.example.com/icon.png", with: "http://cdn.example.com/icon.png"))!.icon, "", "an icon over http is left out, the ad still drawn")
    }

    func testACustomAdIsPrebidsOnlyWithTheFormatTheFlagAndABid() {
        XCTAssertNotNil(PrebidNativeWin.from(FakeCustom("12583815", "1"), formatId: "12583815", win: win(), now: 0))
        XCTAssertNil(PrebidNativeWin.from(FakeCustom("999", "1"), formatId: "12583815", win: win(), now: 0), "another format")
        XCTAssertNil(PrebidNativeWin.from(FakeCustom("12583815", nil), formatId: "12583815", win: win(), now: 0), "no flag")
        XCTAssertNil(PrebidNativeWin.from(FakeCustom("12583815", "1"), formatId: "12583815", win: nil, now: 0), "no bid")
        XCTAssertNil(PrebidNativeWin.from(FakeCustom("12583815", "1"), formatId: "12583815", win: win("{}"), now: 0), "a bid that cannot be drawn")
        XCTAssertEqual(PrebidNativeWin.from(FakeCustom("12583815", "1"), formatId: "12583815", win: win(), now: 0)!.expiresAt, 1_800_000, "30 minutes when the bidder says nothing")
        XCTAssertEqual(PrebidNativeWin.from(FakeCustom("12583815", "1"), formatId: "12583815", win: win(exp: 86_400), now: 0)!.expiresAt, 3_600_000, "never past an hour")
        XCTAssertEqual(PrebidNativeWin.from(FakeCustom("12583815", "1"), formatId: "12583815", win: win(), now: 0)!.source, "Prebid (appnexus)")
    }

    // MARK: what a win reports

    func testTheImpressionCountsOnceTrackersFirstThenAdManager() {
        let custom = FakeCustom("12583815", "1")
        let w = PrebidNativeWin.from(custom, formatId: "12583815", win: win(), now: 0)!
        var fired: [String] = []
        XCTAssertTrue(w.impression { fired.append($0) })
        XCTAssertFalse(w.impression { fired.append($0) }, "once")
        XCTAssertEqual(fired, ["https://t.example.com/imp", "https://t.example.com/ev-img"])
        XCTAssertEqual(custom.impressions, 1)
        XCTAssertEqual(w.paidMicros, 2_500, "the price per impression (the bid is a CPM)")
    }

    func testATapCallsTheClickTrackersTellsAdManagerAndGivesTheLink() {
        let custom = FakeCustom("12583815", "1")
        let w = PrebidNativeWin.from(custom, formatId: "12583815", win: win(), now: 0)!
        var fired: [String] = []
        XCTAssertEqual(w.click { fired.append($0) }, "https://click.example.com/c?x=1")
        XCTAssertEqual(fired, ["https://t.example.com/click"]); XCTAssertEqual(custom.clicks, ["isPrebid"])
    }

    func testADestroyedWinReportsNothing() {
        let custom = FakeCustom("12583815", "1")
        let w = PrebidNativeWin.from(custom, formatId: "12583815", win: win(), now: 0)!
        w.destroy()
        var fired: [String] = []
        XCTAssertFalse(w.impression { fired.append($0) })
        XCTAssertEqual(w.click { fired.append($0) }, "")
        XCTAssertTrue(fired.isEmpty); XCTAssertEqual(custom.impressions, 0); XCTAssertTrue(custom.destroyed)
    }

    // MARK: the request to Google, and what comes back

    private func rig(_ c: Config) -> (FakeEnv, NativeCache) { let env = FakeEnv(engine: FakeEngine(), cfg: c); return (env, NativeCache(env: env)) }

    func testWithoutTheBlockNothingChanges() {
        let (env, cache) = rig(cfg(nil))
        cache.load(env.cfg!.placements["nat"]!) { _ in }
        XCTAssertTrue(env.prebidFullAsked.isEmpty, "no auction")
        XCTAssertEqual(env.native.requests.count, 1)
        XCTAssertEqual(env.native.requests[0].request.customFormatId, "")
        XCTAssertEqual(env.native.requests[0].request.keyValues, ["vfx_pl": "nat"])
    }

    func testAPlacementWithoutAnImpIsNotBidFor() {
        let (env, cache) = rig(cfg())
        cache.load(env.cfg!.placements["plain_nat"]!) { _ in }
        XCTAssertTrue(env.prebidFullAsked.isEmpty)
        XCTAssertEqual(env.native.requests[0].request.customFormatId, "")
    }

    func testABidGoesOnTheRequestWhichThenAcceptsThePrebidFormat() {
        let (env, cache) = rig(cfg())
        env.prebidFullAsk = { _, done in done(self.win()) }
        var got: NativeLoaded?
        cache.load(env.cfg!.placements["nat"]!) { got = $0 }
        let r = env.native.requests[0]
        XCTAssertEqual(r.request.customFormatId, "12583815")
        XCTAssertEqual(r.request.keyValues["hb_pb"], "2.50"); XCTAssertEqual(r.request.keyValues["hb_format"], "native"); XCTAssertEqual(r.request.keyValues["vfx_pl"], "nat")
        let custom = FakeCustom("12583815", "1")
        r.cb(.custom(custom))
        guard case .prebid(let w)? = got else { return XCTFail("the SDK draws the bid") }
        XCTAssertEqual(w.source, "Prebid (appnexus)")
        XCTAssertEqual(env.events.last { $0.0 == "fill" }?.1["src"] as? String, "Prebid (appnexus)")
        XCTAssertFalse(custom.destroyed)
    }

    func testNoBidMeansGoogleAloneAsBefore() {
        let (env, cache) = rig(cfg())
        env.prebidFullAsk = { _, done in done(nil) }
        cache.load(env.cfg!.placements["nat"]!) { _ in }
        XCTAssertEqual(env.native.requests[0].request.customFormatId, "")
        XCTAssertNil(env.native.requests[0].request.keyValues["hb_pb"])
    }

    func testACustomAdThatIsNotPrebidsIsDroppedAsNoFill() {
        let (env, cache) = rig(cfg())
        env.prebidFullAsk = { _, done in done(self.win()) }
        var calls = 0
        var got: NativeLoaded?
        cache.load(env.cfg!.placements["nat"]!) { calls += 1; got = $0 }
        let custom = FakeCustom("12583815", nil)
        env.native.requests[0].cb(.custom(custom))
        XCTAssertEqual(calls, 1); XCTAssertNil(got); XCTAssertTrue(custom.destroyed)
        XCTAssertEqual(env.events.last { $0.0 == "nofill" }?.1["err"] as? String, "prebid-native")
    }

    func testGoogleWinningOverTheBidIsDrawnAsAlways() {
        let (env, cache) = rig(cfg())
        env.prebidFullAsk = { _, done in done(self.win()) }
        var got: NativeLoaded?
        cache.load(env.cfg!.placements["nat"]!) { got = $0 }
        let google = FakeGoogle()
        env.native.requests[0].cb(.google(google))
        guard case .google(let a)? = got else { return XCTFail("Google's ad") }
        XCTAssertTrue(a === google)
    }

    func testAWaitingPrebidAdIsThrownAwayWhenItsBidRunsOut() {
        let (env, cache) = rig(cfg())
        env.prebidFullAsk = { _, done in done(self.win(exp: 600)) }
        var p = env.cfg!.placements["nat"]!
        p.preload = true; p.expiryMin = 59
        cache.prefetch(p)
        let custom = FakeCustom("12583815", "1")
        env.native.requests[0].cb(.custom(custom))
        XCTAssertNotNil(cache.take(p, peek: true), "ready at first")
        env.t += 601_000
        XCTAssertNil(cache.take(p, peek: true), "its bid held for 10 minutes only")
        XCTAssertTrue(custom.destroyed)
    }
}
