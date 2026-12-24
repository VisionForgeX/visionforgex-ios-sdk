import XCTest
@testable import VfxCore

/// Lifetime value (PROTOCOL.md, "ltv"): the settings' block, the app's traffic source, the header's fields.
final class TrafficSourceTests: XCTestCase {
    private func cfg(_ x: String) -> Config? {
        ConfigParser.parse("""
        {"v":1,"ttl":3600,"app":{"enabled":true,"test":false,"reason":""},"global":{"fullGapSec":60,"sessionTimeoutSec":1800,"log":"warn"},
         "consent":{"ump":false,"child":false,"underAge":false,"rating":""},"events":{"on":true,"url":"https://x/e","sample":1,"batch":20,"flushSec":30},
         "placements":{"lv":{"format":"interstitial","on":true,"unit":"/1/u","preload":false}}
        """ + x + "}")
    }

    func testTheBlockIsReadOnlyWhenOn() {
        XCTAssertEqual(cfg("")?.ltvOn, false)
        XCTAssertEqual(cfg(#","ltv":{"on":false}"#)?.ltvOn, false)
        XCTAssertEqual(cfg(#","ltv":{"on":true}"#)?.ltvOn, true)
    }

    func testTheAppsSourceIsKeptCleanedAndCanBeRemoved() {
        let s = MapStore()
        XCTAssertEqual(TrafficSource.current(s).0, "")
        TrafficSource.setApp(s, "  meta ", "Summer Sale")
        XCTAssertEqual(TrafficSource.current(s).0, "meta"); XCTAssertEqual(TrafficSource.current(s).1, "Summer Sale")
        TrafficSource.setApp(s, "<script>", nil)
        XCTAssertEqual(TrafficSource.current(s).0, "script", "markup dropped")
        TrafficSource.setApp(s, String(repeating: "x", count: 80), "c")
        XCTAssertEqual(TrafficSource.current(s).0.count, 40)
        TrafficSource.setApp(s, nil, "ignored")
        XCTAssertEqual(TrafficSource.current(s).0, ""); XCTAssertEqual(TrafficSource.current(s).1, "")
    }

    func testTheHeaderCarriesTheInstallTimeAndSourceOnlyWhenGiven() {
        var sent: [[String: Any]] = []
        let l = EventLog(dir: nil, clock: { 1_800_000_000_000 }, io: { $0() }, send: { _, json in
            if let o = (try? JSONSerialization.jsonObject(with: json.data(using: .utf8)!)) as? [String: Any] { sent.append(o) }
            return HttpResult(code: 200, body: "{\"ok\":true}", etag: nil)
        })
        var h = EventLog.Header(key: "k", install: "i", session: "s", sdk: "1.6.0", appVersion: "2.0", os: "18.0", device: "iPhone", country: "PK", ab: "", sample: 1.0, engine: "gma-ios-13")
        l.add("ses", ["n": 1]); l.flush(url: "https://x/e", header: h) { _ in }
        XCTAssertNil(sent[0]["it"]); XCTAssertNil(sent[0]["src"]); XCTAssertNil(sent[0]["cmp"])
        h.installTime = 1_799_990_000_000; h.source = "meta"; h.campaign = "summer"
        l.add("ses", ["n": 2]); l.flush(url: "https://x/e", header: h) { _ in }
        XCTAssertEqual((sent[1]["it"] as? NSNumber)?.int64Value, 1_799_990_000_000)
        XCTAssertEqual(sent[1]["src"] as? String, "meta"); XCTAssertEqual(sent[1]["cmp"] as? String, "summer")
        h.source = ""
        l.add("ses", ["n": 3]); l.flush(url: "https://x/e", header: h) { _ in }
        XCTAssertNil(sent[2]["cmp"], "no campaign without a source")
    }
}
