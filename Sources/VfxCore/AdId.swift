import Foundation

/// The device IDs for ad revenue sent from VisionForgeX to Meta and TikTok (PROTOCOL.md, "adid"; 1.4.0). Only when the
/// platform asks, and only where the user allows it: never in an app directed at children or for an under-age user,
/// the IDFA only after the user allowed tracking (App Tracking Transparency; the SDK never asks), and where the GDPR
/// applies only with TCF purpose 1 consent. The same rules as Android's AdIdRules.
public enum AdIdRules {
    /// The IDFA to send, or "".
    public static func idfa(send: Bool, child: Bool, underAge: Bool, gdprApplies: Bool?, purposeConsents: String, att: String, id: String?) -> String {
        guard send, !child, !underAge, att == "authorized" else { return "" }
        if gdprApplies == true && purposeConsents.first != "1" { return "" }
        let v = (id ?? "").trimmingCharacters(in: .whitespaces)
        guard v.range(of: "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$", options: .regularExpression) != nil,
              !v.allSatisfy({ $0 == "0" || $0 == "-" }) else { return "" }
        return v.uppercased()
    }
    /// Whether the ID for vendor and the ATT status may go too (they need no ATT permission, the rest is the same).
    public static func vendorAllowed(send: Bool, child: Bool, underAge: Bool, gdprApplies: Bool?, purposeConsents: String) -> Bool {
        guard send, !child, !underAge else { return false }
        return !(gdprApplies == true && purposeConsents.first != "1")
    }
}
