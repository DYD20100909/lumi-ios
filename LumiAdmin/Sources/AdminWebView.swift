import SwiftUI
import UIKit
import WebKit

enum AdminWebLoadState: Equatable {
    case loading
    case ready
    case failed(String)
}

/// The admin console is our own dependency-free SPA. Keeping it in the app
/// bundle makes the administrator app work away from the Windows machine:
/// there is no web host to deploy and no page to fetch before login.
struct AdminWebView: UIViewRepresentable {
    @Binding var loadState: AdminWebLoadState
    let reloadToken: Int

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
        configuration.userContentController.addUserScript(WKUserScript(
            source: Coordinator.hapticScript,
            injectionTime: .atDocumentEnd,
            forMainFrameOnly: true
        ))
        configuration.userContentController.add(context.coordinator, name: "lumiHaptics")

        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.isOpaque = false
        webView.backgroundColor = .clear
        webView.scrollView.backgroundColor = .clear
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.keyboardDismissMode = .interactive
        webView.scrollView.alwaysBounceVertical = true
        // The console is a responsive 320px+ layout and must remain readable
        // for low-vision admins. Keep a one-finger, 1x default, but allow a
        // deliberate pinch up to 3x (and reset it on a fresh document load).
        // Mobile input/select fonts stay at 16px, so focusing never triggers
        // iOS's automatic focus zoom.
        webView.scrollView.minimumZoomScale = 1
        webView.scrollView.maximumZoomScale = 3
        webView.scrollView.bouncesZoom = true
        webView.scrollView.pinchGestureRecognizer?.isEnabled = true
        webView.pageZoom = 1
        webView.allowsLinkPreview = false
        webView.allowsBackForwardNavigationGestures = false
        context.coordinator.webView = webView
        context.coordinator.loadedToken = reloadToken
        context.coordinator.load()
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.loadedToken != reloadToken {
            context.coordinator.loadedToken = reloadToken
            context.coordinator.load()
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var parent: AdminWebView
        weak var webView: WKWebView?
        var loadedToken = -1
        private let selectionHaptic = UISelectionFeedbackGenerator()
        private let lightHaptic = UIImpactFeedbackGenerator(style: .light)
        private let strongHaptic = UIImpactFeedbackGenerator(style: .medium)
        private let softHaptic = UIImpactFeedbackGenerator(style: .soft)

        /// The web pages cannot use navigator.vibrate on iOS. A tiny native
        /// bridge gives Tab/button/sheet transitions the same tactile
        /// confirmation as the main Lumi app, without changing any API call.
        static let hapticScript = #"""
        (function () {
          if (window.__lumiAdminHapticsInstalled) return;
          window.__lumiAdminHapticsInstalled = true;
          var lastTap = 0;
          function tap(kind) {
            var now = Date.now();
            if (kind !== 'sheet' && now - lastTap < 55) return;
            lastTap = now;
            try { window.webkit.messageHandlers.lumiHaptics.postMessage(kind); } catch (_) {}
          }
          document.addEventListener('click', function (event) {
            var node = event.target && event.target.closest
              ? event.target.closest('button, a[href], [role="button"], .filter-chip, label.remember-row')
              : null;
            if (!node || node.disabled || node.getAttribute('aria-disabled') === 'true') return;
            var selection = node.closest('.bottom-link, .nav-link, .segmented button, .filter-chip, .pager-btn, [role="tab"]');
            var strong = node.closest('.btn-primary, .btn-danger, .btn-danger-quiet');
            tap(selection ? 'selection' : (strong ? 'strong' : 'light'));
          }, true);
          var root = document.getElementById('modal-root');
          if (root) {
            var dialogWasOpen = false;
            new MutationObserver(function () {
              var isOpen = !!root.querySelector('.dialog-scrim');
              if (isOpen !== dialogWasOpen) {
                dialogWasOpen = isOpen;
                tap(isOpen ? 'sheet' : 'soft');
              }
            }).observe(root, { childList: true, subtree: true });
          }
        })();
        """#

        init(_ parent: AdminWebView) {
            self.parent = parent
        }

        /// `Web` is a folder reference in the app bundle. The fallback keeps
        /// the app working if an older XcodeGen flattens the resource folder.
        private func indexURL() -> URL? {
            Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Web")
                ?? Bundle.main.url(forResource: "index", withExtension: "html")
        }

        func load() {
            guard let webView else { return }
            guard let url = indexURL() else {
                parent.loadState = .failed("找不到管理台资源。请重新安装。")
                return
            }
            parent.loadState = .loading
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation?) {
            if parent.loadState != .loading {
                parent.loadState = .loading
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // A retry/reload should start at the fitted 1x layout again, while
            // a deliberate pinch during normal use stays available.
            webView.scrollView.setZoomScale(webView.scrollView.minimumZoomScale, animated: false)
            webView.pageZoom = 1
            parent.loadState = .ready
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            report(error)
        }

        private func report(_ error: Error) {
            let nsError = error as NSError
            // A cancelled navigation is what we ask for when an external link
            // is handed to Safari; it is not a loading failure.
            if nsError.code == NSURLErrorCancelled { return }
            parent.loadState = .failed("请检查应用安装是否完整，然后重试。")
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url,
               let scheme = url.scheme?.lowercased(),
               (scheme == "http" || scheme == "https"),
               navigationAction.navigationType == .linkActivated {
                UIApplication.shared.open(url)
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, url.scheme == "http" || url.scheme == "https" {
                UIApplication.shared.open(url)
            }
            return nil
        }

        func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "lumiHaptics", let kind = message.body as? String else { return }
            switch kind {
            case "selection":
                selectionHaptic.prepare()
                selectionHaptic.selectionChanged()
            case "strong":
                strongHaptic.prepare()
                strongHaptic.impactOccurred()
            case "sheet":
                softHaptic.prepare()
                softHaptic.impactOccurred()
            case "soft":
                lightHaptic.prepare()
                lightHaptic.impactOccurred(intensity: 0.55)
            default:
                lightHaptic.prepare()
                lightHaptic.impactOccurred()
            }
        }
    }
}
