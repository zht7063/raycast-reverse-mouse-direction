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
- **原生核心层（Swift / `CoreGraphics`）**：编译为极轻量的本地守护进程，通过 `CGEventTap` 拦截全局滚轮事件，仅对离散滚轮（普通鼠标）取反，触控板事件原样放行。
- **进程管理（macOS `LaunchAgent`）**：统一负责单例运行、状态查询、异常拉起与开机自启。

详细技术设计与边界情况说明请见 [docs/DESIGN.md](docs/DESIGN.md)。

## 环境要求

- **操作系统**：macOS（Apple Silicon / Intel）
- **Raycast**：用于运行和导入本地插件
- **Node.js**：用于构建和开发 Raycast TypeScript 插件
- **Swift 工具链**：安装 Xcode Command Line Tools（`xcode-select --install`）即可使用 `swiftc`
- **系统权限**：需在「系统设置 → 隐私与安全性 → 辅助功能（Accessibility）」中为守护进程授权

## 规划目录结构

```text
raycast-reverse-mouse-direction/
├── README.md
├── docs/
│   └── DESIGN.md               # 架构设计、macOS 事件机制与开发清单
├── swift/
│   └── MouseScrollReverser.swift # 原生 Swift 守护进程源码（规划）
├── src/
│   ├── toggle.ts               # Raycast 主命令：一键开/关（规划）
│   └── lib/
│       └── daemon.ts           # LaunchAgent 启停、状态与权限管理（规划）
├── assets/
│   └── icon.png                # 插件图标（规划）
└── package.json                # Raycast 插件配置与构建脚本（规划）
```

## 交互规划

- **唯一命令**：`Toggle Reverse Mouse Scroll`（`no-view` 模式）
  - 当前未开启 → 启动后台守护进程 → 显示 HUD：`Mouse Scroll Reversal: ON`
  - 当前已开启 → 停止并卸载后台守护进程 → 显示 HUD：`Mouse Scroll Reversal: OFF`
  - 缺少辅助功能权限 → 触发 macOS 授权提示并引导至系统设置

## 已知限制

- **不支持直接上架 Raycast Store**：官方商店限制常驻后台守护进程与预编译二进制分发，本项目定位于**本地自用 / 独立开源发布**。
- **暂不包含妙控鼠标（Magic Mouse）**：妙控鼠标发送的是连续滚动事件，与触控板一致；初版仅针对带实体滚轮的普通鼠标。

## 下一步开发

请基于 `main` 创建新分支，参照 [docs/DESIGN.md](docs/DESIGN.md) 中的分阶段开发清单逐步实现。
