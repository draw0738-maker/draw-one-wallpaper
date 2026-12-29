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
// Render only our own layer in memory. Check that a visible chat remains
// drawn but no artwork reaches the web column beneath the floating window.
func verifyClip(_ art: Wallpaper, _ host: Target, _ layout: WebSplit) {
  let width = Int(host.rect.width)
  let height = Int(host.rect.height)
  let edge = Int(layout.width(in: host.rect.width))
  let bitmap = CGContext(
    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  CATransaction.flush()
  art.panel.contentView!.layer!.render(in: bitmap)
  let bytes = bitmap.data!.assumingMemoryBound(to: UInt8.self)
  var chat = 0
  var web = 0
  for y in 0..<height {
    for x in Int(layout.inset)..<width where bytes[(y * width + x) * 4 + 3] != 0 {
      if x < edge { chat += 1 } else { web += 1 }
    }
  }
  verify(chat > 1000 && web == 0, "preview pixels chat=\(chat) web=\(web)")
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
// Coordinates are relative to the top left of the containing window.
// On smaller displays keep a right pane even when x=700 would not fit.
func insetLeft(_ cmd: String, _ width: CGFloat) -> CGFloat? {
  if cmd == "internal" { return min(700, width - 532 - 340) }
  if cmd == "left" { return 180 }
  return nil
}
func child() {
  let bounds = NSScreen.screens.max { $0.frame.width < $1.frame.width }!.visibleFrame
  let large = bounds.width > 2000
  let base = CGRect(
    x: bounds.minX + 30, y: bounds.minY + 8, width: large ? 2303 : 1300,
    height: large ? 1300 : 850)
  let host = make(base)
  let preview = make(.init(x: 0, y: 0, width: 532, height: 457))
  while let cmd = readLine() {
    if cmd == "stop" { break }
    if cmd == "main" {
      preview.orderOut(nil)
      host.orderFrontRegardless()
    } else {
      let r: CGRect
      if let x = insetLeft(cmd, base.width) {
        r = CGRect(x: base.minX + x, y: base.maxY - 360 - 4, width: 532, height: 360)
      } else {
        let w: CGFloat = cmd == "big" ? 892 : 532
        let h: CGFloat = cmd == "big" ? 817 : (cmd == "small" ? 457 : 384)
        r = CGRect(x: base.maxX - w + 48, y: base.maxY - h - 32, width: w, height: h)
      }
      preview.setFrame(r, display: true)
      preview.orderFrontRegardless()
    }
    sync()
    print(cmd == "main" ? host.windowNumber : preview.windowNumber)
    fflush(stdout)
  }
  preview.orderOut(nil)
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
  let pid = helper.process.processIdentifier
  let height = CGDisplayBounds(CGMainDisplayID()).height
  let hostID = helper.ask("main")
  let art = Wallpaper()
  art.panel.alphaValue = 0.01
  let initial = Target.onScreen()
  guard let host = Target.focus(pid, initial, height: height).main, host.number == hostID else {
    note("FAIL fixture main")
    exit(1)
  }
  note("WindowServer host dimensions \(host.rect.size)")
  var split = WebSplit(0.37)!
  split.useSavedSidebar(240)
  var cycles = 0
  var positions = 0
  var pixelChecks = 0
  var interiorChecks = 0
  for clip in ["Day", "Night"] {
    for style in [WallpaperStyle.reading, .illustration] {
      for through in [false, true] {
        for start in [Pane.standard, .webpage, .reading] {
          art.hide()
          art.webWallpaper = through
          art.style = style
          art.show(host, clip, start, split: start == .webpage ? split : nil)
          sync()
          let shown = art.visible
          let count = art.hideCount
          let paperID = art.panel.windowNumber
          let clipped = start == .webpage && style == .illustration && !through
          if clipped { art.suspend() }
          for size in ["big", "small", "short", "internal", "left"] {
            let hoverID = helper.ask(size)
            let rows = Target.onScreen()
            let frame = Target.focus(pid, rows, height: height)
            verify(
              frame.main == nil && frame.previewHost?.number == hostID, "preview target \(size)")
            if let dx = insetLeft(size, host.rect.width) {
              let expected = CGRect(
                x: host.rect.minX + dx, y: host.rect.maxY - 364, width: 532, height: 360)
              let actual = Target.find(pid, hoverID, rows, height: height)
              verify(actual?.rect == expected, "internal popup bounds \(String(describing: actual?.rect)) vs \(expected)")
              let retained = Target.focus(pid, rows, height: height, retaining: hostID)
              verify(retained.main == nil && retained.previewHost?.number == hostID,
                     "lost retained host \(size) in \(start)")
              interiorChecks += 1
            }
            art.underPreview(
              frame.previewHost!, rows: rows, height: height, webActive: start == .webpage)
            sync()
            verify(art.visible == shown && count == art.hideCount, "visibility drift")
            if shown {
              verify(
                art.last == hostID && art.panel.frame == host.rect && art.parked, "host geometry")
              let ids = Target.onScreen().compactMap {
                ($0[kCGWindowNumber as String] as? NSNumber)?.intValue
              }
              guard let a = ids.firstIndex(of: hoverID), let b = ids.firstIndex(of: paperID),
                let c = ids.firstIndex(of: hostID)
              else {
                note("FAIL missing window")
                exit(1)
              }
              verify(a < b && b < c, "z-order")
              verify(art.trim.opacity == 1, "visible background, no blanking")
              verify(art.keepClippedChat(host) == clipped, "stale layout accepted")
              if clipped {
                verifyClip(art, host, split)
                pixelChecks += 1
              }
              positions += 1
            } else {
              verify(style == .reading && !through && start == .webpage, "expected clear")
            }
          }
          verify(helper.ask("main") == hostID, "dismissed to same host")
          verify(Target.foreground(pid)?.number == hostID, "wrong resume host")
          art.show(host, clip, start, split: start == .webpage ? split : nil)
          if shown { verify(art.visible && !art.parked && art.hideCount == count, "resume") }
          cycles += 1
        }
      }
    }
  }
  art.hide()
  helper.stop()
  verify(cycles == 24 && positions == 110 && pixelChecks == 10 && interiorChecks == 48,
         "incomplete preview coverage")
  note("PASS \(interiorChecks) internal shell bounds, fresh and retained selection, chat/web/document")
  note("PASS \(pixelChecks) clipped chat pixel checks, no wallpaper pixels in browser")
  note(
    "PASS same-process popovers \(cycles) cycles × 5 geometries, \(positions) visible z-order checks, day/night, reading/illustration, web tint on/off"
  )
  exit(0)
}
app.run()
