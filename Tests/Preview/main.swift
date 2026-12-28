import AppKit

// Offscreen fixture with synthetic text. No running Codex or screen capture required.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let previewURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
  .appendingPathComponent(".build/previews")
let paperLayer = Wallpaper()
let width: CGFloat = 1440
let height: CGFloat = 810
func render(_ night: Bool, _ style: WallpaperStyle) {
  let name = night ? "Night" : "Day"
  let label = name + "-" + style.rawValue
  let surface = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: 1440, pixelsHigh: 810, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  let context = NSGraphicsContext(bitmapImageRep: surface)!
  NSGraphicsContext.saveGraphicsState()
  let cg = context.cgContext
  cg.saveGState()
  cg.translateBy(x: 0, y: height)
  cg.scaleBy(x: 1, y: -1)
  NSGraphicsContext.current = NSGraphicsContext(cgContext: cg, flipped: true)
  func color(_ h: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(
      srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255,
      blue: CGFloat(h & 255) / 255, alpha: alpha)
  }
  let fg = color(night ? 0xe5ebf8 : 0x1c2433)
  let muted = color(night ? 0xabbad1 : 0x626c7e)
  let accent = color(night ? 0xb0c7ef : 0x415d9c)
  let line = color(night ? 0xd5e7ff : 0x202940, night ? 0.17 : 0.105)
  let paper = color(night ? 0x202534 : 0xfafcff, night ? 0.93 : 0.92)
  func box(
    _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ fill: NSColor,
    _ border: Bool = false
  ) {
    let p = NSBezierPath(
      roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
    fill.setFill()
    p.fill()
    if border {
      line.setStroke()
      p.lineWidth = 1
      p.stroke()
    }
  }
  func txt(
    _ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat = 15, _ c: NSColor? = nil,
    _ weight: NSFont.Weight = .regular
  ) {
    (s as NSString).draw(
      at: NSPoint(x: x, y: y),
      withAttributes: [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c ?? fg,
      ])
  }
  func icon(_ name: String, _ x: CGFloat, _ y: CGFloat, _ side: CGFloat = 16, _ c: NSColor? = nil) {
    guard let im = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return }
    let s = im.size
    let k = side / max(s.width, s.height)
    let rect = NSRect(
      x: x + (side - s.width * k) / 2, y: y + (side - s.height * k) / 2, width: s.width * k,
      height: s.height * k)
    cg.beginTransparencyLayer(auxiliaryInfo: nil)
    im.draw(
      in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    (c ?? muted).setFill()
    rect.fill(using: .sourceIn)
    cg.endTransparencyLayer()
  }
  box(0, 0, width, height, 0, color(night ? 0x141925 : 0xdfe8f8))
  box(0, 0, 270, height, 0, color(night ? 0x181d29 : 0xf3f5fc, 0.94))
  box(270, 0, 1, height, 0, line)
  for (j, col) in [0xff5f57, 0xfebb2e, 0x28c840].enumerated() {
    box(CGFloat(20 + j * 21), 19, 13, 13, 6.5, color(col))
  }
  icon("sidebar.left", 106, 16, 19)
  icon("arrow.left", 149, 17)
  icon("arrow.right", 182, 17, 16, line)
  txt("Codex", 19, 63, 19, fg, .semibold)
  icon("magnifyingglass", 231, 65, 18)
  for (i, item) in ["新对话", "拉取请求", "定时任务", "插件"].enumerated() {
    let y = CGFloat(104 + i * 36)
    icon(
      [
        "square.and.pencil", "chevron.left.forwardslash.chevron.right", "clock",
        "puzzlepiece.extension",
      ][i], 20, y, 18, fg)
    txt(item, 49, y - 2)
  }
  txt("项目", 20, 264, 13, muted)
  box(11, 292, 246, 35, 9, color(night ? 0x98add6 : 0x6983b7, night ? 0.18 : 0.12))
  icon("folder", 20, 300, 19, accent)
  txt("Whale Ink", 49, 299, 16, accent, .medium)
  for (j, s) in ["鲸鱼娘启动动画", "日夜主题预览", "调整壁纸明暗"].enumerated() {
    txt(s, 49, CGFloat(342 + j * 34), 14, muted)
  }
  txt("对话", 20, 464, 13, muted)
  txt("示例工作区", 20, 495, 14, muted)
  icon("gearshape", 21, 769, 19)
  txt("设置", 49, 767, 15, muted)

  txt("日夜主题预览", 308, 20, 16, fg, .medium)
  txt("Whale Ink", 430, 21, 15, muted)
  box(861, 94, 363, 55, 19, color(night ? 0x313a4d : 0xe4eafa, 0.97), true)
  txt("帮我检查这批数据，看看有没有缺失值。", 882, 110, 16)

  txt("数据核对结果", 415, 210, 20, fg, .semibold)
  txt("共检查 1,200 条示例记录，其中 8 条缺少带宽数据，已单独标记。", 415, 255, 16)
  let body = [
    ["分组", "记录数", "数据完整", "缺失数"], ["A 组", "480", "478", "2"], ["B 组", "420", "415", "5"],
    ["C 组", "300", "299", "1"], ["合计", "1,200", "1,192", "8"],
  ]
  for (j, row) in body.enumerated() {
    let y = CGFloat(307 + j * 42)
    if j == 0 { box(414, y - 8, 780, 38, 7, accent.withAlphaComponent(0.08)) }
    for (k, col) in row.enumerated() {
      txt(
        col, CGFloat([430, 624, 828, 1069][k]), y, 16, j == 0 ? muted : fg,
        j == 4 ? .semibold : .regular)
    }
    if j > 0 && j < 4 { box(416, y + 31, 774, 1, 0, line) }
  }
  txt("缺失项保留为空，方便后续复核。", 416, 522, 15, muted)
  box(388, 648, 932, 130, 24, paper, true)
  txt("随便说点什么", 410, 669, 16, muted)
  icon("plus", 409, 734, 18)
  icon("slider.horizontal.3", 449, 734, 18)
  txt("自定义", 477, 733, 14, muted)
  txt("Codex", 1179, 733, 14, muted)
  icon("chevron.down", 1230, 735, 13)
  box(1263, 724, 37, 37, 18.5, muted)
  icon("arrow.up", 1271, 732, 21, night ? color(0x202534) : .white)
  cg.restoreGState()
  NSGraphicsContext.restoreGraphicsState()
  paperLayer.sidebarWidth = 270
  paperLayer.style = style
  let bounds = CGRect(x: 0, y: 0, width: width, height: height)
  paperLayer.show(Target(number: 1, rect: bounds), name, .standard)
  precondition(paperLayer.visible && paperLayer.panel.contentView!.bounds == bounds)
  CATransaction.flush()
  paperLayer.panel.contentView!.layer!.render(in: cg)
  try! surface.representation(using: .png, properties: [:])!.write(
    to: previewURL.appendingPathComponent(label + ".png"))
}
for night in [false, true] {
  for style in WallpaperStyle.allCases { render(night, style) }
}
paperLayer.hide()
