import Foundation

/// An error from an ad engine: Google's error code and message.
public struct EngineError: Error {
    public let code: Int
    public let message: String
    public init(code: Int, message: String) { self.code = code; self.message = message }
}

/// One request: the key-values, and extras. `collapsible`: banners only. `customFormatId` (1.8.0): native only, Ad Manager's
/// custom native format to accept too (the Prebid native format); "": Google's native ads alone.
public struct EngineRequest {
    public var keyValues: [String: String]
    public var collapsible: String
    public var customFormatId: String
    public init(keyValues: [String: String], collapsible: String = "", customFormatId: String = "") {
        self.keyValues = keyValues; self.collapsible = collapsible; self.customFormatId = customFormatId
    }
}

/// What the SDK needs from an ad engine for full-screen ads. The one that talks to Google Mobile Ads lives in
/// the VisionForgeX target. The SDK decides what to request and when; the engine only requests, shows and reports.
public protocol FullScreenEngine: AnyObject {
    /// Loads one ad. The completion runs once, on any thread.
    func loadFullScreen(format: VfxFormat, unit: String, request: EngineRequest, completion: @escaping (Result<EngineFullScreenAd, EngineError>) -> Void)
}

/// A loaded full-screen ad.
public protocol EngineFullScreenAd: AnyObject {
    /// Which network filled it (Google's ad source name), when known.
    var source: String? { get }
    /// `presenter` is the screen to show from (a UIViewController, on iOS).
    func show(presenter: AnyObject, listener: FullScreenListener)
    func destroy()
    /// Rewarded formats: Google's server-side verification options, set just before show (user ID, custom data).
    func setRewardCheck(userId: String, customData: String)
}

public extension EngineFullScreenAd {
    func setRewardCheck(userId: String, customData: String) {}
}

public protocol FullScreenListener: AnyObject {
    func onShown()
    func onClicked()
    func onDismissed()
    func onFailedToShow(code: Int, message: String)
    func onReward(type: String, amount: Int)
    func onPaid(valueMicros: Int64, currency: String, precision: String)
}

// MARK: native ads (1.8.0)

/// A loaded Google native ad. The VisionForgeX target draws it (UIKit); the core only keeps and counts it.
public protocol EngineNativeAd: AnyObject {
    /// Which network filled it (Google's ad source name), when known.
    var source: String? { get }
    func destroy()
}

/// A custom native ad from Ad Manager: the Prebid native format, whose text variable tells the SDK the winning bid is
/// Prebid's. The SDK draws the bid itself, and tells Ad Manager of the impression and the click so it counts them.
public protocol EngineCustomNativeAd: AnyObject {
    var formatId: String { get }
    func text(_ asset: String) -> String?
    func recordImpression()
    func performClick(_ asset: String)
    func destroy()
}

/// What a native request brought back.
public enum NativeLoadResult {
    case google(EngineNativeAd)
    case custom(EngineCustomNativeAd)
    case failure(EngineError)
}

/// What the SDK needs from an ad engine for native ads. The completion runs once, on any thread.
public protocol NativeEngine: AnyObject {
    func loadNative(unit: String, request: EngineRequest, completion: @escaping (NativeLoadResult) -> Void)
}
