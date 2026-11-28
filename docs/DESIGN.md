# 技术设计文档（Design Doc）

本文档用于明确 `raycast-reverse-mouse-direction` 的技术边界、架构方案、macOS 底层实现细节与开发里程碑，便于后续分支直接按步骤落地。

---

## 1. 目标与非目标

### 目标（In Scope）

1. **普通鼠标滚轮反转**：在 macOS 系统保持「自然滚动（Natural Scrolling）」开启的前提下，让普通实体滚轮鼠标的滚动逻辑与 Windows 一致，同时**完全不影响** MacBook 触控板或外接妙控板。
2. **极简 Raycast 控制**：仅提供一个 `no-view` 命令（Toggle），无菜单栏图标、无复杂配置界面。
3. **状态持久化与单例保证**：通过 macOS `LaunchAgent` 管理生命周期，确保重启电脑后保持上次开关状态，且不会出现多个守护进程同时运行导致“双重反转”。
4. **友好的权限引导**：首次启动或未获「辅助功能（Accessibility）」权限时，能明确检测并提示用户授权。

### 非目标（Out of Scope）

- 不支持 Apple Magic Mouse（妙控鼠标）的区分与反转（其事件特征为连续触摸滚动，与触控板相同，若后续有需求可作为独立迭代通过 IOKit/HID 设备识别扩展）。
- 不提供平滑滚动、滚轮步长倍增、按应用单独配置等进阶鼠标增强功能。
- 不以提交官方 Raycast Store 为目标。

---

## 2. 整体架构

```mermaid
flowchart LR
    User["用户触发 Raycast 命令"] --> TS["Raycast Extension (TypeScript)<br/>src/toggle.ts"]
    TS -->|"bootstrap / bootout / print"| LA["macOS LaunchAgent<br/>~/Library/LaunchAgents/*.plist"]
    LA -->|"启动 / 保活 / 停止"| Swift["Swift 守护进程<br/>mouse-scroll-reverser"]
    Swift -->|"CGEventTap (scrollWheel)"| CG["macOS CoreGraphics"]
    CG -->|"isContinuous == 0"| Rev["取反滚动增量 (Windows 方向)"]
    CG -->|"isContinuous != 0"| Pass["触控板事件原样放行"]
```

### 为什么不采用纯 TypeScript 实现？

- Node.js / Raycast 运行时无法直接调用 macOS `CoreGraphics` 的 `CGEventTap` 接口。
- 仅修改系统默认配置（`defaults write -g com.apple.swipescrolldirection`）会同时影响触控板，且不立即生效。
- 使用 Node FFI 常驻进程会在后台常驻完整 Node 运行时（数十 MB 内存），且需要将「辅助功能」权限授予 `node` 可执行文件本身，带来额外安全风险。

因此采用 **TS（控制层）+ Swift（原生守护进程）** 是最轻量、安全且贴合 macOS 的方案。

---

## 3. Swift 守护进程设计

### 3.1 权限检查

启动时先通过 `ApplicationServices` 检查辅助功能权限：

```swift
let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
let trusted = AXIsProcessTrustedWithOptions(options)
```

- 建议提供两种模式：
  - 默认运行模式：若无权限，退出并返回约定退出码（例如 `EX_NOPERM` / `77`），由 Raycast 层捕获并展示清晰的 Toast/HUD 提示，或由 `--prompt-permission` 参数主动触发系统弹窗。
  - 注意：`LaunchAgent` 配置了 `KeepAlive` 时，如果因无权限立即退出会导致 launchd 反复拉起；因此应仅在 Raycast 确认有权限后再加载 `LaunchAgent`，或使用 `SuccessfulExit` / 退避策略避免循环重启。

### 3.2 事件拦截（`CGEventTap`）

- **Tap 位置**：优先使用 `CGEventTapLocation.cgSessionEventTap`（用户会话级，需辅助功能权限）。
- **挂载位置**：`CGEventTapPlacement.headInsertEventTap`
- **选项**：`CGEventTapOptions.defaultTap`（需要修改事件，不能用 `listenOnly`）
- **事件掩码**：`1 << CGEventType.scrollWheel.rawValue`

### 3.3 区分鼠标与触控板 & 反转逻辑

在事件回调中：

1. **判断设备类型**：
   ```swift
   let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous)
   if isContinuous != 0 {
       return Unmanaged.passUnretained(event) // 触控板 / 连续滚动设备，原样放行
   }
   ```
2. **垂直滚动取反（核心）**：
   对以下三个垂直滚动字段同时取反，兼容不同应用（原生 Cocoa、Electron、浏览器、终端等）读取滚动增量的方式：
   - `.scrollWheelEventDeltaAxis1`（行级整型增量）
   - `.scrollWheelEventPointDeltaAxis1`（像素级整型增量）
   - `.scrollWheelEventFixedPtDeltaAxis1`（定点数/浮点增量，使用 `getDoubleValueField` / `setDoubleValueField`）
3. **横向滚动（可选）**：
   - 在 macOS 开启「自然滚动」时，按住 `Shift + 滚轮` 或使用鼠标横向滚轮也会被系统反转（对应 `Axis2`）。
   - 建议 Swift 进程支持可选参数 `--reverse-horizontal`（或在 Raycast `package.json` 的 Preferences 中暴露为可选项），默认可按需开启或关闭，对 `Axis2` 的三个对应字段执行同样取反。

### 3.4 必须处理的 macOS 边界情况

1. **系统休眠 / 卡顿导致 Tap 自动失效（最常见坑）**：
   macOS 在回调超时或用户输入异常时会发送 `.tapDisabledByTimeout` 或 `.tapDisabledByUserInput` 事件并自动禁用 tap。**必须在回调中显式重新启用**：
   ```swift
   if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
       if let tap = eventTap {
           CGEvent.tapEnable(tap: tap, enable: true)
       }
       return Unmanaged.passUnretained(event)
   }
   ```
2. **优雅退出**：监听 `SIGTERM` 和 `SIGINT`，清理 RunLoop / Tap 后正常退出（返回码 `0`）。
3. **固定安装路径与权限稳定性（TCC 机制）**：
   - macOS 的「辅助功能」权限绑定在可执行文件的路径与代码签名上。
   - 如果每次修改代码都直接重新编译且未签名，TCC 可能判定二进制已变更导致原有授权失效。
   - 建议将编译好的可执行文件（或极简 `.app` bundle）安装到固定路径，例如：
     `~/Library/Application Support/raycast-reverse-mouse-direction/mouse-scroll-reverser`
   - 若频繁更新开发，可使用固定的自签名证书（Keychain 本地代码签名证书）签名，减少重复勾选辅助功能权限的麻烦。

---

## 4. 进程管理设计（LaunchAgent）

使用用户级 `LaunchAgent` 统一管理守护进程生命周期：

- **Label**：`com.local.raycast-reverse-mouse-direction`（可按个人域名调整）
- **Plist 路径**：`~/Library/LaunchAgents/com.local.raycast-reverse-mouse-direction.plist`
- **关键配置项**：
  - `ProgramArguments`：指向固定路径的 Swift 二进制（及可选参数）
  - `RunAtLoad`: `true`（加载时与开机登录后自动启动）
  - `KeepAlive`: `{"SuccessfulExit": false}`（异常崩溃时自动重启，正常停止或明确无权限退出时不无限拉起）
  - `StandardErrorPath` / `StandardOutPath`：指向临时日志文件，方便排查问题

### 常用控制命令（由 TS 层封装调用）

- **检查是否运行**：`launchctl print gui/$(id -u)/<label>`（退出码为 0 且存在运行中 PID 即为已开启）
- **开启服务**：写入 plist → `launchctl bootstrap gui/$(id -u) <plist-path>`
- **关闭服务**：`launchctl bootout gui/$(id -u)/<label>` → 删除 plist（保证重启后不再自动启动）

---

## 5. Raycast 插件层设计

### 5.1 命令清单（`package.json`）

- 仅 1 个命令：`toggle`
  - `title`: `Toggle Reverse Mouse Scroll`
  - `mode`: `no-view`
- 可选扩展偏好设置（`preferences`）：
  - `reverseHorizontal`（`checkbox`，可选）：是否同时反转横向滚轮 / `Shift + 滚轮` 方向。

### 5.2 `toggle` 命令执行流程

1. 检查本地 Swift 二进制是否存在；若未编译/未安装，提示先执行构建脚本。
2. 查询 `LaunchAgent` 当前运行状态：
   - **若已运行**：执行 `bootout` 并移除 plist → `showHUD("Mouse Scroll Reversal: OFF")`。
   - **若未运行**：
     1. 调用二进制权限检测子命令（例如 `--check-permission`）。
     2. 若未授权：触发系统权限弹窗，提示用户前往「系统设置 → 隐私与安全性 → 辅助功能」勾选并重试。
     3. 若已授权：写入 plist 并 `bootstrap` → 校验进程存活 → `showHUD("Mouse Scroll Reversal: ON")`。

---

## 6. 建议开发里程碑

1. **阶段一：独立 Swift 守护进程**
   - 实现 `MouseScrollReverser.swift`（`CGEventTap`、`isContinuous == 0` 过滤、垂直/横向取反、超时自动恢复、`--check-permission`、`SIGTERM` 处理）。
   - 在终端直接运行测试：验证普通鼠标滚轮反转、触控板不受影响、合盖休眠唤醒后依然生效。
2. **阶段二：安装路径与 LaunchAgent 验证**
   - 编写构建与安装脚本（将二进制安装至固定路径并可选 ad-hoc/本地证书签名）。
   - 手动测试 `launchctl bootstrap` / `bootout` 及重启后自启行为。
3. **阶段三：Raycast TypeScript 插件封装**
   - 初始化 Raycast 扩展项目（`package.json`、`tsconfig.json`、`src/toggle.ts`、`src/lib/daemon.ts`）。
   - 串联一键开关、HUD 反馈与无权限引导流程，通过 `npm run dev` 在 Raycast 中实测。
4. **阶段四：边界测试与清理**
   - 验证连续快速触发 Toggle 不会产生双进程。
   - 验证外接鼠标热插拔、Shift+滚轮、不同应用（Chrome / VS Code / Terminal / Finder）下的滚动手感一致。
