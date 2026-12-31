# Draw · 一张壁纸

**[v6.6.12 透明度与分栏修复测试包](https://github.com/draw0738-maker/draw-one-wallpaper/archive/refs/heads/fix/web-original-v6.6.12.zip)**　阅读版与插画版可分别调节壁纸透明度。右侧新标签页也跟随网页开关，避免载入网页后插画挡住文字。下方的正式版下载仍为 v6.6.11。[查看测试范围](docs/TECHNICAL.md#复测)

> **[v6.6.11 正式版](https://github.com/draw0738-maker/draw-one-wallpaper/releases/tag/v6.6.11) · 星鲸开场**　从原图标打开 Codex，小鲸鱼带着星光游过线稿。约 11 秒后转为静态壁纸，点击可跳过。支持日夜切换、两种壁纸浓度、浏览器小窗与子智能体面板。
>
> **[下载 macOS 助手源码包](https://github.com/draw0738-maker/draw-one-wallpaper/releases/download/v6.6.11/Codex-Whale-Ink-v6.6.11.zip)**　·　[只下载日夜壁纸和动画](https://github.com/draw0738-maker/draw-one-wallpaper/releases/download/v6.6.11/Draw-One-Wallpaper-Whale-Ink.zip)　·　[安装与升级](docs/INSTALL.md)

日夜壁纸和动态素材，按主题收录。想换桌面可以直接下载 PNG，支持视频背景的应用可以导入 MP4。每套壁纸单独打包。

**[浏览壁纸目录](wallpapers/README.md)**　·　[下载校验值](https://github.com/draw0738-maker/draw-one-wallpaper/releases/download/v6.6.11/SHA256SUMS.txt)　·　[查看全部发布](https://github.com/draw0738-maker/draw-one-wallpaper/releases)

## 01　鲸鱼娘 · Whale Ink

| 晨雾 · 浅色 | 暮蓝 · 深色 |
| :---: | :---: |
| [![晨雾壁纸](films/Day.png)](films/Day.png) | [![暮蓝壁纸](films/Night.png)](films/Night.png) |
| [PNG 原图](films/Day.png) · [MP4 动画](films/Day.mp4) · [动态预览](films/Day.webp) | [PNG 原图](films/Night.png) · [MP4 动画](films/Night.mp4) · [动态预览](films/Night.webp) |

日夜素材包可独立使用。两张 PNG 原图为 1672 × 941，可在系统设置中设为桌面背景。MP4 是 2560 × 1440、11 秒的无声开场。WebP 预览为 1280 × 720、15 帧/秒。是否支持动态背景取决于目标应用。

## 可选扩展 · macOS 上的 Codex

从平时的 Codex 图标启动，画面与原窗口对齐，线稿从发梢、花瓣和眼睛逐渐显色，小鲸拖着星光游向吊坠，最后淡入壁纸。浅色用「晨雾」，深色用「暮蓝」。目前只有这款扩展提供自动开场、网页分栏避让与阅读淡化。

**[下载 v6.6.11 助手源码包](https://github.com/draw0738-maker/draw-one-wallpaper/releases/download/v6.6.11/Codex-Whale-Ink-v6.6.11.zip)**　·　[安装与卸载](docs/INSTALL.md)　·　[实现与测试](docs/TECHNICAL.md#复测)

### Codex 对话界面预览

打开 Codex，点 Mac 屏幕顶部菜单栏的**波浪图标**，选择 **阅读版** 或 **插画版**。勾选 **网页与子智能体透出壁纸**，可让一张淡壁纸铺满聊天、网页和子智能体面板。取消勾选后，网页和子智能体面板保持原色。两种模式共用这个开关，默认关闭。底部 ⓘ 显示当前效果。

**右侧标签（v6.6.12 测试版）**　网页显示后，布局记录有时仍停在新标签页。菜单显示「右侧标签」时，空白页也跟随网页开关。关闭透出可保留网页原色，开启后才会在右栏显示壁纸。

**调节透明度（v6.6.12 测试版）**　选好模式后拖动「壁纸透明度」。左端全透明，默认 1.00× 保留原来的配色和渐变，向右最多 2.00×。数字表示相对原来的壁纸浓度。点击「恢复阅读版默认浓度」或「恢复插画版默认浓度」只重置当前模式。两种模式各记一个值，日夜共用。开场动画和网页原色开关不受影响。夜间网页在高于默认浓度时会增强蓝色，方便在白色页面看清插画。下文标注的浓度均指默认值。

波浪图标由独立的 macOS 助手提供。登录后助手自动待命，Codex 启动时显示菜单并播放动画，完全退出后菜单收起。平时直接点原图标即可。

| 阅读版 · 默认 | 插画版 |
| :---: | :---: |
| 为了让正文和表格容易读，壁纸整体淡化 | 右侧人物更清晰，正文和输入区仍会淡化 |
| [![日间阅读版](docs/previews/Day-reading.png)](docs/previews/Day-reading.png) | [![日间插画版](docs/previews/Day-illustration.png)](docs/previews/Day-illustration.png) |
| [晨雾 · 阅读版大图](docs/previews/Day-reading.png) | [晨雾 · 插画版大图](docs/previews/Day-illustration.png) |
| [![夜间阅读版](docs/previews/Night-reading.png)](docs/previews/Night-reading.png) | [![夜间插画版](docs/previews/Night-illustration.png)](docs/previews/Night-illustration.png) |
| [暮蓝 · 阅读版大图](docs/previews/Night-reading.png) | [暮蓝 · 插画版大图](docs/previews/Night-illustration.png) |

四张图采用与 v6.6.11 相同的聊天壁纸图层，配合[示例对话窗口](Tests/Preview/main.swift)和[建议配色](docs/INSTALL.md)渲染，不含真实对话。客户端布局、窗口宽度和底色会影响观感。窗口较窄时，插画版也会降低右侧浓度。

喜欢早期设计稿的构图，可以下载[日间设计图](docs/previews/Day-design.png)和[夜间设计图](docs/previews/Night-design.png)。插画版沿用画面主体，设计稿中独立的消息底卡仅作示意，普通安装保留 Codex 原生控件。

### 安装 Codex 助手

只想要图片或视频，直接点上表下载即可。要随 Codex 自动播放，需要在 Mac 上安装一次助手。

1. 安装 Apple 命令行工具。已有 Xcode 或 Command Line Tools 可跳过。首次安装在终端运行 `xcode-select --install`，等安装结束。
2. 下载并解压 [助手源码包](https://github.com/draw0738-maker/draw-one-wallpaper/releases/download/v6.6.11/Codex-Whale-Ink-v6.6.11.zip)。首次安装可先运行 `python3 install.py check`，确认后双击 `Install.command`。已经安装过的用户请先按[升级说明](docs/INSTALL.md#升级已有安装)归档旧版。
3. 保存工作，按 ⌘Q 完全退出 Codex，再点原图标。切回已经打开的窗口不会重播。

想看演示里的效果，可在波浪菜单选择「插画版」，勾选「网页与子智能体透出壁纸」。查看网页、图片和视频原色时可取消勾选。宣传片中的小汐和互动动作仅用于演示，安装包不附带桌宠。

助手在本地编译，已在 Apple 芯片的 Mac 上测试。系统若阻止运行，请先查看[安装说明](docs/INSTALL.md)。Windows 和 Linux 可以使用图片、视频和 WebP。

### 窗口里的效果

- **开场**按 Codex 实际窗口大小播放，不自动放大或缩小。手动拖动时跟随，片尾只改变透明度。
- **聊天壁纸**可随时切换。阅读版保留柔和效果，插画版加强右侧人物。导航栏与聊天区共用一张连续的壁纸。拖动网页分隔线时，花饰和人物一起移动，导航栏会自然露出原图中的不同部分。
- **两种效果都保护文字**。打开 Markdown、代码、文件或审阅页时降低整窗壁纸浓度。阅读版日间最高 5.5%，夜间最高 8%。插画版日间最高 11%，夜间最高 14%。
- **网页原色（默认）**。阅读版保留纯色背景。插画版在分屏时将壁纸收进左侧聊天区，让右侧网页保留原色。切换对话时先收起旧图。人物靠聊天区右边。拖动标题栏时壁纸会跟随整个窗口，切换任务后按保存的导航栏宽度和新分栏比例重新定位。改变主窗口尺寸时原画等比缩放，只拖动分隔线时保持整窗大图的尺寸和高度。聊天区变窄时只裁掉多余部分，画面稍微减淡。网页全宽、窗口过窄或无法确认分隔位置时，助手会收起壁纸。
- **浏览器小窗**缩到角落时壁纸保留在主窗口。开启透出后，网页缩略图也会有轻微叠色，壁纸不跟着小窗移动或裁切。关闭透出后，助手为小窗留出原色区域。
- **悬浮预览**。在主窗右上角或聊天区分隔线旁悬停时，助手根据预览尺寸和位置保持壁纸与主窗对齐，让预览卡片浮在壁纸上方。预览卡片变高、展开或收回时继续跟随主窗口。右栏拖到最窄再重新打开时优先用刚测得的分隔位置。为减少壁纸遮住网页，向右拖动时画面会略晚跟上，向左拖动时立即收窄。
- **网页与子智能体透出壁纸**。开启后，分屏和全宽的网页、子智能体面板都能看见同一张淡壁纸。拖分隔线时画面相对整个窗口保持不动。阅读版最高 5.5%，插画版最高 10.5%。网页内容、图片和视频也会受到轻微叠色，查看原色时请关闭。
- **拖动与选字**。长按空白或跨栏选字时不移动壁纸。只有在分隔线附近以横向调节光标开始拖动，助手才跟随分隔线。无法识别光标时等待布局保存。

### 安装前请了解

这是独立的社区项目，与 OpenAI 和 DreamSkin 主题库没有隶属关系。助手通过用户登录项和外部透明面板工作，不修改 Codex 应用包、签名和更新器。未来版本如调整窗口或布局格式，可能需要适配。

助手读取主窗口位置和尺寸、外观配置与本地标签布局，并在前台根据鼠标左键、指针位置与按下时的光标形状判断切换与拖动。不截屏，不保存点击记录，不上传内容。布局识别依赖 Codex 保存的本地状态，切换时可能略有延迟。默认安装不会替换原生导航、按钮和文字配色。配色建议和可选的开发样式见[安装说明](docs/INSTALL.md)。

[新增自己的壁纸](wallpapers/README.md) · [源码](Sources/) · [使用边界与致谢](NOTICE.md)
