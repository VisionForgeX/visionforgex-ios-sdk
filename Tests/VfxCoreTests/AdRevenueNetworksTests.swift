import XCTest
@testable import VfxCore

// Stand-ins with the Objective-C names and selectors of Firebase's, the Facebook SDK's and TikTok's classes.
@objc(FIRAnalytics) final class FakeFIRAnalytics: NSObject {
    static var logged: [(String, [String: Any]?)] = []
    @objc(logEventWithName:parameters:) static func logEvent(_ name: String, parameters: [String: Any]?) { logged.append((name, parameters)) }
}
@objc(FBSDKAppEvents) final class FakeFBSDKAppEvents: NSObject {
    static let instance = FakeFBSDKAppEvents()
    var logged: [(String, Double, [String: Any]?)] = []
    @objc static func shared() -> FakeFBSDKAppEvents { instance }
    @objc(logEvent:valueToSum:parameters:) func logEvent(_ name: String, valueToSum: Double, parameters: [String: Any]?) { logged.append((name, valueToSum, parameters)) }
}
@objc(TikTokBusiness) final class FakeTikTokBusiness: NSObject {
    static var tracked: [(String, [String: Any]?)] = []
    @objc(trackEvent:withProperties:) static func trackEvent(_ name: String, withProperties: [String: Any]?) { tracked.append((name, withProperties)) }
}

/// Ad revenue to Google Ads (Firebase), Meta and TikTok through their SDKs in the app, and the device IDs' rules (1.4.0).
final class AdRevenueNetworksTests: XCTestCase {
    override func setUp() { FakeFIRAnalytics.logged.removeAll(); FakeFBSDKAppEvents.instance.logged.removeAll(); FakeTikTokBusiness.tracked.removeAll() }

    func testTheSettingsBlocks() throws {
        let c = try XCTUnwrap(ConfigParser.parse(#"{"v":1,"mmp":{"appsflyer":false,"adjust":false,"firebase":true,"meta":true,"tiktok":"ImpressionLevelAdRevenue"},"adid":{"send":true}}"#))
        XCTAssertEqual(c.mmp, Mmp(firebase: true, meta: true, tiktok: "ImpressionLevelAdRevenue"))
        XCTAssertTrue(c.mmp.any); XCTAssertTrue(c.adidSend)
        let off = try XCTUnwrap(ConfigParser.parse(#"{"v":1,"mmp":{"tiktok":"SomethingElse"}}"#))
        XCTAssertEqual(off.mmp, Mmp(), "an unknown TikTok event is off"); XCTAssertFalse(off.adidSend)
    }

    func testFirebaseMetaAndTikTokEachGetTheImpression() {
        let sent = RevenueForwarder().forward(Mmp(firebase: true, meta: true, tiktok: "InAppADImpr"), placement: "level", format: .interstitial, unit: "/1/u-int", micros: 12345, currency: "USD", source: "AppLovin")
        XCTAssertEqual(sent, ["Firebase", "Meta", "TikTok"])
        let (n, p) = FakeFIRAnalytics.logged[0]
        XCTAssertEqual(n, "ad_impression")
        XCTAssertEqual((p?["value"] as? NSNumber)?.doubleValue ?? 0, 0.012345, accuracy: 1e-12)
        XCTAssertEqual(p?["currency"] as? String, "USD"); XCTAssertEqual(p?["ad_platform"] as? String, "Google Ad Manager")
        XCTAssertEqual(p?["ad_source"] as? String, "AppLovin"); XCTAssertEqual(p?["ad_format"] as? String, "interstitial"); XCTAssertEqual(p?["ad_unit_name"] as? String, "/1/u-int")
        let m = FakeFBSDKAppEvents.instance.logged[0]
        XCTAssertEqual(m.0, "AdImpression"); XCTAssertEqual(m.1, 0.012345, accuracy: 1e-12); XCTAssertEqual(m.2?["fb_currency"] as? String, "USD"); XCTAssertEqual(m.2?["ad_type"] as? String, "interstitial")
        let t = FakeTikTokBusiness.tracked[0]
        XCTAssertEqual(t.0, "InAppADImpr"); XCTAssertEqual((t.1?["value"] as? NSNumber)?.doubleValue ?? 0, 0.012345, accuracy: 1e-12); XCTAssertEqual(t.1?["currency"] as? String, "USD")
    }

    func testNoneInTheApp_neverThrown() {
        XCTAssertEqual(RevenueForwarder(find: { _ in nil }).forward(Mmp(firebase: true, meta: true, tiktok: "InAppADImpr"), placement: "x", format: .banner, unit: "/1/u", micros: 10, currency: "USD", source: nil), [])
    }

    func testTheIdfaOnlyWhereTheUserAllowsIt() {
        let id = "ea7583cd-a667-48bc-b806-42ecb2b48606"
        XCTAssertEqual(AdIdRules.idfa(send: true, child: false, underAge: false, gdprApplies: nil, purposeConsents: "", att: "authorized", id: id), "EA7583CD-A667-48BC-B806-42ECB2B48606")
        XCTAssertEqual(AdIdRules.idfa(send: true, child: false, underAge: false, gdprApplies: nil, purposeConsents: "", att: "denied", id: id), "", "tracking not allowed")
        XCTAssertEqual(AdIdRules.idfa(send: false, child: false, underAge: false, gdprApplies: nil, purposeConsents: "", att: "authorized", id: id), "")
        XCTAssertEqual(AdIdRules.idfa(send: true, child: true, underAge: false, gdprApplies: nil, purposeConsents: "", att: "authorized", id: id), "")
        XCTAssertEqual(AdIdRules.idfa(send: true, child: false, underAge: true, gdprApplies: nil, purposeConsents: "", att: "authorized", id: id), "")
        XCTAssertEqual(AdIdRules.idfa(send: true, child: false, underAge: false, gdprApplies: true, purposeConsents: "0", att: "authorized", id: id), "", "GDPR without purpose 1")
        XCTAssertEqual(AdIdRules.idfa(send: true, child: false, underAge: false, gdprApplies: true, purposeConsents: "1", att: "authorized", id: id), "EA7583CD-A667-48BC-B806-42ECB2B48606")
        XCTAssertEqual(AdIdRules.idfa(send: true, child: false, underAge: false, gdprApplies: nil, purposeConsents: "", att: "authorized", id: "00000000-0000-0000-0000-000000000000"), "")
        XCTAssertTrue(AdIdRules.vendorAllowed(send: true, child: false, underAge: false, gdprApplies: nil, purposeConsents: ""))
        XCTAssertFalse(AdIdRules.vendorAllowed(send: true, child: true, underAge: false, gdprApplies: nil, purposeConsents: ""))
        XCTAssertFalse(AdIdRules.vendorAllowed(send: true, child: false, underAge: false, gdprApplies: true, purposeConsents: "01"))
    }
}
