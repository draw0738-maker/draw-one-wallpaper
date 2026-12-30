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
    webItem.toolTip = "勾选后整窗显示淡壁纸，取消后网页与子智能体面板保持原色"
    menu.addItem(webItem)
    menu.addItem(.separator())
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
  func showContext(_ mode: Pane, canSplit: Bool = false, mini: Bool = false, agents: Bool = false, pending: Bool = false) {
    guard context != mode || self.canSplit != canSplit || self.mini != mini || self.agents != agents || self.pending != pending else { return }
    self.pending = pending
    self.mini = mini
    self.agents = agents
    context = mode
    self.canSplit = canSplit
    updateFootnote()
  }
  private func updateFootnote() {
    if mini {
      footnote.title = webWallpaper ? "浏览器小窗 · 整窗淡壁纸" : "浏览器小窗 · 小窗保持原色"
      return
    }
    if pending {
      footnote.title = webWallpaper ? "确认分栏中 · 整窗淡壁纸" : "确认分栏中 · 网页保持原色"
      return
    }
    switch context {
    case .webpage:
      let label = agents ? "子智能体" : "网页"
      if webWallpaper {
        footnote.title = label + " · 整窗淡壁纸"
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
                agents: reader.agents, pending: reader.awaitingLayout)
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
    save(key, to: file) { selection = style }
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
