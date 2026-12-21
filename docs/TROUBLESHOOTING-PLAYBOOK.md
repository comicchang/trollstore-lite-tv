# TrollStore Lite TV 常见疑难排查指南

本文记录在 Apple TV 4K（tvOS 17.x）上安装、调试与维护 TrollStore Lite TV 过程中的常见故障、排查顺序与已知平台边界。

## 1. 典型问题排查表

| 症状 | 优先排查项 | 处理方式 | 验收判据 |
| --- | --- | --- | --- |
| **主屏出现无图标幽灵应用，或改版应用与原版图标无法区分** | 检查 `uicache -l`、`installed.tsv` 及目标包 `Info.plist` 中的 `CFBundleIcons` / `Assets.car` | 卸载残留测试包；为自定义/Demo 应用准备有辨识度的图标（例如反色处理的 `Assets.car`） | 主屏图标清晰、无残留重复项 |
| **局域网安装过慢，或应用启动黑屏/闪退** | 先定位耗时阶段（Mach-O 扫描、文件拷贝、签名）或查看实机崩溃日志与 entitlements | 针对根因修复（例如使用 `machoscan` 与并行签名，或补齐 GPU/IOKit 相关 entitlements） | 安装耗时恢复正常，且在电视端实机确认可正常进入界面 |
| **YouTube TVL（含 TizenTube）进入播放页载入前，进度条下方按钮错位或数量跳变** | 检查托管脚本 `_r()` 对 `TransportControls` 的拦截逻辑（`/next` 返回前的数组边界与原地修改） | 对右侧按钮加 `idx >= 0` 就绪守卫、对互动按钮加非空守卫，全量改用 `.slice()` 避免原地修改并缓存 AST 解析，通过 `:8787` 热更新；也可临时在 TizenTube 设置中关闭「播放器 UI 修补」 | Node `vm` 回归测试（pre-`/next` + post-`/next` + AST 缓存）通过，重启 YouTube TVL 后实机画面正常 |
| **公开仓或提交历史误混入敏感信息** | 对全部分支与标签执行历史扫描 | 先清理工作树，再用 `git-filter-repo` 过滤历史与标签并清理无用对象，确认全历史 0 命中后再推送 | 全历史扫描 0 命中，本地测试与链接检查全部通过 |

## 2. 已知平台边界与已排除方向

| 方向 | 事实依据 | 建议方案 |
| --- | --- | --- |
| 把 tvOS 版 YouTube 当作 `WKWebView` 做 ObjC Hook | 实测内核为 Google Cobalt + Starboard + V8 | 使用基于脚本注入的 `tvos-cobalt-userscript` 方案 |
| 使用 `Lakr233/vphone-cli` 虚拟机复现 tvOS 17.0 | 当前最新版本预设仅支持约 tvOS 26.6–27.x | 直接在目标 tvOS 17.x 实机上使用隔离测试目录验证 |
| 在 tvOS 17.0 上寻找可卸载系统应用来寄生 Persistence Helper | tvOS 17.0 内置系统应用位于只读 `/rootfs/Applications/` | 本项目为越狱 trustcache 方案，不依赖 Persistence Helper |
| 在无法物理接触电视时执行重启类操作 | Apple TV 4K 无 USB 恢复口，重启后会退出越狱态并断开 SSH | 仅在本人位于电视前、具备重新越狱条件时再做重启测试 |

## 3. 安全排查习惯

- 每次设备端验证前，先记录 `tsltv verify` 与 `installed.tsv` 状态，并在独立临时目录（如 `/var/tmp/tsltv-verify`）使用隔离的测试 Bundle ID。
- 验证结束后清理 `/var/tmp` 临时文件，确认生产应用与主屏状态未被改动。
- 涉及应用启动与渲染的问题，不要只看命令退出码，应以电视端实际画面为准。
