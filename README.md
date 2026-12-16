# ActionMonitor

一个面向 MacBook 的原生菜单栏监控工具，支持 macOS 13 及以上版本。点按菜单栏图标可查看 CPU 占用、核心拓扑、温度、内存使用和功耗。右键可以切换显示指标或退出；弹窗内可设置语言（简体中文 / 繁體中文 / English / 日本語）、刷新频率和登录时启动。

## 下载安装

直接前往 [GitHub Releases](https://github.com/shen213/ActionMonitor/releases/latest) 下载 `ActionMonitor-universal.dmg`（支持 Apple Silicon 与 Intel Mac），双击挂载后将 `ActionMonitor.app` 拖入「应用程序」文件夹即可使用。

> 首次打开如遇 macOS 未公证提示，请在「系统设置 → 隐私与安全性」中点击「仍要打开」。

<img src="docs/panel.png" alt="Apple M5 实机面板，含核心使用率、温度、内存与功耗分栏" width="336">

## 后台采样

| 使用状态 | 采样行为 |
| --- | --- |
| 面板打开 | 每 1、2 或 5 秒更新全部指标，曲线保留最近 60 个点。 |
| 面板关闭，菜单栏带数字 | 每 4 秒采集所选指标。例如只显示 CPU 占用时，只读取 Mach 计数器。 |
| 面板关闭，仅显示图标（默认） | 取消采样定时器，采样回调次数为零。 |

在 Apple M5、macOS 26.6 上实测 0.1.0 的 ad-hoc 签名 Release 包：默认仅图标、面板关闭，启动 3 秒后观察 15.07 秒，进程累计使用 1.42 ms CPU 时间，平均占用单核的 0.0094%。每秒采集一次 RSS，范围为 42.14–44.59 MiB。这是一段静置样本，实际占用会随系统和机型变化。

系统休眠时暂停采样，恢复时重建差分基线。首帧的 CPU 占用与 CPU/GPU 功耗显示为 `—`，历史空档保留为断线。

菜单栏可选择「内存使用率」。面板关闭时，此模式只读取内存；选择其他菜单栏指标时会跳过内存采样。

## 数据与兼容性

内存卡片显示已使用 / 总内存和使用率。总量来自 `hw.memsize`，已使用量按 Mach VM 页统计计算：应用内存（内部页扣除可清除页，最低为零）+ 联动内存 + 压缩器实际占用，上限为物理内存；可用量取总量减已使用量。可回收文件缓存不计入。界面中的 GB 按 2³⁰ 字节换算。

卡片按负载从常规色逐步变为琥珀色、橙色和红色。CPU 占用阈值随物理核心数调整，内存阈值随总容量调整。例如 8 GB 机型从 72% 开始变色，16 GB 机型从 65% 开始。温度和功耗按芯片与散热类型分档，未识别的 Apple Silicon 基础款采用主动散热档。系统热状态和可读取的内存压力可分别提高温度和内存的提示等级。

应用进程用当前用户权限直接读取 Mach、sysctl 和 IOKit 数据，不需要 sudo，也不会周期性启动 powermetrics 等子进程。CPU 温度取已识别测点的最高值，优先读取 SMC，必要时尝试已识别的 IOHID 测点。CPU/GPU 功耗根据 IOReport 能量差和单调时钟间隔计算。整机功耗独立取自 SMC PSTR；电池净功率按电压和电流计算，正值表示充入，负值表示放出。外接电源时电池可以是 0 W。

| 环境 | 验证情况 |
| --- | --- |
| Apple M5 / macOS 26.6 | 真机验证核心分组、CPU 占用、SMC 温度、内存使用、CPU/GPU 功耗、PSTR 和电池数据。 |
| 其他 Apple Silicon | 提供 arm64 构建。温度键、功耗通道和可验证的核心分组随机型、系统版本而变，尚未逐机验证。 |
| Intel Mac | x86_64 已交叉编译并链接，尚未验证 Intel 真机读数。 |
| macOS 13 | 两个架构的最低部署版本均为 13.0，实际运行验证使用 macOS 26.6。 |

部分传感器依赖非公开接口。缺失的读数显示为 `—`，无法确认的分组和整机功耗列会隐藏。

## 构建与运行

使用带有 Swift 6 的 Apple Command Line Tools。本项目在 macOS 26.6、Swift 6.3.3 的独立 CLT 上验证，应用图标已随源码提供。在仓库根目录运行以下命令。

```sh
# 首次安装工具链
xcode-select --install

# 测试、运行菜单栏，或输出两帧实机读数
swift test
swift run ActionMonitor
swift run ActionMonitor --probe
```

### 打包

```sh
# 默认打包当前架构，使用 ad-hoc 签名
scripts/build-app.sh
open "dist/ActionMonitor.app"

# 构建可在 Apple Silicon 和 Intel 上运行的通用版本及压缩磁盘镜像
scripts/build-app.sh --arch universal
scripts/build-dmg.sh
```

生成的 `dist/ActionMonitor-universal.dmg` 内含签名的应用和「应用程序」快捷方式。将应用拖入「应用程序」后启动。登录项设置需要从应用包运行。

默认的 ad-hoc 签名供本地构建使用，不含开发者身份证明或 Apple 公证。对于可信来源下载的未公证版本，如果首次打开时被系统阻止，可按 Apple 的指引在「系统设置 → 隐私与安全性」为该应用选择「仍要打开」。[Apple 的首次打开说明](https://support.apple.com/zh-cn/102445)

持有 Developer ID Application 证书时，可以指定钥匙串中的签名身份。脚本会启用 Hardened Runtime 和安全时间戳。公证和装订公证票据属于独立的发布步骤。

```sh
scripts/build-app.sh --arch universal --sign "Developer ID Application: Your Name (TEAMID)"
scripts/build-dmg.sh
```

GitHub Actions 会运行单元测试，构建两个架构，验证签名、Info.plist 和图标，并上传包含完整应用的 DMG。[CI 配置](.github/workflows/ci.yml)

## 许可证

[MIT License](LICENSE)
