// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 根视图：App 启动时在后台线程启动内嵌 Go 网关（127.0.0.1:7863），就绪后刷新 WebView，
// 顶部工具条显示网关/保活状态。

import SwiftUI

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var keepAlive: AudioKeepAlive
    @EnvironmentObject private var gateway: GatewayController

    @State private var showSettings = false
    @State private var reloadToken = 0

    var body: some View {
        Group {
            if let panelURL = settings.panelURL {
                panelScreen(panelURL)
            } else {
                Text("面板地址无效，请在设置中修改")
                    .foregroundStyle(.secondary)
            }
        }
        .sheet(isPresented: $showSettings) {
            SettingsView()
                .environmentObject(settings)
                .environmentObject(keepAlive)
                .environmentObject(gateway)
        }
        .onAppear {
            if settings.keepAliveEnabled { keepAlive.start() }
            ensureGateway()
        }
        .onChange(of: settings.keepAliveEnabled) { _, enabled in
            if enabled { keepAlive.start() } else { keepAlive.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .wb2apiKeyDidChange)) { _ in
            reloadToken += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if settings.keepAliveEnabled {
                if keepAlive.running { keepAlive.resumeIfNeeded() } else { keepAlive.start() }
            }
            gateway.refreshStatus()
            if !gateway.running { ensureGateway() }
        }
    }

    /// 确保网关在跑；起来之后把网关生成的 api_key 填进设置并重载面板。
    private func ensureGateway() {
        gateway.refreshStatus()
        if gateway.running {
            adoptGatewayKey()
            return
        }
        gateway.start(listen: settings.listenAddr) { err in
            if let err, !err.isEmpty {
                NSLog("wb2api gateway start failed: \(err)")
                return
            }
            adoptGatewayKey()
            reloadToken += 1
        }
    }

    /// 内置网关的 api_key 是 config.json 里的那一把：面板必须与它一致，否则 /panel/api 全 401。
    /// 只有面板地址指向内置网关（本机回环）时才自动对齐；连别的网关时保留用户手填的 key。
    private func adoptGatewayKey() {
        guard isUsingEmbeddedGateway else { return }
        guard !gateway.apiKey.isEmpty, settings.apiKey != gateway.apiKey else { return }
        settings.apiKey = gateway.apiKey
        reloadToken += 1
    }

    /// 面板地址是否指向本机内置网关（localhost / 127.0.0.1）。
    private var isUsingEmbeddedGateway: Bool {
        guard let host = settings.baseURL?.host?.lowercased() else { return false }
        return host == "127.0.0.1" || host == "localhost"
    }

    private func panelScreen(_ url: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("WorkBuddy2API")
                    .font(.headline)
                Spacer()
                if gateway.starting {
                    Label("启动中", systemImage: "bolt.badge.clock")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    Label(gateway.running ? "网关运行中" : "网关未运行",
                          systemImage: gateway.running ? "bolt.fill" : "bolt.slash")
                        .font(.caption2)
                        .foregroundStyle(gateway.running ? .green : .orange)
                }
                if keepAlive.running {
                    Label("保活", systemImage: "waveform")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Button {
                    reloadToken += 1
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("刷新")
                Button {
                    showSettings = true
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("设置")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(.bar)

            PanelWebView(url: url, apiKey: settings.apiKey, reloadToken: reloadToken)
        }
    }
}
