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

/// WbStatus 返回的 JSON 快照。字段全部可选：Go 侧增删字段或返回精简兜底 JSON 时不会解码失败。
struct GatewayStatus: Decodable {
    var running: Bool?
    var addr: String?
    var apiKey: String?
    var error: String?
    var version: String?

    enum CodingKeys: String, CodingKey {
        case running, addr, error, version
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
    private(set) var stopping = false
    @Published private(set) var addr = ""
    @Published private(set) var version = ""
    @Published private(set) var apiKey = ""
    @Published private(set) var lastError = ""

    /// 停止过程中的等待回调：重复调用 stop 时排队，等真正停完一起回调。
    private var stopWaiters: [() -> Void] = []

    /// 数据目录：Documents/WB2API（App 沙盒内，配置/账号/状态都在这里）
    var dataDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("WB2API", isDirectory: true)
    }

    /// 启动网关（幂等、异步）。listen 为监听地址（如 127.0.0.1:7863）。
    /// 完成后回调（主线程）：nil 表示成功，否则为错误信息。
    /// 已在运行直接回调成功；正在启动/停止时忽略本次调用（启动中的那次完成时会回调）。
    func start(listen: String = "127.0.0.1:7863", completion: ((String?) -> Void)? = nil) {
        if running {
            completion?(nil)
            return
        }
        guard !starting, !stopping else { return }
        starting = true
        lastError = ""
        let dir = dataDir.path
        Task.detached(priority: .userInitiated) {
            let err = GatewayBridge.start(dataDir: dir, listen: listen)
            await MainActor.run {
                self.starting = false
                self.refreshStatus()
                if let err, !err.isEmpty { self.lastError = err }
                completion?(err)
            }
        }
    }

    /// 停止网关（异步，最多等 8 秒优雅停机）。
    func stop(completion: (() -> Void)? = nil) {
        if let completion { stopWaiters.append(completion) }
        guard !stopping else { return }
        stopping = true
        Task.detached(priority: .userInitiated) {
            let err = GatewayBridge.stop()
            await MainActor.run {
                self.stopping = false
                self.refreshStatus()
                if let err, !err.isEmpty { self.lastError = err }
                let waiters = self.stopWaiters
                self.stopWaiters.removeAll()
                waiters.forEach { $0() }
            }
        }
    }

    /// 刷新状态（从 Go 侧读取 JSON 快照）。
    func refreshStatus() {
        let json = GatewayBridge.status()
        guard let data = json.data(using: .utf8),
              let st = try? JSONDecoder().decode(GatewayStatus.self, from: data) else { return }
        running = st.running ?? false
        addr = st.addr ?? ""
        version = st.version ?? ""
        apiKey = st.apiKey ?? ""
        lastError = st.error ?? ""
    }
}

/// 对 Go 侧 C 接口的薄封装（全部是阻塞调用，调用方负责放到后台线程）。
enum GatewayBridge {
    /// 启动网关；返回 nil 表示成功，否则为错误信息。api_key 传空 = 用 config.json 里的。
    static func start(dataDir: String, listen: String) -> String? {
        let p: UnsafeMutablePointer<CChar>? = dataDir.withCString { d in
            listen.withCString { a in
                // Go 侧 C.GoString 不能收 NULL：传空串（= 用 config.json 里的 api_key）
                "".withCString { k in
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

    /// 停止网关；返回 nil 表示成功，否则为错误信息。
    static func stop() -> String? {
        guard let p = WbStop() else { return nil }
        let msg = String(cString: p)
        freeCString(p)
        return msg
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
