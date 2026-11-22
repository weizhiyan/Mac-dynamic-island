# 手机遥控调研与首版方案

日期：2026-11-22

分支：`codex/mobile-remote-input`

## 目标

让手机在同一个局域网内成为 Mac 的（首台目标设备：小米 Android 手机）：

- 相对位移触控板
- 左右键与拖拽输入
- 体感指针遥控器
- 已运行应用切换器

首版不开放 Shell、任意 URL、AppleScript、远程画面和文件访问。

## 开源项目对比

| 项目 | 许可证 | 值得借鉴 | 是否直接复用 |
| --- | --- | --- | --- |
| [rahatsagor/CmdPalm](https://github.com/rahatsagor/CmdPalm) | AGPL-3.0 | 本地 HTTPS、二维码配对、令牌、Host/Origin 校验、输入 watchdog、应用目录 | 不复制代码，只参考协议与产品边界 |
| [kode2025/MOUSENDECK](https://github.com/kode2025/MOUSENDECK) | MIT | 浏览器触控板、体感轴校准、死区、二进制指针帧、CGEvent 注入、多显示器边界 | 可复用实现思路，保留版权声明 |
| [devashish2531/air-control](https://github.com/devashish2531/air-control) | MIT | 重力分解、静止偏置、One Euro 滤波、校准、安全释放 | 可复用滤波与输入状态机思路 |
| [davlia/NewMotion](https://github.com/davlia/NewMotion) | MIT | BLE 连接、断线释放、输入安全策略 | 首发不采用 BLE，保留为后续方案 |
| [zshnb/open-contexts](https://github.com/zshnb/open-contexts) | Apache-2.0 | 应用/窗口切换、AX 激活、前台顺序 | 可参考，首版不依赖私有 SkyLight API |
| [lwouis/alt-tab-macos](https://github.com/lwouis/alt-tab-macos) | GPL-3.0 | 窗口切换体验 | 只参考体验，不复制代码 |
| [cornradio/AirMouse](https://github.com/cornradio/AirMouse) | 未声明 | 体感遥控体验 | 不复制代码 |

许可证核验基于各仓库根目录的 `LICENSE` 文件，提交时间截至 2026-11-22。

## 结论

### 传输

首发采用 Mac 内嵌 HTTPS + WebSocket：

- 手机不需要安装原生 App，也不需要 iOS 开发者签名。
- Android Chrome 只在安全上下文中提供 `DeviceMotionEvent`；iOS 还需要真实点击授权。因此必须使用 HTTPS。
- Mac 生成一个仅用于局域网的本机 CA 和短期服务器证书；手机安装并信任 CA 后可正常使用体感。
- HTTP 页面、WebSocket、证书下载共用同一端口，减少防火墙和端口管理成本。

网络服务使用 Hummingbird + HummingbirdWebSocket，避免自行实现 HTTP/TLS/WebSocket 解析。

### 配对与安全

- 二维码携带一次性短码。
- 配对成功后，Mac 只把令牌的 SHA-256 哈希保存到权限 `0600` 的本地文件，手机保存原始令牌。
- 拒绝非局域网 `Host`、跨站 `Origin` 和 DNS rebinding。
- 配对失败限速，连接有心跳和 8 秒 watchdog。
- 断线、页面隐藏、退出应用时释放所有按住状态。
- 首版只允许移动、滚动、点击、拖拽和切换正在运行的应用。

### 体感

- 不假设 `alpha/beta/gamma` 在各设备上的物理轴映射一致。
- 首次使用通过“向右转”和“向上抬”两步校准实际轴与方向。
- 使用静止死区、静止偏置估计、积分上限和 One Euro 滤波。
- `dt` 上限 50ms，避免页面挂起后指针跳飞。
- 网络拥塞时合并待发送位移，不回放过期移动包。

### 应用切换

- 使用 `NSWorkspace.runningApplications` 与 `NSApplication.activate`。
- 维护最近使用顺序，并排除自身和后台代理应用。
- 不依赖私有 SkyLight API，避免系统升级后失效。

## 首版范围

- Mac 设置页：开关、状态、二维码、证书安装说明、解除配对。
- 手机页面：触控板、左右键、拖拽、滚动、体感指针、体感校准、运行应用切换。
- Android 证书安装路径按小米 HyperOS/MIUI 的凭据设置提供，页面优先适配 Chrome。
- Mac 输入：CGEvent 鼠标移动、点击、拖拽、滚动、断线释放。

## 本机验证

- 11 个 Swift Testing 测试通过，覆盖二进制帧解析、Host/Origin 策略、配对失败限速。
- 使用本机 CA 校验 HTTPS 证书链成功，`/health` 返回安全服务信息。
- 非预期 `Host` 请求返回 `421`；局域网小米手机已建立受认证连接。
- 设置页按 900 × 640 检查；手机页面按 390 × 844、360 × 640 检查，未发现遮挡。
- 新构建尚未获得 macOS 辅助功能权限，因此真实 CGEvent 注入需要在授权后做最后手感确认。

## 后续候选

- 手机麦克风输入
- 遥控器方向键与媒体控制
- BLE 直连兜底
- 多设备控制权切换
- 窗口级切换与全屏 Space 处理
