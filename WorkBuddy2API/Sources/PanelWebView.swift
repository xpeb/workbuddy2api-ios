// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// WKWebView 容器：加载面板 /panel/，注入 api_key（localStorage wb2api.key），
// 支持返回/前进/刷新/分享、离线提示。

import SwiftUI
import WebKit

struct PanelWebView: UIViewRepresentable {
    let url: URL
    let apiKey: String
    let reloadToken: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        config.websiteDataStore = .default()
        // 密钥在文档开始前注入（比 didFinish 后 evaluateJavaScript 更早，面板首个请求就带上）
        if let script = Coordinator.userScript(apiKey: apiKey) {
            config.userContentController.addUserScript(script)
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground
        webView.customUserAgent = nil

        context.coordinator.webView = webView
        load(webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.parent = self
        if context.coordinator.lastURL != url {
            context.coordinator.lastURL = url
            load(webView, coordinator: context.coordinator)
        }
        if context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastReloadToken = reloadToken
            load(webView, coordinator: context.coordinator)
        }
        if context.coordinator.lastKey != apiKey {
            context.coordinator.lastKey = apiKey
            // 更新 userScript（下次加载生效）+ 当前页立即写入
            if let script = Coordinator.userScript(apiKey: apiKey) {
                webView.configuration.userContentController.removeAllUserScripts()
                webView.configuration.userContentController.addUserScript(script)
            }
            context.coordinator.injectKey(webView)
        }
    }

    private func load(_ webView: WKWebView, coordinator: Coordinator) {
        coordinator.lastURL = url
        coordinator.lastReloadToken = reloadToken
        coordinator.lastKey = apiKey
        webView.load(URLRequest(url: url))
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        var parent: PanelWebView
        weak var webView: WKWebView?
        var lastURL: URL?
        var lastReloadToken = -1
        var lastKey: String?

        init(_ parent: PanelWebView) {
            self.parent = parent
        }

        /// 在文档开始（DOM 构建前）把 api_key 写进面板的 localStorage（面板前端读 wb2api.key）。
        static func userScript(apiKey: String) -> WKUserScript? {
            guard !apiKey.isEmpty else { return nil }
            let js = "try { localStorage.setItem('wb2api.key', '\(jsEscape(apiKey))'); } catch (e) {}"
            return WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true)
        }

        static func jsEscape(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            injectKey(webView)
        }

        /// 把 api_key 写进面板的 localStorage（面板前端读 wb2api.key）
        func injectKey(_ webView: WKWebView) {
            let key = parent.apiKey
            guard !key.isEmpty else { return }
            let js = "try { localStorage.setItem('wb2api.key', '\(Self.jsEscape(key))'); } catch (e) {}"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }

        // MARK: - 导航失败提示

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            // 离线时面板 JS 里 fetch 失败会显示自己的错误，这里只记录，避免刷弹窗
            NSLog("wb2api webview load failed: \(error.localizedDescription)")
        }
    }
}
