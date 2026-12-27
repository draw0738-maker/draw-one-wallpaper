# Whale Ink · 鲸鱼娘

给 macOS 上的 Codex 加一段 11 秒的手绘线稿开场。沿用平时的 Codex 图标，动画贴着原窗口播放，最后淡入同一幅壁纸。浅色用「晨雾」，深色用「暮蓝」。

**[下载 v6.4 安装包与源码](https://github.com/draw0738-maker/codex-whale-ink/releases/tag/v6.4)**　·　[壁纸目录](wallpapers/README.md)　·　[安装和卸载](docs/INSTALL.md)　·　[实现与测试](docs/TECHNICAL.md)

| 晨雾 · 浅色 | 暮蓝 · 深色 |
| :---: | :---: |
| [![晨雾壁纸](films/Day.png)](films/Day.png) | [![暮蓝壁纸](films/Night.png)](films/Night.png) |
| [PNG 原图](films/Day.png) · [MP4 动画](films/Day.mp4) · [动态预览](films/Day.webp) | [PNG 原图](films/Night.png) · [MP4 动画](films/Night.mp4) · [动态预览](films/Night.webp) |

## 第一次使用

只想要图片或视频，直接点上表下载即可。要随 Codex 自动播放，需要在 Mac 上安装一次助手。

1. 安装 Apple 命令行工具。已有 Xcode 或 Command Line Tools 可跳过。首次安装在终端运行 `xcode-select --install`，等安装结束。
2. 下载并解压 [v6.4 的 ZIP](https://github.com/draw0738-maker/codex-whale-ink/releases/download/v6.4/Codex-Whale-Ink-v6.4.zip)，检查源码后双击 `Install.command`。也可在解压目录运行 `python3 install.py install`。无需 sudo。
3. 保存工作，按 ⌘Q 完全退出 Codex，再点原图标。点击画面可以跳过动画，切回已打开的窗口不会重播。

项目提供本地编译的源码包。已在 Apple 芯片的 Mac 上测试。系统若阻止运行，请先查看[安装说明](docs/INSTALL.md)。Windows 和 Linux 可以使用图片、视频和 WebP。

## 窗口里的效果

- **开场**按 Codex 实际窗口大小播放，不自动放大或缩小。手动拖动时跟随，片尾只改变透明度。
- **聊天**保留右侧插画，正文区域减少叠色。新标签页使用柔和版本。
- **阅读**打开 Markdown、代码、文件或审阅页时降低整窗壁纸浓度。日间最高 5.5%，夜间最高 8%。
- **浏览网页**识别到右侧网页标签后撤掉整层装饰，切回后恢复。分屏时左侧聊天也会受影响。

## 安装前请了解

这是独立的社区项目，与 OpenAI 和 DreamSkin 主题库没有隶属关系。助手通过用户登录项和外部透明面板工作，不修改 Codex 应用包、签名和更新器。未来版本如调整窗口或布局格式，可能需要适配。

助手读取主窗口位置和尺寸、外观配置与本地标签布局，不截屏，不上传内容。布局识别依赖 Codex 保存的本地状态，切换时可能略有延迟。默认安装不会替换原生导航、按钮和文字配色。配色建议和可选的开发样式见[安装说明](docs/INSTALL.md)。

[新增自己的壁纸](wallpapers/README.md) · [源码](Sources/) · [使用边界与致谢](NOTICE.md)
