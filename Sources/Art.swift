import AppKit
import QuartzCore
import ImageIO

#if FIXTURE
  let media = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(
    "films")
#else
  let media = base.appendingPathComponent("films-v6")
#endif
func display(_ window: CGRect) -> NSScreen? {
  func area(_ d: NSScreen) -> CGFloat {
    let b = window.intersection(d.frame)
    return b.isNull ? 0 : b.width * b.height
  }
  return NSScreen.screens.max { area($0) < area($1) }
}
func artBox(_ size: CGSize) -> CGRect {
  let width = max(size.width, size.height * 16 / 9)
  return CGRect(
    x: size.width - width, y: (size.height - width * 9 / 16) / 2, width: width,
    height: width * 9 / 16)
}
final class Paper: NSPanel {
  // The host already has a screen-constrained frame. A second adjustment
  // can shift only our layer when the window straddles two displays.
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    frameRect
  }
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
final class Wallpaper {
  let panel = Paper(
    contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  let art = CALayer(), wash = CAGradientLayer(), density = CAGradientLayer(),
    trim = CAGradientLayer()
  private let canvas = CALayer()
  // Night highlights are almost white. Add blue only within their existing
  // silhouette above the default strength. No page pixels are sampled.
  private let accent = CALayer(), accentMask = CALayer()
  private let exclusion = CAShapeLayer()
  private struct Mini {
    let pane: Pane
    let split: WebSplit?
    let hole: CGRect
  }
  private var mini: Mini?
  private var cutout: CGRect? { webWallpaper ? nil : mini?.hole }
  var miniActive: Bool { mini != nil }
  var last: Int?
  var clip: String = ""
  private(set) var modeShown = Pane.standard
  private(set) var parked = false
  private(set) var hideCount = 0
  var webWallpaper = false {
    didSet {
      if webWallpaper != oldValue && (modeShown == .webpage || miniActive) { repaint() }
    }
  }
  var style = WallpaperStyle.reading {
    didSet { if style != oldValue { repaint() } }
  }
  // Scale the original pigment and wash stops, never the navigation fade
  // or the mask. Always use the original stops so resetting is lossless.
  var opacityPercent = 100 {
    didSet { if oldValue != opacityPercent { repaint() } }
  }
  private var appliedOpacity = 100
  private func adjusted(_ alpha: CGFloat) -> CGFloat {
    if opacityPercent == 100 { return alpha }
    return min(1, max(0, alpha * CGFloat(opacityPercent) / 100))
  }
  private var appliedWebWallpaper = false
  private func allowed(_ mode: Pane, _ split: WebSplit?) -> Bool {
    mode != .webpage || webWallpaper || (style == .illustration && split != nil)
  }
  private func repaint() {
    // Don't raise a parked panel when changing preferences from the menu.
    guard visible, let id = last else { return }
    let mode = mini.map { webWallpaper ? Pane.webpage : $0.pane } ?? modeShown
    let split = mini.map { $0.split } ?? webSplit
    guard allowed(mode, split) else { return hide() }
    if miniActive { syncMiniMask() }
    paint(Target(number: id, rect: panel.frame), clip, mode, split)
  }
  // A menu can take focus before the next foreground refresh. Reconcile a
  // newly discovered web surface in place, without raising a parked panel.
  func protectWeb(_ name: String, split: WebSplit?) {
    guard visible, !miniActive, let id = last else { return }
    let host = Target(number: id, rect: panel.frame)
    var safe = split
    if modeShown == .webpage, let current = webSplit, let next = split,
      current.width(in: host.rect.width) < next.width(in: host.rect.width) {
      safe = current
    }
    guard allowed(.webpage, safe) else { return hide() }
    paint(host, name, .webpage, safe)
  }
  private var webSplit: WebSplit?
  private var appliedStyle: WallpaperStyle?
  // Only the current palette is retained. Reuse the source for the richer
  // right margin and cache each pigment plate on its first use.
  private enum Plate { case source, ink, soft }
  private var plates = [Plate: CGImage]()
  private var cachedName: String?
  // Preparing an inactive client's first frame must not unpark or order a window.
  func prepare(_ name: String) {
    _ = plate(name, soft: false, vivid: name == "Day" && style == .illustration)
  }
  private(set) var decodes = 0
  private func plate(_ name: String, soft: Bool, vivid: Bool) -> CGImage? {
    let key: Plate = vivid ? .source : (soft && name == "Day" ? .soft : .ink)
    if name != cachedName {
      cachedName = name
      plates.removeAll(keepingCapacity: true)
    }
    if let hit = plates[key] { return hit }
    if plates[.source] == nil {
      guard
        let src = CGImageSourceCreateWithURL(media.appendingPathComponent(name + ".png") as CFURL, nil),
        let img = CGImageSourceCreateImageAtIndex(src, 0, [
          kCGImageSourceShouldCacheImmediately: true
        ] as CFDictionary)
      else { return nil }
      plates[.source] = img
      decodes += 1
    }
    guard let source = plates[.source] else { return nil }
    if vivid { return source }
    let result = pigment(source, day: name == "Day", soft: key == .soft)
    plates[key] = result
    return result
  }
  private func illustrated(_ mode: Pane) -> Bool {
    style == .illustration && (mode == .standard || mode == .start || mode == .webpage)
  }
  private let frontLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
  // Inactive: share the normal application level, immediately above the
  // host and below the app in front of it. Do not keep a floating panel.
  private func updateFrame(_ w: Target) {
    if panel.frame != w.rect { panel.setFrame(w.rect, display: false) }
    var b = panel.contentView!.bounds
    canvas.frame = b
    if let hole = cutout { setMiniMask(hole, bounds:b) }
    if !webWallpaper, let split = webSplit {
      b.size.width = split.width(in: b.width)
      // The root mask clips the tint and the image together. Keep the same
      // full panel for window stacking and avoid resizing the host.
      if b.size.width <= 0 {
        trim.frame = .zero
        return
      }
    }
    panel.contentView!.layer!.cornerRadius = display(w.rect)?.frame == w.rect ? 0 : 16
    // Size against the host only. The chat pane is a viewport onto
    // the same full-size artwork. Its right edge anchors the portrait.
    let full = artBox(panel.contentView!.bounds.size)
    art.frame = full.offsetBy(dx: b.maxX - full.maxX, dy: 0)
    if accent.superlayer != nil {
      accent.frame = art.bounds
      accentMask.frame = accent.bounds
    }
    density.frame = b.offsetBy(dx: -art.frame.minX, dy: -art.frame.minY)
    wash.frame = b
    trim.frame = b
    if modeShown == .webpage && webWallpaper {
      // One quiet, stationary image across the entire window. No color wash.
      let peak: CGFloat = style == .reading ? 0.055 : 0.105
      density.colors = [0.70, 0.54, 0.60, 0.76, 1.0, 0.78].map {
        NSColor.black.withAlphaComponent(adjusted(peak * $0)).cgColor
      }
      density.locations = [0, 0.28, 0.5, 0.68, 0.9, 1]
      return
    }
    if illustrated(modeShown) {
      if !webWallpaper, let split = webSplit {
        // One continuous image from the window's left edge to the web mask.
        // Sidebar width only affects opacity, never image position or scale.
        let chat = max(0, b.width - split.inset)
        let room = min(1, max(0, (chat - 280) / 740))
        let peak = (clip == "Day" ? 0.12 : 0.10) + 0.06 * room
        let soft: CGFloat = clip == "Day" ? 0.088 : 0.095
        let levels: [CGFloat] = [soft, soft, 0.068, 0.070, peak * 0.8, peak, 0]
        let stops: [CGFloat] = [0, 0.12, 0.43, 0.63, 0.79, 0.91, 1]
        density.colors = levels.map { NSColor.black.withAlphaComponent(adjusted($0)).cgColor }
        density.locations = stops.enumerated().map { index, stop in
          NSNumber(value: Double(index == 0 ? 0 : (split.inset + stop * chat) / b.width))
        }
        return
      }
      // Protect an 820 pt centered column, including a 360 pt sidebar.
      // In a narrow window keep the saturated accent in the outer margin.
      let edge = min(1 - 24 / b.width, 0.5 + 592 / b.width)
      let blend = min(0.085, (1 - edge) * 0.65)
      if modeShown == .start {
        // Keep the strong artwork beyond the new-tab controls, too.
        let space = min(1, max(0, (b.width - 760) / 680))
        let peak = clip == "Day" ? 0.43 + space * 0.35 : 0.34 + space * 0.19
        let levels: [CGFloat] =
          clip == "Day"
          ? [0.067, 0.055, 0.092, 0.122, 0.155, peak, peak + 0.03]
          : [0.10, 0.075, 0.095, 0.155, 0.19, peak, peak + 0.025]
        density.colors = levels.map { NSColor.black.withAlphaComponent(adjusted($0)).cgColor }
        density.locations = [0, 0.12, 0.26, max(0.4,edge-0.15),edge,edge+blend,1]
          .map { NSNumber(value: Double($0)) }
        return
      }
      // Account for the sidebar and a centered chat column. Narrow windows
      // have less spare space, so keep the strong part close to the edge.
      let room = min(1, max(0, (b.width - 1050) / 310))
      let edgeAlpha = clip == "Day" ? 0.40 + 0.48 * room : 0.32 + 0.23 * room
      let levels: [CGFloat] =
        clip == "Day"
        ? [0.066, 0.052, 0.095, 0.125, 0.155, edgeAlpha, edgeAlpha + 0.04]
        : [0.11, 0.078, 0.10, 0.165, 0.21, edgeAlpha, edgeAlpha + 0.03]
      density.colors = levels.map { NSColor.black.withAlphaComponent(adjusted($0)).cgColor }
      density.locations = [0, 0.26, 0.46, max(0.47, edge - 0.10), edge, edge + blend, 1]
        .map { NSNumber(value: Double($0)) }
    }
  }
  // Only while a verified foreground window expands out of the overview.
  // AppKit otherwise scales a transient panel to zero independently of the
  // host. The panel still follows the host bounds on every measured frame.
  func followOverview(_ enabled: Bool) {
    if panel.collectionBehavior.contains(.stationary) == enabled { return }
    panel.collectionBehavior = [enabled ? .stationary : .transient,
                                .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
  }
  // When launched with an existing background client, put a transparent
  // normal-level panel next to that host. Reveal only after validating order.
  func seed(_ w: Target, _ name: String, _ mode: Pane, split: WebSplit?, height: CGFloat) -> Bool {
    guard !visible, allowed(mode, split),
      !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast,
      !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency else { return false }
    followOverview(false)
    panel.level = .normal
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    trim.removeAnimation(forKey: "return")
    trim.opacity = 0
    paint(w, name, mode, mode == .webpage ? split : nil, behindCover: true)
    CATransaction.commit()
    guard visible else { return false }
    CATransaction.flush()
    let next = Target.onScreen()
    guard Target.seated(panel.windowNumber, w, next, height:height) else {
      hide()
      return false
    }
    parked = true
    restoreOpacity(immediate:true)
    CATransaction.flush()
    return true
  }
  func park(_ w: Target, reanchor: Bool = false) {
    followOverview(false)
    guard visible, last == w.number else { return hide() }
    if panel.frame != w.rect {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      updateFrame(w)
      CATransaction.commit()
    }
    if !parked || reanchor {
      panel.level = .normal
      panel.order(.above, relativeTo: w.number)
      // Commit the new z-order before WindowServer is queried for it.
      CATransaction.flush()
      NSApp.updateWindows()
      parked = true
    }
  }
  // Another app can reorder its windows while the panel is parked. If
  // placement drifted, correct once and verify the result before keeping it.
  func parkChecked(_ target: Target, rows: [[String: Any]], height: CGFloat) -> Bool {
    guard visible, last == target.number else { return false }
    let current = parked && Target.seated(panel.windowNumber, target, rows, height: height)
    park(target, reanchor: !current)
    if current { return true }
    if Target.seated(panel.windowNumber, target, Target.onScreen(), height: height) { return true }
    hide()
    return false
  }
  func resume() {
    if parked || panel.level != frontLevel {
      panel.level = frontLevel
      parked = false
    }
  }
  var visible = false
  init() {
    panel.isReleasedWhenClosed = false
    panel.isFloatingPanel = false
    panel.level = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
    panel.animationBehavior = .none
    panel.backgroundColor = .clear
    panel.isOpaque = false
    panel.hasShadow = false
    panel.isMovable = false
    panel.ignoresMouseEvents = true
    panel.hidesOnDeactivate = false
    panel.isExcludedFromWindowsMenu = true
    panel.setAccessibilityElement(false)
    panel.collectionBehavior = [
      .transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace,
    ]
    let view = panel.contentView!
    view.wantsLayer = true
    let root = view.layer!
    root.masksToBounds = true
    root.cornerCurve = .continuous
    root.addSublayer(canvas)
    canvas.addSublayer(wash)
    canvas.addSublayer(art)
    exclusion.fillRule = .evenOdd
    exclusion.fillColor = NSColor.black.cgColor
    root.mask = trim
    art.contentsGravity = .resize
    art.minificationFilter = .trilinear
    art.mask = density
    for g in [wash, density] {
      g.startPoint = CGPoint(x: 0, y: 0.5)
      g.endPoint = CGPoint(x: 1, y: 0.5)
    }
    trim.startPoint = CGPoint(x: 0, y: 0)
    trim.endPoint = CGPoint(x: 0, y: 1)
    wash.locations = [0, 0.18, 0.42, 0.73, 1]
  }
  // Suppress both pigment and wash while the host saves its new layout.
  // Keep this panel seated, without changing the user's wallpaper choice.
  func suspend() {
    guard visible, trim.opacity != 0 else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    trim.removeAnimation(forKey: "return")
    trim.opacity = 0
    CATransaction.commit()
    CATransaction.flush()
  }
  private func setMiniMask(_ hole: CGRect, bounds: CGRect) {
    let path = CGMutablePath()
    path.addRect(bounds)
    path.addRect(hole.intersection(bounds))
    exclusion.frame = bounds
    exclusion.path = path
    canvas.mask = exclusion
  }
  private func syncMiniMask() {
    guard cutout != nil || canvas.mask != nil else { return }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    if let hole = cutout {
      setMiniMask(hole, bounds: panel.contentView!.bounds)
    } else {
      canvas.mask = nil
    }
    CATransaction.commit()
  }
  func endMini() {
    guard miniActive else { return }
    mini = nil
    syncMiniMask()
    note("browser mini ended")
  }
  // The native shell can be much larger than the page being animated in it.
  // Keep the web layer stationary while tint is enabled, even if a delayed
  // pane snapshot reports chat. Only original-color mode needs an exclusion.
  func showMini(_ host: Target, _ name: String, _ mode: Pane, split: WebSplit?, hole: CGRect) {
    guard !hole.isEmpty, !hole.isNull else { return hide() }
    // A larger right pane or a full-screen tab invalidates an old clip.
    // Never reveal extra image based on a stale larger chat viewport.
    let held = last == host.number && modeShown == .webpage ? webSplit : nil
    var safe = mode == .webpage ? split : nil
    if let previous = held, let current = safe,
      previous.width(in: host.rect.width) < current.width(in: host.rect.width) {
      safe = previous
    }
    let active = miniActive
    let oldHole = cutout
    mini = Mini(pane: mode, split: safe, hole: hole)
    if oldHole != cutout { syncMiniMask() }
    present(host, name, webWallpaper ? .webpage : mode, split: safe)
    if !active && miniActive && visible && last == host.number && trim.opacity == 1 {
      note(canvas.mask == nil ? "browser mini continuous web layer" : "browser mini original colors")
    }
  }
  func show(_ w: Target, _ name: String, _ mode: Pane = .standard, split: WebSplit? = nil,
            immediate: Bool = false) {
    endMini()
    present(w, name, mode, split: split, immediate: immediate)
  }
  private func present(_ w: Target, _ name: String, _ mode: Pane, split: WebSplit?,
                       immediate: Bool = false) {
    guard allowed(mode, split) else { return hide() }
    guard
      !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    else { return hide() }
    // Update clipping before raising the existing panel. Publish the first
    // safe return immediately, even if a navigation fade was interrupted.
    let returning = immediate || parked || !visible
    paint(w, name, mode, mode == .webpage ? split : nil)
    guard visible else { return }
    restoreOpacity(immediate: returning)
    resume()
    if returning { CATransaction.flush() }
  }
  // A known web layer is either clipped, or already using the user's
  // low-opacity through mode. Do not reveal ordinary chat over a webpage.
  func holdWeb(_ host: Target) -> Bool {
    guard visible, last == host.number, panel.frame == host.rect, modeShown == .webpage,
      webWallpaper || webSplit != nil, allowed(.webpage, webSplit) else { return false }
    restoreOpacity()
    return true
  }
  func completeFold(_ host: Target, split: WebSplit?) {
    guard let split = split, split.ratio == 0, !webWallpaper, webSplit != nil,
      holdWeb(host) else { return }
    paint(host, clip, .webpage, split)
  }
  func keepPreviewWeb(_ host: Target) -> Bool {
    parked && holdWeb(host)
  }
  func keepClippedChat(_ host: Target) -> Bool {
    !webWallpaper && keepPreviewWeb(host)
  }
  func underPreview(_ host: Target, rows: [[String: Any]], height: CGFloat, webActive: Bool) {
    endMini()
    guard visible else { return }
    guard last == host.number, !webActive || modeShown == .webpage,
      parkChecked(host, rows: rows, height: height) else { return hide() }
    if modeShown == .webpage {
      _ = keepPreviewWeb(host)
    } else if !webActive {
      restoreOpacity()
    }
  }
  private func restoreOpacity(immediate: Bool = false) {
    // A navigation fade can still be running after a rapid toggle. The web
    // layer is already dimmed. It must never fade in again for each card.
    if visible && (immediate || (webWallpaper && modeShown == .webpage)) {
      guard trim.opacity != 1 || trim.animation(forKey: "return") != nil else { return }
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      trim.removeAnimation(forKey: "return")
      trim.opacity = 1
      CATransaction.commit()
      return
    }
    if visible && trim.opacity == 0 {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      trim.opacity = 1
      let fade = CABasicAnimation(keyPath: "opacity")
      fade.fromValue = 0
      fade.toValue = 1
      fade.duration = 0.14
      trim.add(fade, forKey: "return")
      CATransaction.commit()
    }
  }
  private func paint(_ w: Target, _ name: String, _ mode: Pane, _ split: WebSplit?,
                     behindCover: Bool = false) {
    let gentle = mode == .start
    let through = mode == .webpage && webWallpaper
    if visible && panel.frame == w.rect && last == w.number && clip == name && modeShown == mode
      && appliedStyle == style && appliedOpacity == opacityPercent
      && appliedWebWallpaper == through && (through || split == webSplit)
    {
      // Preserve the last split for toggling back without re-laying out the full canvas.
      webSplit = split
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    webSplit = split
    let changed =
      clip != name || modeShown != mode || appliedStyle != style
      || appliedOpacity != opacityPercent || appliedWebWallpaper != through
    if changed {
      let day = name == "Day"
      let vivid = illustrated(mode)
      guard let plate = plate(name, soft: gentle, vivid: vivid && day) else { return hide() }
      art.contents = plate
      if through && !day && opacityPercent > 100 {
        if accent.superlayer == nil {
          accent.backgroundColor = NSColor(srgbRed: 0.18, green: 0.37, blue: 0.80, alpha: 1).cgColor
          accent.mask = accentMask
          accentMask.contents = plate
          art.addSublayer(accent)
        }
        accent.opacity = Float(opacityPercent - 100) * (style == .reading ? 0.003 : 0.005)
      } else if accent.superlayer != nil {
        accent.removeFromSuperlayer()
        accentMask.contents = nil
      }
      clip = name
      modeShown = mode
      appliedStyle = style
      appliedOpacity = opacityPercent
      appliedWebWallpaper = through
      if vivid && gentle {
        // Leave the lower edge of new tabs clear for the composer.
        trim.colors = [0.14, 0.26, 1, 1, 0.45, 0.14].map {
          NSColor.black.withAlphaComponent($0).cgColor
        }
        trim.locations = [0, 0.20, 0.28, 0.87, 0.93, 1]
      } else if vivid {
        trim.colors = [0.10, 0.20, 0.23, 1, 1, 0.21, 0.12].map {
          NSColor.black.withAlphaComponent($0).cgColor
        }
        trim.locations = [0, 0.12, 0.19, 0.28, 0.90, 0.96, 1]
      } else {
        trim.colors = [0.18, 0.82, 1, 1, 0.78, 0.18].map {
          NSColor.black.withAlphaComponent($0).cgColor
        }
        trim.locations = [0, 0.08, 0.16, 0.83, 0.92, 1]
      }
      density.locations =
        gentle ? [0, 0.26, 0.46, 0.57, 0.68, 0.84, 1] : [0, 0.26, 0.46, 0.615, 0.72, 0.84, 1]
      let hue =
        day
        ? NSColor(srgbRed: 0.25, green: 0.365, blue: 0.612, alpha: 1)
        : NSColor(srgbRed: 0.18, green: 0.38, blue: 0.78, alpha: 1)
      let tints: [CGFloat] =
        mode == .webpage
        ? [0, 0, 0, 0, 0]
        : mode == .reading
          ? [0.069, 0.039, 0.016, 0.012, 0.014]
          : day
            ? (gentle ? [0.061, 0.038, 0.014, 0.021, 0.026] : [0.104, 0.068, 0.035, 0.044, 0.051])
            : [0.097, 0.064, 0.024, 0.036, 0.052]
      wash.colors = tints.map { hue.withAlphaComponent(adjusted($0)).cgColor }
      if !vivid {
        // Keep the reading preset quieter even where the illustrated
        // gradient moves outward to protect a narrow column.
        let alphas: [CGFloat] =
          mode == .reading && style == .illustration
          ? (day
            ? [0.055, 0.055, 0.056, 0.067, 0.082, 0.10, 0.11]
            : [0.08, 0.07, 0.074, 0.084, 0.10, 0.125, 0.14])
          : mode == .reading
            ? (day
              ? [0.055, 0.055, 0.048, 0.041, 0.043, 0.055, 0.046]
              : [0.08, 0.07, 0.064, 0.059, 0.062, 0.075, 0.065])
            : gentle
              ? (day
                ? [0.056, 0.044, 0.050, 0.068, 0.098, 0.122, 0.106]
                : [0.085, 0.060, 0.074, 0.108, 0.128, 0.144, 0.135])
              : day
                ? [0.055, 0.043, 0.061, 0.083, 0.114, 0.128, 0.122]
                : [0.085, 0.060, 0.074, 0.108, 0.137, 0.156, 0.147]
        density.colors = alphas.map { NSColor.black.withAlphaComponent(adjusted($0)).cgColor }
      }
    }
    updateFrame(w)
    let b = panel.contentView!.bounds
    #if !PREVIEW
      if !visible {
        if behindCover { panel.order(.above, relativeTo: w.number) }
        else { panel.orderFrontRegardless() }
      }
    #endif
    if !visible || last != w.number {
      note("wallpaper visible clip=\(name) size=\(Int(b.width))x\(Int(b.height))")
    }
    visible = true
    last = w.number
  }
  func hide() {
    endMini()
    followOverview(false)
    if visible {
      hideCount += 1
      panel.orderOut(nil)
      visible = false
      last = nil
      parked = false
    }
  }
  deinit {
    panel.orderOut(nil)
    panel.close()
  }
}
