# LidSleep

[English](README.md)

LidSleep 是一个常驻 macOS 菜单栏的合盖睡眠开关。适用于 macOS 13 及以上版本。

![LidSleep 菜单栏面板，包含充电器和电池供电时的防休眠开关，以及合盖锁屏开关](docs/screenshots/menu-bar.png)

点击菜单栏的月亮图标打开面板。图中显示 Mac 正接通充电器，两种供电模式都设为合盖后继续运行。

## 系统设置里没有的合盖选项

macOS 的「防止自动睡眠」设置针对电脑闲置时的睡眠。LidSleep 补上了两种常用的合盖用法。

- **插电合盖继续跑任务，拔掉电源后恢复正常合盖睡眠。** 给充电器和电池设置不同的规则，LidSleep 会随供电方式变化自动切换。例如，插电时让 AI 任务、代码构建或下载继续，拔掉充电器后合盖即可按 macOS 的规则睡眠。
- **合盖锁屏，后台任务继续运行。** 同时开启当前供电模式的「阻止合盖休眠」和「合盖锁屏」，合盖时会锁定会话，打开盖子需要解锁。计算和下载可以在锁屏期间继续。

## 使用方式

- 单击菜单栏右侧的月亮图标打开面板，分别设置接通充电器和电池供电时是否阻止合盖休眠。打开开关会阻止合盖休眠。当前电源行显示系统实际状态，另一行显示切换电源后要应用的设置。
- 需要让 Mac 立即睡眠时，先关闭当前供电模式的「阻止合盖休眠」，再合盖或选择苹果菜单里的「睡眠」。
- 「合盖锁屏」独立于睡眠设置。开启后，合盖会锁定当前会话，重新开盖需要解锁。若设置为合盖不休眠，后台任务继续运行。关闭后，macOS 的锁屏规则仍适用。此功能要求 LidSleep 保持运行。
- 右键点击图标可以查看状态或退出。退出应用后，系统保留最后一次生效的设置。保持 LidSleep 运行并完成管理员授权，才能在供电变化时自动应用保存的设置。

阻止合盖休眠使用 macOS 的 `pmset -a disablesleep 1`，会全局禁用系统睡眠，也适用于电池供电。关闭开关会恢复 macOS 的常规睡眠规则，例如外接显示器时的闭盖模式。应用保留各供电模式原有的空闲睡眠计时器。合盖运行任务时应保持通风。

## 构建并运行

安装 Xcode 或 Xcode Command Line Tools 后，在项目目录运行以下命令。应用启动时会通过 macOS 请求管理员授权。授权后可使用面板开关切换。取消或执行失败时，当前供电模式的开关会读回系统实际状态。可在面板底部再次授权。macOS 在授权过期时可能再次提示。应用退出时释放授权。

```sh
./build.sh
open build/LidSleep.app
```

## 打包 DMG

```sh
python3 -m venv build/dmg-venv
source build/dmg-venv/bin/activate
python3 -m pip install -r Resources/dmg-requirements.txt
./package.sh
```

脚本在 `build/` 下生成 `LidSleep-<版本>-universal.dmg`，支持 Apple 芯片和 Intel Mac。打开 DMG 后，按照窗口内的箭头将 LidSleep 拖到 Applications。版本号取自 `Info.plist` 的 `CFBundleShortVersionString`。

公开分发时，可用 Developer ID Application 证书签名，并使用已配置的 `notarytool` 钥匙串配置提交 Apple 公证。脚本会等待公证通过并将票据附加到 DMG。

```sh
CODESIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
NOTARY_PROFILE="LidSleep" ./package.sh
```

未指定证书时，脚本生成本地签名的测试包。其他 Mac 下载后可能会被 Gatekeeper 拦截。
