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
    @State private var key = ""
    @State private var showKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Text("状态")
                        Spacer()
                        Text(gateway.running ? "运行中" : "未运行")
                            .foregroundStyle(gateway.running ? .green : .orange)
                    }
                    if !gateway.addr.isEmpty {
                        LabeledContent("监听地址", value: gateway.addr)
                    }
                    if !gateway.version.isEmpty {
                        LabeledContent("内核版本", value: gateway.version)
                    }
                    LabeledContent("数据目录", value: "Documents/WB2API")
                    Button("重启网关") {
                        gateway.stop()
                        _ = gateway.start()
                    }
                    if !gateway.lastError.isEmpty {
                        Text(gateway.lastError).font(.caption).foregroundStyle(.red)
                    }
                } header: {
                    Text("内置网关")
                } footer: {
                    Text("网关内核 workbuddy2api 已编进 App，在本机回环 127.0.0.1:7863 运行。配置、账号与状态保存在 App 沙盒 Documents/WB2API。")
                }

                Section {
                    TextField("http://127.0.0.1:7863", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("面板地址")
                } footer: {
                    Text("默认 http://127.0.0.1:7863（内置网关），不带 /panel；也可改成局域网里另一台设备的面板。保存后自动重新加载。")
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
                    Button("从网关读取当前 api_key") {
                        gateway.refreshStatus()
                        if !gateway.apiKey.isEmpty {
                            key = gateway.apiKey
                        }
                    }
                } header: {
                    Text("管理员密钥")
                } footer: {
                    Text("只保存在本机 Keychain，不写日志、不同步。内置网关首次启动会生成 config.json 与随机 api_key，可点上方按钮自动填入。")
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
                key = settings.apiKey
                gateway.refreshStatus()
            }
        }
    }

    private func save() {
        settings.serverURL = server.trimmingCharacters(in: .whitespacesAndNewlines)
        settings.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        dismiss()
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(v) (\(b))"
    }
}
