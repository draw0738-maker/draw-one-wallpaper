import AppKit

enum WallpaperStyle: String, CaseIterable {
  case reading, illustration

  var title: String {
    self == .reading ? "阅读版（默认）" : "插画版"
  }
  static func load(from url: URL) -> Self {
    guard let text = try? String(contentsOf: url, encoding: .utf8),
      let style = Self(rawValue: text.trimmingCharacters(in: .whitespacesAndNewlines))
    else { return .reading }
    return style
  }
}

// Keep drag handling within the menu. Preview every movement but commit
// once per drag. Keyboard and accessibility actions commit immediately.
final class OpacitySlider: NSSlider {
  private(set) var trackingDrag = false
  var finish: (() -> Void)?
  override func mouseDown(with event: NSEvent) {
    guard isEnabled, let window = window, let cell = cell as? NSSliderCell,
          !trackingDrag else { return }
    // A menu can consume subsequent drag events after NSSlider returns
    // from mouseDown. Own this gesture up to the release in this window.
    let start = doubleValue
    let knob = cell.knobRect(flipped: isFlipped)
    let point = convert(event.locationInWindow, from: nil)
    let offset = knob.contains(point) ? point.x - knob.midX : 0
    let margin = knob.width / 2
    let range = max(1, bounds.width - 2 * margin)
    func apply(_ n: Double) {
      let value = min(maxValue, max(minValue, n.rounded()))
      guard doubleValue != value else { return }
      doubleValue = value
      _ = sendAction(action, to: target)
    }
    func move(_ e: NSEvent) {
      let x = convert(e.locationInWindow, from: nil).x - offset
      let t = Double((x - bounds.minX - margin) / range)
      apply(minValue + (maxValue - minValue) * (userInterfaceLayoutDirection == .rightToLeft ? 1 - t : t))
    }
    trackingDrag = true
    defer { trackingDrag = false; finish?() }
    if !knob.contains(point) { move(event) }
    var moved = false
    while window.isVisible && self.window === window {
      guard let e = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp, .keyDown],
        until: Date(timeIntervalSinceNow: 0.16), inMode: .eventTracking, dequeue: true) else {
        if NSEvent.pressedMouseButtons & 1 == 0 { break }
        continue
      }
      if e.type == .keyDown {
        if e.keyCode == 53 { apply(start); break }
        continue
      }
      if e.type == .leftMouseUp && !moved && knob.contains(point) && e.locationInWindow == event.locationInWindow { break }
      moved = true
      move(e)
      if e.type == .leftMouseUp { break }
    }
  }
}

final class StyleMenu: NSObject, NSMenuDelegate {
  let menu = NSMenu(title: "Whale Ink")
  private let footnote = NSMenuItem(title: "", action: nil, keyEquivalent: "")
  private var status: NSStatusItem?
  private let file: URL
  private let webFile: URL
  private let webItem = NSMenuItem(
    title: "网页与子智能体透出壁纸", action: #selector(toggleWeb), keyEquivalent: "")
  private(set) var webWallpaper: Bool
  private(set) var selection: WallpaperStyle
  var onChange: ((WallpaperStyle) -> Void)?
  private let slider = OpacitySlider(frame: NSRect(x: 14, y: 23, width: 222, height: 22))
  private let readout = NSTextField(labelWithString: "")
  private let reset = NSMenuItem(title: "恢复当前模式默认浓度", action: #selector(resetOpacity), keyEquivalent: "")
  private var stored: [WallpaperStyle: Int] = [:]
  private(set) var opacityPercent = 100
  var onOpacity: ((Int) -> Void)?
  private func opacityFile(_ style: WallpaperStyle) -> URL {
    file.deletingLastPathComponent().appendingPathComponent("opacity-" + style.rawValue)
  }
  private func addOpacityControls() {
    for style in WallpaperStyle.allCases {
      let raw = try? String(contentsOf: opacityFile(style), encoding: .utf8)
      let n = raw.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 100
      stored[style] = (0...200).contains(n) ? n : 100
    }
    opacityPercent = stored[selection] ?? 100
    let group = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: 76))
    func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat,
               _ align: NSTextAlignment = .left, heading: Bool = false) {
      let item = NSTextField(labelWithString: text)
      item.frame = NSRect(x: x, y: y, width: w, height: 18)
      item.alignment = align
      item.font = .systemFont(ofSize: heading ? 13 : 11, weight: heading ? .medium : .regular)
      item.textColor = heading ? .labelColor : .secondaryLabelColor
      group.addSubview(item)
    }
    label("壁纸透明度", 15, 50, 106, heading: true)
    readout.frame = NSRect(x: 122, y: 50, width: 113, height: 18)
    readout.alignment = .right
    readout.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    group.addSubview(readout)
    label("全透明", 15, 2, 60)
    label("默认", 95, 2, 60, .center)
    label("2.00×", 182, 2, 53, .right)
    slider.minValue = 0
    slider.maxValue = 200
    slider.isContinuous = true
    slider.altIncrementValue = 5
    slider.target = self
    slider.action = #selector(adjustOpacity(_:))
    slider.finish = { [weak self] in self?.commitOpacity() }
    slider.toolTip = "向左更透明，向右更浓，最高 2.00×。1.00× 保留原效果，两个模式分别记忆。"
    group.addSubview(slider)
    let control = NSMenuItem(title: "壁纸透明度", action: nil, keyEquivalent: "")
    control.view = group
    menu.addItem(control)
    reset.target = self
    reset.image = NSImage(systemSymbolName: "arrow.counterclockwise", accessibilityDescription: "恢复默认")
    menu.addItem(reset)
    menu.addItem(.separator())
    refreshOpacity()
  }
  private func refreshOpacity() {
    if !slider.trackingDrag { slider.integerValue = opacityPercent }
    let mode = selection == .reading ? "阅读版" : "插画版"
    let amount = String(format: "%.2f×", Double(opacityPercent) / 100)
    readout.stringValue = (opacityPercent == 100 ? "默认 " : "浓度 ") + amount
    slider.setAccessibilityLabel(mode + "壁纸浓度，默认 100")
    reset.isEnabled = opacityPercent != 100
    reset.title = "恢复" + mode + "默认浓度"
  }
  private func previewOpacity(_ n: Int) {
    guard n != opacityPercent else { return }
    opacityPercent = n
    refreshOpacity()
    updateFootnote()
    onOpacity?(n)
  }
  private func commitOpacity() {
    let old = stored[selection] ?? 100
    guard old != opacityPercent else { return }
    do {
      try Data(("\(opacityPercent)\n").utf8).write(to: opacityFile(selection), options: .atomic)
      stored[selection] = opacityPercent
    } catch {
      previewOpacity(old)
      footnote.title = "保存失败 · 已恢复原浓度"
      note("opacity preference write failed")
    }
  }
  @objc private func adjustOpacity(_ sender: NSSlider) {
    previewOpacity(Int(sender.doubleValue.rounded()))
    if !slider.trackingDrag { commitOpacity() }
  }
  @objc private func resetOpacity() {
    previewOpacity(100)
    commitOpacity()
  }
  var onOpen: (() -> Void)?
  func menuWillOpen(_ menu: NSMenu) { onOpen?() }

  init(directory: URL) {
    file = directory.appendingPathComponent("appearance-style")
    selection = .load(from: file)
    webFile = directory.appendingPathComponent("web-wallpaper")
    webWallpaper = (try? Data(contentsOf: webFile)) == Data("on\n".utf8)
    super.init()
    menu.delegate = self
    menu.autoenablesItems = false
    for style in WallpaperStyle.allCases {
      let item = menu.addItem(
        withTitle: style.title, action: #selector(choose(_:)), keyEquivalent: "")
      item.representedObject = style.rawValue
      item.target = self
      item.toolTip = style == .reading ? "淡化壁纸，方便阅读文字" : "加强右侧原画，正文区保留淡化"
    }
    menu.addItem(.separator())
    webItem.target = self
    webItem.toolTip = "勾选后整窗显示淡壁纸，取消后网页与子智能体面板保持原色。右侧新标签页也跟随此开关。"
    menu.addItem(webItem)
    menu.addItem(.separator())
    addOpacityControls()
    footnote.isEnabled = false
    footnote.image = NSImage(systemSymbolName: "info.circle", accessibilityDescription: "当前状态")
    menu.addItem(footnote)
    update()
  }
  private var context: Pane = .standard
  private var canSplit = false
  private var mini = false
  private var agents = false
  private var pending = false
  private var placeholder = false
  func showContext(_ mode: Pane, canSplit: Bool = false, mini: Bool = false, agents: Bool = false,
                   pending: Bool = false, placeholder: Bool = false) {
    guard context != mode || self.canSplit != canSplit || self.mini != mini || self.agents != agents
      || self.pending != pending || self.placeholder != placeholder else { return }
    self.pending = pending
    self.placeholder = placeholder
    self.mini = mini
    self.agents = agents
    context = mode
    self.canSplit = canSplit
    updateFootnote()
  }
  private func updateFootnote() {
    if opacityPercent == 0 {
      footnote.title = "壁纸全透明 · 拖动滑块恢复"
      return
    }
    let webEffect = opacityPercent > 100 ? "整窗增强壁纸" : "整窗淡壁纸"
    if mini {
      footnote.title = webWallpaper ? "浏览器小窗 · " + webEffect : "浏览器小窗 · 小窗保持原色"
      return
    }
    if pending {
      footnote.title = webWallpaper ? "确认分栏中 · " + webEffect : "确认分栏中 · 网页保持原色"
      return
    }
    switch context {
    case .webpage:
      let label = agents ? "子智能体" : (placeholder ? "右侧标签" : "网页")
      if webWallpaper {
        footnote.title = label + " · " + webEffect
        return
      }
      footnote.title = !canSplit ? label + " · 已隐藏壁纸" :
        label + "原色 · " + (selection == .illustration ? "左侧显示插画" : "左侧纯色")
    case .reading: footnote.title = "文档 · 壁纸自动减淡"
    case .start: footnote.title = "新标签页 · 壁纸已开启"
    case .standard: footnote.title = "聊天 · 壁纸已开启"
    }
  }
  @discardableResult
  func syncLayout(_ reader: PaneReader, paper: Wallpaper, palette: String, width: CGFloat) -> Pane {
    let mode = reader.current(force: true)
    if mode == .webpage { paper.protectWeb(palette, split: reader.split) }
    showContext(mode, canSplit: (reader.split?.width(in: width) ?? 0) > 0,
                agents: reader.agents, pending: reader.awaitingLayout, placeholder: reader.placeholder)
    return mode
  }
  func display(_ enabled: Bool) {
    if enabled && status == nil {
      let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      if let image = NSImage(systemSymbolName: "water.waves", accessibilityDescription: "鲸鱼娘壁纸") {
        item.button?.image = image
      } else {
        item.button?.title = "鲸"
      }
      item.menu = menu
      status = item
      update()
      note("style menu ready " + selection.rawValue)
    } else if !enabled, let item = status {
      NSStatusBar.system.removeStatusItem(item)
      status = nil
    }
  }
  private func update() {
    updateFootnote()
    webItem.state = webWallpaper ? .on : .off
    for item in menu.items where item.representedObject != nil {
      item.state = (item.representedObject as? String) == selection.rawValue ? .on : .off
    }
    status?.button?.toolTip = "鲸鱼娘 · " + selection.title
  }
  @objc private func toggleWeb() {
    save(webWallpaper ? "off" : "on", to: webFile) { webWallpaper.toggle() }
  }
  @objc private func choose(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String, let style = WallpaperStyle(rawValue: key),
      style != selection
    else { return }
    save(key, to: file) {
      selection = style
      opacityPercent = stored[style] ?? 100
      refreshOpacity()
    }
  }
  private func save(_ key: String, to url: URL, apply: () -> Void) {
    do {
      try Data((key + "\n").utf8).write(to: url, options: .atomic)
      apply()
      update()
      onChange?(selection)
    } catch {
      let alert = NSAlert()
      alert.messageText = "无法保存壁纸选择，已保留原效果"
      alert.informativeText = error.localizedDescription
      alert.runModal()
    }
  }
}
