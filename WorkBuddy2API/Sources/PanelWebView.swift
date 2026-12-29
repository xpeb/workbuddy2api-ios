// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// WKWebView 容器：加载面板 /panel/，注入 api_key（localStorage wb2api.key），
// 支持返回/前进手势。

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
        config.userContentController.addUserScript(Coordinator.userScript(apiKey: apiKey))

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        webView.scrollView.keyboardDismissMode = .interactive
        webView.isOpaque = false
        webView.backgroundColor = .systemBackground
        webView.scrollView.backgroundColor = .systemBackground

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
            // 更新 userScript（下次加载生效）+ 当前页立即写入。
            // 空 key 也要替换脚本：旧脚本会把旧密钥重新写回 localStorage。
            let uc = webView.configuration.userContentController
            uc.removeAllUserScripts()
            uc.addUserScript(Coordinator.userScript(apiKey: apiKey))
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
        var lastURL: URL?
        var lastReloadToken = -1
        var lastKey: String?

        init(_ parent: PanelWebView) {
            self.parent = parent
        }

        /// 在文档开始（DOM 构建前）把 api_key 写进面板的 localStorage（面板前端读 wb2api.key）。
        static func userScript(apiKey: String) -> WKUserScript {
            WKUserScript(source: keyScript(apiKey), injectionTime: .atDocumentStart, forMainFrameOnly: true)
        }

        /// 写 key；空 key 时删掉旧值，避免面板继续发已失效的旧密钥。
        static func keyScript(_ apiKey: String) -> String {
            if apiKey.isEmpty {
                return "try { localStorage.removeItem('wb2api.key'); } catch (e) {}"
            }
            return "try { localStorage.setItem('wb2api.key', '\(jsEscape(apiKey))'); } catch (e) {}"
        }

        static func jsEscape(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "'", with: "\\'")
                .replacingOccurrences(of: "\n", with: "\\n")
                .replacingOccurrences(of: "\r", with: "\\r")
                .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            injectKey(webView)
        }

        /// 把 api_key 写进面板的 localStorage（面板前端读 wb2api.key）
        func injectKey(_ webView: WKWebView) {
            webView.evaluateJavaScript(Self.keyScript(parent.apiKey), completionHandler: nil)
        }
    }
}
