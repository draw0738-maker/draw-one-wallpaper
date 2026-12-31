import AVFoundation
import AppKit
import SQLite3

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func require(_ b: Bool, _ s: String) {
  if !b {
    note("FAIL " + s)
    exit(1)
  }
}
var db: OpaquePointer?
require(sqlite3_open(":memory:", &db) == SQLITE_OK, "layout database")
let fixtureDB = db!
func sql(_ text: String) {
  require(sqlite3_exec(fixtureDB, text, nil, nil, nil) == SQLITE_OK, "fixture")
}
sql("CREATE TABLE settings(scope TEXT,key TEXT,value TEXT,PRIMARY KEY(scope,key)) WITHOUT ROWID")
sql(
  #"INSERT INTO settings VALUES ('electron-owner-atoms:signed-out','desktop-last-route-v1','{"route":"/local/fixture"}')"#
)
sql(
  #"INSERT INTO settings VALUES ('atom','thread-tab-routes-v1:fixture','{"routes":[{"kind":"browser","tabId":"w"},{"kind":"workspace-new-tab","tabId":"s"},{"kind":"review","tabId":"r"},{"kind":"text-file-editor","tabId":"f"},{"kind":"workspace-file","tabId":"d"},{"kind":"artifact","tabId":"a"},{"kind":"subagents","tabId":"c"}],"topology":{"right":{"open":true,"activeTabId":"w"}}}')"#
)
for _ in 0..<20 {
  for (tab, want) in [
    ("w", Pane.webpage), ("s", Pane.webpage), ("r", Pane.reading), ("f", Pane.reading),
    ("d", Pane.reading), ("a", Pane.reading), ("c", Pane.webpage),
  ] {
    sql(
      "UPDATE settings SET value=json_set(value,'$.topology.right.activeTabId','\(tab)') WHERE scope='atom'"
    )
    let tabState = PaneReader.read(fixtureDB)
    require(tabState?.mode == want && tabState?.agents == (tab == "c")
      && tabState?.placeholder == (tab == "s") && tabState?.pending == false, "tab classification")
  }
}
sql(
  "UPDATE settings SET value=json_set(value,'$.topology.right.open',0,'$.topology.right.activeTabId','w') WHERE scope='atom'"
)
require(PaneReader.read(fixtureDB)?.mode == Pane.standard
  && PaneReader.read(fixtureDB)?.closed == true, "closed browser")
sql(
  "UPDATE settings SET value=json_set(value,'$.topology.right.open',1,'$.topology.layoutMode','split','$.topology.rightPanelFullWidth',0) WHERE scope='atom'"
)
require(PaneReader.read(fixtureDB)?.split == nil, "no saved width")
sql(
  "INSERT INTO settings VALUES('electron-owner-atoms:signed-out','app-shell:right-panel-width:v3','0.5')"
)
require(PaneReader.read(fixtureDB)?.split?.ratio == 0.5, "normalized split")
for bad in ["-0.1", "1.2", "true", "null", "invalid", "1e999"] {
  sql("UPDATE settings SET value='\(bad)' WHERE key='app-shell:right-panel-width:v3'")
  require(
    PaneReader.read(fixtureDB)?.mode == .webpage && PaneReader.read(fixtureDB)?.split == nil,
    "invalid ratio")
}
sql("UPDATE settings SET value='0.4' WHERE key='app-shell:right-panel-width:v3'")
for change in [
  "'$.topology.layoutMode','full'", "'$.topology.rightPanelFullWidth',1",
  "'$.topology.selectedSurface','content'",
] {
  sql("SAVEPOINT layout")
  sql("UPDATE settings SET value=json_set(value,\(change)) WHERE scope='atom'")
  require(PaneReader.read(fixtureDB)?.split == nil, "full or reversed layout")
  sql("ROLLBACK TO layout")
  sql("RELEASE layout")
}
require(PaneReader.read(fixtureDB)?.split?.ratio == 0.4, "restore split")
sql("INSERT INTO settings VALUES('electron-owner-atoms:signed-out','sidebar-width','294')")
require(PaneReader.read(fixtureDB)?.sidebar == 294, "sidebar preference")
require(PaneReader.read(fixtureDB)?.measured == true, "verified sidebar width")
sql("UPDATE settings SET value='-999' WHERE key='sidebar-width'")
require(PaneReader.read(fixtureDB)?.sidebar == 280, "invalid sidebar preference")
require(PaneReader.read(fixtureDB)?.measured == false, "fallback is not a measured sidebar")
require(PaneReader.read(fixtureDB)?.split?.sidebar == 0, "invalid width cannot enlarge web mask")
sql("UPDATE settings SET value='240' WHERE key='sidebar-width'")
sql("UPDATE settings SET value='0.979' WHERE key='app-shell:right-panel-width:v3'")
let narrowLayout = PaneReader.read(fixtureDB)!
require(
  narrowLayout.split?.sidebar == 240 && narrowLayout.sidebar == 240, "sidebar reaches initial split"
)
sql("UPDATE settings SET value=json_set(value,'$.topology.right.activeTabId','c') WHERE scope='atom'")
let agentsState = PaneReader.read(fixtureDB)!
require(agentsState.agents && agentsState.mode == .webpage && agentsState.split == narrowLayout.split,
  "subagents must protect the same split as a web tab")
sql("UPDATE settings SET value=json_set(value,'$.topology.rightPanelFullWidth',1) WHERE scope='atom'")
require(PaneReader.read(fixtureDB)?.split == nil && PaneReader.read(fixtureDB)?.agents == true,
  "full-width subagents")
sql("UPDATE settings SET value=json_set(value,'$.topology.right.open',0) WHERE scope='atom'")
require(PaneReader.read(fixtureDB)?.mode == .standard && PaneReader.read(fixtureDB)?.agents == false,
  "closed subagents")
sqlite3_close(fixtureDB)
note("PASS 140 web/right-tab/reading/standard changes and closed browser")
let tracker = Tracker()
let screens = [
  CGRect(x: 0, y: 0, width: 2560, height: 1440), CGRect(x: -1920, y: 0, width: 1920, height: 1080),
  CGRect(x: 1440, y: 0, width: 1440, height: 900),
]
for s in screens {
  for size in [
    CGSize(width: 1436, height: 987), CGSize(width: 1239, height: 839),
    CGSize(width: 2306, height: 1320), CGSize(width: 701, height: 610),
  ] {
    let w = CGRect(
      x: s.midX - size.width / 2, y: s.midY - size.height / 2, width: size.width,
      height: size.height)
    let crop = artBox(w.size)
    require(
      crop.maxX == w.width && crop.minX + crop.width * 0.954 > 0
        && crop.minY + crop.height * 0.54 < w.height, "eye crop")
  }
}
note("PASS 3 displays x 4 shapes, right aligned art")
let art = Wallpaper()
art.panel.alphaValue = 0.01
// Render our own layer tree only. Every pixel in the simulated web view
// must be transparent, including any blue tint behind the illustration.
func checkSplitPixels(_ target: Target, _ layout: WebSplit) {
  let width = Int(target.rect.width)
  let height = Int(target.rect.height)
  let ctx = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  CATransaction.flush()
  art.panel.contentView!.layer!.render(in: ctx)
  let edge = Int(layout.width(in: target.rect.width))
  if edge > 0 {
    require(art.art.frame.size == artBox(target.rect.size).size, "full artwork dimensions")
    require(art.trim.frame.height == target.rect.height, "full-height clip")
    require(abs(art.art.frame.maxX - CGFloat(edge)) < 0.01, "right edge aligned")
  }
  let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
  var marked = 0
  var sidebarPixels = 0
  for y in 0..<height {
    for x in 0..<width where pixels[(y * width + x) * 4 + 3] != 0 {
      require(x < edge, "web pixels changed")
      if x < Int(floor(layout.inset)) {
        sidebarPixels += 1
        require(pixels[(y * width + x) * 4 + 3] <= 32, "muted sidebar")
      }
      require(pixels[(y * width + x) * 4 + 3] <= 47, "split alpha cap")
      marked += 1
    }
  }
  require(edge == 0 ? marked == 0 : marked - sidebarPixels > 1000, "chat artwork")
  if edge > 0 && layout.inset > 160 {
    require(sidebarPixels > 1000, "visible sidebar texture")
  }
}

func navigationTests(_ name: String) {
  let w: CGFloat = 2287
  let sidebar: CGFloat = 294
  let target = Target(number: 1, rect: CGRect(x: 0, y: 0, width: w, height: 1289))
  let saved = WebSplit(0.736)!
  var state = PaneGuard()
  @discardableResult
  func update(
    _ time: Double, _ x: CGFloat? = nil, y: CGFloat = 500,
    mode: Pane = .webpage, split: WebSplit? = saved
  ) -> WebSplit? {
    let result = state.resolve(
      mode, split: mode == .webpage ? split : nil, width: w,
      sidebar: sidebar, pointer: x.map { CGPoint(x: $0, y: y) }, now: time, cursor: .resize)
    if result.waiting { art.suspend() } else { art.show(target, name, mode, split: result.split) }
    if !result.waiting && result.split != nil {
      let full = artBox(target.rect.size)
      require(
        art.art.frame.size == full.size && art.art.frame.minY == full.minY,
        "drag does not zoom or shift vertically")
      require(
        abs(art.art.frame.maxX - art.trim.frame.maxX) < 0.01,
        "portrait follows mask")
    }
    return result.split
  }
  var longPress = PaneGuard()
  for t in [0.0, 0.9, 1.4, 1.5, 2.0] {
    let result = longPress.resolve(
      .standard, split: nil, width: w, sidebar: sidebar,
      pointer: t < 1.5 ? CGPoint(x: 120, y: 540) : nil, now: t)
    require(result.waiting, "protect delayed switch after long press")
  }
  require(
    !longPress.resolve(
      .standard, split: nil, width: w, sidebar: sidebar,
      pointer: nil, now: 2.4
    ).waiting, "finish navigation after long press")
  update(0, mode: .standard)
  let id = art.panel.windowNumber
  let hides = art.hideCount
  update(0.2, 600, mode: .standard)
  update(0.3, mode: .standard)
  require(art.trim.opacity == 1, "chat click stable")
  update(1, 130, mode: .standard)
  update(1.05, mode: .standard)
  update(1.55, mode: .standard)
  require(art.trim.opacity == 0 && art.visible, "shield old wallpaper during delayed navigation")
  update(1.58)
  let start = update(1.85)!
  require(
    art.trim.opacity == 1 && art.hideCount == hides && art.panel.windowNumber == id,
    "same panel after navigation")
  checkSplitPixels(target, start)
  update(2, 1630)
  update(2.1, 1820)
  require(update(2.2) == start, "selection within web content")
  update(3, saved.divider(w, sidebar))
  for x in stride(from: 940, through: 620, by: -20) {
    let split = update(3.1, CGFloat(x))!
    require(abs(art.trim.frame.maxX - CGFloat(x) + 48) <= 1, "following drag left")
    require(split.inset == sidebar, "sidebar calibrated")
  }
  checkSplitPixels(target, update(3.3, 615)!)
  update(3.4, 420)
  update(3.5, 310)
  require(!art.visible, "full browser while held")
  update(3.6)
  state.cancelPress()
  update(4, split: nil)
  update(5)
  update(8.9)
  require(!art.visible, "no rebound after release and stale width")
  update(9, w - 56, y: 23)
  update(9.05)
  let restored = update(9.9)!
  require(art.trim.frame.maxX <= sidebar + 320, "restore at minimum chat")
  checkSplitPixels(target, restored)
  update(10, 614)
  for x in stride(from: 650, through: 1540, by: 10) {
    update(10.1, CGFloat(x))
    require(abs(art.trim.frame.maxX - CGFloat(x) + 48) <= 1, "following drag right")
  }
  let held = update(10.6)!
  require(update(16) == held && art.trim.frame.maxX > 1480, "ignore stale fraction")
  checkSplitPixels(target, held)
  let confirmed = update(17, split: WebSplit(427.0 / 1353))!
  require(abs(confirmed.width(in: w) - held.width(in: w)) <= 1, "persist without jumping")
  update(18, 1540, split: confirmed)
  update(18.1, 985, split: confirmed)
  let final = update(18.3, split: confirmed)!
  require(abs(final.width(in: w) - 937) <= 1, "second drag")
  checkSplitPixels(target, final)
  for i in 0..<60 {
    require(update(19 + Double(i) / 60, split: final) == final, "scroll stability")
  }
  update(20, 900, y: 20)
  update(20.1, mode: .standard)
  update(20.2, mode: .standard)
  require(art.trim.opacity == 0, "intermediate chat protected")
  update(21, mode: .standard)
  require(art.trim.opacity == 1 && art.trim.frame.size == target.rect.size, "chat restored")
  note(
    "PASS navigation delay, bidirectional divider, collapse, stale release, restore, scroll " + name
  )
}

func reversalTests(_ name: String) {
  let target = Target(number: 1, rect: CGRect(x: 0, y: 0, width: 2138, height: 1289))
  let sidebar: CGFloat = 294
  let old = WebSplit(0.8)!
  var guardState = PaneGuard()
  var tick = 0.0
  @discardableResult
  func move(_ x: CGFloat?, _ expectedEdge: CGFloat?, _ ratio: WebSplit? = nil) -> WebSplit? {
    tick += 0.02
    let step = guardState.resolve(
      .webpage, split: ratio ?? old, width: target.rect.width,
      sidebar: sidebar, pointer: x.map { CGPoint(x: $0, y: 440) }, now: tick, cursor: .resize)
    art.show(target, name, .webpage, split: step.split)
    if let edge = expectedEdge {
      require(art.visible && abs(art.trim.frame.maxX - edge + 48) < 1.1, "split clamp or reversal")
      require(art.art.frame.size == artBox(target.rect.size).size, "preserve whole-window size")
    } else {
      require(!art.visible, "fold at half minimum")
    }
    return step.split
  }
  // The host reopened at the rightmost stop with a stale saved ratio.
  var state = PaneGuard()
  let initial = state.resolve(
    .webpage, split: WebSplit(1), width: 2138,
    sidebar: sidebar, pointer: nil, now: 0)
  require(initial.split != nil, "minimum split remains visible on startup")
  guardState = state
  _ = guardState.resolve(
    .webpage, split: old, width: 2138, sidebar: sidebar,
    pointer: CGPoint(x: 1818, y: 440), now: 0.01, cursor: .resize)
  move(1450, 1450)
  move(1160, 1160)
  move(614, 614)
  let narrow = move(576, 614)!
  checkSplitPixels(target, narrow)
  move(474, 614)
  move(455, 614)
  move(430, nil)
  move(600, 614)
  move(980, 980)
  move(576, 614)
  move(nil, 614)
  tick += 5
  move(nil, 614)
  move(614, 614)
  move(1190, 1190)
  let expanded = move(1620, 1620)!
  checkSplitPixels(target, expanded)
  move(nil, 1620)
  let wideSize = art.art.frame.size
  let smaller = Target(number: 1, rect: CGRect(x: 0, y: 0, width: 1500, height: 900))
  art.show(smaller, name, .webpage, split: expanded)
  require(
    art.art.frame.size == artBox(smaller.rect.size).size && art.art.frame.width < wideSize.width
      && art.art.frame.height < wideSize.height,
    "outer window resizes artwork proportionally")
  checkSplitPixels(smaller, expanded)
  state = PaneGuard()
  func right(_ time: Double, _ mode: Pane, _ x: CGFloat? = nil, _ y: CGFloat = 400) -> WebSplit? {
    state.resolve(
      mode, split: mode == .webpage ? old : nil, width: 2138,
      sidebar: sidebar, pointer: x.map { CGPoint(x: $0, y: y) }, now: time, cursor: .resize
    ).split
  }
  _ = right(1, .webpage, old.divider(2138, 294))
  _ = right(1.5, .webpage, 2070)
  _ = right(1.6, .webpage)
  _ = right(2, .standard)
  _ = right(3, .standard, 2110, 24)
  _ = right(3.1, .standard)
  _ = right(3.5, .webpage)
  require(right(4, .webpage)?.width(in: 2138) == 1770, "reopen at last right stop")
  _ = right(5, .webpage, 1818)
  require(right(5.1, .webpage, 1100)?.width(in: 2138) == 1052, "regrab after reopening")
  note("PASS split reversal, both stops, delayed save, sidebar, host resize " + name)
}

// Compare rendered pixels on either side of the sidebar boundary. A second
// stationary crop would fail both the motion and the seam checks.
func continuousArtworkTests(_ name: String) {
  let w = 1440
  let h = 810
  let left = 270
  let shift = 64
  let target = Target(number: 1, rect: CGRect(x: 0, y: 0, width: w, height: h))
  func sample(_ edge: Int) -> [UInt32] {
    var split = WebSplit(Double(w - 320 - edge) / Double(w - left - 640))!
    split.sidebar = CGFloat(left)
    split.inset = CGFloat(left)
    art.show(target, name, .webpage, split: split)
    require(
      art.trim.frame.minX == 0 && art.art.frame.minX + art.density.frame.minX == 0,
      "no independent sidebar crop")
    require(art.trim.frame.width == art.density.frame.width, "mask spans sidebar and chat")
    require(art.art.frame.maxX == CGFloat(edge - 48), "exact test edge")
    let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    CATransaction.flush()
    art.panel.contentView!.layer!.render(in: ctx)
    return Array(
      UnsafeBufferPointer(start: ctx.data!.assumingMemoryBound(to: UInt32.self), count: w * h))
  }
  let first = sample(670)
  let second = sample(670 + shift)
  var different = 0
  var mismatches = 0
  var crossing = 0
  for y in 100..<700 {
    for x in 15..<left + 8 {
      let i = y * w + x
      if first[i] != second[i] { different += 1 }
      if x < left && x + shift >= left && first[i] != 0 { crossing += 1 }
      if x + shift < left + 44 && first[i] != second[i + shift] { mismatches += 1 }
    }
  }
  note("sidebar motion \(name) changed=\(different) crossing=\(crossing) mismatch=\(mismatches)")
  require(
    different > 1000 && crossing > 1000 && mismatches < 200,
    "same image translates from sidebar into chat")
  require(sample(670) == first, "reversing drag restores original pixels")
  note("PASS continuous artwork across sidebar and chat " + name)
}

// Exercise the production path from saved layout through the first paint.
// A check against split.width alone cannot catch a wrong sidebar origin.
func sidebarAlignmentTests(_ name: String) {
  let wide: CGFloat = 2264
  let target = Target(number: 1, rect: CGRect(x: 0, y: 0, width: wide, height: 1236))
  var state = PaneGuard()
  @discardableResult
  func step(
    _ now: Double, _ x: CGFloat? = nil, _ y: CGFloat = 380, role: PointerRole = .ordinary,
    mode: Pane = .webpage
  ) -> WebSplit? {
    let result = state.resolve(
      mode, split: mode == .webpage ? narrowLayout.split : nil, width: wide,
      sidebar: narrowLayout.sidebar, pointer: x.map { CGPoint(x: $0, y: y) }, now: now, cursor: role
    )
    if result.waiting { art.suspend() } else { art.show(target, name, mode, split: result.split) }
    return result.split
  }
  func verify(_ now: Double, expanded: Bool) {
    let split = step(now)!
    // Independent reference geometry for 240 / 349 / 1675 pt panes.
    let separator: CGFloat = expanded ? 589 : 354
    let eye = art.art.frame.minX + art.art.frame.width * 0.954
    require(art.visible && art.trim.opacity == 1, "split visible after navigation")
    require(
      art.art.frame.maxX == separator - (expanded ? 8 : 48)
        && art.art.frame.size == artBox(target.rect.size).size,
      "correct origin with full-size art")
    require(eye > (expanded ? 240 : 0) && eye < separator, "eye inside actual chat")
    require(art.trim.frame.maxX < separator, "no web overlap")
    checkSplitPixels(target, split)
  }
  verify(0, expanded: true)
  step(1, 130)
  step(1.1)
  verify(2, expanded: true)
  step(3, 800, 22)
  step(3.1)
  verify(4, expanded: true)
  step(5, 104, 22)
  step(5.1)
  verify(6, expanded: false)
  step(7, 820, 22)
  step(7.1)
  verify(8, expanded: false)
  step(9, 104, 22)
  step(9.1)
  verify(10, expanded: true)
  step(11, 104, 22)
  step(11.1, 170, 28)
  step(11.2)
  verify(12, expanded: true)
  step(13, 104, 22)
  state.cancelPress()
  verify(14, expanded: true)
  step(15, 354, 380, role: .resize)
  step(15.1, 470, 380, role: .resize)
  step(15.2)
  step(16, 790, 22)
  step(16.1)
  verify(17, expanded: false)
  step(18, 589, 380, role: .resize)
  step(18.1, 700, 380, role: .resize)
  step(18.2)
  step(19, 110)
  step(19.1)
  verify(20, expanded: true)
  step(21, mode: .standard)
  step(22, mode: .standard)
  verify(23, expanded: true)
  art.webWallpaper = true
  require(art.trim.frame.width == wide, "web switch covers full window")
  art.webWallpaper = false
  verify(24, expanded: true)
  var count = 0
  for sidebar: CGFloat in [180, 240, 293.875, 360, 520, 620] {
    for w: CGFloat in [1280, 1440, 1889, 2264, 2800] {
      for r: CGFloat in [0, 0.2, 0.5, 0.8, 0.979, 1] {
        var stored = WebSplit(Double(r))!
        stored.useSavedSidebar(sidebar)
        var fresh = PaneGuard()
        let rendered = fresh.resolve(
          .webpage, split: stored, width: w, sidebar: sidebar, pointer: nil, now: 0
        ).split!
        let divider = sidebar + 320 + (1 - r) * (w - sidebar - 640)
        let actual = rendered.width(in: w)
        require(
          actual <= divider && abs(divider - actual - 8) < 1.001 && rendered.inset == sidebar,
          "first paint must include sidebar")
        count += 1
      }
    }
  }
  note(
    "PASS sidebar alignment, first paint, navigation, hide/show, regrab and web toggle, cases=\(count) "
      + name)
}

// Compare independent divider coordinates with the displayed layer after
// moving the host, switching tasks and returning with another saved split.
func windowMoveTests(_ name: String) {
  var state = PaneGuard()
  var origin = CGPoint(x: 90, y: 40)
  let wide: CGFloat = 2303
  var saved = WebSplit(0.7130574472759227)!
  saved.useSavedSidebar(240)
  let title = CGPoint(x: 460, y: 22)
  let task = CGPoint(x: 122, y: 400)
  var time = 0.0
  @discardableResult
  func draw(
    _ p: CGPoint? = nil, _ divider: CGFloat? = nil, _ role: PointerRole = .ordinary,
    _ mode: Pane = .webpage
  ) -> WebSplit? {
    time += 0.02
    let reply = state.resolve(
      mode, split: mode == .webpage ? saved : nil, width: wide, sidebar: 240, pointer: p, now: time,
      cursor: role, windowOrigin: origin)
    let t = Target(number: 1, rect: CGRect(origin: origin, size: CGSize(width: wide, height: 1355)))
    if reply.waiting { art.suspend() } else { art.show(t, name, mode, split: reply.split) }
    if let expected = divider {
      require(
        !reply.waiting && art.visible && art.trim.opacity == 1, "moving window never suppresses art"
      )
      require(
        art.panel.frame == t.rect && art.art.frame.size == artBox(t.rect.size).size,
        "host and artwork must follow together")
      let gap = expected - art.trim.frame.maxX
      require(gap >= 7.99 && gap < 9.01, "right margin after moving and returning")
    }
    return reply.split
  }
  draw(nil, 968)
  draw(CGPoint(x: 968, y: 400), 968, .resize)
  draw(CGPoint(x: 1100, y: 400), 1100, .resize)
  draw(nil, 1100)
  // Keep the unsaved ratio when the pointer drags the whole title bar.
  for i in 0..<20 {
    draw(title, 1100)
    origin.x = [110, 1540, 1350, -170, 90][i % 5]
    origin.y = [50, 24, 90, -100, 40][i % 5]
    draw(title, 1100)
    draw(nil, 1100)
  }
  for i in 0..<20 {
    draw(task)
    draw(nil, nil, .ordinary, .standard)
    time += 1
    draw(nil, nil, .ordinary, .standard)
    draw(task, nil, .ordinary, .standard)
    saved = WebSplit(i % 2 == 0 ? 0.979 : 0.7130574472759227)!
    saved.useSavedSidebar(240)
    draw()
    time += 1
    let expected: CGFloat = i % 2 == 0 ? 589 : 968
    let back = draw(nil, expected)!
    draw(title, expected)
    origin.x += i % 2 == 0 ? 7 : -7
    draw(title, expected)
    draw(nil, expected)
    state.cancelPress()
    draw(nil, expected)
    if i > 17 { checkSplitPixels(Target(number: 1, rect: art.panel.frame), back) }
  }
  note("PASS window movement, 40 title drags and 20 task returns, gap 8-9 pt " + name)
}

func inputIsolationTests(_ name: String) {
  let w: CGFloat = 2138
  let left: CGFloat = 294
  let saved = WebSplit(0.66)!
  let expanded = saved.divider(w, left)
  let folded = saved.divider(w, 0)
  let target = Target(number: 1, rect: CGRect(x: 0, y: 0, width: w, height: 1289))
  let resize: NSCursor
  if #available(macOS 15.0, *) { resize = .columnResize } else { resize = .resizeLeftRight }
  require(PointerRole.classify(resize) == .resize, "horizontal cursor")
  let copy = NSCursor(image: resize.image, hotSpot: resize.hotSpot)
  require(PointerRole.classify(copy) == .resize, "copied resize cursor")
  require(PointerRole.classify(nil) == .unknown, "unavailable cursor")
  for cursor: NSCursor? in [
    NSCursor.arrow, .pointingHand, .iBeam, .openHand, .closedHand, .crosshair, nil,
  ] {
    let role = PointerRole.classify(cursor)
    require(role != .resize, "selection and hand cursors")
    for x in [folded, expanded, left + 320, w - 320, 740, 1700] {
      var state = PaneGuard()
      func input(_ t: Double, _ point: CGFloat?, _ kind: PointerRole) -> WebSplit? {
        state.resolve(
          .webpage, split: saved, width: w, sidebar: left,
          pointer: point.map { CGPoint(x: $0, y: 600) }, now: t, cursor: kind
        ).split
      }
      let first = input(0, nil, role)!
      require(input(1, x, role) == first && input(4, x, role) == first, "stationary hold")
      // Crossing a real divider after selecting text cannot start a drag.
      for (i, to) in [expanded, 1600, 420, 2070, 860].enumerated() {
        require(input(5 + Double(i), to, .resize) == first, "content drag moved art")
      }
      require(input(10, nil, role) == first, "content release")
      _ = input(11, expanded, .resize)
      require(input(11.2, 1200, .resize)?.width(in: w) == 1152, "regrab after content drag")
      _ = input(12, nil, role)
      _ = input(13, 1200, role)
      require(input(14, 1800, role)?.width(in: w) == 1152, "selection after calibration")
    }
  }
  for delay in [1.0, 13.0, 45.0] {
    for navigate in [false, true] {
      var state = PaneGuard()
      @discardableResult func step(
        _ t: Double, _ mode: Pane, _ width: CGFloat, _ x: CGFloat? = nil, _ y: CGFloat = 500
      ) -> WebSplit? {
        state.resolve(
          mode, split: mode == .webpage ? saved : nil, width: width, sidebar: left,
          pointer: x.map { CGPoint(x: $0, y: y) }, now: t,
          cursor: mode == .webpage ? .resize : .ordinary
        ).split
      }
      step(0, .webpage, w, expanded)
      step(0.05, .webpage, w, 2060)
      step(0.1, .webpage, w)
      step(0.15, .standard, w)
      step(0.4, .standard, 979)
      if navigate {
        step(0.5, .standard, 979, 120)
        step(0.6, .standard, 979)
      }
      step(delay, .standard, 1889)
      step(delay + 0.15, .standard, 1889, 1864, 22)
      step(delay + 0.2, .standard, 1889)
      step(delay + 0.4, .webpage, 1889)
      let restored = step(delay + 1.1, .webpage, 1889)!
      require(
        restored.width(in: 1889) == (navigate ? saved.width(in: 1889) : 1521),
        "delayed reopen or unrelated navigation")
    }
  }
  // Even a resize cursor over an unrelated in-page widget must not
  // move the artwork. Vertical and abandoned gestures stay cancelled.
  for (start, vertical) in [(CGFloat(1560), false), (expanded, true)] {
    var other = DividerGuard()
    _ = other.resolve(
      saved, width: w, sidebar: left, down: true, pointer: CGPoint(x: start, y: 510),
      cursor: .resize)
    if vertical {
      _ = other.resolve(
        saved, width: w, sidebar: left, down: false, pointer: CGPoint(x: start, y: 560),
        cursor: .resize)
    }
    let after = other.resolve(
      saved, width: w, sidebar: left, down: false, pointer: CGPoint(x: 1780, y: 510),
      cursor: .resize)
    require(after?.width(in: w) == saved.width(in: w), "unrelated resize or vertical drag")
  }
  var cancel = PaneGuard()
  _ = cancel.resolve(
    .webpage, split: saved, width: w, sidebar: left, pointer: CGPoint(x: expanded, y: 510), now: 1,
    cursor: .resize)
  cancel.cancelPress()
  let safe = cancel.resolve(
    .webpage, split: saved, width: w, sidebar: left, pointer: CGPoint(x: 1800, y: 510), now: 2,
    cursor: .ordinary
  ).split!
  art.show(target, name, .webpage, split: safe)
  require(safe.width(in: w) == saved.width(in: w), "focus loss cancels pending press")
  checkSplitPixels(target, safe)
  for offset: CGFloat in [-1790, 80] {
    let r = CGRect(x: offset, y: 64, width: 1380, height: 825)
    require(
      EdgeDrag(r, point: CGPoint(x: r.midX, y: r.midY), now: 0) == nil, "center is not border")
    for dx: CGFloat in [-1, 0, 1] {
      for dy: CGFloat in [-1, 0, 1] where dx != 0 || dy != 0 {
        let origin = CGPoint(
          x: r.midX + dx * (r.width / 2 - 2), y: r.midY + dy * (r.height / 2 - 2))
        var edge = EdgeDrag(r, point: origin, now: 0)!
        let point = CGPoint(x: origin.x - dx * 120, y: origin.y - dy * 80)
        require(edge.clipped(r, point: point, now: 0.01) == r, "border drags require a host resize")
        let host = CGRect(
          x: r.minX + max(0, -dx) * 10, y: r.minY + max(0, -dy) * 10, width: r.width - abs(dx) * 10,
          height: r.height - abs(dy) * 10)
        let expected = CGRect(
          x: r.minX + max(0, -dx) * 120, y: r.minY + max(0, -dy) * 80,
          width: r.width - abs(dx) * 120, height: r.height - abs(dy) * 80)
        require(
          edge.clipped(host, point: point, now: 0.02) == expected,
          "trim inward before delayed window report")
        require(edge.clipped(host, point: point, now: 0.10) == host, "settle on actual bounds")
        require(edge.clipped(host, point: origin, now: 0.11) == host, "never predict expansion")
      }
    }
  }
  note(
    "PASS input isolation, hold, select, release, regrab, delayed reopen, edges and corners " + name
  )
}

func webPreferenceTests(_ dir: URL, _ name: String, agents: Bool = false) {
  let menu = StyleMenu(directory: dir)
  let toggle = menu.menu.items[3]
  let t = Target(number: 1, rect: CGRect(x: 0, y: 0, width: 1440, height: 810))
  var layout = WebSplit(0.5)
  menu.showContext(.webpage, canSplit: true)
  menu.onChange = { [unowned menu] choice in
    art.webWallpaper = menu.webWallpaper
    art.style = choice
    art.show(t, name, .webpage, split: layout)
  }
  require(
    !menu.webWallpaper && toggle.state == .off && toggle.isEnabled && toggle.action != nil,
    "web off default")
  for i in 0..<4 {
    let choice = i % 2
    menu.menu.performActionForItem(at: choice)
    layout = i < 2 ? WebSplit(0.5) : nil
    menu.showContext(.webpage, canSplit: layout != nil, agents: agents)
    require(menu.menu.items.last!.title.hasPrefix(agents ? "子智能体" : "网页"),"specific menu state")
    art.show(t, name, .webpage, split: layout)
    let expected = choice == 1 && layout != nil
    require(art.visible == expected, "initial web visibility")
    // A hidden reading panel may still have the previous palette cached.
    let decodes = art.decodes + (art.clip == name ? 0 : 1)
    menu.menu.performActionForItem(at: 3)
    require(
      toggle.state == .on && menu.menu.items[choice].state == .on
        && menu.menu.items.last!.title.contains("整窗"), "independent checks")
    let reload = StyleMenu(directory: dir)
    require(reload.webWallpaper && reload.selection == menu.selection, "independent reload")
    require(
      art.visible && art.trim.frame == art.panel.contentView!.bounds
        && art.panel.ignoresMouseEvents, "whole web panel")
    let frame = art.art.frame
    let ctx = CGContext(
      data: nil, width: 1440, height: 810, bitsPerComponent: 8, bytesPerRow: 1440 * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    CATransaction.flush()
    art.panel.contentView!.layer!.render(in: ctx)
    let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
    var count = 0
    for y in 0..<810 {
      for x in 830..<1440 {
        let alpha = bytes[(y * 1440 + x) * 4 + 3]
        if alpha > 0 { count += 1 }
        require(alpha <= (choice == 0 ? 15 : 28), "web alpha cap")
      }
    }
    require(count > 1000, "visible web artwork")
    menu.menu.performActionForItem(at: 1 - choice)
    require(toggle.state == .on && art.visible, "style preserves web setting")
    menu.menu.performActionForItem(at: choice)
    art.show(t, name, .webpage, split: WebSplit(0.2))
    require(art.art.frame == frame, "whole image stationary on divider change")
    art.show(t, name, .webpage, split: layout)
    menu.menu.performActionForItem(at: 3)
    require(!StyleMenu(directory: dir).webWallpaper && toggle.state == .off, "persist web off")
    require(art.visible == expected, "disable web restores previous layout")
    require(art.decodes == decodes, "one decode per palette")
    if expected { checkSplitPixels(t, layout!) }
  }
  menu.menu.performActionForItem(at: 0)
  art.hide()
  note("PASS web preference, full and split, alpha cap, persistence, restore " + name
       + (agents ? " subagents" : " browser"))
}

func splitTests(_ menu: StyleMenu, _ name: String) {
  let wide = Target(number: 1, rect: CGRect(x: 30, y: 30, width: 1440, height: 810))
  let half = WebSplit(0.5)!
  menu.showContext(.webpage, canSplit: true)
  menu.onChange = { pick in
    art.style = pick
    art.show(wide, name, .webpage, split: half)
  }
  art.show(wide, name, .webpage, split: half)
  require(!art.visible && menu.menu.items[8].title.contains("纯色"), "web reading plain")
  menu.menu.performActionForItem(at: 1)
  require(art.visible && menu.menu.items[8].title.contains("插画"), "web chat switch")
  let id = art.panel.windowNumber
  let hides = art.hideCount
  let decodes = art.decodes
  for width in [700, 960, 1440, 2280] {
    let t = Target(number: 1, rect: CGRect(x: 0, y: 0, width: width, height: 810))
    for ratio in [0.0, 0.3, 0.5, 0.8, 1.0] {
      let split = WebSplit(ratio)!
      art.show(t, name, .webpage, split: split)
      for sidebar: CGFloat in [0, 240, 320, 520] {
        for minimum: CGFloat in [320, 352] {
          let span = max(0, CGFloat(width) - sidebar - 320 - minimum)
          let divider = CGFloat(width) - (320 + CGFloat(ratio) * span)
          require(split.width(in: CGFloat(width)) <= divider, "conservative boundary")
        }
      }
      checkSplitPixels(t, split)
    }
  }
  var drag = DividerGuard()
  for x in stride(from: 720, through: 400, by: -8) {
    let split = drag.resolve(
      half, width: 1440, sidebar: 280, down: x == 720,
      pointer: CGPoint(x: x, y: 400), cursor: .resize)!
    art.show(wide, name, .webpage, split: split)
    require(art.trim.frame.maxX <= CGFloat(x) - 47, "divider drag")
  }
  drag.release()
  let held = drag.resolve(half, width: 1440, sidebar: 280, down: false, pointer: nil)!
  require(held.width(in: 1440) < 400, "hold until persisted")
  let settled = drag.resolve(WebSplit(0.9)!, width: 1440, sidebar: 280, down: false, pointer: nil)
  require(settled == WebSplit(0.9), "released divider")
  art.show(wide, name, .webpage, split: half)
  require(
    art.hideCount == hides && art.decodes == decodes && art.panel.windowNumber == id,
    "web reuses panel")
  art.show(wide, name, .standard)
  require(art.trim.frame.size == wide.rect.size, "restore full clip after webpage")
  art.show(wide, name, .webpage, split: half)
  navigationTests(name)
  reversalTests(name)
  continuousArtworkTests(name)
  inputIsolationTests(name)
  sidebarAlignmentTests(name)
  windowMoveTests(name)
  let panoramic = Target(number: 1, rect: CGRect(x: 0, y: 0, width: 2000, height: 600))
  art.show(panoramic, name)
  let full = art.art.frame
  for ratio in [0.0, 0.5, 0.9, 1.0] {
    let split = WebSplit(ratio)!
    art.show(panoramic, name, .webpage, split: split)
    require(
      art.art.frame.size == full.size && art.art.frame.minY == full.minY,
      "ultrawide scale preserved")
    checkSplitPixels(panoramic, split)
  }
  note("PASS full scale, right edge, vertical alignment, narrow to ultrawide " + name)
  menu.menu.performActionForItem(at: 0)
  require(!art.visible, "remove in reading mode")
  note("PASS split web mask, 20 pixel checks, drag, switch and restore " + name)
}
func styleTests() throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
  defer { try? FileManager.default.removeItem(at: dir) }
  let menu = StyleMenu(directory: dir)
  require(menu.selection == .reading && menu.menu.items[0].state == .on, "reading default")
  let items = menu.menu.items
  require(
    items.count == 9 && items[2].isSeparatorItem && items[4].isSeparatorItem
      && items[5].view?.subviews.contains(where: { $0 is NSSlider }) == true
      && items[6].action != nil && items[7].isSeparatorItem,
    "two choices above separator")
  require(items.prefix(2).allSatisfy { $0.isEnabled && $0.action != nil }, "selectable styles")
  require(
    !items[8].isEnabled && items[8].action == nil && items[8].image != nil, "informational footer")
  for (mode, hint) in [(Pane.webpage, "隐藏"), (.reading, "减淡"), (.start, "新标签页"), (.standard, "聊天")]
  {
    menu.showContext(mode)
    require(items[8].title.contains(hint) && items[8].state == .off, "context footer")
    require(
      items[0].title == WallpaperStyle.reading.title
        && items[1].title == WallpaperStyle.illustration.title, "stable item labels")
  }
  note("PASS menu order, separator, info footer and context")
  let target = Target(number: 1, rect: CGRect(x: 0, y: 0, width: 1440, height: 810))
  var name = "Day"
  menu.onChange = { style in
    art.style = style
  }
  func peak() -> CGFloat { (art.density.colors as! [CGColor]).map { $0.alpha }.max()! }
  for palette in ["Day", "Night"] {
    name = palette
    let day = name == "Day"
    // Switch while staying on the same tab, with no refresh or focus event.
    for pane in [Pane.start, .reading, .webpage, .standard] {
      menu.showContext(pane)
      art.show(target, name, pane)
      let initial = peak()
      let previousHides = art.hideCount
      let frame = art.panel.frame
      for _ in 0..<5 {
        menu.menu.performActionForItem(at: 1)
        switch pane {
        case .start:
          require(
            peak() > initial + 0.25 && menu.menu.items[8].title.contains("新标签页"),
            "new tab immediate")
        case .reading:
          require(
            peak() > initial + 0.04 && peak() <= (day ? 0.111 : 0.141), "document changes gently")
        case .webpage:
          require(
            !art.visible && !art.panel.isVisible && menu.menu.items[8].title.contains("隐藏"),
            "web preference only")
        case .standard: require(peak() > initial + 0.25, "chat immediate")
        }
        menu.menu.performActionForItem(at: 0)
        require(
          peak() == initial && art.panel.frame == frame && art.hideCount == previousHides,
          "same-tab restore")
      }
    }
    note("PASS in-place menu switch without focus or refresh on start, reading, web, chat " + name)
    let original = art.art.contents as AnyObject
    let hides = art.hideCount
    let decodes = art.decodes
    let panelID = art.panel.windowNumber
    for i in 0..<20 {
      menu.menu.performActionForItem(at: 1)
      require(menu.menu.items[1].state == .on && menu.menu.items[0].state == .off, "menu check")
      require(StyleMenu(directory: dir).selection == .illustration, "restore selection")
      require(peak() > (day ? 0.9 : 0.55) && art.panel.ignoresMouseEvents, "illustration contrast")
      let margin = art.density.locations![4].doubleValue
      art.show(Target(number: 1, rect: CGRect(x: 0, y: 0, width: 740, height: 560)), name)
      require(
        peak() < 0.46 && art.density.locations![4].doubleValue > margin, "small chat protection")
      art.show(target, name, .reading)
      require(
        peak() <= (day ? 0.111 : 0.141) && original === art.art.contents as AnyObject,
        "document protection")
      art.show(target, name, .start)
      require(peak() > 0.5, "illustrated new tab")
      art.show(target, name)
      require(peak() > 0.55, "illustration restored")
      menu.menu.performActionForItem(at: 0)
      require(peak() <= 0.301 && original === art.art.contents as AnyObject, "reading restored")
      require(
        art.panel.windowNumber == panelID && art.hideCount == hides && art.decodes == decodes
          && art.visible, "reuse on switch")
      if i == 0 { require(StyleMenu(directory: dir).selection == .reading, "saved reading") }
    }
    menu.menu.performActionForItem(at: 1)
    art.show(target, name, .webpage)
    require(!art.visible && !art.panel.isVisible, "illustration website clear")
    menu.menu.performActionForItem(at: 0)
    art.hide()
    note(
      "PASS 40 menu changes, saved style, resize, reading, start, webpage, no hides or re-decodes "
        + name)
  }
  for palette in ["Day", "Night"] { splitTests(menu, palette) }
  for palette in ["Day", "Night"] {
    webPreferenceTests(dir, palette)
    webPreferenceTests(dir, palette, agents: true)
  }
  try Data("bad".utf8).write(to: dir.appendingPathComponent("web-wallpaper"))
  require(!StyleMenu(directory: dir).webWallpaper, "invalid web preference fallback")
  try Data("bad".utf8).write(to: dir.appendingPathComponent("appearance-style"))
  require(StyleMenu(directory: dir).selection == .reading, "invalid style fallback")
  note("PASS invalid preference fallback")
}
try styleTests()
let small = CGRect(x: 150, y: 110, width: 1239, height: 839)
func row(_ owner: Int, _ index: Int, _ r: CGRect) -> [String: Any] {
  [
    kCGWindowOwnerPID as String: owner, kCGWindowNumber as String: index,
    kCGWindowLayer as String: 0, kCGWindowBounds as String: r.dictionaryRepresentation,
  ]
}
let main = row(300, 21, small)
let blocker = row(401, 22, small)
let wall = row(301, 24, small)
let popup = row(300, 23, CGRect(x: 150, y: 100, width: 201, height: 151))
for k in 0..<20 {
  let p = pid_t(300 + k)
  require(tracker.begin(p, themed: k % 2 == 0) && !tracker.begin(p, themed: false), "once")
  tracker.end(p)
  let t = Target(
    number: 21,
    rect: CGRect(x: small.minX, y: 1440 - small.maxY, width: small.width, height: small.height))
  require(Target.seated(24, t, [blocker, wall, main], height: 1440), "correct z order")
  require(
    !Target.seated(24, t, [wall, blocker, main], height: 1440), "must not cover unrelated app")
  require(!Target.seated(24, t, [main, wall], height: 1440), "behind target")
  require(!Target.seated(24, t, [wall], height: 1440), "missing target")
  require(Target.front(300, [blocker, main], height: 1440) == nil, "obscured")
  require(Target.front(300, [popup, main], height: 1440) == nil, "popup")
  require(Target.front(300, [], height: 1440) == nil, "space")
  require(Target.front(300, [main], height: 1440)?.number == 21, "visible")
}
note("PASS 20 cycles covering small dialog, occlusion, space, activation, once")
// Replay notification order, never synthesize system gestures. Each input
// path can present an empty space, a covered host or a delayed activation.
for path in ["overview", "space", "switcher", "direct"] {
  for round in 0..<20 {
    let start = Double(round + 1)
    var recovery = ReturnCadence()
    recovery.begin(300,now:start)
    require(recovery.delay(301,now:start) == nil, "foreign PID")
    var elapsed = 0.0
    let lag = 0.003 + Double(round) * 0.018
    var obtained = false
    while let delay = recovery.delay(300,now:start + elapsed) {
      var stack = [main]
      if elapsed < lag {
        switch path {
        case "overview": stack = elapsed < lag/2 ? [popup, main] : [blocker, main]
        case "space": stack = []
        case "switcher": stack = [blocker, wall, main]
        default: stack = [blocker, main, wall]
        }
      }
      if let top = Target.front(300, stack, height:1440) {
        require(top.number == 21 && elapsed >= lag && elapsed - lag <= 1.0/60 + 0.0001,
          "foreign cover or late retry")
        obtained = true
        break
      }
      elapsed += delay
    }
    require(obtained && recovery.delay(300, now:start + 0.5) == nil, "recovery expiry")
    recovery.cancel()
    require(recovery.delay(300, now:start + 0.02) == nil, "late event")
  }
  note("PASS 20 synthetic return sequences " + path)
}
for clip in ["Day", "Night"] {
  let tested = Wallpaper()
  tested.panel.alphaValue = 0.01
  tested.style = .illustration
  tested.prepare(clip)
  require(!tested.visible && !tested.panel.isVisible && tested.last == nil && tested.decodes == 1,
          "prewarm ordered the panel")
  let mock = Target(number:21,rect:small)
  tested.show(mock,clip,.standard)
  tested.suspend()
  tested.show(mock,clip,.standard,immediate:true)
  require(tested.trim.opacity == 1 && tested.trim.animation(forKey:"return") == nil
    && tested.decodes == 1, "extra fade or reload on right toggle")
  tested.hide()
}
for step in 0..<20 {
  for opening in [true, false] {
    var guardState = PaneGuard()
    let before: Pane = opening ? .standard : .webpage
    let after: Pane = opening ? .webpage : .standard
    func tick(_ mode: Pane,_ t: Double,_ point: CGPoint? = nil, closed: Bool = false) -> Bool {
      guardState.resolve(mode, split:mode == .webpage ? WebSplit(0.4) : nil,
        width:1440,sidebar:260,pointer:point,now:t,confirmedClosed:closed).waiting
    }
    let lag = Double(step)*0.031
    require(!tick(before, 1.0), "initial pane")
    require(!tick(before, 1.1,CGPoint(x:1418,y:22)), "title press")
    require(tick(before, 1.14) && guardState.togglingRight, "pending panel")
    require(tick(before, 1.14+lag), "stale pane not protected")
    require(!tick(after,1.15+lag,closed:!opening), "confirmed pane waited for timeout")
    require(!guardState.togglingRight, "right button remained armed")
  }
}
for longPress in [false,true] {
  var g = PaneGuard()
  func tap(_ t: Double, _ p: CGPoint?) -> Bool {
    g.resolve(.standard,split:nil,width:1440,sidebar:260,pointer:p,now:t).waiting
  }
  require(!tap(1.0,nil) && !tap(1.01,CGPoint(x:1418,y:22)), "initial hold")
  if !longPress { require(!tap(1.08,CGPoint(x:1378,y:100)), "motion") }
  require(!tap(longPress ? 2.1 : 1.1,nil) && !g.togglingRight,"unintended panel toggle")
}
let regular = Target(number:21,rect:small)
for i in 1...20 {
  let scale = 0.45 + 0.025 * CGFloat(i)
  let shrunk = CGRect(x:220,y:200,width:small.width * scale,height:small.height * scale)
  require(ReturnCadence.overview(Target(number:21,rect:shrunk),relativeTo:regular), "overview scale")
  require(!ReturnCadence.overview(Target(number:98,rect:shrunk),relativeTo:regular), "foreign overview")
  require(!ReturnCadence.overview(Target(number:21,rect:small.insetBy(dx:60,dy:0)),relativeTo:regular),
          "resize mistaken for overview")
}
art.followOverview(true)
require(art.panel.collectionBehavior.contains(.stationary) &&
        !art.panel.collectionBehavior.contains(.transient), "double system transform")
art.hide()
require(art.panel.collectionBehavior.contains(.transient) &&
        !art.panel.collectionBehavior.contains(.stationary), "overview lingered")
note("PASS 40 right-panel button open/close sequences and two cached palettes")
note("PASS overview zoom, identity, resize, button cancel and long press")
let pid = getpid()
let win = NSWindow(contentRect: small, styleMask: [.borderless], backing: .buffered, defer: false)
win.isReleasedWhenClosed = false
win.hasShadow = false
win.ignoresMouseEvents = true
win.backgroundColor = .clear
win.isOpaque = false
win.alphaValue = 0.12
win.animationBehavior = .none
win.orderBack(nil)
let id = win.windowNumber
var cases = ["fixedDay", "fixedNight", "Day", "Night", "skip", "hidden", "bad"]
func runCase() {
  if cases.isEmpty {
    win.orderOut(nil)
    note("PASS native suite")
    exit(0)
  }
  let topic = cases.removeFirst()
  let fixed = topic.hasPrefix("fixed")
  art.style = fixed ? .illustration : .reading
  let requestedRect = topic == "fixedNight" ? CGRect(x: 48, y: 87, width: 1099, height: 812) : small
  var visibleSamples = 0
  var focus = true
  var saw = false
  var moved = false
  var handedOff = false
  var changedInFade = false
  let name = topic == "bad" ? "absent" : topic.hasSuffix("Night") ? "Night" : "Day"
  let begin = uptimeNow()
  win.setFrame(requestedRect, display: true)
  CATransaction.flush()
  app.updateWindows()
  let startRect = win.frame  // macOS can constrain the origin to the available screen
  require(startRect.size == requestedRect.size, "test window size")
  tracker.intro = Intro(
    pid: pid, name: name, focused: { focus },
    target: { n in
      let target = Target.visible(pid, n ?? id)
      if let w = target, uptimeNow() - begin > 1.0 {
        require(w.rect.equalTo(win.frame), "settled geometry conversion")
      }
      return target
    },
    finish: { reason, moves in
      let expected =
        topic == "bad" ? "media-error" : topic == "skip" || topic == "hidden" ? topic : "complete"
      require(reason == expected, topic + " exit " + reason)
      if fixed {
        require(
          saw && handedOff && art.visible && moves == 0 && visibleSamples > 80
            && uptimeNow() - begin >= 11.45, "fixed window duration")
        require(art.panel.frame == startRect && !tracker.intro!.panel.isVisible, "fixed handoff")
        require(
          (art.density.colors as! [CGColor]).last!.alpha > (name == "Day" ? 0.6 : 0.35),
          "fixed illustration handoff")
        note(
          "PASS fixed bounds " + name + " " + String(Int(startRect.width)) + "x"
            + String(Int(startRect.height)) + " samples=" + String(visibleSamples) + " changes=0")
        art.hide()
        tracker.intro = nil
        DispatchQueue.main.async { runCase() }
        return
      }
      if expected == "complete" {
        require(
          saw && moved && handedOff && art.visible && moves >= 1 && uptimeNow() - begin >= 11.45,
          "follow and duration")
      }
      require(tracker.intro!.panel.isVisible == false, "panel released")
      if expected == "complete" || expected == "skip" {
        let target = Target(number: id, rect: win.frame)
        art.show(target, name)
        require(
          art.visible && art.panel.frame == win.frame && art.panel.ignoresMouseEvents
            && !art.panel.canBecomeKey && art.art.contents != nil,
          "paper visible, aligned, click-through")
        if expected == "complete" {
          require(
            art.panel.level.rawValue == win.level.rawValue + 1
              && tracker.intro!.panel.level.rawValue > art.panel.level.rawValue, "window levels")

          require(changedInFade && win.frame == art.panel.frame, "handoff after second resize")
          note("PASS fade resize " + name)
          let firstID = art.panel.windowNumber
          for i in 0..<50 {
            win.orderFrontRegardless()
            let f = win.frame.offsetBy(dx: CGFloat(i % 2), dy: 0)
            art.show(Target(number: id, rect: f), name)
            require(
              art.visible && art.panel.windowNumber == firstID && art.panel.isVisible
                && art.panel.frame == f, "panel reuse")
            CATransaction.flush()
            app.updateWindows()
            let rows =
              CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
              ?? []
            let ids = rows.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
            require(
              (ids.firstIndex(of: firstID) ?? Int.max) < (ids.firstIndex(of: id) ?? -1),
              "front stacking")
          }
          let hides = art.hideCount
          let screenHeight = CGDisplayBounds(CGMainDisplayID()).height
          let other = NSWindow(
            contentRect: CGRect(x: 225, y: 175, width: 520, height: 360), styleMask: [.borderless],
            backing: .buffered, defer: false)
          other.backgroundColor = .clear
          other.isOpaque = false
          other.alphaValue = 0.12
          other.hasShadow = false
          other.ignoresMouseEvents = true
          other.animationBehavior = .none
          other.isReleasedWhenClosed = false
          win.setFrame(target.rect, display: true)
          for iteration in 0..<30 {
            other.orderFrontRegardless()
            CATransaction.flush()
            app.updateWindows()
            art.park(target)
            let rows = Target.onScreen()
            let ids = rows.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
            require(art.parked && art.visible && art.panel.level == .normal, "normal park")
            require(
              Target.seated(firstID, target, rows, height: screenHeight),
              "target below parked paper")
            require(
              (ids.firstIndex(of: other.windowNumber) ?? Int.max)
                < (ids.firstIndex(of: firstID) ?? -1), "other window above paper")
            if iteration == 0 {
              art.style = .illustration
              require(
                art.parked && art.panel.level == .normal && art.hideCount == hides,
                "menu while parked")
              art.style = .reading
              art.panel.order(.above, relativeTo: other.windowNumber)
              CATransaction.flush()
              app.updateWindows()
              let drifted = Target.onScreen()
              require(
                !Target.seated(firstID, target, drifted, height: screenHeight), "inject drift")
              require(
                art.parkChecked(target, rows: drifted, height: screenHeight),
                "restore correct order")
              require(art.hideCount == hides, "reanchor hide")
              note("PASS reanchor without hiding " + name)
            }
            win.orderFrontRegardless()
            art.show(target, name)
            CATransaction.flush()
            app.updateWindows()
            require(
              art.visible && !art.parked && art.panel.level.rawValue == 1
                && art.panel.windowNumber == firstID, "re-activate")
            require(art.hideCount == hides, "flash on cycle " + String(iteration))
          }
          other.orderOut(nil)
          other.close()
          note("PASS 30 switch cycles, parked below overlapping window, zero hides " + name)
          let prior = art.art.contents as AnyObject
          for i in 0..<120 {
            let j = i < 60 ? i : 119 - i
            let box = CGRect(
              x: 126 + j * 3, y: 67 + j * 2, width: 1348 - j * 11, height: 923 - j * 7)
            win.setFrame(box, display: false)
            let next = Target(number: id, rect: win.frame)
            art.show(next, name, i % 2 == 0 ? .reading : .standard)
            CATransaction.flush()
            app.updateWindows()
            require(
              art.panel.frame == win.frame && art.panel.isVisible && art.visible
                && art.panel.windowNumber == firstID, "resize geometry")
            require(
              art.hideCount == hides && prior === art.art.contents as AnyObject, "resize reuse")
            require(
              art.art.frame.maxX == win.frame.width && art.wash.frame.size == win.frame.size,
              "resize bounds")
          }
          note(
            "PASS 120 resizes 1348x923 to 699x510 and back, same panel and image, zero hides "
              + name)
          art.show(target, name, .reading)
          let peak = (art.density.colors as! [CGColor]).map { $0.alpha }.max()!
          require(peak <= (name == "Day" ? 0.0551 : 0.0801), "text density")
          note("PASS reading peak " + String(Double(peak)))
          art.show(target, name, .webpage)
          require(!art.panel.isVisible && !art.visible, "no overlay on website")
          art.show(target, name, .start)
          require(
            art.visible && art.panel.isVisible && art.density.locations?[3].doubleValue == 0.57,
            "new tab wallpaper")
          art.show(target, name, .standard)
          require(art.visible && art.density.locations?[3].doubleValue == 0.615, "normal returns")
          let decodes = art.decodes
          for _ in 0..<20 {
            art.show(target, name, .start)
            art.show(target, name, .standard)
            require(prior === art.art.contents as AnyObject, "restored original plate")
          }
          require(art.decodes == decodes, "decoded warmed image")
          note("PASS warm cache 40 switches, no extra decodes " + name)
          note("PASS website clear, start soft, chat standard " + name)
          note("PASS 50 window raises and 1pt position changes " + name)
        }
        art.hide()
        require(!art.visible && !art.panel.isVisible, "dismiss")
      }
      note("PASS " + topic)
      tracker.intro = nil
      DispatchQueue.main.async { runCase() }
    })
  let run = tracker.intro!
  run.sample = { host, overlay in
    require(overlay == host.rect, "overlay must match host on every tick")
    if fixed {
      require(
        overlay == startRect,
        "fixed clip position and size expected=\(startRect) actual=\(overlay) win=\(win.frame)")
    }
    visibleSamples += 1
  }
  run.onFadeLayout = { [weak run] w in
    guard let run = run else {
      require(false, "missing intro")
      return
    }
    require(
      run.panel.isVisible && run.panel.frame == w.rect && win.frame == w.rect, "aligned before fade"
    )
    art.show(w, name)
    if handedOff {
      changedInFade = true
    } else if !fixed {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.19) {
        win.setFrame(NSRect(x: 126, y: 67, width: 1348, height: 923), display: true)
      }
    }
    require(
      art.visible && art.panel.frame == w.rect && art.panel.isVisible, "wallpaper before fade")
    handedOff = true
    note("PASS handoff before fade " + name)
  }
  Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { t in
    if run.done {
      t.invalidate()
      return
    }
    guard run.first != nil else { return }
    let p = run.panel
    if !saw {
      require(p.isVisible && p.frame == startRect && run.layer.isReadyForDisplay, "first frame")
      saw = true
      if fixed { return }
      if topic == "skip" {
        p.cancelOperation(nil)
        return
      }
      if topic == "hidden" {
        focus = false
        return
      }
      win.setFrame(NSRect(x: 110, y: 67, width: 1436, height: 987), display: true)
    } else if p.frame.equalTo(win.frame) && run.layer.frame.maxX == p.contentView!.bounds.width {
      moved = true
    }
  }
}
DispatchQueue.main.async { runCase() }
app.run()
