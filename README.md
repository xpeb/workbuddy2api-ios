# WorkBuddy2API iOS

[workbuddy2api-panel](https://github.com/yreidev/workbuddy2api-panel) 的原生 iOS 外壳（SwiftUI + WKWebView）。

- **面板**：内嵌 `/panel/` Web 管理面板，自动把管理员 `api_key` 注入面板的 `localStorage`
- **开箱即用**：内置默认面板地址 `http://127.0.0.1:7863`，首次打开直接进入面板；地址与管理员密钥可在设置页修改（密钥存 Keychain）
- **后台音频保活**：循环播放静音 WAV + `AVAudioSession(.playback)` + `UIBackgroundModes=audio`，切后台后保持进程
- **构建**：GitHub Actions（`xcode-27` runner）编译**未签名 IPA**，无需签名证书

## 安装

从 Actions 产物下载 `WorkBuddy2API-unsigned-ipa`，用 [AltStore](https://altstore.io/) / SideStore / 全能签 等重签后安装（需要自备签名，本仓库不提供签名）。

## 本地构建（可选）

```bash
brew install xcodegen
xcodegen generate
open WorkBuddy2API.xcodeproj
```

## 说明

- 部署目标 iOS 17.0，Xcode 27 / iOS 27 SDK 编译
- 后台音频保活属于常见的后台保活手法，App Store 审核可能认为滥用后台模式；仅建议自签/侧载使用
