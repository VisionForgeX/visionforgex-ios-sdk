import Foundation

/// Lifetime value (PROTOCOL.md, "ltv"): where an install came from, as the app said with
/// VisionForgeX.setTrafficSource (e.g. from its AppsFlyer or Adjust attribution). Kept on the device.
public enum TrafficSource {
    public static let appSource = "vfx_ts_src"
    public static let appCampaign = "vfx_ts_cmp"
    static let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: " _.-()/|:+"))

    /// Letters, digits and a few signs, trimmed and cut to length.
    public static func clean(_ s: String?, _ max: Int) -> String {
        let kept = String(String.UnicodeScalarView((s ?? "").trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.filter { allowed.contains($0) }))
        return String(kept.prefix(max)).trimmingCharacters(in: .whitespaces)
    }

    public static func setApp(_ store: KeyValueStore, _ source: String?, _ campaign: String?) {
        let s = clean(source, 40)
        store.putString(appSource, s.isEmpty ? nil : s)
        let c = clean(campaign, 40)
        store.putString(appCampaign, s.isEmpty || c.isEmpty ? nil : c)
    }

    /// (source, campaign), ("", "") when the app gave none.
    public static func current(_ store: KeyValueStore) -> (String, String) {
        let s = store.getString(appSource) ?? ""
        return s.isEmpty ? ("", "") : (s, store.getString(appCampaign) ?? "")
    }
}
