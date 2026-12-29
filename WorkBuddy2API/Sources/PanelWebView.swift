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
        let dataStore = WKWebsiteDataStore.default()
        config.websiteDataStore = dataStore

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground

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

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            injectKey(webView)
        }

        /// 把 api_key 写进面板的 localStorage（面板前端读 wb2api.key）
        func injectKey(_ webView: WKWebView) {
            let key = parent.apiKey
            guard !key.isEmpty else { return }
            let escaped = key
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
            let js = "try { localStorage.setItem('wb2api.key', '\(escaped)'); } catch (e) {}"
            webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }
}
