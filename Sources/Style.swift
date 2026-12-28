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

final class StyleMenu: NSObject {
  let menu = NSMenu(title: "Whale Ink")
  private var status: NSStatusItem?
  private let file: URL
  private(set) var selection: WallpaperStyle
  var onChange: ((WallpaperStyle) -> Void)?

  init(directory: URL) {
    file = directory.appendingPathComponent("appearance-style")
    selection = .load(from: file)
    super.init()
    menu.autoenablesItems = false
    menu.addItem(withTitle: "鲸鱼娘 · 壁纸", action: nil, keyEquivalent: "").isEnabled = false
    for style in WallpaperStyle.allCases {
      let item = menu.addItem(
        withTitle: style.title, action: #selector(choose(_:)), keyEquivalent: "")
      item.representedObject = style.rawValue
      item.target = self
      item.toolTip = style == .reading ? "淡化壁纸，方便阅读文字" : "加强右侧原画，正文区保留淡化"
    }
    update()
  }
  private var context: Pane = .standard
  private var canSplit = false
  func showContext(_ mode: Pane, canSplit: Bool = false) {
    guard context != mode || self.canSplit != canSplit else { return }
    context = mode
    self.canSplit = canSplit
    updateTitle()
  }
  private func updateTitle() {
    let mode = context
    switch mode {
    case .webpage:
      menu.items[0].title =
        !canSplit ? "网页 · 已隐藏壁纸" : (selection == .illustration ? "网页原色 · 左侧显示插画" : "网页原色 · 左侧纯色")
    case .reading: menu.items[0].title = "文档 · 壁纸自动减淡"
    case .start: menu.items[0].title = "鲸鱼娘 · 新标签页"
    case .standard: menu.items[0].title = "鲸鱼娘 · 壁纸"
    }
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
    updateTitle()
    for item in menu.items {
      item.state = (item.representedObject as? String) == selection.rawValue ? .on : .off
    }
    status?.button?.toolTip = "鲸鱼娘 · " + selection.title
  }
  @objc private func choose(_ sender: NSMenuItem) {
    guard let key = sender.representedObject as? String, let style = WallpaperStyle(rawValue: key),
      style != selection
    else { return }
    do {
      try Data((key + "\n").utf8).write(to: file, options: .atomic)
      selection = style
      update()
      onChange?(style)
    } catch {
      let alert = NSAlert()
      alert.messageText = "无法保存壁纸选择，已保留原效果"
      alert.informativeText = error.localizedDescription
      alert.runModal()
    }
  }
}
