// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 本地设置：面板地址、监听地址、管理员密钥（Keychain）、是否启用后台音频保活。

import Foundation
import Security

@MainActor
final class AppSettings: ObservableObject {
    /// 面板地址（默认指向内置网关 http://127.0.0.1:7863，不带 /panel）
    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: Keys.serverURL) }
    }

    /// 内置网关监听地址（默认 127.0.0.1:7863；给局域网里其他设备用时改成 0.0.0.0:7863）
    @Published var listenAddr: String {
        didSet { UserDefaults.standard.set(listenAddr, forKey: Keys.listenAddr) }
    }

    /// 管理员密钥（config.json 里的 api_key），只存 Keychain
    @Published var apiKey: String {
        didSet { Keychain.set(apiKey, account: Keys.apiKeyAccount) }
    }

    /// 是否启用后台音频保活
    @Published var keepAliveEnabled: Bool {
        didSet { UserDefaults.standard.set(keepAliveEnabled, forKey: Keys.keepAlive) }
    }

    /// 规范化后的服务器根地址（去掉尾部 / 与 /panel 路径）
    var baseURL: URL? {
        var s = serverURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            s = "http://" + s
        }
        while s.hasSuffix("/") { s.removeLast() }
        if s.lowercased().hasSuffix("/panel") { s.removeLast(6) }
        return URL(string: s)
    }

    /// 面板入口地址（/panel/）
    var panelURL: URL? {
        baseURL?.appendingPathComponent("panel", isDirectory: true)
    }

    /// 内置默认面板地址
    static let defaultServerURL = "http://127.0.0.1:7863"
    /// 内置默认监听地址
    static let defaultListenAddr = "127.0.0.1:7863"

    private enum Keys {
        static let serverURL = "wb2api.serverURL"
        static let listenAddr = "wb2api.listenAddr"
        static let keepAlive = "wb2api.keepAlive"
        static let apiKeyAccount = "wb2api.apiKey"
    }

    init() {
        let defaults = UserDefaults.standard
        // 默认直连本机网关（workbuddy2api 默认监听 :7863），开箱即用；
        // 面板或监听地址需要改时在设置页修改，结果写回 UserDefaults。
        serverURL = defaults.string(forKey: Keys.serverURL) ?? AppSettings.defaultServerURL
        listenAddr = defaults.string(forKey: Keys.listenAddr) ?? AppSettings.defaultListenAddr
        keepAliveEnabled = defaults.object(forKey: Keys.keepAlive) as? Bool ?? true
        apiKey = Keychain.get(account: Keys.apiKeyAccount) ?? ""
    }
}

/// 极简 Keychain 封装：只存一个字符串，不落日志、不 iCloud 同步。
enum Keychain {
    private static let service = Bundle.main.bundleIdentifier ?? "com.xpeb.workbuddy2api"

    static func set(_ value: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        if SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess {
            SecItemUpdate(query as CFDictionary, attrs as CFDictionary)
        } else {
            var add = query
            add.merge(attrs) { _, new in new }
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    static func get(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
              let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
