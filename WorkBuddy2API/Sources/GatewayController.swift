// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 网关控制器：调用内嵌的 Go 网关（libwb2api.a，c-archive）在 App 内启动
// workbuddy2api 服务（默认 127.0.0.1:7863），供面板使用。
//
// 线程模型：WbStart / WbStop 会阻塞（启动要加载账号与持久化状态、停止要等优雅停机），
// 一律在后台队列调用，结果回到主线程更新 @Published 状态。

import Combine
import Foundation

/// WbStatus 返回的 JSON 快照
struct GatewayStatus: Decodable {
    var running: Bool = false
    var stopping: Bool = false
    var addr: String = ""
    var dataDir: String = ""
    var apiKey: String = ""
    var error: String = ""
    var version: String = ""
    var uptime: Int = 0

    enum CodingKeys: String, CodingKey {
        case running, stopping, addr, error, version, uptime
        case dataDir = "data_dir"
        case apiKey = "api_key"
    }
}

/// 网关控制器（进程内单实例，Go 侧同样是单实例）。
@MainActor
final class GatewayController: ObservableObject {
    static let shared = GatewayController()

    /// 是否运行中
    @Published private(set) var running = false
    @Published private(set) var starting = false
    @Published private(set) var addr = ""
    @Published private(set) var version = ""
    @Published private(set) var apiKey = ""
    @Published private(set) var lastError = ""

    /// 数据目录：Documents/WB2API（App 沙盒内，配置/账号/状态都在这里）
    var dataDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("WB2API", isDirectory: true)
    }

    /// 启动网关（幂等、异步）。listen 为监听地址（如 127.0.0.1:7863）。
    /// 完成后回调（主线程）：nil 表示成功，否则为错误信息。
    func start(listen: String = "127.0.0.1:7863", completion: ((String?) -> Void)? = nil) {
        if running || starting {
            completion?(nil)
            return
        }
        starting = true
        lastError = ""
        let dir = dataDir.path
        Task.detached(priority: .userInitiated) {
            let err = GatewayBridge.start(dataDir: dir, listen: listen, apiKey: "")
            await MainActor.run {
                self.starting = false
                if let err, !err.isEmpty { self.lastError = err }
                self.refreshStatus()
                completion?(err)
            }
        }
    }

    /// 停止网关（异步，最多等 8 秒优雅停机）。
    func stop(completion: (() -> Void)? = nil) {
        Task.detached(priority: .userInitiated) {
            GatewayBridge.stop()
            await MainActor.run {
                self.refreshStatus()
                completion?()
            }
        }
    }

    /// 刷新状态（从 Go 侧读取 JSON 快照）。
    func refreshStatus() {
        let json = GatewayBridge.status()
        guard let data = json.data(using: .utf8),
              let st = try? JSONDecoder().decode(GatewayStatus.self, from: data) else { return }
        running = st.running
        addr = st.addr
        version = st.version
        apiKey = st.apiKey
        if !st.error.isEmpty { lastError = st.error }
    }
}

/// 对 Go 侧 C 接口的薄封装（全部是阻塞调用，调用方负责放到后台线程）。
enum GatewayBridge {
    /// 启动网关；返回 nil 表示成功，否则为错误信息。
    static func start(dataDir: String, listen: String, apiKey: String) -> String? {
        let p: UnsafeMutablePointer<CChar>? = dataDir.withCString { d in
            listen.withCString { a in
                apiKey.withCString { k in
                    WbStart(UnsafeMutablePointer(mutating: d),
                            UnsafeMutablePointer(mutating: a),
                            UnsafeMutablePointer(mutating: k))
                }
            }
        }
        guard let p else { return nil }
        let msg = String(cString: p)
        freeCString(p)
        return msg
    }

    /// 停止网关。
    static func stop() {
        if let p = WbStop() {
            freeCString(p)
        }
    }

    /// 状态快照 JSON。
    static func status() -> String {
        guard let p = WbStatus() else { return "{\"running\":false}" }
        let s = String(cString: p)
        freeCString(p)
        return s
    }

    private static func freeCString(_ p: UnsafeMutablePointer<CChar>) {
        WbFree(UnsafeMutableRawPointer(p))
    }
}
