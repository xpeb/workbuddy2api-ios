// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 根视图：App 启动时在进程内启动 Go 网关（127.0.0.1:7863），
// 然后显示承载面板的 WebView + 顶部工具条 + 设置弹层。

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
            startGatewayAndReload()
        }
        .onChange(of: settings.keepAliveEnabled) { _, enabled in
            if enabled { keepAlive.start() } else { keepAlive.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if settings.keepAliveEnabled { keepAlive.resumeIfNeeded() }
            gateway.refreshStatus()
            if !gateway.running {
                startGatewayAndReload()
            }
        }
    }

    /// 启动内嵌网关；成功后把面板密钥写进 App 设置并刷新 WebView。
    private func startGatewayAndReload() {
        if gateway.running {
            adoptGatewayKey()
            return
        }
        if let err = gateway.start() {
            // 启动失败（端口被占等）不影响已配置的远程面板地址
            NSLog("wb2api gateway start failed: \(err)")
            return
        }
        adoptGatewayKey()
        reloadToken += 1
    }

    /// 网关首次启动会生成 config.json 与随机 api_key；设置页未填密钥时自动采用它。
    private func adoptGatewayKey() {
        if settings.apiKey.isEmpty, !gateway.apiKey.isEmpty {
            settings.apiKey = gateway.apiKey
            reloadToken += 1
        }
    }

    private func panelScreen(_ url: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("WorkBuddy2API")
                    .font(.headline)
                Spacer()
                Label(gateway.running ? "网关运行中" : "网关未运行",
                      systemImage: gateway.running ? "bolt.fill" : "bolt.slash")
                    .font(.caption2)
                    .foregroundStyle(gateway.running ? .green : .orange)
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
