import UIKit
#if canImport(VfxCore)
import VfxCore
#endif

/// A native ad for one placement (1.8.0), drawn in the SDK's own layout ("small": icon, headline, button; "medium": with the
/// media and the description), the one the platform names. Takes the ad waiting in the cache when there is one, so it
/// shows at once. Give it a width; its height follows the layout.
///
///     let ad = VfxNativeView(placement: "feed_native")   // add it to your layout; it loads by itself once on screen
public final class VfxNativeView: UIView {
    /// The placement's name, as on the platform.
    public var placement: String { didSet { if window != nil { start() } } }

    private var current: NativeLoaded?
    private var drawn: UIView?
    private var started = false
    private var seq = 0   // a load that began before a stop or a newer load is forgotten when it answers

    public init(placement: String = "") {
        self.placement = placement
        super.init(frame: .zero)
    }
    public required init?(coder: NSCoder) {
        self.placement = ""
        super.init(coder: coder)
    }

    private func sdk() -> Sdk? { VisionForgeX.sdk }
    private func p() -> Placement? { sdk()?.config()?.placements[placement].flatMap { $0.format == .native ? $0 : nil } }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { sdk()?.passViews.add(self); start() } else { sdk()?.passViews.remove(self); stop() }
    }

    /// The ad-free pass started or ended: empty while it lasts, fill again after.
    func passChanged() {
        guard let s = sdk() else { return }
        if s.passBlocks(.native) { clear() } else if window != nil && started && current == nil { load() }
    }

    private func start() {
        if started || placement.isEmpty { return }
        started = true
        VisionForgeX.whenReady { [weak self] in if let self = self, self.window != nil { self.load() } }
    }

    private func stop() { clear(); started = false }

    private func clear() {
        seq += 1
        (drawn as? PrebidNativeView)?.stop()
        drawn?.removeFromSuperview(); drawn = nil
        current?.destroy(); current = nil
        invalidateIntrinsicContentSize()
    }

    /// Loads a new ad into the view. Usually not needed: it loads by itself.
    public func load() {
        guard let s = sdk() else { return }
        guard let p = p() else { VLog.w("Native \"\(placement)\": no such native placement in the settings."); return }
        if !p.on || p.unit.isEmpty || !s.canRequest() { return }
        if s.passBlocks(.native) { clear(); s.event("capped", p, ["why": "pass"]); return }   // an ad-free pass lasts
        if let ad = s.nativeCache.take(p) { show(ad, p); return }
        seq += 1
        let mine = seq
        s.nativeCache.load(p) { [weak self] ad in
            guard let ad = ad else { return }
            guard let self = self, mine == self.seq, self.window != nil else { ad.destroy(); return }
            self.show(ad, p)
        }
    }

    private func show(_ ad: NativeLoaded, _ p: Placement) {
        guard let s = sdk() else { ad.destroy(); return }
        clear()
        current = ad
        let events = NativeEvents(
            impression: { [weak s] in s?.event("show", p, [:]) },
            click: { [weak s] in s?.event("click", p, [:]) },
            paid: { [weak s] v, cur, prec in s?.event("paid", p, ["v": v, "cur": cur, "prec": prec]) })
        let view: UIView
        switch ad {
        case .google(let a):
            guard let g = a as? GmaNative else { ad.destroy(); current = nil; return }
            view = g.render(template: p.template, events: events)
        case .prebid(let w):
            view = PrebidNativeView(win: w, template: p.template, events: events)
        }
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: leadingAnchor), view.trailingAnchor.constraint(equalTo: trailingAnchor),
            view.topAnchor.constraint(equalTo: topAnchor), view.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        drawn = view
        invalidateIntrinsicContentSize()
    }
}

extension VfxNativeView: PassAware {}
