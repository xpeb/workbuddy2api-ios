// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 网关控制器：调用内嵌的 Go 网关（libwb2api.a，c-archive）在 App 内启动
// workbuddy2api 服务（默认 127.0.0.1:7863），供面板使用。

import Combine
import Foundation

/// WbStatus 返回的 JSON 快照
struct GatewayStatus: Decodable {
    var running: Bool = false
    var addr: String = ""
    var dataDir: String = ""
    var apiKey: String = ""
    var error: String = ""
    var version: String = ""
    var uptime: Int = 0

    enum CodingKeys: String, CodingKey {
        case running, addr, error, version, uptime
        case dataDir = "data_dir"
        case apiKey = "api_key"
    }
}

/// 网关控制器（进程内单实例，Go 侧同样是单实例）。
final class GatewayController: ObservableObject {
    static let shared = GatewayController()

    /// 是否运行中
    @Published private(set) var running = false
    @Published private(set) var addr = ""
    @Published private(set) var version = ""
    @Published private(set) var apiKey = ""
    @Published private(set) var lastError = ""

    /// 数据目录：Documents/WB2API（App 沙盒内，配置/账号/状态都在这里）
    var dataDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("WB2API", isDirectory: true)
    }

    /// 启动网关（幂等）。返回 nil 表示成功，否则为错误信息。
    @discardableResult
    func start() -> String? {
        if running { return nil }
        let dir = dataDir.path
        let err: String? = dir.withCString { d in
            "127.0.0.1:7863".withCString { a in
                "".withCString { k in
                    startGateway(d, a, k)
                }
            }
        }
        if let err, !err.isEmpty {
            lastError = err
            return err
        }
        lastError = ""
        refreshStatus()
        return nil
    }

    func stop() {
        if let p = WbStop() {
            WbFree(UnsafeMutableRawPointer(p))
        }
        refreshStatus()
    }

    /// 刷新状态（从 Go 侧读取 JSON 快照）。
    func refreshStatus() {
        guard let p = WbStatus() else { return }
        let json = String(cString: p)
        WbFree(UnsafeMutableRawPointer(p))
        guard let data = json.data(using: .utf8),
              let st = try? JSONDecoder().decode(GatewayStatus.self, from: data) else { return }
        running = st.running
        addr = st.addr
        version = st.version
        apiKey = st.apiKey
        if !st.error.isEmpty { lastError = st.error }
    }

    /// 调用 Go 侧 WbStart；返回 nil 表示成功，否则为错误信息。
    private func startGateway(_ dataDir: UnsafePointer<CChar>,
                              _ listen: UnsafePointer<CChar>,
                              _ apiKey: UnsafePointer<CChar>) -> String? {
        guard let p = WbStart(UnsafeMutablePointer(mutating: dataDir),
                              UnsafeMutablePointer(mutating: listen),
                              UnsafeMutablePointer(mutating: apiKey)) else { return nil }
        let msg = String(cString: p)
        WbFree(UnsafeMutableRawPointer(p))
        return msg
    }
}
