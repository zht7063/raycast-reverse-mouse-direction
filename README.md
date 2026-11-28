# Raycast Reverse Mouse Direction

一个极简、独立的 macOS Raycast 插件，只做一件事：**一键将普通滚轮鼠标的滚动方向反转为 Windows 逻辑，同时完全保留 macOS 触控板原本的“自然滚动”体验。**

## 特性

- **鼠标与触控板独立**：在系统设置保持「自然滚动」开启的前提下，仅对实体滚轮鼠标（离散滚动事件）取反，MacBook 触控板 / 妙控板不受任何影响。
- **零菜单栏侵入**：没有顶部 Menu Bar 常驻图标，没有 Dock 图标，全部通过 Raycast 单一命令一键开关。
- **重启持久化**：通过 macOS `LaunchAgent` 管理后台守护进程，开启后重启电脑自动恢复；关闭后彻底退出并移除配置，不留残余。
- **休眠自动恢复**：内置 `CGEventTap` 超时/休眠失效监听，合盖唤醒后依然生效。
- **可选横向反转**：支持在 Raycast 插件偏好设置中按需反转横向滚轮 / `Shift + 滚轮`（`Axis 2`）。

## 环境要求

- **macOS**（Apple Silicon / Intel，macOS 13+）
- **Raycast**
- **Node.js**（用于构建与导入 Raycast 插件）
- **Xcode Command Line Tools**（提供 `swiftc`，如未安装可执行 `xcode-select --install`）

## 快速安装

```bash
# 1. 克隆仓库
git clone https://github.com/zht7063/raycast-reverse-mouse-direction.git
cd raycast-reverse-mouse-direction

# 2. 安装依赖
npm install

# 3. 编译 Swift 守护进程并构建 Raycast 插件
npm run build
```

构建完成后，将插件导入 Raycast（任选一种方式）：

- **方式一（推荐）**：打开 Raycast，运行 **`Import Extension`**，选择本仓库根目录。
- **方式二（开发模式）**：在仓库根目录运行 `npm run dev`，Raycast 会自动注册并加载插件。

> 守护进程会被编译并打包为无界面 `.app` bundle 安装到固定路径：
> `~/Library/Application Support/raycast-reverse-mouse-direction/MouseScrollReverser.app`

## 使用方式

1. 打开 Raycast，运行命令：**`Toggle Reverse Mouse Scroll`**。
2. **首次开启授权**：
   - 插件会自动触发 macOS 辅助功能权限提示，并打开「系统设置 → 隐私与安全性 → 辅助功能」。
   - 在列表中勾选 **`MouseScrollReverser`**。
   - 再次运行 **`Toggle Reverse Mouse Scroll`**，看到 HUD 提示 **`Mouse Scroll Reversal: ON`** 即刻生效。
3. **关闭**：再次运行 **`Toggle Reverse Mouse Scroll`**，看到 **`Mouse Scroll Reversal: OFF`** 即完全停止后台进程并取消开机自启。

### 可选设置

在 Raycast 的插件偏好设置（Extension Preferences）中可勾选：

- **`Reverse Horizontal Scroll`**：同时反转横向滚轮及 `Shift + 滚轮` 方向（修改后重新 Toggle 一次生效）。

### 本地代码签名（可选）

默认使用 ad-hoc 签名（`-`）。如果你需要修改源码并频繁重新编译守护进程，可以指定钥匙串中的本地代码签名证书，避免 macOS 重复要求勾选辅助功能权限：

```bash
CODESIGN_IDENTITY="Your Local Cert Name" npm run build:daemon
```

## 工作原理

项目采用 **TypeScript（Raycast 控制层）+ Swift（原生后台守护进程）** 架构：

- **控制层（`src/toggle.ts`、`src/lib/daemon.ts`）**：提供唯一的 `no-view` 命令，通过 `launchctl bootstrap` / `bootout` / `print` 管理用户级 `LaunchAgent`，配合文件锁避免快速连点导致竞态。
- **原生守护进程（`swift/MouseScrollReverser.swift`）**：通过 `CoreGraphics` 的 `CGEventTap`（`.cgSessionEventTap`）拦截 `.scrollWheel` 事件，仅在 `scrollWheelEventIsContinuous == 0` 时对垂直（及可选横向）滚动增量取反，触控板事件原样放行。

详细技术设计与边界情况说明请见 [docs/DESIGN.md](docs/DESIGN.md)。

## 目录结构

```text
raycast-reverse-mouse-direction/
├── README.md
├── docs/
│   └── DESIGN.md                     # 架构设计、macOS 事件机制与边界说明
├── swift/
│   └── MouseScrollReverser.swift     # 原生 Swift 守护进程源码
├── scripts/
│   └── build-daemon.sh               # 编译、签名并安装 MouseScrollReverser.app
├── src/
│   ├── toggle.ts                     # Raycast 主命令：Toggle Reverse Mouse Scroll
│   └── lib/
│       └── daemon.ts                 # LaunchAgent 启停、状态查询与权限引导
├── assets/
│   └── icon.png                      # 插件图标
├── package.json
└── tsconfig.json
```

## 排查与调试

- **查看 `LaunchAgent` 运行状态**：
  ```bash
  launchctl print gui/$(id -u)/com.local.raycast-reverse-mouse-direction
  ```
- **查看守护进程日志**：
  - 标准输出：`/tmp/raycast-reverse-mouse-direction.out.log`
  - 错误输出：`/tmp/raycast-reverse-mouse-direction.err.log`
- **手动卸载后台服务**：
  ```bash
  launchctl bootout gui/$(id -u)/com.local.raycast-reverse-mouse-direction
  rm -f ~/Library/LaunchAgents/com.local.raycast-reverse-mouse-direction.plist
  ```

## 已知限制

- **不支持上架 Raycast Store**：官方商店限制常驻后台守护进程与本地二进制，本项目定位为本地自用 / 独立开源发布。
- **暂不支持 Apple Magic Mouse（妙控鼠标）**：妙控鼠标发送的是连续滚动事件，与触控板一致；当前版本仅针对带实体滚轮的普通鼠标。

## License

MIT
