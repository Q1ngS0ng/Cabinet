import AppKit
import SwiftUI
import WebKit

enum HelpTab: String, Identifiable {
    case thanks, guide, changelog

    var id: String { rawValue }
}

/// A native sheet hosts the same bundled guide and motion as the approved preview.
struct HelpSheet: View {
    let initialTab: HelpTab
    let availableSize: CGSize
    let appearance: NSAppearance?
    let startTutorial: () -> Void
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // The sheet's default environment can inherit NSApp.appearance instead of the panel's.
        let dark = appearance.map { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua } ?? (colorScheme == .dark)
        HelpWebView(initialTab: initialTab, language: L10n.language, dark: dark,
                    reduceMotion: reduceMotion, close: { dismiss() }, startTutorial: startTutorial)
            .frame(width: min(854, max(320, availableSize.width - 32)),
                   height: min(660, max(400, availableSize.height - 32)))
            .preferredColorScheme(appearance == nil ? nil : dark ? .dark : .light)
            .onExitCommand { dismiss() }
    }
}

enum HelpResources {
    static var directory: URL? { Bundle.cabinetResources.url(forResource: "Help", withExtension: nil) }

    static var index: URL? { directory?.appendingPathComponent("index.html") }

    /// Only the bundled document can remain in the web view; links leave through the browser.
    static func isDocument(_ url: URL) -> Bool {
        guard url.isFileURL, let index else { return false }
        return url.standardizedFileURL.path == index.standardizedFileURL.path
    }
}

struct HelpWebView: NSViewRepresentable {
    let initialTab: HelpTab
    let language: String
    let dark: Bool
    let reduceMotion: Bool
    let close: () -> Void
    let startTutorial: () -> Void

    private var environment: [String: Any] {
        ["initialTab": initialTab.rawValue, "version": CabinetApp.version,
         "language": language, "content": L10n.helpContent(language: language), "dark": dark, "reduceMotion": reduceMotion]
    }

    func makeCoordinator() -> Coordinator { Coordinator(close: close, startTutorial: startTutorial) }

    func makeNSView(context: Context) -> WKWebView {
        context.coordinator.environment = environment
        let config = WKWebViewConfiguration()
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let json = String(data: try! JSONSerialization.data(withJSONObject: environment), encoding: .utf8)!
        config.userContentController.addUserScript(WKUserScript(
            source: "window.__cabinetHelp = \(json);", injectionTime: .atDocumentStart, forMainFrameOnly: true))
        config.userContentController.add(context.coordinator, name: "help")
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        view.allowsBackForwardNavigationGestures = false
        if let index = HelpResources.index, let directory = HelpResources.directory {
            view.loadFileURL(index, allowingReadAccessTo: directory)
        } else {
            view.loadHTMLString("<p>\(L10n.text("help.unavailable"))</p>", baseURL: nil)
        }
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.close = close
        context.coordinator.startTutorial = startTutorial
        context.coordinator.environment = environment
        view.callAsyncJavaScript("window.updateHelpEnvironment?.(environment)",
                                 arguments: ["environment": environment], in: nil, in: .page)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.configuration.userContentController.removeScriptMessageHandler(forName: "help")
        view.navigationDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var close: () -> Void
        var startTutorial: () -> Void
        var environment: [String: Any] = [:]

        init(close: @escaping () -> Void, startTutorial: @escaping () -> Void) {
            self.close = close
            self.startTutorial = startTutorial
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            // A language change during navigation must survive the initial document script.
            webView.callAsyncJavaScript("window.updateHelpEnvironment?.(environment)",
                                        arguments: ["environment": environment], in: nil, in: .page)
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let url = message.frameInfo.request.url,
                  HelpResources.isDocument(url), let body = message.body as? [String: Any] else { return }
            if body["close"] as? Bool == true { close() }
            if body["tutorial"] as? Bool == true { startTutorial() }
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = action.request.url else { decisionHandler(.cancel); return }
            if HelpResources.isDocument(url) { decisionHandler(.allow); return }
            if action.navigationType == .linkActivated, url.scheme == "https" {
                NSWorkspace.shared.open(url)
            }
            decisionHandler(.cancel)
        }
    }
}
