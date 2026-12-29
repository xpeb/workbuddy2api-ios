// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 监听地址校验与规范化：支持 IPv4:port、主机名:port、IPv6 [addr]:port。

import Foundation

enum ListenAddressError: LocalizedError {
    case empty
    case invalidPort
    case badFormat(String)

    var errorDescription: String? {
        switch self {
        case .empty: return "监听地址不能为空"
        case .invalidPort: return "端口号必须在 1–65535 之间"
        case .badFormat(let s): return "地址格式不对（\(s)），示例：127.0.0.1:7863 或 [::]:7863"
        }
    }
}

enum ListenAddress {
    /// 规范化输入：
    /// - 去掉首尾空白与路径（/panel 之类）
    /// - 自动剥掉 http:// / https:// 前缀
    /// - 校验端口号范围
    static func normalize(_ input: String) -> Result<String, ListenAddressError> {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return .failure(.empty) }

        for prefix in ["http://", "https://"] {
            if s.lowercased().hasPrefix(prefix) {
                s = String(s.dropFirst(prefix.count))
                break
            }
        }
        // 去掉尾部路径（例如 0.0.0.0:7863/panel）
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        guard !s.isEmpty else { return .failure(.empty) }

        // 端口部分
        let portPart: String
        if s.hasPrefix("[") {
            // IPv6 方括号：[::1]:7863 或 [::]:7863
            guard let close = s.firstIndex(of: "]") else {
                return .failure(.badFormat("缺少 ]"))
            }
            let rest = s[s.index(after: close)...]
            guard rest.hasPrefix(":") else {
                return .failure(.badFormat("方括号后应为 :端口"))
            }
            portPart = String(rest.dropFirst())
            let host = String(s[s.index(after: s.startIndex)..<close])
            guard !host.isEmpty else { return .failure(.badFormat("IPv6 地址为空")) }
        } else {
            // 非方括号里只能有一个冒号（裸 IPv6 需加 []）
            let colons = s.filter { $0 == ":" }.count
            if colons == 0 {
                // 只写了主机名或 IP，没写端口 -> 补默认端口 7863
                s = s + ":7863"
                portPart = "7863"
            } else if colons == 1 {
                let colon = s.lastIndex(of: ":")!
                portPart = String(s[s.index(after: colon)...])
                // ":7863"（空主机）= 监听所有网卡，规范成 0.0.0.0:7863，避免绕过局域网安全确认
                if s[s.startIndex..<colon].isEmpty {
                    s = "0.0.0.0" + s
                }
            } else {
                return .failure(.badFormat("IPv6 地址请用方括号，例如 [::]:7863"))
            }
        }

        guard let port = Int(portPart), port >= 1, port <= 65535 else {
            return .failure(.invalidPort)
        }
        guard !s.contains(" "), !s.contains("\t") else {
            return .failure(.badFormat("含空白字符"))
        }
        return .success(s)
    }

    /// 是否是监听所有网卡的地址（0.0.0.0、[::]、空主机 ":7863" 或只写端口）。
    static func isWildcard(_ input: String) -> Bool {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for prefix in ["http://", "https://"] where s.hasPrefix(prefix) {
            s = String(s.dropFirst(prefix.count))
            break
        }
        if let slash = s.firstIndex(of: "/") {
            s = String(s[..<slash])
        }
        if s.hasPrefix("[") {
            guard let close = s.firstIndex(of: "]") else { return false }
            let host = String(s[s.index(after: s.startIndex)..<close])
            return host == "::" || host == "0:0:0:0:0:0:0:0"
        }
        let host = s.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).first.map { String($0) } ?? ""
        return host.isEmpty || host == "0.0.0.0"
    }

    /// 生成强随机 api_key：sk- 加 24 字节随机数（hex 48 字符）
    static func generateAPIKey() -> String {
        var bytes = [UInt8](repeating: 0, count: 24)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status != errSecSuccess {
            // 极端情况下回退到 UUID 派生的字节（仍含 122 位随机性）
            let u = UUID().uuidString.replacingOccurrences(of: "-", with: "")
            return "sk-" + String((u + u).prefix(48))
        }
        return "sk-" + bytes.map { String(format: "%02x", $0) }.joined()
    }
}
