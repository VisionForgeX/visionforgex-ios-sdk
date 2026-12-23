import Foundation
import AdSupport
import ObjectiveC

/// Apple's ATTrackingManager (iOS 14 on), found by name: the SDK still runs on iOS 13, where the framework does not exist,
/// and links nothing it might not find.
@objc private protocol VfxATT {
    @objc(trackingAuthorizationStatus) static func vfxStatus() -> UInt
}

/// The device's advertising identifiers, read only (the SDK never shows Apple's tracking prompt; the app does).
enum DeviceIds {
    /// "authorized", "denied", "restricted" or "notDetermined" (ATTrackingAuthorizationStatus 3, 2, 1, 0).
    static func attStatus() -> String {
        if let cls = NSClassFromString("ATTrackingManager"), let meta = object_getClass(cls), class_respondsToSelector(meta, NSSelectorFromString("trackingAuthorizationStatus")) {
            if !class_conformsToProtocol(cls, VfxATT.self) { class_addProtocol(cls, VfxATT.self) }
            if let t = cls as? VfxATT.Type {
                switch t.vfxStatus() { case 3: return "authorized"; case 2: return "denied"; case 1: return "restricted"; default: return "notDetermined" }
            }
        }
        return ASIdentifierManager.shared().isAdvertisingTrackingEnabled ? "authorized" : "denied"   // before iOS 14
    }
    static func idfa() -> String { ASIdentifierManager.shared().advertisingIdentifier.uuidString }
}
