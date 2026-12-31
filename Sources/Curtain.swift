import AVFoundation
import AppKit
import QuartzCore

let base = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Application Support/CodexWhaleInk")
func note(_ s: String) {
  FileHandle.standardOutput.write(
    Data((ISO8601DateFormatter().string(from: Date()) + " " + s + "\n").utf8))
}
func uptimeNow() -> Double { ProcessInfo.processInfo.systemUptime }
struct Target {
  let number: Int
  let rect: CGRect
  static func find(_ pid: pid_t, _ number: Int?, _ rows: [[String: Any]], height: CGFloat)
    -> Target?
  {
    var candidates = [Target]()
    for row in rows {
      guard (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
        (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        ((row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.1,
        let id = (row[kCGWindowNumber as String] as? NSNumber)?.intValue,
        number == nil || number == id,
        let b = row[kCGWindowBounds as String] as? NSDictionary,
        let f = CGRect(dictionaryRepresentation: b), f.width >= 500, f.height >= 340
      else { continue }
      candidates.append(
        Target(
          number: id, rect: CGRect(x: f.minX, y: height - f.maxY, width: f.width, height: f.height))
      )
    }
    return candidates.max { $0.rect.width * $0.rect.height < $1.rect.width * $1.rect.height }
  }
  static func onScreen() -> [[String: Any]] {
    CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
  }
  // Require the panel to be immediately over the original window for
  // the overlapping part of the screen, never over another normal window.
  static func seated(_ panel: Int, _ target: Target, _ rows: [[String: Any]], height: CGFloat)
    -> Bool
  {
    var found = false
    let area = CGRect(
      x: target.rect.minX, y: height - target.rect.maxY, width: target.rect.width,
      height: target.rect.height)
    for row in rows {
      guard let id = (row[kCGWindowNumber as String] as? NSNumber)?.intValue else { continue }
      if id == target.number { return found }
      if id == panel {
        found = true
        continue
      }
      if found, (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        let b = row[kCGWindowBounds as String] as? NSDictionary,
        let f = CGRect(dictionaryRepresentation: b),
        f.intersects(area)
      {
        return false
      }
    }
    return false
  }
  // Only the frontmost matching normal window. Do not paint another app or a small dialog.
  static func foreground(_ pid: pid_t) -> Target? {
    let rows =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    return front(pid, rows, height: CGDisplayBounds(CGMainDisplayID()).height)
  }
  static func front(_ pid: pid_t, _ rows: [[String: Any]], height: CGFloat) -> Target? {
    focus(pid, rows, height: height).main
  }
  // An in-chat preview can be pinned to an internal divider, even with a
  // document or the agents panel open. There is no saved web split then.
  // Restrict this exception to measured transparent shells, not all small
  // foreground windows. Both boxes are in WindowServer coordinates.
  // Browser previews fit either the long or short side into a frame.
  // A portrait preview has a fixed height and content-dependent width.
  static func portrait(_ shell: CGRect, over box: CGRect) -> Bool {
    let compact = abs(shell.height - 532) <= 2 && (240...531).contains(shell.width)
    let large = abs(shell.height - 892) <= 2 && (320...891).contains(shell.width)
    return (compact || large) && (-32...16).contains(shell.minY - box.minY)
      && shell.minX + 66 >= box.minX && shell.maxX - 66 <= box.maxX + 24
      && shell.intersection(box).height >= min(box.height * 0.6, shell.height * 0.5)
  }

  // A controlled browser uses two different windows with matching bounds.
  // During collapse both move across the host and resize with the page.
  // Check the complete stack before trusting a size-independent pair.
  private static func pairedCard(
    _ pid: pid_t, over box: CGRect, host: Int, rows: [[String: Any]]
  ) -> CGRect? {
    var first: CGRect?
    var ids = Set<Int>()
    for row in rows {
      guard let id = (row[kCGWindowNumber as String] as? NSNumber)?.intValue else { continue }
      if id == host { return ids.count == 2 ? first : nil }
      guard let owner = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
        owner != getpid(), (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        ((row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.05,
        let data = row[kCGWindowBounds as String] as? NSDictionary,
        let r = CGRect(dictionaryRepresentation:data), r.width > 2, r.height > 2,
        r.intersects(box)
      else { continue }
      guard owner == pid, r.width >= 224, r.height >= 224, r.width < box.width,
        abs(r.minY - box.minY) <= 32, r.minX + 66 >= box.minX, r.maxX - 66 <= box.maxX,
        r.intersection(box).height >= min(box.height * 0.6, r.height * 0.5),
        first == nil || first == r, ids.insert(id).inserted
      else { return nil }
      first = r
    }
    return nil
  }

  // Attached child windows cannot always be separated from their parent
  // by a panel from another process. Only permit a foreground cutout if
  // every overlapping window above this host is a recognized browser card.
  // Use the same WindowServer snapshot as focus(), including sub-500pt rows.
  static func miniCutout(_ pid: pid_t, host: Target, rows: [[String: Any]], height: CGFloat)
    -> CGRect?
  {
    let box = CGRect(x:host.rect.minX, y:height-host.rect.maxY,
                     width:host.rect.width,height:host.rect.height)
    func localCard(_ r: CGRect) -> CGRect {
      // Exclude the visible card plus a small margin, not its transparent shadow.
      let card = r.insetBy(dx:60,dy:60)
      return CGRect(x:card.minX-box.minX,y:box.maxY-card.maxY,
                    width:card.width,height:card.height)
    }
    let bounds = CGRect(origin:.zero,size:box.size)
    if let pair = pairedCard(pid, over:box, host:host.number, rows:rows) {
      return localCard(pair).intersection(bounds)
    }
    var combined = CGRect.null
    var portraitCard = false
    var frames = Set<Int>()
    for row in rows {
      guard let id = (row[kCGWindowNumber as String] as? NSNumber)?.intValue else { continue }
      if id == host.number {
        guard portraitCard || frames.count >= 2, !combined.isNull else { return nil }
        return combined.intersection(bounds)
      }
      guard let owner = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
        owner != getpid(), (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        ((row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.05,
        let b = row[kCGWindowBounds as String] as? NSDictionary,
        let r = CGRect(dictionaryRepresentation:b), r.intersects(box), r.width > 2, r.height > 2
      else { continue }
      let vertical = portrait(r, over:box)
      guard owner == pid, r.width < box.width,
        vertical || chatPreview(r, over:box) else { return nil }
      frames.insert(id)
      portraitCard = portraitCard || vertical
      combined = combined.union(localCard(r))
    }
    return nil
  }

  static func chatPreview(_ shell: CGRect, over box: CGRect) -> Bool {
    if portrait(shell, over: box) { return true }
    let compact = abs(shell.width - 532) <= 2 && abs(shell.height - 360) <= 2
    // The preview grows vertically with its content. When folding, the
    // wide and narrow shells can both be between the divider and corner.
    let changing = (abs(shell.width - 532) <= 2 && (380...552).contains(shell.height))
      || (abs(shell.width - 892) <= 2 && (760...912).contains(shell.height))
    let top = shell.minY - box.minY
    let right = box.maxX - shell.maxX
    guard (compact && abs(top - 4) <= 6 && right >= 250)
      || (changing && (-24...10).contains(top) && right >= -410) else { return false }
    return shell.minX + 66 >= box.minX && shell.maxY - 66 <= box.maxY
  }

  static func focus(
    _ pid: pid_t, _ rows: [[String: Any]], height: CGFloat, retaining: Int? = nil
  )
    -> (main: Target?, previewHost: Target?)
  {
    var above = [CGRect]()
    for (index, row) in rows.enumerated() {
      guard let owner = (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
        owner != getpid(),
        (row[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
        ((row[kCGWindowAlpha as String] as? NSNumber)?.doubleValue ?? 1) > 0.05,
        let b = row[kCGWindowBounds as String] as? NSDictionary,
        let rect = CGRect(dictionaryRepresentation: b), rect.width > 2, rect.height > 2
      else { continue }
      if owner == pid {
        guard !above.contains(where: { $0.intersects(rect) }) else { return (nil, nil) }
        var previewHost: Target?
        for behind in rows.dropFirst(index + 1) {
          guard let host = find(pid, nil, [behind], height: height) else { continue }
          let box = CGRect(x: host.rect.minX, y: height - host.rect.maxY,
                           width: host.rect.width, height: host.rect.height)
          if rect.width < box.width,
            pairedCard(pid, over:box, host:host.number, rows:rows) == rect {
            return (nil,host)
          }
          // Only count the footprint on the host. Transparent margins can
          // make the shell taller than a small main window. An equally sized
          // window or a separate editor on a second display remains eligible.
          let overlap = box.intersection(rect)
          guard !overlap.isNull, overlap.width >= min(96, rect.width * 0.5),
            overlap.height >= min(80, rect.height * 0.5),
            rect.width < box.width, overlap.width < box.width * 0.88,
            overlap.width * overlap.height < box.width * box.height * 0.72,
            (rect.maxX >= box.maxX - 96 && rect.minY <= box.minY + 96)
              || chatPreview(rect, over: box)
          else { continue }
          // A resizing popover can briefly have a second shell below it.
          // Prefer the tracked host when both shapes look like a parent.
          if host.number == retaining || retaining == nil { return (nil, host) }
          if previewHost == nil { previewHost = host }
        }
        if let host = previewHost { return (nil, host) }
        return (find(pid, nil, [row], height: height), nil)
      }
      above.append(rect)
    }
    return (nil, nil)
  }
  static func visible(_ pid: pid_t, _ number: Int?) -> Target? {
    let rows =
      CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] ?? []
    return find(pid, number, rows, height: CGDisplayBounds(CGMainDisplayID()).height)
  }
}
// Activation, the active flag and the new front-to-back order need not
// arrive on the same run-loop turn. A short, PID-bound retry window takes
// priority over the parked cadence. A return never grants drawing rights.
struct ReturnCadence {
  private var pid: pid_t?
  private var began = 0.0
  static func overview(_ next: Target, relativeTo previous: Target?) -> Bool {
    guard let previous = previous, previous.number == next.number,
      previous.rect.intersects(next.rect), previous.rect.width > 0, previous.rect.height > 0
    else { return false }
    let x = next.rect.width / previous.rect.width
    let y = next.rect.height / previous.rect.height
    return x >= 0.18 && x < 0.995 && abs(x-y) <= 0.006
  }
  mutating func begin(_ id: pid_t, now: Double) {
    pid = id
    began = now
  }
  mutating func cancel() { pid = nil }
  func delay(_ id: pid_t, now: Double) -> TimeInterval? {
    let elapsed = now - began
    guard id == pid, elapsed >= 0, elapsed < 0.48 else { return nil }
    return elapsed < 0.065 ? 1.0 / 120 : 1.0 / 60
  }
}
struct HostHandoff {
  private var candidate: Int?
  private var since: Double = 0
  mutating func deferSwitch(_ next: Target?, from id: Int?, frame: CGRect?, now: Double) -> Bool {
    guard let next = next, let id = id, next.number != id, let frame = frame,
      next.rect.width < frame.width, next.rect.intersects(frame)
    else { candidate = nil; return false }
    let shell = CGRect(x: next.rect.minX, y: -next.rect.maxY,
      width: next.rect.width, height: next.rect.height)
    let box = CGRect(x: frame.minX, y: -frame.maxY, width: frame.width, height: frame.height)
    let corner = abs(shell.width - 532) <= 2 || abs(shell.width - 892) <= 2
    guard Target.chatPreview(shell, over: box)
      || (corner && shell.maxX >= box.maxX - 96 && shell.minY <= box.minY + 96)
    else { candidate = nil; return false }
    if candidate != next.number {
      candidate = next.number
      since = now
    }
    return now - since < 0.18
  }
}
final class Curtain: NSPanel {
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { false }
  var skip: (() -> Void)?
  override func keyDown(with e: NSEvent) { skip?() }
  override func cancelOperation(_ sender: Any?) { skip?() }
  override func mouseDown(with event: NSEvent) { skip?() }
}
final class Intro: NSObject {
  let pid: pid_t
  let start = uptimeNow()
  let panel = Curtain(
    contentRect: NSRect(x: 0, y: 0, width: 800, height: 500),
    styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
  let layer = AVPlayerLayer()
  let player: AVPlayer
  let label = NSTextField(labelWithString: "   点击跳过   ")
  var timer: Timer?
  var first: Double?
  var fade: Double?
  var number: Int?
  var moves = 0
  // Let macOS finish restoring the main window while the player decodes.
  var candidate: Target?
  var stableSince: Double = 0
  #if FIXTURE
    var sample: ((Target, CGRect) -> Void)?
  #endif
  var lastWindow: CGRect?
  var onFadeLayout: ((Target) -> Void)?
  var done = false
  var focused: () -> Bool
  var target: (Int?) -> Target?
  var finish: (String, Int) -> Void
  init(
    pid: pid_t, name: String, focused: @escaping () -> Bool, target: @escaping (Int?) -> Target?,
    finish: @escaping (String, Int) -> Void
  ) {
    self.pid = pid
    self.focused = focused
    self.target = target
    self.finish = finish
    player = AVPlayer(url: media.appendingPathComponent(name + ".mp4"))
    super.init()
    note("prepare pid=\(pid) clip=\(name)")
    player.isMuted = true
    player.actionAtItemEnd = .pause
    player.automaticallyWaitsToMinimizeStalling = false
    panel.isReleasedWhenClosed = false
    panel.isFloatingPanel = false
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 2)
    panel.animationBehavior = .none
    panel.isOpaque = false
    panel.hasShadow = false
    panel.backgroundColor = .clear
    panel.isMovable = false
    panel.hidesOnDeactivate = false
    panel.isExcludedFromWindowsMenu = true
    panel.collectionBehavior = [
      .transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace,
    ]
    panel.skip = { [weak self] in self?.close("skip") }
    let view = panel.contentView!
    view.wantsLayer = true
    let container = view.layer!
    container.cornerCurve = .continuous
    container.cornerRadius = 16
    container.masksToBounds = true
    layer.videoGravity = .resize
    layer.frame = artBox(view.bounds.size)
    layer.player = player
    layer.autoresizingMask = []
    container.addSublayer(layer)
    label.textColor = .white
    label.alignment = .center
    label.font = .systemFont(ofSize: 12, weight: .medium)
    label.wantsLayer = true
    label.layer?.backgroundColor = NSColor(calibratedWhite: 0.09, alpha: 0.73).cgColor
    label.layer?.cornerRadius = 10
    label.layer?.masksToBounds = true
    label.frame = NSRect(x: view.bounds.width - 109, y: 20, width: 88, height: 19)
    label.autoresizingMask = [.minXMargin, .maxYMargin]
    view.addSubview(label)
    let t = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in self?.tick() }
    timer = t
    RunLoop.main.add(t, forMode: .common)
  }
  func tick() {
    let now = uptimeNow()
    if player.status == .failed || player.currentItem?.status == .failed {
      return close("media-error")
    }
    guard now - start < 30, now - (first ?? now) < 14 else { return close("timeout") }
    guard focused(), let w = target(number) else {
      if first != nil { return close("hidden") }
      candidate = nil
      if now - start > 15 { close("no-visible-main") }
      return
    }
    if first == nil {
      if candidate?.number != w.number || candidate?.rect != w.rect {
        candidate = w
        stableSince = now
      }
      guard now - stableSince >= 0.16 else { return }
    }
    let moved = lastWindow != w.rect
    if lastWindow != nil && moved { moves += 1 }
    lastWindow = w.rect
    let time = player.currentTime().seconds
    // Geometry comes exclusively from the host, never the playback clock.
    let frame = w.rect
    if moved || panel.frame != frame || layer.frame != artBox(frame.size) {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      panel.setFrame(frame, display: false)
      layer.frame = artBox(panel.contentView!.bounds.size)
      panel.contentView?.layer?.cornerRadius =
        NSScreen.screens.contains(where: { $0.frame.equalTo(w.rect) }) ? 0 : 16
      CATransaction.commit()

    }
    if first == nil {
      guard layer.isReadyForDisplay else { return }
      number = w.number
      first = now
      #if FIXTURE
        panel.ignoresMouseEvents = true
        panel.alphaValue = 0.01
      #endif
      panel.orderFrontRegardless()
      #if !FIXTURE
        panel.makeKey()
      #endif
      player.playImmediately(atRate: 1)
      note(
        "playing pid=\(pid) size=\(Int(frame.width))x\(Int(frame.height)) wait=\(String(format:"%.2f",now-start))"
      )
    }
    #if FIXTURE
      sample?(w, panel.frame)
    #endif
    if fade == nil && time >= 10.8 {
      fade = now
      onFadeLayout?(w)
      note("fade pid=\(pid) aligned=\(panel.frame==w.rect)")
    } else if fade != nil && moved {
      onFadeLayout?(w)
    }
    if let f = fade {
      let t = min(1, (now - f) / 0.82)
      #if FIXTURE
        panel.alphaValue = 0.01 * (1 - t * t * (3 - 2 * t))
      #else
        panel.alphaValue = 1 - t * t * (3 - 2 * t)
      #endif
      if t >= 1 { close("complete") }
    }
  }
  func close(_ why: String) {
    if done { return }
    done = true
    timer?.invalidate()
    timer = nil
    panel.orderOut(nil)
    panel.close()
    player.pause()
    layer.player = nil
    note("end pid=\(pid) reason=\(why) follow=\(moves)")
    finish(why, moves)
  }
}

final class Tracker {
  var seen = Set<pid_t>()
  var intro: Intro?
  func begin(_ pid: pid_t, themed: Bool) -> Bool {
    guard pid > 0, seen.insert(pid).inserted else { return false }
    if themed { note("renderer wallpaper pid=\(pid)") }
    return true
  }
  func end(_ pid: pid_t) {
    seen.remove(pid)
    if intro?.pid == pid { intro?.close("exit") }
  }
}
#if !FIXTURE
  let host = "com.openai.codex"
  func match(_ a: NSRunningApplication) -> Bool {
    guard !a.isTerminated, a.bundleIdentifier == host, let url = a.bundleURL else { return false }
    let app = url.standardizedFileURL
    let folder = app.deletingLastPathComponent().path
    let userApplications = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      "Applications"
    ).path
    return (folder == "/Applications" || folder == userApplications)
      && ["ChatGPT.app", "Codex.app"].contains(app.lastPathComponent)
  }
  func themed(_ pid: pid_t) -> Bool {
    // Leave wallpaper to Dream Skin on its launch path. No connection to the client.
    let p = Process()
    let pipe = Pipe()
    p.executableURL = URL(fileURLWithPath: "/bin/ps")
    p.arguments = ["-p", String(pid), "-o", "command="]
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return false }
    let s = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    p.waitUntilExit()
    return s.contains(" --remote-debugging-port=")
      && s.contains(" --remote-debugging-address=127.0.0.1")
  }
  final class Service: NSObject, NSApplicationDelegate {
    let tracker = Tracker()
    let ws = NSWorkspace.shared
    let wallpaper = Wallpaper()
    let pane = PaneReader()
    let styles = StyleMenu(directory: base)
    var timer: Timer?
    var returning = ReturnCadence()
    var settledHost: Target?
    var frontObserver: NSKeyValueObservation?
    var current: NSRunningApplication?
    var skin = false
    var lastPalette: Double = 0
    var palette = "Day"
    var lastFrame: CGRect?
    var quickUntil: Double = 0
    var background = false
    var webActive = false
    var layout = PaneGuard()
    var mask = SplitMask()
    var handoff = HostHandoff()
    var trackedWindow: Int?
    var activeTarget: Target?
    var activeMode = Pane.standard
    var inputTimer: Timer?
    var pointer: CGPoint?
    var pressRole = PointerRole.unknown
    var edgeDrag: EdgeDrag?
    var ignoreUntilRelease = false

    func pauseInput(keepFold: Bool = false) {
      if !keepFold { mask = SplitMask() }
      inputTimer?.invalidate()
      inputTimer = nil
      activeTarget = nil
      pointer = nil
      edgeDrag = nil
      pressRole = .unknown
      layout.cancelPress()
    }
    func sampleInput() {
      guard let target = activeTarget, let a = current, a.isActive, !a.isHidden,
        !a.isTerminated, tracker.intro == nil
      else { return pauseInput() }
      let down = NSEvent.pressedMouseButtons & 1 != 0
      if ignoreUntilRelease {
        if !down { ignoreUntilRelease = false }
        return
      }
      guard down || pointer != nil || edgeDrag != nil else { return }
      let now = uptimeNow()
      if !down && edgeDrag != nil {
        edgeDrag = nil
        refresh()
        return
      }
      var next: CGPoint?
      if down {
        let point = NSEvent.mouseLocation
        if pointer == nil && edgeDrag == nil {
          edgeDrag = EdgeDrag(target.rect, point: point, now: now)
          if edgeDrag == nil {
            guard target.rect.contains(point) else {
              ignoreUntilRelease = true
              return
            }
            pressRole =
              activeMode == .webpage ? PointerRole.classify(NSCursor.currentSystem) : .unknown
          }
        }
        if let edge = edgeDrag {
          guard point != edge.previous else { return }
          quickUntil = now + 0.20
          refresh()
          return
        }
        next = CGPoint(x: point.x - target.rect.minX, y: target.rect.maxY - point.y)
      }
      guard next != pointer else { return }
      let button = next ?? pointer
      let releasing = pointer != nil && next == nil
      pointer = next
      if let button = button, PaneGuard.rightButton(button, width: target.rect.width) {
        quickUntil = now + 0.40
        if releasing { refresh(); return }
        schedule()
      }
      draw(target, mode: activeMode, now: now)
    }
    func watchInput(_ target: Target, _ mode: Pane) {
      if trackedWindow != target.number {
        pauseInput()
        layout = PaneGuard()
        trackedWindow = target.number
      }
      activeTarget = target
      activeMode = mode
      guard inputTimer == nil else { return }
      // A press already in progress when switching windows or apps has
      // no trustworthy starting point. Wait for the next complete gesture.
      ignoreUntilRelease = NSEvent.pressedMouseButtons & 1 != 0
      let t = Timer(timeInterval: 1.0 / 90, repeats: true) { [weak self] _ in self?.sampleInput() }
      inputTimer = t
      RunLoop.main.add(t, forMode: .common)
    }
    func stopPaper() {
      wallpaper.hide()
      timer?.invalidate()
      timer = nil
      lastFrame = nil
      quickUntil = 0
      background = false
      webActive = false
      pauseInput()
    }
    func reactivate(_ a: NSRunningApplication) {
      guard current?.processIdentifier == a.processIdentifier,
        !a.isTerminated, !skin, tracker.intro == nil else { return }
      returning.begin(a.processIdentifier, now: uptimeNow())
      if a.isActive && !a.isHidden { refresh() } else { schedule() }
    }
    func schedule() {
      timer?.invalidate()
      let now = uptimeNow()
      let retry = current.flatMap { returning.delay($0.processIdentifier, now: now) }
      guard let a = current, !a.isTerminated, !skin, tracker.intro == nil,
        retry != nil || (!a.isHidden && (a.isActive || wallpaper.visible))
      else {
        timer = nil
        return
      }
      let quick = now < quickUntil
      let interval: TimeInterval = retry ?? (background
        ? 0.22 : (quick ? 1.0 / 60 : (webActive ? (wallpaper.visible ? 0.032 : 0.10) : 0.07)))
      let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in self?.refresh() }
      timer = t
      t.tolerance = retry == nil ? interval * 0.08 : 0
      RunLoop.main.add(t, forMode: .common)
    }
    func track(_ a: NSRunningApplication) {
      guard !a.isTerminated && !skin && tracker.intro == nil && a.isActive && !a.isHidden else {
        return
      }
      refresh()
    }
    func seedBackground(_ a: NSRunningApplication) {
      guard !a.isActive, !a.isHidden, !a.isTerminated, !skin, tracker.intro == nil,
            !wallpaper.visible else { return }
      let pid = a.processIdentifier
      let h = CGDisplayBounds(CGMainDisplayID()).height
      let rows = Target.onScreen()
      let own = rows.filter {
        ($0[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid
          && ($0[kCGWindowLayer as String] as? NSNumber)?.intValue == 0
      }
      // A detached popup, second editor or hidden host is ambiguous.
      guard own.count == 1, let host = Target.find(pid, nil, own, height:h) else { return }
      let mode = pane.current()
      if wallpaper.seed(host, palette, mode, split:pane.split, height:h) {
        settledHost = host
        trackedWindow = host.number
        lastFrame = host.rect
        background = true
        styles.showContext(mode, canSplit:(pane.split?.width(in:host.rect.width) ?? 0) > 0,
                           agents:pane.agents, pending:pane.awaitingLayout, placeholder:pane.placeholder)
        note("background wallpaper seated")
      }
    }
    func park(_ a: NSRunningApplication) {
      pauseInput()
      guard wallpaper.visible, let id = wallpaper.last else { return stopPaper() }
      let h = CGDisplayBounds(CGMainDisplayID()).height
      let rows = Target.onScreen()
      guard let w = Target.find(a.processIdentifier, id, rows, height: h) else {
        return stopPaper()
      }
      if !wallpaper.miniActive && pane.current() == .webpage {
        wallpaper.protectWeb(palette, split: pane.split)
        styles.showContext(.webpage, canSplit: (pane.split?.width(in: w.rect.width) ?? 0) > 0,
                           agents: pane.agents, pending: pane.awaitingLayout, placeholder: pane.placeholder)
      }
      guard wallpaper.parkChecked(w, rows: rows, height: h) else { return stopPaper() }
      background = true
    }
    func draw(_ target: Target, mode: Pane, now: Double) {
      let wasToggling = layout.togglingRight
      let result = layout.resolve(
        mode, split: pane.split, width: target.rect.width,
        sidebar: pane.sidebar, pointer: pointer, now: now, cursor: pressRole,
        windowOrigin: target.rect.origin, confirmedClosed: pane.confirmedClosed)
      if result.waiting {
        if layout.togglingRight && wallpaper.last == target.number {
          if wallpaper.webWallpaper {
            // Use the light layer while the panel opens instead of blanking
            // the window and fading it in again after the settings write.
            wallpaper.show(target, palette, .webpage, split: pane.split)
            styles.showContext(.webpage, canSplit: (pane.split?.width(in: target.rect.width) ?? 0) > 0, agents: pane.agents, pending: pane.awaitingLayout, placeholder: pane.placeholder)
            return
          }
          if wallpaper.holdWeb(target) { return }
        }
        // Toolbar clicks may precede the first preview row or the saved split.
        // There is no divider to wait for on an already tinted web surface.
        if wallpaper.webWallpaper && wallpaper.last == target.number && wallpaper.modeShown == .webpage {
          wallpaper.show(target, palette, .webpage, split: pane.split)
          styles.showContext(.webpage, canSplit: (pane.split?.width(in: target.rect.width) ?? 0) > 0, agents: pane.agents, pending: pane.awaitingLayout, placeholder: pane.placeholder)
          return
        }
        if wallpaper.miniActive && layout.leavingPreview(now: now) {
          wallpaper.endMini()
          if wallpaper.holdWeb(target) { return }
        }
        if layout.foldInProgress && wallpaper.holdWeb(target) {
          wallpaper.completeFold(target, split: mask.finishFold(size: target.rect.size, now: now))
          return
        }
        mask = SplitMask()
        if layout.leavingPreview(now: now) && wallpaper.holdWeb(target) { return }
        wallpaper.suspend()
        return
      }
      styles.showContext(mode, canSplit: (result.split?.width(in: target.rect.width) ?? 0) > 0,
                         agents: pane.agents, pending: pane.awaitingLayout, placeholder: pane.placeholder)
      let clip = mask.render(result.split, size: target.rect.size, now: now,
        enabled: mode == .webpage && !wallpaper.webWallpaper && wallpaper.style == .illustration,
        dragging: layout.dragging)
      if mask.catchingUp { quickUntil = now + 0.14 }
      wallpaper.show(target, palette, mode, split: clip, immediate: wasToggling)
    }
    func refresh() {
      guard let a = current, !a.isTerminated, !skin, tracker.intro == nil else {
        returning.cancel()
        return stopPaper()
      }
      defer { schedule() }
      guard !a.isHidden else { return stopPaper() }
      guard a.isActive else {
        if !background || returning.delay(a.processIdentifier, now:uptimeNow()) == nil { park(a) }
        return
      }
      let mode = pane.current()
      webActive = mode == .webpage
      let now = uptimeNow()
      if now - lastPalette > 1.0 {
        lastPalette = now
        palette = Palette.current()
      }
      let rows = Target.onScreen()
      let h = CGDisplayBounds(CGMainDisplayID()).height
      let focus = Target.focus(
        a.processIdentifier, rows, height: h, retaining: trackedWindow)
      let recent = returning.delay(a.processIdentifier, now: now) != nil
      let inOverview = recent && (focus.main.map {
        ReturnCadence.overview($0, relativeTo: settledHost)
      } ?? false)
      wallpaper.followOverview(inOverview)
      if !recent, let target = focus.main { settledHost = target }
      // If the main row disappears for one snapshot, do not reset its
      // divider state or paint a preview as a new standalone editor.
      if handoff.deferSwitch(focus.main, from: trackedWindow, frame: lastFrame, now: now) {
        pauseInput()
        wallpaper.suspend()
        quickUntil = now + 0.20
        return
      }
      if let host = focus.previewHost {
        // Only the main window owns the wallpaper, even during a card animation.
        let down = NSEvent.pressedMouseButtons & 1 != 0
        if trackedWindow != host.number {
          mask = SplitMask()
          layout = PaneGuard()
          trackedWindow = host.number
        }
        let stationary = lastFrame == host.rect && wallpaper.miniActive
        lastFrame = host.rect
        layout.coveredByPreview(now: now, down: down || pointer != nil)
        pauseInput(keepFold: layout.foldInProgress)
        if let hole = Target.miniCutout(a.processIdentifier, host:host, rows:rows, height:h) {
          wallpaper.showMini(host, palette, mode, split:pane.split, hole:hole)
          styles.showContext(mode,canSplit:pane.split != nil,mini:true)
          if wallpaper.webWallpaper && wallpaper.miniActive {
            // A moving card does not invalidate a full-size web image.
            // Use normal foreground web cadence once the host settles.
            webActive = true
            background = false
            if !stationary || down { quickUntil = now + 0.12 }
            return
          }
        } else {
          wallpaper.underPreview(host, rows: rows, height: h, webActive: webActive)
        }
        if layout.foldInProgress && wallpaper.parked {
          wallpaper.completeFold(host, split: mask.finishFold(size: host.rect.size, now: now))
        }
        // A real app switch can poll slowly. Here the user may reopen the
        // pane while still hovering. Keep foreground cadence and catch taps.
        background = false
        quickUntil = now + 0.12
        return
      }
      guard let target = focus.main else {
        pauseInput()
        if webActive && wallpaper.modeShown != .webpage { wallpaper.hide() }
        if wallpaper.visible { park(a) }
        return
      }
      background = false
      if target.rect != lastFrame {
        quickUntil = now + 0.24
        lastFrame = target.rect
      }
      // The click that dismisses the preview may be visible for the
      // first time here. watchInput intentionally ignores a held button.
      if layout.previewPresent && trackedWindow == target.number {
        layout.dismissedPreview(now: now, down: NSEvent.pressedMouseButtons & 1 != 0)
      }
      watchInput(target, mode)
      if edgeDrag != nil, NSEvent.pressedMouseButtons & 1 != 0,
        let clipped = edgeDrag?.clipped(target.rect, point: NSEvent.mouseLocation, now: now)
      {
        draw(Target(number: target.number, rect: clipped), mode: mode, now: now)
        CATransaction.flush()
      } else {
        draw(target, mode: mode, now: now)
      }
    }
    @objc func deactivate(_ n: Notification) {
      guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        a.processIdentifier == current?.processIdentifier
      else { return }
      returning.cancel()
      wallpaper.followOverview(false)
      pauseInput()
      if n.name == NSWorkspace.didHideApplicationNotification || a.isHidden {
        stopPaper()
      } else if wallpaper.visible {
        park(a)
        schedule()
      }
      if tracker.intro?.first != nil { tracker.intro?.close("hidden") }
    }
    @objc func changeSpace(_ n: Notification) {
      guard let a = current, !a.isTerminated, !a.isHidden else { return stopPaper() }
      if a.isActive { reactivate(a) }
      else {
        stopPaper()
        // A space switch can be reported before its activation.
        if ws.frontmostApplication?.processIdentifier == a.processIdentifier { reactivate(a) }
      }
    }
    // Preserve preview ownership and the current stacking level while the
    // macOS menu is tracking the pointer outside the client.
    func syncMenuLayout() {
      guard let a = current, !a.isTerminated, !a.isHidden, !skin,
        tracker.intro == nil, !wallpaper.miniActive else { return }
      let mode = styles.syncLayout(pane, paper: wallpaper, palette: palette,
                                   width: lastFrame?.width ?? 0)
      webActive = mode == .webpage
      if webActive && activeTarget != nil { activeMode = .webpage }
    }
    func applicationDidFinishLaunching(_ notification: Notification) {
      wallpaper.webWallpaper = styles.webWallpaper
      wallpaper.style = styles.selection
      wallpaper.opacityPercent = styles.opacityPercent
      styles.onOpacity = { [weak self] value in
        self?.wallpaper.opacityPercent = value
        CATransaction.flush()
      }
      styles.onOpen = { [weak self] in self?.syncMenuLayout() }
      styles.onChange = { [weak self] style in
        guard let self = self else { return }
        self.wallpaper.webWallpaper = self.styles.webWallpaper
        self.wallpaper.style = style
        self.wallpaper.opacityPercent = self.styles.opacityPercent
        self.syncMenuLayout()
        guard let a = self.current else { return }
        if a.isActive {
          self.track(a)
        } else if !self.wallpaper.visible {
          // Turning off web tint can hide the entire panel. The menu may
          // still have focus when it is turned on again. Only reseat it
          // below other apps if the host and stacking order are unambiguous.
          self.palette = Palette.current()
          self.lastPalette = uptimeNow()
          self.seedBackground(a)
          self.schedule()
        }
      }
      // NSWorkspace can publish the frontmost PID before didActivate.
      // Re-read it on the main loop and discard stale callbacks.
      frontObserver = ws.observe(\.frontmostApplication, options: [.new]) { [weak self] _, event in
        guard let application = event.newValue ?? nil else { return }
        let pid = application.processIdentifier
        DispatchQueue.main.async { [weak self] in
          guard let self = self, let a = self.current, a.processIdentifier == pid,
            self.ws.frontmostApplication?.processIdentifier == pid else { return }
          self.reactivate(a)
        }
      }
      let nc = ws.notificationCenter
      nc.addObserver(
        self, selector: #selector(launch(_:)), name: NSWorkspace.didLaunchApplicationNotification,
        object: nil)
      nc.addObserver(
        self, selector: #selector(launch(_:)), name: NSWorkspace.didActivateApplicationNotification,
        object: nil)
      nc.addObserver(
        self, selector: #selector(quit(_:)), name: NSWorkspace.didTerminateApplicationNotification,
        object: nil)
      for event in [
        NSWorkspace.didDeactivateApplicationNotification,
        NSWorkspace.didHideApplicationNotification,
      ] {
        nc.addObserver(self, selector: #selector(deactivate(_:)), name: event, object: nil)
      }
      nc.addObserver(
        self, selector: #selector(changeSpace(_:)),
        name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
      nc.addObserver(
        self, selector: #selector(launch(_:)), name: NSWorkspace.didUnhideApplicationNotification,
        object: nil)
      for a in NSRunningApplication.runningApplications(withBundleIdentifier: host) where match(a) {
        tracker.seen.insert(a.processIdentifier)
        current = a
        skin = themed(a.processIdentifier)
        if !skin && (!a.isActive || a.isHidden) {
          palette = Palette.current()
          lastPalette = uptimeNow()
          wallpaper.prepare(palette)
          seedBackground(a)
        }
        if !a.isActive && !a.isHidden { schedule() } else { reactivate(a) }
      }
      styles.display(current != nil && !skin)
      note("ready v6.6.12-tabs existing=\(tracker.seen.count)")
    }
    @objc func launch(_ n: Notification) {
      guard let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        match(a)
      else { return }
      let pid = a.processIdentifier
      if tracker.seen.contains(pid) {
        if current?.processIdentifier == pid { reactivate(a) }
        return
      }
      returning.cancel()
      settledHost = nil
      stopPaper()
      trackedWindow = nil
      current = a
      skin = themed(pid)
      styles.display(!skin)
      palette = Palette.current()
      lastPalette = uptimeNow()
      if let date = a.launchDate, Date().timeIntervalSince(date) > 30 {
        tracker.seen.insert(pid)
        track(a)
        return
      }
      guard tracker.begin(pid, themed: skin) else { return }
      if skin {
        // Publish a short-lived claim only for this cold launch, so the in-page fallback defers.
        let lease = base.appendingPathComponent("native-intro-v6.pid")
        do { try Data(String(pid).utf8).write(to: lease, options: .atomic) } catch { return }
      }
      tracker.intro?.close("replaced")
      tracker.intro = Intro(
        pid: pid, name: palette, focused: { !a.isTerminated && !a.isHidden && a.isActive },
        target: { Target.visible(pid, $0) },
        finish: { [weak self] reason, _ in
          guard let self = self else { return }
          self.tracker.intro = nil
          if reason != "exit" && reason != "replaced" {
            self.track(a)
          }
        })
      tracker.intro?.onFadeLayout = { [weak self] w in
        guard let self = self, !self.skin, a.isActive, !a.isHidden,
          let front = Target.foreground(pid), front.number == w.number
        else { return }
        self.lastFrame = w.rect
        self.draw(w, mode: self.pane.current(), now: uptimeNow())
      }
    }
    @objc func quit(_ n: Notification) {
      if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
        a.bundleIdentifier == host
      {
        if current?.processIdentifier == a.processIdentifier {
          returning.cancel()
          settledHost = nil
          stopPaper()
          current = nil
          styles.display(false)
        }
        tracker.end(a.processIdentifier)
      }
    }
  }
#endif
