import Foundation
import WebKit
#if canImport(VfxCore)
import VfxCore
#endif

/// Shared pacing with the app's web pages (PROTOCOL.md, "web"; SDK 1.4.0): the WKWebViews the app handed over, and the
/// bridge their pages see as `window.VisionForgeXApp`. WebKit has no synchronous call from a page to the app, so the SDK
/// keeps the page's copy of the pacing state up to date (at document start, and whenever it changes) and the page
/// answers `mayShowFullScreen` from it; what the page did comes back as messages ("vfxApp").
final class WebPaceHub {
    static let handlerName = "vfxApp"
    weak var sdk: Sdk?
    private let views = NSHashTable<WKWebView>.weakObjects()
    private let bridged = NSHashTable<WKWebView>.weakObjects()
    private let scripts = NSMapTable<WKWebView, WKUserScript>.weakToStrongObjects()

    init(sdk: Sdk) { self.sdk = sdk }

    func attach(_ v: WKWebView) { views.add(v); sync() }
    func detach(_ v: WKWebView) {
        views.remove(v)
        guard bridged.contains(v) else { return }
        bridged.remove(v)
        let ucc = v.configuration.userContentController
        ucc.removeScriptMessageHandler(forName: WebPaceHub.handlerName)
        replaceScript(v, with: nil)
        v.evaluateJavaScript("window.__vfxPace && window.__vfxPace({on:false})", completionHandler: nil)
    }

    /// Adds the bridge to the views not yet bridged, once the settings switch shared pacing on.
    func sync() {
        guard let s = sdk, s.webPaceOn else { push(); return }
        for v in views.allObjects where !bridged.contains(v) {
            v.configuration.userContentController.add(WeakHandler(self), name: WebPaceHub.handlerName)
            bridged.add(v)
            VLog.d("Shared pacing: the bridge is on the WebView (from the next page it loads)")
        }
        push()
    }

    /// The pacing state, to every bridged page now and to the pages they load next.
    func push() {
        guard let s = sdk else { return }
        let state = s.webState()
        guard let data = try? JSONSerialization.data(withJSONObject: state), let json = String(data: data, encoding: .utf8) else { return }
        for v in bridged.allObjects {
            replaceScript(v, with: WKUserScript(source: WebPaceHub.script(json), injectionTime: .atDocumentStart, forMainFrameOnly: true))
            v.evaluateJavaScript("window.__vfxPace && window.__vfxPace(\(json))", completionHandler: nil)
        }
    }

    func received(_ body: Any, mainFrame: Bool) {
        guard mainFrame, let b = body as? [String: Any] else { return }
        sdk?.webMessage(b)
    }

    /// Only our script changes: the app's own user scripts are put back as they were, in their order.
    private func replaceScript(_ v: WKWebView, with new: WKUserScript?) {
        let ucc = v.configuration.userContentController
        let old = scripts.object(forKey: v)
        let others = ucc.userScripts.filter { $0 !== old }
        if old != nil { ucc.removeAllUserScripts(); others.forEach { ucc.addUserScript($0) } }
        if let n = new { ucc.addUserScript(n); scripts.setObject(n, forKey: v) } else { scripts.removeObject(forKey: v) }
    }

    /// The page's side: the same rules as WebPaceRules, from the state the SDK last gave it.
    static func script(_ state: String) -> String {
        return """
        (function () {
          var S = \(state);
          window.__vfxPace = function (s) { S = s || { on: false }; };
          if (window.VisionForgeXApp) return;
          function post(m) { try { window.webkit.messageHandlers.\(handlerName).postMessage(m); } catch (e) {} }
          window.VisionForgeXApp = {
            mayShowFullScreen: function (k) {
              if (!S.on) return true;
              var why = S.showing ? 'showing' : S.pass ? 'pass' : (Date.now() < S.until ? 'gap' : '');
              if (why) { post({ t: 'held', k: String(k || ''), why: why }); return false; }
              return true;
            },
            didShowFullScreen: function (k) { if (S.on) { S.until = Date.now() + (S.gap || 0); post({ t: 'did', k: String(k || '') }); } },
            store: function () { return S.store || ''; },
            version: function () { return S.v || ''; }
          };
        })();
        """
    }
}

/// WebKit keeps its message handler strongly: this one keeps the hub weakly.
private final class WeakHandler: NSObject, WKScriptMessageHandler {
    weak var hub: WebPaceHub?
    init(_ hub: WebPaceHub) { self.hub = hub }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        hub?.received(message.body, mainFrame: message.frameInfo.isMainFrame)
    }
}
