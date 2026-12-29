# WorkBuddy2API iOS — 全量 review 报告

范围：`WorkBuddy2API/Sources/*.swift`、`project.yml`、`.github/workflows/ios.yml`、`gateway/cmd/server/ios_export.go`、`Assets.xcassets/AppIcon`。
结论按「已修复 / 建议（未改）/ 已知限制」分类。

## 一、已修复

| # | 级别 | 问题 | 修复 |
|---|---|---|---|
| 1 | 高 | `GatewayController.start()/stop()` 在主线程同步调用 C 接口；Go 侧 `WbStart` 会加载账号/状态、`WbStop` 最多等 8 秒优雅停机 → 首屏卡顿、点「重启网关」卡死界面 | 全部丢到后台队列（`Task.detached` / `DispatchQueue.global`），回调 `MainActor.run` 再更新 `@Published`；新增 `starting` 状态显示「启动中」 |
| 2 | 高 | `api_key` 注入时机：原来只在 `didFinish` 后 `evaluateJavaScript`，面板 JS 首个 `/panel/api/*` 请求可能先发出 → 401 → 弹出 KeyGate | 用 `WKUserScript(atDocumentStart)` 在文档开始前写入 `localStorage['wb2api.key']`；`didFinish` 再补一次 |
| 3 | 高 | `api_key` 两条真源（Keychain 里的 `settings.apiKey` vs 网关 `config.json`）不一致时面板全 401，且用户不知道该信哪个 | 面板地址指向本机回环时，`adoptGatewayKey()` 一律以网关的 `api_key` 为准（覆盖设置）；连外部网关时不动用户的 key |
| 4 | 中 | `project.yml` 同时用 `GENERATE_INFOPLIST_FILE: YES` + `INFOPLIST_KEY_*` 和 `info.properties`，`UIBackgroundModes` 一处是字符串一处是数组，极易踩坑 | 删掉 `GENERATE_INFOPLIST_FILE` 与所有 `INFOPLIST_KEY_*`，只保留 `info.properties`（数组/布尔值规范），并显式写版本号变量 |
| 5 | 中 | Go 侧 `iosStop()` 的竞态：停机等待期间 `iosCancel` 仍非 nil，并发 `WbStart` 会先报「已在运行」再被清空状态 | 加 `iosStopping` 标志：停机中拒绝启动并返回明确提示；状态 JSON 增加 `stopping` 字段 |
| 6 | 中 | 沙盒绝对路径与监听地址只在内存里生效，`config.json` 里还是 `./auths`、`:7863` —— 面板「配置」页显示的与实际不符 | `persistSandboxConfig()` 把 `auth_dir` / `state_file` / `listen` 回写 `config.json`（只改这几个键） |
| 7 | 中 | 监听地址写死 `127.0.0.1:7863`，手机外用不了，App 里没入口改 | 新增设置项 `listenAddr`（默认 `127.0.0.1:7863`）+ 设置页开关「允许局域网访问（0.0.0.0:7863）」；改完自动重启网关 |
| 8 | 中 | 设置页「重启网关」在主线程同步执行，UI 冻结 | 改异步 `stop → start` 回调链，按钮显示「重启中…」并禁用 |
| 9 | 低 | 设置页「从网关读取当前 api_key」只改局部 `@State`，没有写入设置 → 容易误以为点了就生效 | 改为「用网关的 api_key 覆盖」，同时写 `key` 与 `settings.apiKey` |
| 10 | 低 | `WKUIDelegate` 设了但没实现任何方法；加载失败没日志 | 实现 `didFailProvisionalNavigation` 打日志（不弹窗，面板自己有错误态） |
| 11 | 低 | 图标字母不居中：锯齿笔画（4 条线段）bbox 中心 (511.5, 504.5)，垂直偏上 7.5px，且中间峰偏矮不像标准 W | 重新生成 1024×1024 图标：2×2 超采样抗锯齿 + 与画布中心对齐（bbox 中心 511.5,511.5）、标准 W 字形（中峰 0.50 高） |

## 二、建议（未改，留作后续）

1. **登录态与迁移**：面板的登录态存在 `WKWebsiteDataStore.default()` 里，App 重装会丢 cookie；无影响（面板鉴权是 Bearer，不是 cookie）。
2. **静音音频被系统打断**：低电量模式 / 控制中心「暂停音频」/ 锁屏歌词等仍可能暂停后台音频，保活不是 100%。可在 `onReceive(didBecomeActiveNotification)` 里补 `resumeIfNeeded()`（已做）。
3. **后台保活合规**：App Store 审核可能认定滥用 `audio` 背景模式；仅侧载使用。
4. **iPad 适配**：`TARGETED_DEVICE_FAMILY 1,2`，面板是响应式网页，iPad 上可用但未专门调过。
5. **`WbStart` 参数 `apiKey`**：目前 Swift 恒传空串（用 `config.json` 的 key）。后续要做「在 App 内改 key」需写回 `config.json`（面板「配置」页已能改 `api_key`，走 `saveConfig` 热生效）。
6. **`WbStatus` 每次返回 JSON 字符串**，频率很低可忽略；若将来做实时状态可改成 C 结构体。
7. **`selfupdate.Launch`** 在 iOS 上会走 `unsupportedReason` 分支（`GOOS=ios` 不在 linux/darwin 名单里），面板「一键更新」会显示不支持 —— 符合预期（沙盒里无法 exec 新二进制）。
8. **`gateway/` 是上游源码快照**（`1.16.2-beta.17`），上游更新后需要重新同步；`ios_export.go` 是我们唯一的新增文件。
9. **`iosLogFile` 打开后 `os.Stderr = f`**：只重定向 Go 侧日志，Swift 的 `NSLog` 仍走系统日志，互不影响。
10. **`.gitignore` 里的 `gateway/internal/panel/dist/assets/`**：面板前端构建产物不入库（CI 每次现编），避免仓库里塞进几百 KB 的 JS。

## 三、已知限制

- 未签名 IPA 需重签（AltStore / SideStore / 全能签）。
- 网关只监听 127.0.0.1 时，只有手机本机（含同机其他 App）能访问；局域网访问要在设置页打开开关。
- 本机（Linux iSH，2GB 内存）无法编译 Go / Swift，所有构建都在 GitHub `xcode-27` runner 上完成。
