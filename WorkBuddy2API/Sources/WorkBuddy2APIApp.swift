// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// WorkBuddy2API iOS App：
//   - 把 workbuddy2api 网关内核（Go，c-archive）编进 App，启动时在本机 127.0.0.1:7863 运行
//   - WKWebView 承载内置网关提供的 Web 管理面板（/panel/）
//   - 后台音频保活：静音循环音频 + AVAudioSession(.playback)，让 App 切到后台后仍保持进程
//
// 工程由 XcodeGen 生成，见仓库根目录 project.yml。

import SwiftUI

@main
struct WorkBuddy2APIApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var keepAlive = AudioKeepAlive()
    @StateObject private var gateway = GatewayController.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(keepAlive)
                .environmentObject(gateway)
                .preferredColorScheme(nil)
        }
    }
}
