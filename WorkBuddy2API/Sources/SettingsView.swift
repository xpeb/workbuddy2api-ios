// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 设置页：内置网关状态、面板地址、管理员密钥、后台音频保活、关于。

import SwiftUI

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

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(gatewayStateText)
                            .foregroundStyle(gatewayStateColor)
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
                    .disabled(restarting)
                    if !gateway.lastError.isEmpty {
                        Text(gateway.lastError).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("内置网关")
                } footer: {
                    Text("网关内核 workbuddy2api 已编进 App，在本机回环 127.0.0.1:7863 运行。配置、账号与状态保存在 App 沙盒 Documents/WB2API。")
                }

                Section {
                    TextField("127.0.0.1:7863", text: $listen)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Toggle("允许局域网访问（0.0.0.0:7863）", isOn: Binding(
                        get: { listen.hasPrefix("0.0.0.0") },
                        set: { on in listen = on ? "0.0.0.0:7863" : "127.0.0.1:7863" }
                    ))
                } header: {
                    Text("内置网关监听地址")
                } footer: {
                    Text("默认只监听本机回环 127.0.0.1:7863（只有手机自己能用）。改成 0.0.0.0:7863 后，同一局域网里其它设备也能访问；注意网关鉴权全靠 api_key。改完点「重启网关」生效。")
                }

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

                Section {
                    HStack {
                        if showKey {
                            TextField("api_key", text: $key)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("api_key", text: $key)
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
                    Button("用网关的 api_key 覆盖") {
                        gateway.refreshStatus()
                        if !gateway.apiKey.isEmpty {
                            key = gateway.apiKey
                            settings.apiKey = gateway.apiKey
                        }
                    }
                } header: {
                    Text("管理员密钥")
                } footer: {
                    Text("面板前端用这个 key 调 /panel/api。内置网关启动时从 config.json 读 api_key，面板必须与它一致；不一致时面板会弹「需要访问密钥」。密钥存本机 Keychain。")
                }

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
                    Text("循环播放静音音频并申请后台音频会话，让 App 切到后台后仍保持进程。关闭后切后台会被系统挂起。")
                }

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
                    Button("完成") { save() }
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
            }
        }
    }

    private var gatewayStateText: String {
        if gateway.starting { return "启动中…" }
        return gateway.running ? "运行中" : "未运行"
    }

    private var gatewayStateColor: Color {
        if gateway.starting { return .secondary }
        return gateway.running ? .green : .orange
    }

    /// 先停后启（都在后台线程），完成后刷新状态并同步网关的 api_key。
    private func restart() {
        restarting = true
        gateway.stop {
            gateway.start(listen: settings.listenAddr) { _ in
                restarting = false
                if !gateway.apiKey.isEmpty {
                    key = gateway.apiKey
                    settings.apiKey = gateway.apiKey
                }
            }
        }
    }

    private func save() {
        let newListen = listen.trimmingCharacters(in: .whitespacesAndNewlines)
        let listenChanged = !newListen.isEmpty && newListen != settings.listenAddr
        settings.serverURL = server.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.listenAddr = newListen.isEmpty ? AppSettings.defaultListenAddr : newListen
        settings.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
        // 监听地址变了要重启网关才生效；用单例而不是 self（sheet 关闭后本视图可能已销毁）
        if listenChanged {
            let gw = GatewayController.shared
            let addr = settings.listenAddr
            gw.stop {
                gw.start(listen: addr) { _ in }
            }
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
