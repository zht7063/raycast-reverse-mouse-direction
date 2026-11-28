# Handoff Document

> 本交接文档面向从零上下文接手开发的下一位 Agent 或开发者。请在开始编码前先阅读本文件与 [docs/DESIGN.md](DESIGN.md)。

## Task

基于 `main` 创建新的开发分支，按照 [README.md](../README.md) 与 [docs/DESIGN.md](DESIGN.md) 实现一个独立的 macOS Raycast 插件（**TypeScript 控制层 + Swift 后台守护进程**），提供单一功能：开启后将普通实体滚轮鼠标的滚动方向反转为 Windows 逻辑，同时保留 macOS 触控板原本的自然滚动体验。

## Context

- **项目目的**：用户在 macOS 上希望保持系统「自然滚动」开启（保障触控板正常使用），但在接入外接鼠标时，滚轮方向能够与 Windows 保持一致（向下滚滚轮 → 页面向下滚）。
- **用户诉求**：极简、独立、单功能，不需要菜单栏常驻图标，也不需要平滑滚动/加速等附加功能。
- **本机环境（已验证）**：
  - OS: macOS (`arm64-apple-macosx27.2.0`)
  - Node.js: `v26.13.0` / npm: `11.20.0`
  - Swift: Apple Swift `6.4.2` (`swiftc` 可直接编译)
  - 仓库目录：`/Users/iris/orca/projects/raycast-reverse-mouse-direction`

## Relevant files

- `README.md` — 项目定位、目标与非目标、规划目录结构、交互方式与已知限制。
- `docs/DESIGN.md` — 完整技术方案，包含架构图、Swift `CGEventTap` 实现细节、macOS TCC/休眠边界处理、`LaunchAgent` 生命周期设计、Raycast 命令流程以及 4 阶段开发里程碑。
- `docs/HANDOFF.md` — 本交接文档。

## Current state

- **已完成**：项目目标梳理、技术选型定稿、[README.md](../README.md) 与 [docs/DESIGN.md](DESIGN.md) 编写，并提交至 `main` 分支。
- **未开始**：尚未编写任何 Swift 或 TypeScript 源码，尚未初始化 `package.json`。用户明确要求在新的分支中开展开发。

## What was tried / Alternatives evaluated

- **纯 TypeScript / Node.js 实现** — 已否决：JS/TS 无内置 `CoreGraphics` 拦截能力；`defaults write` 修改全局自然滚动会同时反转触控板且不立即生效；使用 Node FFI 常驻后台会带来数十 MB 内存占用，且需要将「辅助功能」权限授予 `node` 进程本身，存在明显安全隐患。
- **TypeScript + Rust 守护进程** — 技术可行且体积极小，但已放弃：相比 Swift 需要额外维护 C FFI 绑定及 Cargo 工具链，调用 macOS 权限引导与系统 API 不如 Swift 直接。
- **妙控鼠标（Apple Magic Mouse）兼容** — 首版不做：妙控鼠标发送的是连续滚动事件（`isContinuous == 1`），与触控板特征一致，区分成本较高；用户确认仅需处理普通滚轮鼠标。

## Decisions

- **架构选型**：采用 **TypeScript (`@raycast/api`) + Swift (`CoreGraphics` / `ApplicationServices`)**。
- **设备过滤策略**：仅拦截并反转 `scrollWheelEventIsContinuous == 0` 的离散滚轮事件；连续滚动事件（触控板等）原样放行。
- **滚轮反转字段**：垂直滚动同时对 `scrollWheelEventDeltaAxis1`、`scrollWheelEventPointDeltaAxis1`、`scrollWheelEventFixedPtDeltaAxis1` 取反；横向滚动（`Axis2`，如 `Shift + 滚轮` 或横向滚轮）可通过可选 CLI 参数 `--reverse-horizontal` / Raycast Preference 控制。
- **Raycast 交互**：仅提供 1 个 `no-view` 命令（`Toggle Reverse Mouse Scroll`），通过 HUD 展示开/关状态；**不添加顶部菜单栏（Menu Bar）图标**。
- **进程生命周期**：通过用户级 macOS `LaunchAgent`（`launchctl bootstrap` / `bootout`）管理守护进程，保证单例运行、异常自动拉起以及重启电脑后保持上次状态。
- **分发定位**：本地自用 / 独立开源项目，不以提交官方 Raycast Store 为目标。

## Acceptance criteria

- [ ] 从 `main` 切出新分支完成开发，不直接在 `main` 上提交功能代码。
- [ ] Swift 守护进程独立可编译并运行，开启后普通鼠标滚轮方向与 Windows 一致，触控板滚动方向完全不受影响。
- [ ] 正确处理 `.tapDisabledByTimeout` 与 `.tapDisabledByUserInput`，系统休眠唤醒或短时卡顿后滚轮反转依然有效。
- [ ] 正确处理 `SIGTERM` / `SIGINT` 优雅退出，以及缺少「辅助功能（Accessibility）」权限时的检测与引导提示。
- [ ] 通过 `LaunchAgent` 管理启停：连续快速 Toggle 不会出现双进程（避免双重反转），关闭后彻底停止并移除 plist，开启后重启电脑仍生效。
- [ ] Raycast `Toggle Reverse Mouse Scroll`（`no-view`）命令可一键切换状态并展示清晰 HUD；无状态栏图标。
- [ ] 更新 `README.md` 中的构建、安装与使用说明，确保与实际命令一致。

## Constraints

- **不要添加菜单栏（Menu Bar）命令或图标**（用户明确表示不需要）。
- **不要改动触控板滚动行为**（禁止修改 macOS 全局 `com.apple.swipescrolldirection`）。
- **避免 TCC 权限频繁失效**：编译后的 Swift 二进制需安装到固定路径（如 `~/Library/Application Support/raycast-reverse-mouse-direction/mouse-scroll-reverser`），必要时提供签名说明。
- **不要过度设计**：保持代码极简，仅聚焦于鼠标滚轮反转这一单一功能。
