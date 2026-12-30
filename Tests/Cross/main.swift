import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func syncWindows() {
  CATransaction.flush()
  app.updateWindows()
}
func check(_ result: Bool, _ msg: String) {
  if !result {
    note("FAIL " + msg)
    exit(1)
  }
}
// The child can acknowledge orderFront before WindowServer publishes it.
// Wait only for the two fixture windows, never for the wallpaper or the
// production foreground check. Test that check against the same snapshot.
func orderedRows(front: Int, back: Int) -> [[String: Any]] {
  let deadline = uptimeNow() + 0.5
  var retries = 0
  repeat {
    let rows = Target.onScreen()
    let order = rows.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
    if let a = order.firstIndex(of: front), let b = order.firstIndex(of: back), a < b {
      if retries > 0 { note("Fixture order settled after \(retries) retries") }
      return rows
    }
    retries += 1
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  } while uptimeNow() < deadline
  note("FAIL fixture window order front=\(front) back=\(back)")
  exit(1)
}
func transparentWindow() {
  let w = NSWindow(
    contentRect: CGRect(x: 150, y: 130, width: 645, height: 390), styleMask: .borderless,
    backing: .buffered, defer: false)
  w.animationBehavior = .none
  w.isOpaque = false
  w.backgroundColor = .clear
  w.alphaValue = 0.12
  w.hasShadow = false
  w.ignoresMouseEvents = true
  while let op = readLine() {
    if op == "exit" { break }
    if let n = Int(op) {
      w.setFrame(CGRect(x: 150 + n, y: 130, width: 645 + n * 9, height: 390 + n * 5), display: true)
    } else {
      w.orderFrontRegardless()
    }
    syncWindows()
    RunLoop.main.run(until: Date().addingTimeInterval(0.017))
    print(w.windowNumber)
    fflush(stdout)
  }
  w.orderOut(nil)
}
final class Child {
  let p = Process(), pin = Pipe(), pout = Pipe()
  init() {
    p.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
    p.arguments = ["test"]
    p.standardInput = pin
    p.standardOutput = pout
    try! p.run()
  }
  func ask(_ op: String) -> Int {
    pin.fileHandleForWriting.write(Data((op + "\n").utf8))
    let answer = String(decoding: pout.fileHandleForReading.availableData, as: UTF8.self)
    return Int(answer.trimmingCharacters(in: .whitespacesAndNewlines)) ?? -1
  }
  func stop() {
    pin.fileHandleForWriting.closeFile()
    p.waitUntilExit()
  }
}
DispatchQueue.main.async {
  if CommandLine.arguments.count > 1 {
    transparentWindow()
    exit(0)
  }
  let host = Child()
  let other = Child()
  let art = Wallpaper()
  art.panel.alphaValue = 0.01
  let pid = host.p.processIdentifier
  let h = CGDisplayBounds(CGMainDisplayID()).height
  var covered = 0
  var previousCover: Int?
  do {
    let id = host.ask("front")
    let cover = other.ask("front")
    let blocked = orderedRows(front:cover, back:id)
    guard let target = Target.find(pid, id, blocked, height:h) else { note("FAIL no seed host"); exit(1) }
    check(art.seed(target,"Day",.reading,split:nil,height:h),"no background preposition")
    let after = Target.onScreen()
    check(art.parked && art.visible && art.panel.level == .normal, "seed level")
    check(Target.seated(art.panel.windowNumber,target,after,height:h) &&
          Target.front(pid, after, height:h) == nil, "seed escaped cover")
    check(host.ask("front") == id, "seed host changed")
    let front = orderedRows(front:id, back:cover)
    guard let restored = Target.front(pid,front,height:h) else { note("FAIL return hidden"); exit(1) }
    art.show(restored,"Day",.reading)
    check(!art.parked && art.hideCount == 0 && art.trim.opacity == 1 &&
          art.trim.animation(forKey:"return") == nil,"unexpected seed fade")
    art.hide()
    previousCover = cover
  }
  note("PASS cold seat behind foreground cover and direct return")
  do {
    let id = host.ask("front")
    let cover = other.ask("front")
    let blocked = orderedRows(front:cover,back:id)
    guard let t = Target.find(pid,id,blocked,height:h) else { note("FAIL no parked host"); exit(1) }
    for name in ["Day", "Night"] {
      for style in WallpaperStyle.allCases {
        art.style = style
        for _ in 0..<3 {
          art.webWallpaper = true
          check(art.seed(t,name,.webpage,split:nil,height:h), "menu failed to reseat")
          let rows = Target.onScreen()
          check(art.parked && art.visible && art.trim.opacity == 1 && art.panel.level == .normal &&
                Target.seated(art.panel.windowNumber,t,rows,height:h) &&
                Target.front(pid,rows,height:h) == nil,"menu exposed active cover")
          art.webWallpaper = false
          check(!art.visible && !art.panel.isVisible,"disabled tint left residue")
          check(!art.seed(t,name,.webpage,split:nil,height:h),"full pane must retain original colors")
        }
      }
    }
    art.style = .reading
    previousCover = cover
    note("PASS 12 background web tint restores behind another process")
  }
  let initialHides = art.hideCount
  for i in 0..<20 {
    let id = host.ask("front")
    if let cover = previousCover { _ = orderedRows(front: id, back: cover) }
    guard let t = Target.foreground(pid), t.number == id else {
      note(
        "FAIL foreground iteration=\(i) id=\(id) match=\(String(describing:Target.visible(pid,id))) ownIDs=\(Target.onScreen().filter{($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value==pid}.map{($0[kCGWindowNumber as String] as? NSNumber)?.intValue ?? -1})"
      )
      exit(1)
    }
    art.show(t, "Day", .reading)
    syncWindows()
    let cover = other.ask("front")
    previousCover = cover
    let blocked = orderedRows(front: cover, back: id)
    check(Target.front(pid, blocked, height: h) == nil, "occlusion by other app")
    check(art.parkChecked(t, rows: blocked, height: h), "parking host")
    let rows = Target.onScreen()
    let ids = rows.compactMap { ($0[kCGWindowNumber as String] as? NSNumber)?.intValue }
    check(
      Target.seated(art.panel.windowNumber, t, rows, height: h), "ordering by foreign window number"
    )
    check(
      (ids.firstIndex(of: cover) ?? Int.max) < (ids.firstIndex(of: art.panel.windowNumber) ?? -1),
      "cover above layer")
    check(host.ask("front") == id, "new window")
    for n in 0..<6 {
      check(host.ask(String((n + i) % 14)) == id, "resize request")
      // Resize the window behind another app as well as in front.
      if n == 3 { check(other.ask("front") == cover, "cover resize") }
      if n == 4 { check(host.ask("front") == id, "host resize") }
      let order = n == 3 ? orderedRows(front: cover, back: id) : orderedRows(front: id, back: cover)
      guard let r = Target.find(pid, id, order, height: h) else {
        note("FAIL host lost")
        exit(1)
      }
      if let top = Target.front(pid, order, height: h) {
        check(n != 3 && top.number == id, "unexpected foreground")
        art.show(top, "Day", .reading)
        syncWindows()
        check(!art.parked, "failed to resume")
      } else {
        check(n == 3, "unexpected occlusion")
        covered += 1
        check(art.parkChecked(r, rows: order, height: h) && art.parked, "stack during resize")
      }
      check(
        art.visible && art.panel.frame == r.rect && art.hideCount == initialHides, "resize or switch flash")
    }
  }
  check(covered == 20, "expected 20 obscured and 100 foreground resizes")
  note("Resizes obscured: \(covered), foreground: \(120-covered)")
  art.hide()
  host.stop()
  other.stop()
  note("PASS 3 processes, 40 cover/return cycles, 120 frame changes, no hides")
  exit(0)
}
app.run()
