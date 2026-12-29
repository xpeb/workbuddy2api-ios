# WorkBuddy2API iOS

[workbuddy2api-panel](https://github.com/yreidev/workbuddy2api-panel) 的 iOS App：**网关内核直接编进 App**，启动即在手机本机 `127.0.0.1:7863` 运行，不需要额外的服务器或电脑。

## 它做什么

| 组成 | 说明 |
|---|---|
| **内置网关** | Go 写的 workbuddy2api 网关，编译成 iOS 静态库（`-buildmode=c-archive`）链接进 App，`WbStart` 启动、`WbStop` 停止、`WbStatus` 查状态 |
| **面板** | WKWebView 打开 `/panel/`（网关自带的前端，`go:embed` 在里面），自动注入 `api_key` |
| **后台音频保活** | 循环播放静音 WAV + `AVAudioSession(.playback)` + `UIBackgroundModes=audio`，切后台后保持进程 |
| **数据** | 全部在 App 沙盒 `Documents/WB2API/`：`config.json`、`auths/`（账号凭证）、`data/`（状态与用量） |

## 使用

1. 安装后打开 App，内置网关自动启动并显示面板（首次启动自动生成 `config.json` 与随机 `api_key`，并已自动填入）。
2. 在面板里「添加账号」完成登录，账号凭证落在 `Documents/WB2API/auths/`。
3. 把 `http://127.0.0.1:7863` 和面板里的 API Key 填到你要用的客户端（同一台手机的 App 可直接访问本机回环；其他设备需要把监听地址改成 `0.0.0.0:7863`，可在 `config.json` 里改）。
4. 设置页（齿轮）可看网关状态、重启网关、改端口/面板地址、开关后台保活。

## 构建

GitHub Actions（`xcode-27` runner）**全程云端编译**，产出未签名 IPA：

1. `npm ci && vite build` 构建面板前端（供网关 `go:embed`）
2. `GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go build -tags carchive -buildmode=c-archive` → `libwb2api.a`
3. `xcodegen generate` → `xcodebuild -destination 'generic/platform=iOS'`，产物打包为 `WorkBuddy2API-unsigned.ipa`

本地开发需要 macOS + Xcode 27 + Go 1.26 + Node 24 + XcodeGen。

## 说明

- 部署目标 iOS 17.0；`xcode-27` runner（Xcode 27.3 / iphoneos27.3 SDK）
- 未签名 IPA 需用 AltStore / SideStore / 全能签 等重签后安装
- 网关内核来自 [yreidev/workbuddy2api-panel](https://github.com/yreidev/workbuddy2api-panel)（AGPL-3.0），源码快照在 `gateway/`
- 后台音频保活属于常见保活手法，App Store 审核可能认为滥用后台模式；仅建议自签/侧载使用
