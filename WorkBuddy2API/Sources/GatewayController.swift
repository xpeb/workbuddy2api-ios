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
        case running, addr, apiKey, error, version, uptime
        case dataDir = "data_dir"
    }
}

final class GatewayController: ObservableObject {
    static let shared = GatewayController()

    /// 是否运行中（面板加载的判定）
    @Published private(set) var running = false
    @Published private(set) var addr = ""
    @Published private(set) var version = ""

    /// 启动网关（幂等）。返回 nil 表示成功，否则为错误信息。
    func start() -> String? {
        if running { return nil }
        let dir = dataDir.path
        let err = withCString(dir) { d in
            withCString("127.0.0.1:7863") { a in
                withCString("") { k in
                    wbStart(d, a, k)
                }
            }
        }
        if let err, !err.isEmpty {
            return err
        }
        refreshStatus()
        return nil
    }

    func stop() {
        _ = wbStop()
        refreshStatus()
    }

    /// 刷新状态（从 Go 侧读取 JSON 快照）。
    func refreshStatus() {
        guard let jsonPtr = wbStatus() else { return }
        let json = String(cString: jsonPtr)
        defer { free(UnsafeMutableRawPointer(UnsafeMutablePointer(mutating: jsonPtr))) }
        guard let data = json.data(using: .utf8),
              let st = try? JSONDecoder().decode(GatewayStatus.self, from: data) else { return }
        running = st.running
        addr = st.addr
        version = st.version
    }

    /// 数据目录：Documents/WB2API（App 沙盒内，配置/账号/状态都在这里）
    var dataDir: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("WB2API", isDirectory: true)
    }
}

// MARK: - C 桥接辅助（libwb2api.h 由 Go 构建产物提供）

/// Go 侧函数签名：返回 C 字符串（失败时非空，需释放）或 NULL。
private func withCString<T>(_ s: String, _ body: (UnsafePointer<CChar>) -> T) -> T {
    s.withCString { body($0) }
}

private func wbStart(_ dataDir: UnsafePointer<CChar>,
                     _ listen: UnsafePointer<CChar>,
                     _ apiKey: UnsafePointer<CChar>) -> String? {
    guard let p = WbStart(UnsafeMutablePointer(mutating: dataDir),
                          UnsafeMutablePointer(mutating: listen),
                          UnsafeMutablePointer(mutating: apiKey)) else { return nil }
    let msg = String(cString: p)
    WbFree(UnsafeMutableRawPointer(p))
    return msg
}

private func wbStop() -> String? {
    guard let p = WbStop() else { return nil }
    let msg = String(cString: p)
    WbFree(UnsafeMutableRawPointer(p))
    return msg
}

private func wbStatus() -> UnsafePointer<CChar>? {
    WbStatus()
}
