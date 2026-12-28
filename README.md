# Whale Ink · 鲸鱼娘

给 macOS 上的 Codex 加一段 11 秒的手绘线稿开场。沿用平时的 Codex 图标，动画贴着原窗口播放，最后淡入同一幅壁纸。浅色用「晨雾」，深色用「暮蓝」。

**[下载 v6.6.2 安装包与源码](https://github.com/draw0738-maker/codex-whale-ink/releases/tag/v6.6.2)**　·　[壁纸目录](wallpapers/README.md)　·　[安装和卸载](docs/INSTALL.md)　·　[实现与测试](docs/TECHNICAL.md)

## Codex 对话界面预览

打开 Codex，点 Mac 屏幕顶部菜单栏的**波浪图标**，选择 **阅读版** 或 **插画版**。菜单上方两项可点击，勾号标出当前选择。分隔线下方的 ⓘ 说明当前页面的壁纸效果。助手自动记住选择，浅色和深色共用这一偏好。

波浪图标由独立的 macOS 助手提供。登录后助手自动待命，Codex 启动时显示菜单并播放动画，完全退出后菜单收起。平时直接点原图标即可。

| 阅读版 · 默认 | 插画版 |
| :---: | :---: |
| 为了让正文和表格容易读，壁纸整体淡化 | 右侧人物更清晰，正文和输入区仍会淡化 |
| [![日间阅读版](docs/previews/Day-reading.png)](docs/previews/Day-reading.png) | [![日间插画版](docs/previews/Day-illustration.png)](docs/previews/Day-illustration.png) |
| [晨雾 · 阅读版大图](docs/previews/Day-reading.png) | [晨雾 · 插画版大图](docs/previews/Day-illustration.png) |
| [![夜间阅读版](docs/previews/Night-reading.png)](docs/previews/Night-reading.png) | [![夜间插画版](docs/previews/Night-illustration.png)](docs/previews/Night-illustration.png) |
| [暮蓝 · 阅读版大图](docs/previews/Night-reading.png) | [暮蓝 · 插画版大图](docs/previews/Night-illustration.png) |

四张图使用[示例对话窗口](Tests/Preview/main.swift)和 v6.6.2 实际壁纸图层渲染，采用[建议配色](docs/INSTALL.md)，不含真实对话。客户端布局、窗口宽度和底色会影响观感。窗口较窄时，插画版也会降低右侧浓度。

喜欢早期设计稿的构图，可以下载[日间设计图](docs/previews/Day-design.png)和[夜间设计图](docs/previews/Night-design.png)。插画版沿用画面主体，设计稿中独立的消息底卡仅作示意，普通安装保留 Codex 原生控件。

## 壁纸与启动动画

| 晨雾 · 浅色 | 暮蓝 · 深色 |
| :---: | :---: |
| [![晨雾壁纸](films/Day.png)](films/Day.png) | [![暮蓝壁纸](films/Night.png)](films/Night.png) |
| [PNG 原图](films/Day.png) · [MP4 动画](films/Day.mp4) · [动态预览](films/Day.webp) | [PNG 原图](films/Night.png) · [MP4 动画](films/Night.mp4) · [动态预览](films/Night.webp) |

## 第一次使用

只想要图片或视频，直接点上表下载即可。要随 Codex 自动播放，需要在 Mac 上安装一次助手。

1. 安装 Apple 命令行工具。已有 Xcode 或 Command Line Tools 可跳过。首次安装在终端运行 `xcode-select --install`，等安装结束。
2. 下载并解压 [v6.6.2 的 ZIP](https://github.com/draw0738-maker/codex-whale-ink/releases/download/v6.6.2/Codex-Whale-Ink-v6.6.2.zip)，检查源码后双击 `Install.command`。也可在解压目录运行 `python3 install.py install`。无需 sudo。
3. 保存工作，按 ⌘Q 完全退出 Codex，再点原图标。点击画面可以跳过动画，切回已打开的窗口不会重播。

项目提供本地编译的源码包。已在 Apple 芯片的 Mac 上测试。系统若阻止运行，请先查看[安装说明](docs/INSTALL.md)。Windows 和 Linux 可以使用图片、视频和 WebP。

## 窗口里的效果

- **开场**按 Codex 实际窗口大小播放，不自动放大或缩小。手动拖动时跟随，片尾只改变透明度。
- **聊天和新标签页**都能在原地切换壁纸。新标签页的阅读版保留柔和效果，插画版加强右侧人物。
- **两种效果都保护文字**。打开 Markdown、代码、文件或审阅页时降低整窗壁纸浓度。阅读版日间最高 5.5%，夜间最高 8%。插画版日间最高 11%，夜间最高 14%。
- **浏览网页**时，阅读版保留纯色背景。插画版在分屏时将壁纸收进左侧聊天区，让右侧网页保留原色。切换对话时先收起旧图。左右拖动分隔线时插画跟随聊天区，聊天越窄，插画越淡。网页全宽、窗口过窄或无法确认分隔位置时，助手会收起壁纸。

## 安装前请了解

这是独立的社区项目，与 OpenAI 和 DreamSkin 主题库没有隶属关系。助手通过用户登录项和外部透明面板工作，不修改 Codex 应用包、签名和更新器。未来版本如调整窗口或布局格式，可能需要适配。

助手读取主窗口位置和尺寸、外观配置与本地标签布局，并在前台根据鼠标左键和指针位置判断切换与拖动。不截屏，不保存点击记录，不上传内容。布局识别依赖 Codex 保存的本地状态，切换时可能略有延迟。默认安装不会替换原生导航、按钮和文字配色。配色建议和可选的开发样式见[安装说明](docs/INSTALL.md)。

[新增自己的壁纸](wallpapers/README.md) · [源码](Sources/) · [使用边界与致谢](NOTICE.md)
