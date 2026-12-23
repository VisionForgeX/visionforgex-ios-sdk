import XCTest
@testable import VfxCore

/// Shared pacing with the app's web pages (PROTOCOL.md, "web"): the settings' block and the gap shared both ways.
final class WebPaceTests: XCTestCase {
    private var now: Int64 = 1_800_000_000_000
    private let store = MapStore()
    private func pacer() -> Pacer { Pacer(store: store, clock: { [unowned self] in self.now }) }
    private let level = Placement(name: "level", format: .interstitial, on: true, unit: "/1/u", preload: false, expiryMin: 55, refreshSec: 0, cap: Cap(), retry: Retry(), floors: Floors(), collapsible: "", template: "", autoShow: false)
    private func settings(_ web: String) -> String {
        """
        {"v":1,"app":{"enabled":true},"global":{"fullGapSec":60},"placements":{}\(web)}
        """
    }

    func testTheBlockIsReadOnlyWhenOn() {
        XCTAssertFalse(ConfigParser.parse(settings(""))!.webPace, "absent")
        XCTAssertFalse(ConfigParser.parse(settings(",\"web\":{\"pace\":false}"))!.webPace, "off")
        XCTAssertFalse(ConfigParser.parse(settings(",\"web\":true"))!.webPace, "not an object")
        XCTAssertTrue(ConfigParser.parse(settings(",\"web\":{\"pace\":true}"))!.webPace)
    }

    func testTheGapIsSharedBothWays() {
        let p = pacer(); p.startSession(number: 5, at: now - 100_000)
        XCTAssertTrue(p.webMay(fullGapSec: 60), "nothing shown yet")
        p.recordShow(level)
        XCTAssertEqual(WebPaceRules.why(on: true, showing: false, passBlocks: false, pacer: p, fullGapSec: 60), "gap", "the app's interstitial: the page waits")
        now += 61_000
        XCTAssertNil(WebPaceRules.why(on: true, showing: false, passBlocks: false, pacer: p, fullGapSec: 60))
        p.recordWeb()
        XCTAssertEqual(p.check(level, fullGapSec: 60), "web", "the page's interstitial: the app's waits, and says why")
        now += 61_000
        XCTAssertNil(p.check(level, fullGapSec: 60))
        p.recordShow(level); now += 1_000
        XCTAssertEqual(p.check(level, fullGapSec: 60), "gap", "after the app's own it is gap again")
        now += 100_000
        XCTAssertEqual(WebPaceRules.why(on: true, showing: true, passBlocks: false, pacer: p, fullGapSec: 60), "showing")
        XCTAssertEqual(WebPaceRules.why(on: true, showing: false, passBlocks: true, pacer: p, fullGapSec: 60), "pass")
        XCTAssertNil(WebPaceRules.why(on: false, showing: true, passBlocks: true, pacer: p, fullGapSec: 60), "off: always yes")
        XCTAssertTrue(p.webMay(fullGapSec: 0))
        XCTAssertEqual(WebPaceRules.kind("<script>"), "interstitial")
        XCTAssertEqual(WebPaceRules.kind(nil), "interstitial")
        XCTAssertEqual(WebPaceRules.kind("rewarded"), "rewarded")
    }
}
