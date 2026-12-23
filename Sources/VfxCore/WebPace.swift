import Foundation

/// Shared pacing between the app's full-screen ads and those of the web pages it shows (PROTOCOL.md, "web"; SDK 1.4.0).
/// Off unless the platform's settings carry `"web": {"pace": true}`. The same rules as Android's WebPaceRules.
public enum WebPaceRules {
    /// The kind a page names, or "interstitial".
    public static func kind(_ k: String?) -> String {
        guard let k = k, k.range(of: "^[a-z_]{1,20}$", options: .regularExpression) != nil else { return "interstitial" }
        return k
    }
    /// Nil when the page may show its full-screen ad now; otherwise why not ("showing", "pass", "gap").
    public static func why(on: Bool, showing: Bool, passBlocks: Bool, pacer: Pacer, fullGapSec: Int) -> String? {
        if !on { return nil }
        if showing { return "showing" }
        if passBlocks { return "pass" }
        if !pacer.webMay(fullGapSec: fullGapSec) { return "gap" }
        return nil
    }
}
