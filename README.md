# WorkBuddy2API iOS

[workbuddy2api-panel](https://github.com/yreidev/workbuddy2api-panel) 的 iOS App：**网关内核直接编进 App**，启动即在手机本机 `127.0.0.1:7863` 运行，不需要额外服务器或电脑。

## 功能

- **内置网关**：Go 网关编成 iOS 静态库（`-buildmode=c-archive`），`WbStart` / `WbStop` / `WbStatus` 控制
- **面板**：WKWebView 打开 `/panel/`，自动注入 `api_key`
- **后台音频保活**：静音 WAV + `AVAudioSession(.playback)` + `UIBackgroundModes=audio`
- **数据**：全部在 App 沙盒 `Documents/WB2API/`：`config.json`、`auths/`、`data/`

## 使用

1. 打开 App，内置网关自动启动并显示面板（首次启动自动生成 `config.json` 与随机 `api_key`）。
2. 在面板「添加账号」完成登录，凭证落在 `Documents/WB2API/auths/`。
3. 把 `http://127.0.0.1:7863` 和 API Key 填到客户端；其他设备访问需在设置页开启「允许局域网访问（0.0.0.0:7863）」。
4. 设置页（齿轮）可看网关状态、重启网关、改监听地址、改管理员密钥、开关后台保活。

## 维护

- **改管理员密钥**：设置页「管理员密钥」→「应用密钥到网关并保存」，直接写回 `config.json` 并热生效（不重启网关）；网关未运行时保存会直接写沙盒里的 `config.json`。面板里直接改 key 也会在 App 回到前台时自动对齐。
- **局域网访问**：开启时会弹安全提醒（`:7863`、`[::]:7863` 等通配写法同样触发）；网关没开鉴权时自动补一把强随机 `api_key`。
- **监听地址**：支持 `127.0.0.1:7863`、`0.0.0.0:7863`、`[::]:7863`，端口 1–65535，非法输入不保存。以 App 设置页为准（启动时传给网关），面板配置页里改的 `listen` 会在下次启动被覆盖。
- **保活恢复**：来电结束、耳机路由变化后自动恢复播放；前台 20 秒心跳会在启动失败后继续重试。
- **版本**：App 版本号由 CI 用内核 `appVersion` 注入（`MARKETING_VERSION`），与内置网关版本一致。

## 同步上游

网关快照在 `gateway/`（来源与 commit 见 `gateway/UPSTREAM.txt`）：

- 在仓库 Actions 手动运行 **sync-gateway** 工作流（可填上游分支/tag，默认 `main`）：同步后先做一次 `go build -tags carchive` 编译校验（含 `ios_export.go`），通过才提交推送，并显式触发 **iOS Build** 出新 IPA，或
- 本地：`bash scripts/sync-gateway.sh main`（或 tag / commit SHA），脚本会保留 `gateway/cmd/server/ios_export.go`。

## 构建

GitHub Actions（`xcode-27` runner）全程云端编译，产出未签名 IPA：

1. `npm ci && tsc -b && vite build` 构建面板前端（供网关 `go:embed`）
2. `GOOS=ios GOARCH=arm64 CGO_ENABLED=1 go build -tags carchive -buildmode=c-archive` → `libwb2api.a`
3. `xcodegen generate` → `xcodebuild -destination 'generic/platform=iOS'`（注入内核版本号），打包为 `WorkBuddy2API-unsigned.ipa`

本地开发需要 macOS + Xcode 27 + Go 1.26 + Node 24 + XcodeGen。

## 说明

- 部署目标 iOS 17.0；`xcode-27` runner（Xcode 27.3 / iphoneos27.3 SDK）
- 未签名 IPA 需用 AltStore / SideStore / 全能签 等重签后安装
- 网关内核来自 [yreidev/workbuddy2api-panel](https://github.com/yreidev/workbuddy2api-panel)（AGPL-3.0），精简快照在 `gateway/`
- 后台音频保活可能被 App Store 审核认为滥用后台模式；仅建议自签/侧载使用
