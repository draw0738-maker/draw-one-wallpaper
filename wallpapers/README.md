# 壁纸目录

| 套装 | 白天 | 夜间 | 动画 |
| --- | --- | --- | --- |
| 鲸鱼娘 | [晨雾 PNG](../films/Day.png) | [暮蓝 PNG](../films/Night.png) | [日间 MP4](../films/Day.mp4) · [夜间 MP4](../films/Night.mp4) |

## 发布另一套壁纸

在本目录下为每套新图建立独立目录，例如 `wallpapers/ocean/`。放入 `Day.png`、`Night.png`，并在本页表格中增加链接。可以只发一张静态图。建议使用 16:9 构图，把人物或主体放在右侧，给左侧和中间的文字留出空间。请确认有公开分享素材的权限，并检查图片元数据。

只添加目录不会改变已有安装。v6.6.2 的阅读版与插画版共用 [films](../films/) 下的鲸鱼娘，尚无内置多套壁纸选择器。上传新图片不会自动生成配套开场。

## 用新壁纸制作开场

在一份独立的仓库副本中准备好 `films/Day.png` 和 `films/Night.png`。先备份原素材，再用自己的两张图替换副本中的这两个文件。仅制作动画才需要以下依赖。

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install numpy opencv-python-headless imageio-ffmpeg
python3 tools/render.py Day sample
python3 tools/render.py Day
python3 tools/render.py Night
```

预览和 MP4 生成在 `rendered/`。生成器按 16:9 处理，扫光起点针对鲸鱼娘的右侧眼睛设计，可按构图调整 [render.py](../tools/render.py) 里的 eye 坐标。已有同名 MP4 时会拒绝覆盖。确认效果后可将成片和原图一起放入新套装目录。

如要让这套图片成为自己构建版本的默认主题，还需把对应视频放进 `films/`。用带 libwebp_anim 的 FFmpeg 为两个视频分别制作备用 WebP，统一更新素材清单。以下操作仅在制作新套装的副本中进行。

```bash
for name in Day Night; do
  cp "rendered/$name.mp4" "films/$name.mp4"
  ffmpeg -y -i "films/$name.mp4" -vf scale=1920:1080 -an -c:v libwebp_anim -quality 88 -compression_level 3 -loop 1 "films/$name.webp"
done
shasum -a 256 films/{Day,Night}.{mp4,png,webp} > films/SHA256SUMS
python3 install.py check
```

备用播放器示例 `extras/whale-intro.mjs` 独立校验 WebP，集成该示例时需要同步更新其中的 digests。默认安装不会运行这个示例。已经安装的旧版本需要先卸载归档，再从新副本安装。
