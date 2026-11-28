# Raycast Reverse Mouse Direction

一个极简、独立的 macOS Raycast 插件，仅包含一个核心功能：**开启后，将普通鼠标的滚轮方向反转为 Windows 逻辑，同时保留 macOS 触控板原本的“自然滚动”体验。**

## 项目目标

- **单一职责**：只做“反转普通鼠标滚轮方向”一件事，不做平滑滚动、鼠标加速、快捷键映射等额外功能。
- **零侵入体验**：不需要顶部菜单栏（Menu Bar）常驻图标，全部通过 Raycast 命令一键开关。
- **行为贴合直觉**：
  - 前提：macOS 系统设置中保持「自然滚动」开启（保障触控板正常体验）。
  - 开启后：普通实体滚轮鼠标的滚动方向与 Windows 一致（向下滚滚轮 → 页面向下滚）。
  - 持久化：开启后重启电脑仍保持开启，关闭后彻底退出后台进程，不留残余。

## 技术方案

采用 **TypeScript（Raycast 控制层）+ Swift（原生后台守护进程）** 架构：

- **Raycast 插件层（TypeScript / `@raycast/api`）**：提供唯一的 `no-view` 命令，用于一键切换开关状态、弹出 HUD 提示，以及在缺少系统权限时引导授权。
- **原生核心层（Swift / `CoreGraphics`）**：编译为极轻量的本地守护进程，通过 `CGEventTap` 拦截全局滚轮事件，仅对离散滚轮（`scrollWheelEventIsContinuous == 0`）取反，触控板事件原样放行；内置 `.tapDisabledByTimeout` / `.tapDisabledByUserInput` 自动恢复与 `SIGTERM`/`SIGINT` 优雅退出。
- **进程管理（macOS `LaunchAgent`）**：统一负责单例运行、状态查询、异常拉起与开机自启；Raycast 侧通过文件锁防止连续快速 Toggle 产生竞态。

详细技术设计与边界情况说明请见 [docs/DESIGN.md](docs/DESIGN.md)。

## 环境要求

- **操作系统**：macOS（Apple Silicon / Intel）
- **Raycast**：用于运行和导入本地插件
- **Node.js**：用于构建和开发 Raycast TypeScript 插件
- **Swift 工具链**：安装 Xcode Command Line Tools（`xcode-select --install`）即可使用 `swiftc`
- **系统权限**：需在「系统设置 → 隐私与安全性 → 辅助功能（Accessibility）」中为守护进程授权

## 目录结构

```text
raycast-reverse-mouse-direction/
├── README.md
├── docs/
│   ├── DESIGN.md                     # 架构设计、macOS 事件机制与开发清单
│   └── HANDOFF.md                    # 开发交接文档
├── swift/
│   └── MouseScrollReverser.swift     # 原生 Swift 守护进程源码
├── scripts/
│   └── build-daemon.sh               # 编译、签名并安装守护进程到固定路径
├── src/
│   ├── toggle.ts                     # Raycast 主命令：一键开/关
│   └── lib/
│       └── daemon.ts                 # LaunchAgent 启停、状态与权限管理
├── assets/
│   └── icon.png                      # 插件图标
├── package.json                      # Raycast 插件配置与构建脚本
└── tsconfig.json                     # TypeScript 配置
```

## 构建与安装

1. 安装依赖：

   ```bash
   npm install
   ```

2. 构建守护进程并打包插件（会将 Swift 守护进程打包为无界面 `.app` bundle 安装到 `~/Library/Application Support/raycast-reverse-mouse-direction/MouseScrollReverser.app`）：

   ```bash
   npm run build
   ```

3. 导入到 Raycast：
   - 方式一（开发模式，推荐本地调试）：运行 `npm run dev`，Raycast 会自动加载本插件。
   - 方式二（手动导入）：在 Raycast 中搜索并运行 `Import Extension`，选择本仓库根目录。

> **提示（本地代码签名，可选）**：默认使用 ad-hoc 签名（`-`）。如果后续频繁重新编译守护进程，可通过环境变量指定钥匙串中的本地代码签名证书，避免 macOS 重复要求勾选辅助功能权限：
>
> ```bash
> CODESIGN_IDENTITY="Your Local Cert Name" npm run build:daemon
> ```

## 使用方式

- 在 Raycast 中运行命令：**`Toggle Reverse Mouse Scroll`**（`no-view` 模式）
  - **首次开启（未授权）**：自动通过 LaunchServices 触发 `MouseScrollReverser` 的 macOS 辅助功能权限弹窗并打开「系统设置 → 隐私与安全性 → 辅助功能」，勾选 **`MouseScrollReverser`** 后再次运行命令即可。
  - **未开启 → 开启**：加载 `LaunchAgent` 并启动后台守护进程，显示 HUD：`Mouse Scroll Reversal: ON`。
  - **已开启 → 关闭**：停止并卸载 `LaunchAgent` 且删除 plist，显示 HUD：`Mouse Scroll Reversal: OFF`。
- **可选偏好设置**：在 Raycast 插件设置中可勾选 `Reverse Horizontal Scroll`，开启后将同时反转横向滚轮 / `Shift + 滚轮`（`Axis 2`）方向（修改后重新 Toggle 一次生效）。

## 排查与调试

- **查看 LaunchAgent 状态**：
  ```bash
  launchctl print gui/$(id -u)/com.local.raycast-reverse-mouse-direction
  ```
- **查看守护进程日志**：
  - 标准输出：`/tmp/raycast-reverse-mouse-direction.out.log`
  - 错误输出：`/tmp/raycast-reverse-mouse-direction.err.log`
- **手动测试二进制权限与运行**：
  ```bash
  "$HOME/Library/Application Support/raycast-reverse-mouse-direction/MouseScrollReverser.app/Contents/MacOS/MouseScrollReverser" --check-permission
  ```

## 已知限制

- **不支持直接上架 Raycast Store**：官方商店限制常驻后台守护进程与预编译二进制分发，本项目定位于**本地自用 / 独立开源发布**。
- **暂不包含妙控鼠标（Magic Mouse）**：妙控鼠标发送的是连续滚动事件，与触控板一致；初版仅针对带实体滚轮的普通鼠标。
