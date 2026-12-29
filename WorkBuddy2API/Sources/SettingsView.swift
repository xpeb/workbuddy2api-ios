// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 设置页：内置网关状态、监听地址（带校验与局域网安全提醒）、管理员密钥（App 内直接改并生效）、
// 面板地址、后台音频保活、关于。

import SwiftUI

@MainActor
struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var keepAlive: AudioKeepAlive
    @EnvironmentObject private var gateway: GatewayController
    @Environment(\.dismiss) private var dismiss

    @State private var server = ""
    @State private var listen = ""
    @State private var key = ""
    @State private var showKey = false
    @State private var restarting = false

    // 改密钥 / 安全提醒
    @State private var applyingKey = false
    @State private var confirmLAN = false
    @State private var alertMessage: String?
    @State private var statusMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                // MARK: 内置网关状态
                Section {
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(gatewayState.text)
                            .foregroundStyle(gatewayState.color)
                    }
                    if !gateway.addr.isEmpty {
                        LabeledContent("监听地址", value: gateway.addr)
                    }
                    if !gateway.version.isEmpty {
                        LabeledContent("内核版本", value: gateway.version)
                    }
                    LabeledContent("数据目录", value: "Documents/WB2API")
                    Button(restarting ? "重启中…" : "重启网关") {
                        restart()
                    }
                    .disabled(restarting || gateway.starting)
                    if !gateway.lastError.isEmpty {
                        Text(gateway.lastError).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("内置网关")
                } footer: {
                    Text("网关内核 workbuddy2api 已编进 App，在本机回环 127.0.0.1:7863 运行。配置、账号与状态保存在 App 沙盒 Documents/WB2API。")
                }

                // MARK: 监听地址
                Section {
                    TextField("127.0.0.1:7863", text: $listen)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("允许局域网访问（0.0.0.0:7863）", isOn: Binding(
                        get: { isLANListen },
                        set: { on in toggleLAN(on) }
                    ))
                } header: {
                    Text("内置网关监听地址")
                } footer: {
                    Text("默认只监听本机回环 127.0.0.1:7863（只有手机自己能用）。改成 0.0.0.0:7863 后同一局域网里其它设备也能访问；网关鉴权只靠 api_key。改完保存会自动重启网关。")
                }

                // MARK: 管理员密钥
                Section {
                    HStack {
                        if showKey {
                            TextField("api_key（留空 = 不鉴权）", text: $key)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("api_key（留空 = 不鉴权）", text: $key)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        Button {
                            showKey.toggle()
                        } label: {
                            Image(systemName: showKey ? "eye.slash" : "eye")
                        }
                        .buttonStyle(.borderless)
                    }
                    Button("随机生成一个强密钥") {
                        key = ListenAddress.generateAPIKey()
                    }
                    Button(applyingKey ? "正在写入网关…" : "应用密钥到网关并保存") {
                        Task { @MainActor in await applyKey() }
                    }
                    .disabled(applyingKey || !gateway.running)
                    Button("从网关重新读取当前 api_key") {
                        Task { @MainActor in await readKeyFromGateway() }
                    }
                    .disabled(applyingKey || !gateway.running)
                    if let statusMessage {
                        Text(statusMessage).font(.caption).foregroundStyle(.green)
                    }
                } header: {
                    Text("管理员密钥（api_key）")
                } footer: {
                    Text("点「应用密钥到网关并保存」会直接写回网关的 config.json 并热生效（不重启网关），同时存进本机 Keychain、刷新面板。如果改了密钥不点这个按钮，点「完成」时也会一并写入网关。")
                }

                // MARK: 面板地址
                Section {
                    TextField("http://127.0.0.1:7863", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("面板地址")
                } footer: {
                    Text("默认 http://127.0.0.1:7863（内置网关），不带 /panel。只在内嵌网关以外的场景（例如连另一台设备的 workbuddy2api）才需要改。")
                }

                // MARK: 保活
                Section {
                    Toggle("后台音频保活", isOn: $settings.keepAliveEnabled)
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(keepAlive.running ? "运行中" : "未运行")
                            .foregroundStyle(keepAlive.running ? .green : .secondary)
                    }
                    if let err = keepAlive.lastError {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("保活")
                } footer: {
                    Text("循环播放静音音频并申请后台音频会话，让 App 切到后台后仍保持进程。已加来电/拔耳机等中断后的自动恢复与前台心跳，但系统低电量限制仍无法完全规避。")
                }

                // MARK: 关于
                Section {
                    LabeledContent("App 版本", value: appVersion)
                    Link(destination: URL(string: "https://github.com/yreidev/workbuddy2api-panel")!) {
                        Label("面板项目", systemImage: "link")
                    }
                } header: {
                    Text("关于")
                } footer: {
                    Text("内置网关基于 workbuddy2api-panel（AGPL-3.0），所有数据都来自你自己部署的网关，不经任何第三方。")
                }
            }
            .navigationTitle("设置")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { finish() }
                }
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
            .onAppear {
                server = settings.serverURL
                listen = settings.listenAddr
                key = settings.apiKey
                gateway.refreshStatus()
                // 若网关正在跑，把 key 同步成网关里真实的那把
                Task { @MainActor in await syncKeyIfDifferent() }
            }
            .alert("提示", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好", role: .cancel) { alertMessage = nil }
            } message: {
                Text(alertMessage ?? "")
            }
            // 打开局域网访问的安全确认
            .alert("开启局域网访问？", isPresented: $confirmLAN) {
                Button("取消", role: .cancel) {}
                Button("确认开启") {
                    listen = "0.0.0.0:7863"
                    Task { @MainActor in await ensureAPIKeyBeforeLAN() }
                }
            } message: {
                Text("开启后同一 Wi-Fi 下的任何设备都能访问这个网关。网关只靠 api_key 鉴权——请确认 api_key 已设置（留空=无鉴权，任何人均可调用），且只在可信网络里开启。")
            }
        }
    }

    // MARK: - 派生状态

    private var isLANListen: Bool {
        ListenAddress.isWildcard(listen)
    }

    private var gatewayState: (text: String, color: Color) {
        if gateway.starting { return ("启动中…", .secondary) }
        return gateway.running ? ("运行中", .green) : ("未运行", .orange)
    }

    // MARK: - 行为

    private func toggleLAN(_ on: Bool) {
        if on {
            if isLANListen { return }
            confirmLAN = true
        } else {
            listen = "127.0.0.1:7863"
        }
    }

    /// 开启局域网前确认网关有 api_key：为空时自动配一把强随机 key（避免局域网裸奔）。
    private func ensureAPIKeyBeforeLAN() async {
        if gateway.running, let client = GatewayConfigClient(baseURL: settings.baseURL) {
            do {
                let current = try await client.readAPIKey(currentKey: settings.apiKey)
                if current.isEmpty {
                    let generated = ListenAddress.generateAPIKey()
                    try await client.setAPIKey(currentKey: settings.apiKey, newKey: generated)
                    adopt(generated)
                    NotificationCenter.default.post(name: .wb2apiKeyDidChange, object: nil)
                    statusMessage = "已自动为网关生成 api_key（局域网访问必须鉴权）"
                }
            } catch {
                alertMessage = "检查网关鉴权失败：\(error.localizedDescription)"
            }
            return
        }
        // 网关未运行：直接检查/补写沙盒 config.json，别让局域网在无鉴权状态下暴露
        do {
            if let current = LocalGatewayConfig.readAPIKey(dataDir: gateway.dataDir), current.isEmpty {
                let generated = ListenAddress.generateAPIKey()
                try LocalGatewayConfig.setAPIKey(generated, dataDir: gateway.dataDir)
                adopt(generated)
                statusMessage = "已自动为网关生成 api_key（局域网访问必须鉴权）"
            }
        } catch {
            alertMessage = "检查网关鉴权失败：\(error.localizedDescription)"
        }
    }

    private func syncKeyIfDifferent() async {
        guard gateway.running, settings.isLoopback, let client = GatewayConfigClient(baseURL: settings.baseURL) else { return }
        guard let real = try? await client.readAPIKey(currentKey: settings.apiKey) else { return }
        if real != settings.apiKey { adopt(real) }
    }

    /// 把输入框里的 key 写到网关并保存到 App 设置。返回是否成功。
    /// baseURL 为空时用当前设置的面板地址；「完成」时传入改之前的地址，避免同时改了地址打到新地址。
    @discardableResult
    private func applyKey(baseURL: URL? = nil) async -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let client = GatewayConfigClient(baseURL: baseURL ?? settings.baseURL) else {
            alertMessage = GatewayConfigError.badURL.localizedDescription
            return false
        }
        applyingKey = true
        statusMessage = nil
        defer { applyingKey = false }
        do {
            // 当前鉴权用的 key 以 settings.apiKey（Keychain）为准，它刚同步过网关
            try await client.setAPIKey(currentKey: settings.apiKey, newKey: trimmed)
            adopt(trimmed)
            NotificationCenter.default.post(name: .wb2apiKeyDidChange, object: nil)
            statusMessage = trimmed.isEmpty ? "已关闭网关鉴权并保存" : "已写入网关并热生效（已保存到 Keychain）"
            return true
        } catch {
            alertMessage = "修改网关 api_key 失败：\(error.localizedDescription)"
            return false
        }
    }

    private func readKeyFromGateway() async {
        guard let client = GatewayConfigClient(baseURL: settings.baseURL) else { return }
        do {
            let real = try await client.readAPIKey(currentKey: settings.apiKey)
            adopt(real)
            statusMessage = "已从网关读取当前 api_key"
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    /// 同步网关里的真实 api_key 到 App 设置与输入框。
    private func adopt(_ value: String) {
        settings.apiKey = value
        key = value
    }

    /// 先停后启（都在后台线程），完成后同步网关的 api_key。
    private func restart() {
        guard !restarting, !gateway.starting else { return }
        restarting = true
        restartGateway(listen: normalizedListenOrDefault()) {
            restarting = false
            Task { @MainActor in await self.syncKeyIfDifferent() }
        }
    }

    /// 重启内置网关：先停后启，完成后回调。
    private func restartGateway(listen: String, completion: @escaping () -> Void = {}) {
        gateway.stop {
            gateway.start(listen: listen) { _ in
                completion()
            }
        }
    }

    /// 校验监听地址；不合法返回 nil 并弹提示。
    private func validatedListen() -> String? {
        switch ListenAddress.normalize(listen) {
        case .success(let v): return v
        case .failure(let e):
            alertMessage = e.localizedDescription
            return nil
        }
    }

    private func normalizedListenOrDefault() -> String {
        switch ListenAddress.normalize(settings.listenAddr) {
        case .success(let v): return v
        case .failure: return AppSettings.defaultListenAddr
        }
    }

    private func finish() {
        guard let validListen = validatedListen() else { return }
        let listenChanged = validListen != settings.listenAddr
        let keyTrimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyChanged = keyTrimmed != settings.apiKey
        let newServer = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let previousBase = settings.baseURL

        if keyChanged && gateway.running {
            // 用改之前的面板地址把密钥写进网关：同时改了地址时不能拿旧 key 打新地址。
            // 成功后再统一保存 serverURL / listenAddr，失败则整页不落盘。
            Task { @MainActor in
                let ok = await applyKey(baseURL: previousBase)
                guard ok else { return }
                settings.serverURL = newServer
                settings.listenAddr = validListen
                restartIfNeeded(listenChanged: listenChanged)
                dismiss()
            }
            return
        }

        if keyChanged {
            // 网关没在运行：直接写沙盒里的 config.json，下次启动生效
            do {
                try LocalGatewayConfig.setAPIKey(keyTrimmed, dataDir: gateway.dataDir)
            } catch {
                alertMessage = "写入网关配置失败：\(error.localizedDescription)"
                return
            }
        }

        settings.serverURL = newServer
        settings.listenAddr = validListen
        settings.apiKey = keyTrimmed
        restartIfNeeded(listenChanged: listenChanged)
        dismiss()
    }

    private func restartIfNeeded(listenChanged: Bool) {
        guard listenChanged else { return }
        restartGateway(listen: settings.listenAddr)
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
