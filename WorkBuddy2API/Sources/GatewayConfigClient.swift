// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 直接读写内置网关 config.json 的 api_key（走网关自身的 /panel/api/config 接口，
// 由网关做校验、原子落盘与热生效，不重启进程、不改 Go 代码）。

import Foundation

enum GatewayConfigError: LocalizedError {
    case badURL
    case http(Int, String)
    case network(String)
    case missingConfig

    var errorDescription: String? {
        switch self {
        case .badURL: return "面板地址无效"
        case .http(let code, let msg):
            return code == 401 ? "当前 api_key 不正确（HTTP 401）" : "网关返回 HTTP \(code)：\(msg)"
        case .network(let m): return "网络错误：\(m)"
        case .missingConfig: return "响应里没有 config 字段"
        }
    }
}

struct GatewayConfigClient {
    let baseURL: URL

    init?(baseURL: URL?) {
        guard let baseURL else { return nil }
        self.baseURL = baseURL
    }

    private func endpoint(_ path: String) -> URL {
        baseURL.appendingPathComponent("panel/api/\(path)")
    }

    private func request(_ url: URL, method: String, key: String, body: Data? = nil) async throws -> Data {
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = method
        if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        if let body {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = body
        }
        let data: Data
        let resp: URLResponse
        do {
            (data, resp) = try await URLSession.shared.data(for: req)
        } catch {
            throw GatewayConfigError.network(error.localizedDescription)
        }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw GatewayConfigError.http(code, msg ?? String(data: data, encoding: .utf8) ?? "")
        }
        return data
    }

    /// 读取网关 config.json 中的 api_key（空表示未开启鉴权）。
    func readAPIKey(currentKey: String) async throws -> String {
        let data = try await request(endpoint("config"), method: "GET", key: currentKey)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let cfg = obj["config"] as? [String: Any] else {
            throw GatewayConfigError.missingConfig
        }
        return cfg["api_key"] as? String ?? ""
    }

    /// 修改 api_key 并立即生效（写回 config.json + 热更新鉴权快照）。
    /// 返回是否设置了重启项（改 api_key 本身不需要重启）。
    @discardableResult
    func setAPIKey(currentKey: String, newKey: String) async throws -> [String] {
        // 1) 先拉全量配置
        let data = try await request(endpoint("config"), method: "GET", key: currentKey)
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              var cfg = obj["config"] as? [String: Any] else {
            throw GatewayConfigError.missingConfig
        }
        // 2) 改 api_key，回传完整配置（后端按 schema 深合并，保留未知键）
        cfg["api_key"] = newKey
        let body = try JSONSerialization.data(withJSONObject: cfg, options: [])
        let out = try await request(endpoint("config"), method: "POST", key: currentKey, body: body)
        if let res = try? JSONSerialization.jsonObject(with: out) as? [String: Any] {
            return (res["restart_required"] as? [String]) ?? []
        }
        return []
    }
}

/// 网关未运行时直接读写沙盒里的 config.json（只动 api_key 一个键，其余原样保留）。
enum LocalGatewayConfig {
    private static func fileURL(in dataDir: URL) -> URL {
        dataDir.appendingPathComponent("config.json")
    }

    /// 读当前 api_key；文件不存在或解析失败返回 nil（空字符串表示未开启鉴权）。
    static func readAPIKey(dataDir: URL) -> String? {
        guard let data = try? Data(contentsOf: fileURL(in: dataDir)),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return obj["api_key"] as? String ?? ""
    }

    static func setAPIKey(_ key: String, dataDir: URL) throws {
        let file = fileURL(in: dataDir)
        let data = try Data(contentsOf: file)
        guard var obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw GatewayConfigError.missingConfig
        }
        obj["api_key"] = key
        let out = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: file, options: .atomic)
    }
}

extension Notification.Name {
    /// 管理员密钥被修改后通知 RootView 重新加载面板（旧的 KeyGate 弹窗一并清掉）。
    static let wb2apiKeyDidChange = Notification.Name("wb2api.keyDidChange")
}
