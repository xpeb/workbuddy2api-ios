// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 设置页：服务器地址、管理员密钥、后台音频保活开关与状态、关于。

import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var keepAlive: AudioKeepAlive
    @Environment(\.dismiss) private var dismiss

    @State private var server = ""
    @State private var key = ""
    @State private var showKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://127.0.0.1:7863", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("面板地址")
                } footer: {
                    Text("默认 http://127.0.0.1:7863（本机网关监听端口），不带 /panel；保存后自动重新加载面板。")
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
                } header: {
                    Text("管理员密钥")
                } footer: {
                    Text("只保存在本机 Keychain，不写日志、不同步。")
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
                    LabeledContent("版本", value: appVersion)
                    Link(destination: URL(string: "https://github.com/yreidev/workbuddy2api-panel")!) {
                        Label("面板项目", systemImage: "link")
                    }
                } header: {
                    Text("关于")
                } footer: {
                    Text("本 App 只是 workbuddy2api-panel 的原生外壳，所有数据来自你自己部署的面板。")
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
