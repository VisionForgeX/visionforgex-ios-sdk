import UIKit
import GoogleMobileAds
#if canImport(VfxCore)
import VfxCore
#endif

/// What a drawn native ad tells its view: seen, tapped, and what it earned.
final class NativeEvents {
    let impression: () -> Void
    let click: () -> Void
    let paid: (Int64, String, String) -> Void
    init(impression: @escaping () -> Void, click: @escaping () -> Void, paid: @escaping (Int64, String, String) -> Void) {
        self.impression = impression; self.click = click; self.paid = paid
    }
}

/// The two native layouts (1.8.0), the same as on Android: "small" (the "Ad" badge, icon, headline, advertiser, button) and
/// "medium" (the same over the media and the description). Light and dark follow the app's appearance.
enum NativeLayouts {
    static let accent = UIColor(red: 0x7C / 255.0, green: 0x3A / 255.0, blue: 0xED / 255.0, alpha: 1)
    static let badgeColor = UIColor(red: 0xF5 / 255.0, green: 0x9E / 255.0, blue: 0x0B / 255.0, alpha: 1)
    static func dyn(_ light: UInt32, _ dark: UInt32) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) }
    }
    static func rgb(_ v: UInt32) -> UIColor {
        UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
    static let fg = dyn(0x111827, 0xF3F4F6)
    static let fg2 = dyn(0x6B7280, 0x9CA3AF)
    static let card = dyn(0xFFFFFF, 0x1F2937)
    static let stroke = dyn(0xE5E7EB, 0x374151)
    static let mediaBack = dyn(0xF3F4F6, 0x111827)

    /// The parts both layouts share; the caller registers them (Google) or fills them (Prebid).
    final class Parts {
        let card = UIView()
        let stack = UIStackView()
        let icon = UIImageView()
        let headline = UILabel()
        let advertiser = UILabel()
        let body = UILabel()
        let cta = UILabel()
        let headRow = UIStackView()
        let texts = UIStackView()
        let top = UIStackView()

        init() {
            card.backgroundColor = NativeLayouts.card
            card.layer.cornerRadius = 12
            card.layer.borderWidth = 1
            card.layer.borderColor = NativeLayouts.stroke.cgColor
            card.clipsToBounds = true
            stack.axis = .vertical; stack.spacing = 10
            stack.translatesAutoresizingMaskIntoConstraints = false
            card.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 12),
                stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -12),
                stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 10),
                stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -12),
            ])
            let badge = BadgeLabel()
            badge.text = "Ad"
            badge.font = .boldSystemFont(ofSize: 10)
            badge.textColor = .white
            badge.backgroundColor = NativeLayouts.badgeColor
            badge.layer.cornerRadius = 4
            badge.clipsToBounds = true
            badge.setContentHuggingPriority(.required, for: .horizontal)
            badge.setContentCompressionResistancePriority(.required, for: .horizontal)
            headline.font = .boldSystemFont(ofSize: 15); headline.textColor = NativeLayouts.fg; headline.numberOfLines = 1; headline.lineBreakMode = .byTruncatingTail
            headRow.axis = .horizontal; headRow.spacing = 6; headRow.alignment = .center
            headRow.addArrangedSubview(badge); headRow.addArrangedSubview(headline)
            advertiser.font = .systemFont(ofSize: 12); advertiser.textColor = NativeLayouts.fg2; advertiser.numberOfLines = 1
            texts.axis = .vertical; texts.spacing = 2
            texts.addArrangedSubview(headRow)
            icon.contentMode = .scaleAspectFill; icon.clipsToBounds = true; icon.layer.cornerRadius = 8
            icon.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 44), icon.heightAnchor.constraint(equalToConstant: 44)])
            top.axis = .horizontal; top.spacing = 10; top.alignment = .center
            top.addArrangedSubview(icon); top.addArrangedSubview(texts)
            stack.addArrangedSubview(top)
            body.font = .systemFont(ofSize: 13); body.textColor = NativeLayouts.fg2; body.numberOfLines = 3; body.lineBreakMode = .byTruncatingTail
            cta.font = .boldSystemFont(ofSize: 14); cta.textColor = .white; cta.textAlignment = .center
            cta.backgroundColor = NativeLayouts.accent; cta.layer.cornerRadius = 10; cta.clipsToBounds = true
            cta.translatesAutoresizingMaskIntoConstraints = false
            cta.heightAnchor.constraint(equalToConstant: 42).isActive = true
        }

        /// A media area of the given view, 180 points high.
        func addMedia(_ v: UIView) {
            v.translatesAutoresizingMaskIntoConstraints = false
            v.heightAnchor.constraint(equalToConstant: 180).isActive = true
            stack.addArrangedSubview(v)
        }
    }

    /// Google's native ad in the SDK's layout: every asset Google gives is registered with the NativeAdView, as its policy
    /// requires; the badge is always shown; the button lets Google's view take the tap.
    static func google(_ ad: NativeAd, template: String) -> UIView {
        let nav = NativeAdView()
        let parts = Parts()
        parts.headline.text = ad.headline
        if let img = ad.icon?.image { parts.icon.image = img } else { parts.icon.isHidden = true }
        if let a = ad.advertiser, !a.isEmpty { parts.advertiser.text = a; parts.texts.addArrangedSubview(parts.advertiser) }
        var media: MediaView?
        if template != "small" {
            let m = MediaView()
            m.contentMode = .scaleAspectFill
            m.clipsToBounds = true
            m.mediaContent = ad.mediaContent
            parts.addMedia(m)
            media = m
            if let b = ad.body, !b.isEmpty { parts.body.text = b; parts.stack.addArrangedSubview(parts.body) }
        }
        if let c = ad.callToAction, !c.isEmpty {
            parts.cta.text = c
            parts.cta.isUserInteractionEnabled = false   // the tap goes to Google's view
            parts.stack.addArrangedSubview(parts.cta)
        }
        parts.card.translatesAutoresizingMaskIntoConstraints = false
        nav.addSubview(parts.card)
        NSLayoutConstraint.activate([
            parts.card.leadingAnchor.constraint(equalTo: nav.leadingAnchor), parts.card.trailingAnchor.constraint(equalTo: nav.trailingAnchor),
            parts.card.topAnchor.constraint(equalTo: nav.topAnchor), parts.card.bottomAnchor.constraint(equalTo: nav.bottomAnchor),
        ])
        nav.headlineView = parts.headline
        if ad.icon?.image != nil { nav.iconView = parts.icon }
        if parts.advertiser.superview != nil { nav.advertiserView = parts.advertiser }
        if parts.body.superview != nil { nav.bodyView = parts.body }
        if parts.cta.superview != nil { nav.callToActionView = parts.cta }
        if let m = media { nav.mediaView = m }
        nav.nativeAd = ad
        return nav
    }
}

/// A label with a little padding (the "Ad" badge).
final class BadgeLabel: UILabel {
    override func drawText(in rect: CGRect) { super.drawText(in: rect.inset(by: UIEdgeInsets(top: 1, left: 6, bottom: 1, right: 6))) }
    override var intrinsicContentSize: CGSize { let s = super.intrinsicContentSize; return CGSize(width: s.width + 12, height: s.height + 2) }
}

/// Trackers and images (1.8.0), off the main thread with short timeouts; a failure is only logged.
enum Pixels {
    static func fire(_ url: String) {
        guard let u = URL(string: url) else { return }
        var r = URLRequest(url: u, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5)
        r.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: r) { _, _, e in if let e = e { VLog.d("Tracker \(url) failed: \(e.localizedDescription)") } }.resume()
    }

    /// Loads an image and hands it to `done` on the main thread (nil on failure).
    static func image(_ url: String, _ done: @escaping (UIImage?) -> Void) {
        guard let u = URL(string: url) else { done(nil); return }
        var r = URLRequest(url: u, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 10)
        r.setValue(Http.userAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: r) { data, resp, _ in
            let ok = ((resp as? HTTPURLResponse)?.statusCode ?? 0) / 100 == 2
            let img = ok ? data.flatMap { $0.count <= 8 * 1024 * 1024 ? UIImage(data: $0) : nil } : nil
            DispatchQueue.main.async { done(img) }
        }.resume()
    }
}

/// A Prebid native win, drawn by the SDK in the same layouts. The impression is counted once at least half the ad has been
/// on screen for one second with the app in front (the IAB's display rule): then the bidder's impression trackers are
/// called and Ad Manager is told. A tap opens the bid's link (the web or the App Store only), calls its click trackers and
/// tells Ad Manager.
final class PrebidNativeView: UIView {
    private let win: PrebidNativeWin
    private let events: NativeEvents
    private var timer: Timer?
    private var visibleSince: Date?
    private var stopped = false

    init(win: PrebidNativeWin, template: String, events: NativeEvents) {
        self.win = win; self.events = events
        super.init(frame: .zero)
        let bid = win.bid
        let parts = Parts()
        parts.headline.text = bid.title
        if bid.icon.isEmpty { parts.icon.isHidden = true } else {
            parts.icon.isHidden = true
            Pixels.image(bid.icon) { [weak self, weak icon = parts.icon] img in
                guard let self = self, !self.stopped, let img = img else { return }
                icon?.image = img; icon?.isHidden = false
            }
        }
        if !bid.privacy.isEmpty {
            let info = UIButton(type: .system)
            info.setTitle("\u{24D8}", for: .normal)
            info.tintColor = NativeLayouts.fg2
            info.accessibilityLabel = "Ad choices"
            info.addTarget(self, action: #selector(openPrivacy), for: .touchUpInside)
            info.setContentHuggingPriority(.required, for: .horizontal)
            parts.headRow.addArrangedSubview(info)
        }
        if !bid.sponsor.isEmpty { parts.advertiser.text = bid.sponsor; parts.texts.addArrangedSubview(parts.advertiser) }
        if template != "small" {
            let media = UIImageView()
            media.contentMode = .scaleAspectFill
            media.clipsToBounds = true
            media.backgroundColor = NativeLayouts.mediaBack
            parts.addMedia(media)
            Pixels.image(bid.image) { [weak self, weak media] img in
                guard let self = self, !self.stopped, let img = img else { return }
                media?.image = img
            }
            if !bid.body.isEmpty { parts.body.text = bid.body; parts.stack.addArrangedSubview(parts.body) }
        }
        if !bid.cta.isEmpty { parts.cta.text = bid.cta; parts.stack.addArrangedSubview(parts.cta) }
        parts.card.translatesAutoresizingMaskIntoConstraints = false
        addSubview(parts.card)
        NSLayoutConstraint.activate([
            parts.card.leadingAnchor.constraint(equalTo: leadingAnchor), parts.card.trailingAnchor.constraint(equalTo: trailingAnchor),
            parts.card.topAnchor.constraint(equalTo: topAnchor), parts.card.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        if !bid.click.isEmpty { addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped))) }
        isAccessibilityElement = false
    }

    required init?(coder: NSCoder) { fatalError("PrebidNativeView is made in code") }

    private typealias Parts = NativeLayouts.Parts

    override func didMoveToWindow() {
        super.didMoveToWindow()
        timer?.invalidate(); timer = nil; visibleSince = nil
        guard window != nil, !stopped, !win.counted else { return }
        let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in self?.check() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func check() {
        if stopped || win.counted { timer?.invalidate(); timer = nil; return }
        guard halfOnScreen() else { visibleSince = nil; return }
        guard let since = visibleSince else { visibleSince = Date(); return }
        if Date().timeIntervalSince(since) >= 1 {
            timer?.invalidate(); timer = nil
            if win.impression(fire: Pixels.fire) {
                events.impression()
                if win.paidMicros > 0 { events.paid(win.paidMicros, "USD", "ESTIMATED") }
            }
        }
    }

    private func halfOnScreen() -> Bool {
        guard let w = window, !isHidden, alpha > 0.01, UIApplication.shared.applicationState == .active else { return false }
        let r = convert(bounds, to: w).intersection(w.bounds)
        if r.isNull || bounds.width <= 0 || bounds.height <= 0 { return false }
        return r.width * r.height * 2 >= bounds.width * bounds.height
    }

    @objc private func tapped() {
        let url = win.click(fire: Pixels.fire)
        if win.destroyed { return }
        events.click()
        open(url)
    }

    @objc private func openPrivacy() { open(win.bid.privacy) }

    private func open(_ url: String) {
        guard NativeBid.openable(url), let u = URL(string: url) else { return }
        UIApplication.shared.open(u, options: [:], completionHandler: nil)
    }

    func stop() { stopped = true; timer?.invalidate(); timer = nil }
}
