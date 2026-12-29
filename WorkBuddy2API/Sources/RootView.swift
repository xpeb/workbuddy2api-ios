// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 根视图：直接显示面板 + 顶部工具条 + 设置弹层（内置默认地址，开箱即用）。

import SwiftUI

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var keepAlive: AudioKeepAlive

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
        }
        .onAppear {
            if settings.keepAliveEnabled { keepAlive.start() }
        }
        .onChange(of: settings.keepAliveEnabled) { _, enabled in
            if enabled { keepAlive.start() } else { keepAlive.stop() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            if settings.keepAliveEnabled { keepAlive.resumeIfNeeded() }
        }
    }

    private func panelScreen(_ url: URL) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("WorkBuddy2API")
                    .font(.headline)
                Spacer()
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
