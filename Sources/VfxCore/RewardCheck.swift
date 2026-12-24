import Foundation

/// Rewarded ad verification (PROTOCOL.md, "ssv"). Google's custom data carries "vfx1|<tag>|<placement>|<the app's own
/// data, base64url>", so the platform knows which app and placement a verified reward came from; the user ID is the
/// app's own name for the player, as Google sends it back.
public enum RewardCheck {
    public static let maxUser = 128
    public static let maxData = 256

    /// Nil when the platform has it off for this app (no tag).
    public static func options(tag: String, placement: String, userId: String, data: String) -> (String, String)? {
        if tag.isEmpty { return nil }
        let enc = data.isEmpty ? "" : Data(data.utf8).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        return (userId, "vfx1|\(tag)|\(placement)|\(enc)")
    }

    /// What the app gave, kept to Google's limits: trimmed, cut to length; nil becomes empty.
    public static func clean(_ userId: String?, _ data: String?) -> (String, String) {
        (String((userId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxUser)), String((data ?? "").prefix(maxData)))
    }
}
