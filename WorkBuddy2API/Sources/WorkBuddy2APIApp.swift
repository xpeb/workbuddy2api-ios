// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// WorkBuddy2API 原生 iOS 外壳：
//   - WKWebView 承载 workbuddy2api-panel 的 Web 管理面板（/panel/）
//   - 设置页配置服务器地址 + 管理员 api_key（Keychain）
//   - 后台音频保活：静音循环音频 + AVAudioSession(.playback)，让 App 在切后台后仍可保持进程
//
// 工程由 XcodeGen 生成，见仓库根目录 project.yml。

import SwiftUI

@main
struct WorkBuddy2APIApp: App {
    @StateObject private var settings = AppSettings()
    @StateObject private var keepAlive = AudioKeepAlive()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(keepAlive)
                .preferredColorScheme(nil)
        }
    }
}
