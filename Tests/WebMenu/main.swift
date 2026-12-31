import AppKit
import SQLite3

// Exercise real file stamps, NSMenu actions and the layer output without
// reading desktop state or displaying a window.
#if !PREVIEW || !FIXTURE
#error("This check must run offscreen.")
#endif
func check(_ ok: Bool, _ message: String) {
  if !ok { print("FAIL", message); exit(1) }
}
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: root) }
let file = root.appendingPathComponent("state.sqlite")
var connection: OpaquePointer?
check(sqlite3_open(file.path, &connection) == SQLITE_OK, "open")
defer { sqlite3_close(connection) }
func sql(_ text: String) {
  check(sqlite3_exec(connection, text, nil, nil, nil) == SQLITE_OK, "fixture SQL")
}
sql("""
  CREATE TABLE settings(scope TEXT,key TEXT,value TEXT,PRIMARY KEY(scope,key)) WITHOUT ROWID;
  INSERT INTO settings VALUES
    ('electron-owner-atoms:signed-out','desktop-last-route-v1','{"route":"/local/demo"}'),
    ('electron-owner-atoms:signed-out','sidebar-width','240'),
    ('electron-owner-atoms:signed-out','app-shell:right-panel-width:v3','0.70'),
    ('atom','thread-tab-routes-v1:demo','{"routes":[{"kind":"browser","tabId":"b"},{"kind":"subagents","tabId":"s"},{"kind":"review","tabId":"d"},{"kind":"workspace-file","tabId":"f"},{"kind":"workspace-new-tab","tabId":"n","params":null}],"topology":{"layoutMode":"split","rightPanelFullWidth":false,"right":{"open":false,"activeTabId":"b"}}}');
  """)
func route(_ path: String) {
  sql("UPDATE settings SET value=json_set(value,'$.route','/local/\(path)') WHERE key='desktop-last-route-v1'")
}
func tab(_ tab: String, open: Bool = true) {
  sql("UPDATE settings SET value=json_set(value,'$.topology.right.open',\(open ? 1 : 0),'$.topology.right.activeTabId','\(tab)') WHERE scope='atom'")
}
let host = Target(number: 71, rect: CGRect(x: 0, y: 0, width: 1600, height: 900))
let menu = StyleMenu(directory: root)
let slider = menu.menu.items[5].view!.subviews.compactMap { $0 as? OpacitySlider }.first!
let paper = Wallpaper()
let reader = PaneReader(file: file)
menu.onOpacity = { paper.opacityPercent = $0 }
var palette = "Night"
var opens = 0
menu.onOpen = {
  opens += 1
  menu.syncLayout(reader, paper: paper, palette: palette, width: host.rect.width)
}
menu.onChange = { style in
  paper.webWallpaper = menu.webWallpaper
  paper.style = style
  menu.syncLayout(reader, paper: paper, palette: palette, width: host.rect.width)
}
func openMenu() {
  let before = opens
  menu.menu.delegate?.menuWillOpen?(menu.menu)
  check(opens == before + 1, "delegate")
}
func toggle(_ on: Bool) {
  if menu.webWallpaper != on { menu.menu.performActionForItem(at: 3) }
  check(menu.webWallpaper == on && paper.webWallpaper == on, "switch")
  check(StyleMenu(directory: root).webWallpaper == on, "saved choice")
}
func pixels(_ through: Bool, _ style: WallpaperStyle) {
  check(!paper.panel.isVisible, "offscreen")
  if !paper.visible {
    check(!through && style == .reading, "unexpected blank layer in \(palette) \(style) tint=\(through)")
    return
  }
  check(paper.modeShown == .webpage, "stale chat layer")
  let w = Int(host.rect.width), h = Int(host.rect.height)
  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  CATransaction.flush()
  paper.panel.contentView!.layer!.render(in: ctx)
  let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
  // The test split is 320 + 70% of the available span from the right.
  let edge = w - 320 - 504
  var left = 0, right = 0
  for y in 0..<h {
    for x in 0..<w {
      let alpha = Int(bytes[(y*w+x)*4+3])
      if x >= edge { right = max(right,alpha) } else { left = max(left,alpha) }
    }
  }
  check(left > 0, "left chat lost")
  let peak = (style == .reading ? 15 : 28) * menu.opacityPercent / 100
  check(through ? right > 0 && right <= peak : right == 0,
        "right peak \(right) in \(palette) \(style) tint=\(through)")
}
var groups = 0
for journal in ["DELETE","WAL"] {
  sql("PRAGMA journal_mode=\(journal)")
  for name in ["Day","Night"] {
    palette = name
    for style in WallpaperStyle.allCases {
      for id in ["b","s","n"] {
        for initial in [true,false] {
          route("demo")
          tab(id, open: false)
          menu.menu.performActionForItem(at: style == .reading ? 0 : 1)
          toggle(initial)
          check(reader.current(force: true) == .standard, "closed panel")
          paper.show(host,name,.standard)
          // The previous frame and menu still say chat when the panel opens.
          let oldDate = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate!
          tab(id)
          if journal == "DELETE" {
            try FileManager.default.setAttributes([.modificationDate: oldDate], ofItemAtPath: file.path)
          }
          openMenu()
          let label = id == "s" ? "子智能体" : (id == "n" ? "右侧标签" : "网页")
          check(menu.menu.items.last!.title.contains(label), "wrong label")
          check(reader.agents == (id == "s") && reader.placeholder == (id == "n"), "wrong surface")
          check(!reader.awaitingLayout && reader.split != nil, "confirmed split")
          pixels(initial, style)
          if !paper.visible { paper.show(host, name, .standard) }
          toggle(!initial)
          pixels(!initial, style)
          tab("pending")
          openMenu()
          check(reader.awaitingLayout && reader.split == nil, "unresolved tab")
          if !menu.webWallpaper { check(!paper.visible, "unknown tab must be clear") }
          tab(id)
          route("demo?tab=1#test")
          openMenu()
          check(!reader.awaitingLayout && reader.split != nil, "route suffix")
          route("demo/#section")
          check(reader.current(force:true) == .webpage, "fragment")
          tab("d")
          check(reader.current(force:true) == .reading, "document")
          groups += 1
        }
      }
    }
  }
}
// Keep the same active ID while the browser replaces the new-tab route.
// Changing opacity must not toggle web tint, even during this transition.
route("demo")
tab("n")
func replaceKind(_ kind: String) {
  sql("UPDATE settings SET value=json_set(value,'$.routes[4].kind','\(kind)') WHERE scope='atom'")
}
for name in ["Day", "Night"] {
  palette = name
  for style in WallpaperStyle.allCases {
    menu.menu.performActionForItem(at: style == .reading ? 0 : 1)
    for enabled in [false, true] {
      tab("f")
      check(reader.current(force:true) == .reading, "adjacent file")
      paper.show(host, name, .reading)
      tab("n")
      openMenu()
      toggle(enabled)
      for kind in ["workspace-new-tab", "browser", "workspace-new-tab"] {
        replaceKind(kind)
        let mode = reader.current(force:true)
        check(mode == .webpage && reader.split != nil && !reader.awaitingLayout, "tab replacement")
        paper.show(host, name, mode, split:reader.split)
        openMenu()
        let hint = kind == "browser" ? "网页" : "右侧标签"
        check(menu.menu.items.last!.title.hasPrefix(hint), "stale label")
        pixels(enabled, style)
        slider.integerValue = 200
        check(slider.sendAction(slider.action, to:slider.target), "slider action")
        check(menu.opacityPercent == 200 && menu.webWallpaper == enabled, "independent slider")
        pixels(enabled, style)
        menu.menu.performActionForItem(at: 6)
        check(menu.opacityPercent == 100 && menu.webWallpaper == enabled, "independent reset")
        pixels(enabled, style)
      }
      // Commit every change so the read-only connection sees it.
      sql("UPDATE settings SET value=json_set(value,'$.topology.rightPanelFullWidth',1) WHERE scope='atom'")
      openMenu()
      check(reader.split == nil && reader.placeholder, "full width placeholder")
      if enabled { pixels(true, style) } else { check(!paper.visible, "full width must be clear") }
      sql("UPDATE settings SET value=json_set(value,'$.topology.rightPanelFullWidth',0) WHERE scope='atom'")
    }
  }
}
sql(#"UPDATE settings SET value=json_insert(value,'$.routes[#]',json('{"kind":"workspace-file","tabId":"n"}')) WHERE scope='atom'"#)
openMenu()
check(reader.awaitingLayout && reader.split == nil && !reader.placeholder, "ambiguous active ID")
toggle(false)
check(!paper.visible, "ambiguous active ID must be clear")
sql("UPDATE settings SET value=json_remove(value,'$.routes[5]') WHERE scope='atom'")
tab("n", open:false)
check(reader.current(force:true) == .standard && reader.confirmedClosed && !reader.placeholder, "close right tab")
print("PASS right tab transitions, adjacent file, same ID, slider, reset, full width, duplicate and close")
route("demo")
tab("b")
check(reader.current(force:true,now:1) == .webpage, "initial browser")
route("new-thread")
check(reader.current(force:true,now:1.1) == .webpage && reader.split == nil, "no stale split")
check(reader.current(force:true,now:1.7) == .standard, "ordinary chat restored")
route("demo")
tab("b",open:false)
check(reader.current(force:true,now:2) == .standard && reader.confirmedClosed, "closed")
tab("b")
check(reader.current(now:2.6) == .webpage, "bounded cache refresh")
paper.hide()
print("PASS \(groups) menu groups, DELETE/WAL, both styles, day/night, right panel off zero pixels, on bounded, delayed tabs and route recovery")
