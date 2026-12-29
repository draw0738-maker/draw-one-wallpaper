import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func verify(_ ok: Bool, _ label: String) {
  if !ok {
    note("FAIL " + label)
    exit(1)
  }
}
func sync() {
  CATransaction.flush()
  app.updateWindows()
  RunLoop.main.run(until: Date().addingTimeInterval(0.035))
}
func make(_ frame: CGRect) -> NSWindow {
  let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
  w.isReleasedWhenClosed = false
  w.animationBehavior = .none
  w.backgroundColor = .clear
  w.isOpaque = false
  w.ignoresMouseEvents = true
  w.alphaValue = 0.12
  w.hasShadow = false
  return w
}

// Generic portrait fixtures use a 3:4 viewport plus the shadow margin.
func browserSize(_ large: Bool) -> CGSize {
  let content: CGFloat = large ? 760 : 400
  return CGSize(width: content * 0.75 + 132, height: content + 132)
}

// Vary the viewport aspect ratio, horizontal position and size as one
// linked child pair travels from an internal divider to the top corner.
func geometry(_ action: String) -> (CGFloat, CGFloat, CGFloat) {
  switch action {
  case "square": return (548, 548, -256)
  case "right": return (548, 548, 36)
  case "wide": return (964, 600, -80)
  case "landscape": return (612, 402, 36)
  default:
    let large = action == "expand"
    return (browserSize(large).width, browserSize(large).height, large ? -160 : 0)
  }
}

func child() {
  let screen = NSScreen.screens.max { $0.visibleFrame.width < $1.visibleFrame.width }!.visibleFrame
  let box = CGRect(
    x: screen.minX + 12, y: screen.minY + 12, width: min(screen.width - 32, 1536),
    height: min(1024, screen.height - 32))
  let host = make(box)
  let shell = make(box)
  let content = make(box)
  host.orderFrontRegardless()
  while let cmd = readLine() {
    if cmd == "stop" { break }
    if cmd == "main" {
      if let owner = content.parent { owner.removeChildWindow(content) }
      if let owner = shell.parent { owner.removeChildWindow(shell) }
      shell.orderOut(nil)
      content.orderOut(nil)
      host.orderFrontRegardless()
    } else {
      let (width, height, dx) = geometry(cmd)
      let card = CGRect(
        x: box.maxX + dx - width, y: box.maxY - height, width: width, height: height)
      shell.setFrame(card, display: true)
      if shell.parent == nil { host.addChildWindow(shell, ordered: .above) }
      shell.orderFrontRegardless()
      content.setFrame(card, display: true)
      if content.parent == nil { shell.addChildWindow(content, ordered: .above) }
      content.orderFrontRegardless()
    }
    sync()
    print(host.windowNumber)
    fflush(stdout)
  }
  content.orderOut(nil)
  shell.orderOut(nil)
  host.orderOut(nil)
}
final class Child {
  let process = Process(), input = Pipe(), output = Pipe()
  init() {
    process.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    process.arguments = ["transparent-fixture"]
    process.standardInput = input
    process.standardOutput = output
    try! process.run()
  }
  func ask(_ action: String) -> Int {
    input.fileHandleForWriting.write(Data((action + "\n").utf8))
    let reply = String(decoding: output.fileHandleForReading.availableData, as: UTF8.self)
    return Int(reply.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
  }
  func stop() {
    input.fileHandleForWriting.closeFile()
    process.waitUntilExit()
  }
}

DispatchQueue.main.async {
  if CommandLine.arguments.count > 1 {
    child()
    exit(0)
  }
  let helper = Child()
  let art = Wallpaper()
  art.panel.alphaValue = 0.01
  let pid = helper.process.processIdentifier
  let height = CGDisplayBounds(CGMainDisplayID()).height
  let id = helper.ask("main")
  guard let host = Target.visible(pid, id) else {
    note("FAIL host missing")
    exit(1)
  }

  @discardableResult
  func pixels(_ excluded: CGRect?, webLimit: CGFloat? = nil) -> Data {
    let w = Int(host.rect.width)
    let h = Int(host.rect.height)
    let ctx = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    CATransaction.flush()
    art.panel.contentView!.layer!.render(in: ctx)
    let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
    var hits = 0
    var spill = 0
    var lower = 0
    var cardPixels = 0
    for y in 0..<h {
      for x in 0..<w {
        let point = CGPoint(x: x, y: h - 1 - y)
        let inBox = excluded?.contains(point) == true
        if inBox { cardPixels += 1 }
        if bytes[(y * w + x) * 4 + 3] == 0 { continue }
        if inBox || CGFloat(x) >= (webLimit ?? CGFloat(w)) { spill += 1 }
        hits += 1
        if x > w * 3 / 4 && y > h * 3 / 4 { lower += 1 }
      }
    }
    verify(hits > w * h / 50 && spill == 0, "mask pixels hits=\(hits) spill=\(spill)")
    if excluded != nil { verify(cardPixels > 10000, "empty mask check") }
    if webLimit == nil && (excluded?.height ?? 0) < host.rect.height / 2 {
      verify(lower > 500, "bottom-right portrait missing or mask upside down")
    }
    return Data(bytes: bytes, count: w * h * 4)
  }
  var matched = 0, masked = 0, toggles = 0
  var split = WebSplit(0.5)!
  split.useSavedSidebar(256)
  var frames = 0
  var restored = 0
  var parkedPixels = 0
  for name in ["Day", "Night"] {
    for style in [WallpaperStyle.illustration, .reading] {
      for through in [true, false] {
        art.hide()
        art.style = style
        art.webWallpaper = through
        art.show(host, name, .webpage, split: split)
        sync()
        let reference = through ? pixels(nil) : nil
        let hides = art.hideCount
        for action in ["compact", "expand", "compact", "square", "wide", "landscape", "right"] {
          verify(helper.ask(action) == id, "host changed")
          let (width, cardHeight, dx) = geometry(action)
          let requested = CGRect(x: host.rect.maxX + dx - width, y: height - host.rect.maxY,
                                 width: width, height: cardHeight)
          // AppKit can acknowledge a resize before WindowServer publishes both
          // children. Gate only on raw fixture bounds, never on production output.
          let deadline = uptimeNow() + 0.6
          var rows = [[String: Any]]()
          var ourRows = [[String: Any]]()
          var delays = 0
          while true {
            rows = Target.onScreen()
            ourRows = rows.filter {
              ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
              && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
            }
            let ids = ourRows.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
            let actual = ourRows.prefix(2).compactMap { row -> CGRect? in
              guard let b = row[kCGWindowBounds as String] as? NSDictionary else { return nil }
              return CGRect(dictionaryRepresentation: b)
            }
            if ids.count == 3 && Set(ids).count == 3 && ids.last == id &&
                actual == [requested, requested] { break }
            if delays == 0 { note("Waiting for \(action) fixture \(requested), observed \(actual)") }
            verify(uptimeNow() < deadline, "fixture geometry unavailable " + action)
            delays += 1
            RunLoop.main.run(until: Date().addingTimeInterval(0.008))
          }
          let selected = Target.focus(pid, rows, height: height, retaining: id)
          guard let original = selected.previewHost, original.number == id,
            let hole = Target.miniCutout(pid, host: original, rows: rows, height: height)
          else {
            note("FAIL preview host or exclusion " + action)
            exit(1)
          }
          let expected = CGRect(
            x: host.rect.width + dx - width + 66,
            y: host.rect.height - cardHeight + 66, width: width - 132, height: cardHeight - 132
          )
          .intersection(CGRect(origin: .zero, size: host.rect.size))
          verify(hole.contains(expected), "\(action) expected \(expected) outside mask \(hole)")
          if action == "square" {
            let children = ourRows.filter {
              ($0[kCGWindowNumber as String] as? NSNumber)?.intValue != id
            }
            let parent = ourRows.filter {
              ($0[kCGWindowNumber as String] as? NSNumber)?.intValue == id
            }
            verify(children.count == 2 && parent.count == 1, "invalid pair")
            var unrelated = children[0]
            unrelated[kCGWindowOwnerPID as String] = NSNumber(value: -1)
            let unpaired = [[children[0]], [children[0],children[0]], [unrelated,children[1]]]
            for invalid in unpaired {
              verify(Target.miniCutout(pid, host: host, rows: invalid + parent, height: height) == nil,
                     "allowed an unpaired or foreign window")
            }
            let fresh = Target.focus(pid, rows, height: height)
            verify(fresh.previewHost?.number == id && fresh.main == nil, "wrong initial target")
          }
          let mode: Pane = (through || style == .illustration) ? .webpage : .standard
          if !through || action == "expand" { art.suspend() }
          let decodeCount = art.decodes
          for tick in 0..<12 {
            // While the card shrinks, pane state can lag or oscillate.
            let stale = through && (tick % 2 == 1)
            art.showMini(original, name, stale ? .standard : mode, split: stale ? nil : split, hole: hole)
            if through {
              verify(art.modeShown == .webpage && art.decodes == decodeCount,
                     "mini changed the web surface")
              verify(art.trim.animation(forKey: "return") == nil, "unexpected opacity fade")
            }
            verify(
              art.last == id && art.panel.frame == host.rect && art.miniActive && art.visible
                && art.trim.opacity == 1 && art.hideCount == hides, "lost wallpaper while minimized"
            )
            verify(art.panel.ignoresMouseEvents && !art.panel.canBecomeKey, "input intercepted")
            frames += 1
          }
          sync()
          let limit = !through && mode == .webpage ? split.width(in: host.rect.width) : nil
          if let reference = reference {
            verify(pixels(nil) == reference, "moving shell left a patch in the web layer")
            matched += 1
            if action == "right" {
              // Current pane snapshot says chat. Change the preference while
              // retaining this card, without another showMini call.
              art.webWallpaper = false
              verify(art.miniActive && art.modeShown == .standard, "stale web pane after toggle")
              pixels(expected)
              art.webWallpaper = true
              verify(art.miniActive && pixels(nil) == reference, "leftover exclusion after toggle")
              toggles += 2
            }
          } else {
            pixels(expected, webLimit: limit)
            masked += 1
          }
          parkedPixels += 1
        }
        verify(helper.ask("main") == id, "restore changed host")
        art.show(host, name, .webpage, split: split)
        verify(!art.miniActive, "missing mask cleanup")
        if through || style == .illustration {
          verify(
            art.visible && art.last == id && art.hideCount == hides, "lost wallpaper on restore")
          let after = pixels(nil, webLimit: through ? nil : split.width(in: host.rect.width))
          if let reference = reference { verify(after == reference, "changed layer after reopen") }
        } else {
          verify(!art.visible, "reading web should be clear")
        }
        restored += 1
      }
    }
  }
  art.hide()
  helper.stop()
  verify(frames == 672 && restored == 8 && parkedPixels == 56, "coverage")
  verify(matched == 28 && masked == 28 && toggles == 8, "incomplete tint coverage")
  note("PASS 28 identical web layers, 28 original-color exclusions, 8 live toggles")
  note("PASS attached browser: 672 held frames, 56 layer pixel checks, 8 restores")
  exit(0)
}
app.run()
