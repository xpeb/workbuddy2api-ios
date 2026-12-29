// SPDX-FileCopyrightText: 2026 xpeb
// SPDX-License-Identifier: MIT
//
// 首次启动的引导页：填服务器地址与管理员密钥。

import SwiftUI

struct SetupView: View {
    @EnvironmentObject private var settings: AppSettings
    var onDone: () -> Void = {}

    @State private var server = ""
    @State private var key = ""
    @State private var showKey = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("http://192.168.1.10:7863", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                } header: {
                    Text("面板地址")
                } footer: {
                    Text("workbuddy2api-panel 的监听地址，不带 /panel。App 会自动打开 /panel/ 管理面板。")
                }

                Section {
                    HStack {
                        if showKey {
                            TextField("config.json 里的 api_key", text: $key)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField("config.json 里的 api_key", text: $key)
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
                    Text("面板鉴权用的 Bearer 密钥，只保存在本机 Keychain。可稍后在设置里修改。")
                }

                Section {
                    Button {
                        settings.serverURL = server.trimmingCharacters(in: .whitespacesAndNewlines)
                        settings.apiKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
                        onDone()
                    } label: {
                        Text("进入面板")
                            .frame(maxWidth: .infinity)
                    }
                    .disabled(server.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .navigationTitle("连接面板")
        }
    }
}
