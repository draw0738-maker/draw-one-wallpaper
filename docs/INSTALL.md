# 安装与卸载

## 环境

- 需要 macOS 图形登录会话、可用的 Apple 命令行工具、Swift 编译器和 Python 3.9 或更高版本。原生安装仅用 Python 标准库。
- 识别包标识为 `com.openai.codex` 的 Codex 桌面应用。支持在 `/Applications` 或 `~/Applications` 下名为 `Codex.app` 或 `ChatGPT.app` 的安装。仅名称相同的其他应用不会触发。
- 请从此仓库的 [Releases](https://github.com/draw0738-maker/codex-whale-ink/releases) 下载安装包。公开版提供可检查的源码和脚本，没有公证的预编译应用。

## 先检查，再安装

解压后，打开终端，输入 `cd ` 并把解压目录拖进终端，然后回车。下面的命令都在该目录执行。

```bash
xcode-select -p
xcrun swiftc --version
python3 --version
python3 install.py check
```

缺少 Apple 工具时运行 `xcode-select --install`。检查命令会核对六个媒体文件、编译助手，在临时目录测试安装、重复安装保护和卸载归档，不会注册服务。

确认来源和脚本内容后，双击根目录的 `Install.command`，或执行以下命令，二选一即可。

```bash
python3 install.py install
python3 install.py status
```

助手只安装在当前用户目录，使用本机临时签名。系统如果提示无法验证来源，请核对发布页校验值并查看系统提示，保留系统安全设置。安装后保存工作并按 ⌘Q 退出 Codex，再从原图标启动。已经在运行的 Codex 不会被强制退出。

## 选择壁纸效果

从原图标打开 Codex，点 macOS 菜单栏的波浪图标，选择「阅读版」或「插画版」。系统不支持波浪图标时会显示「鲸」。勾号表示当前选择，聊天和新标签页都能直接看到变化，无需重启。完全退出 Codex 后菜单收起。

- **阅读版（默认）**延续 v6.4 的淡化效果，适合长对话和数据表格。
- **插画版**突出右侧的人物和发饰，正文和输入区淡化。窗口越窄，右侧可用空间越小，画面也会相应收淡。

两种效果都沿用同一套日夜开场。打开文件、代码或审阅页会自动淡化，两版在这些页面的差别较小。浏览网页时会隐藏整层壁纸，菜单会提示当前状态。此时切换会保存选择，离开网页后生效。可在[首页](../README.md)对比界面图。

双击安装默认使用阅读版。希望第一次打开就用插画版，可在尚未安装时运行以下命令。

```bash
python3 install.py install --style illustration
```

使用 `python3 install.py status` 可查看已保存的选择。偏好仅保存在助手目录内的 `appearance-style` 中。从 v6.4 或 v6.5 升级时，先用旧版安装器执行 `python3 install.py uninstall` 归档旧版，再安装新版。旧版的偏好也会归档，安装后可以重新选择。

## 可选配色

壁纸会跟随外观。安装器不写入 Codex 配置。若版本支持自定义外观，可以在设置中分别使用以下色值。

| 外观 | 背景 | 正文 | 强调色 |
| --- | --- | --- | --- |
| 晨雾 | `#DFE8F8` | `#1C2433` | `#415D9C` |
| 暮蓝 | `#141925` | `#E5EBF8` | `#ADC7EF` |

[extras](../extras/) 中的聊天 CSS 和备用页内播放器是可选的开发参考，依赖匹配的第三方页面结构和加载逻辑。普通安装不运行这些文件，不安装第三方换肤软件，不启用调试端口。已有特殊换肤启动参数时，助手可将壁纸交给外部主题组件。

## 位置与卸载

| 内容 | 路径 |
| --- | --- |
| 助手、媒体和日志 | `~/Library/Application Support/CodexWhaleInk/` |
| 当前用户登录项 | `~/Library/LaunchAgents/io.github.draw0738-maker.codex-whale-ink.plist` |
| 源码目录中的构建产物 | `.build/` |

在解压目录运行 `python3 install.py uninstall`。它会停止该服务，把本项目文件和登录项移入 `~/Library/Application Support/WhaleInk-backup-…` 备份目录，并打印位置。不会移除 Codex 或修改其他配置。升级时先卸载旧版，再从新目录安装。若检测到旧版私人助手或已有同名目录，安装器会停止以避免覆盖或重复播放。

## 常见情况

- **找不到切换入口**。先检查服务状态并确认 Codex 正在运行。菜单栏拥挤时可以先切换到菜单较少的应用。通过已有第三方组件接管壁纸的启动方式不会显示这个入口。
- **没出现动画**。确认状态为“服务已载入”，检查 macOS 登录项是否允许后台运行，确认是完全退出后打开，主窗口可见且至少 500×340 点。仅关闭窗口不会结束应用进程。
- **没有壁纸**。网页标签会隐藏装饰。系统开启增强对比度或降低透明度时也会收起壁纸。切回聊天并检查当前外观。
- **页面判断有延迟**。窗口遮挡、多个主窗口、不同账号、非本地会话或 Codex 更新后的布局变化都可能影响判断。目前按整窗调整，无法独立处理分栏。
- **需要看日志**。运行 `tail -n 20 "$HOME/Library/Application Support/CodexWhaleInk/events.log"`。公开反馈前请移除本地信息，不要上传配置文件、数据库或聊天记录。
