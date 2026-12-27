import AppKit
import QuartzCore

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
  override var canBecomeKey: Bool { false }
  override var canBecomeMain: Bool { false }
}
final class Wallpaper {
  let panel = Paper(
    contentRect: NSRect(x: 0, y: 0, width: 500, height: 350),
    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
  let art = CALayer(), wash = CAGradientLayer(), density = CAGradientLayer(),
    trim = CAGradientLayer()
  var last: Int?
  var clip: String = ""
  private(set) var modeShown = Pane.standard
  private(set) var parked = false
  private(set) var hideCount = 0
  // Keep at most two 1672x941 plates for the current appearance only.
  // Day uses separate pigments on the new tab. Night only changes the mask.
  private var plates = [Bool: CGImage]()
  private(set) var decodes = 0
  private func plate(_ name: String, soft: Bool) -> CGImage? {
    let day = name == "Day"
    let key = soft && name == "Day"
    if name == clip, let hit = plates[key] { return hit }
    guard
      let img = NSImage(contentsOf: media.appendingPathComponent(name + ".png"))?.cgImage(
        forProposedRect: nil, context: nil, hints: nil),
      let result = pigment(img, day: day, soft: key)
    else { return nil }
    if name != clip { plates.removeAll(keepingCapacity: true) }
    plates[key] = result
    decodes += 1
    return result
  }
  private let frontLevel = NSWindow.Level(rawValue: NSWindow.Level.normal.rawValue + 1)
  // Inactive: share the normal application level, immediately above the
  // host and below the app in front of it. Do not keep a floating panel.
  private func updateFrame(_ w: Target) {
    panel.setFrame(w.rect, display: false)
    let b = panel.contentView!.bounds
    panel.contentView!.layer!.cornerRadius = display(w.rect)?.frame == w.rect ? 0 : 16
    art.frame = artBox(b.size)
    density.frame = CGRect(origin: CGPoint(x: -art.frame.minX, y: -art.frame.minY), size: b.size)
    wash.frame = b
    trim.frame = b
  }
  func park(_ w: Target, reanchor: Bool = false) {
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
    root.addSublayer(wash)
    root.addSublayer(art)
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
    trim.colors = [0.18, 0.82, 1, 1, 0.78, 0.18].map {
      NSColor.black.withAlphaComponent($0).cgColor
    }
    trim.locations = [0, 0.08, 0.16, 0.83, 0.92, 1]
    density.locations = [0, 0.26, 0.46, 0.615, 0.72, 0.84, 1]
    wash.locations = [0, 0.18, 0.42, 0.73, 1]
  }
  func show(_ w: Target, _ name: String, _ mode: Pane = .standard) {
    guard mode != .webpage else { return hide() }
    let gentle = mode == .start
    guard
      !NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast
        && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
    else { return hide() }
    resume()
    if visible && panel.frame == w.rect && last == w.number && clip == name && modeShown == mode {
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let changed = clip != name || modeShown != mode
    if changed {
      let day = name == "Day"
      if clip != name || (modeShown == .start) != gentle {
        guard let plate = plate(name, soft: gentle) else { return hide() }
        art.contents = plate
        clip = name
      }
      modeShown = mode
      density.locations =
        gentle ? [0, 0.26, 0.46, 0.57, 0.68, 0.84, 1] : [0, 0.26, 0.46, 0.615, 0.72, 0.84, 1]
      let hue =
        day
        ? NSColor(srgbRed: 0.25, green: 0.365, blue: 0.612, alpha: 1)
        : NSColor(srgbRed: 0.18, green: 0.38, blue: 0.78, alpha: 1)
      let tints: [CGFloat] =
        mode == .reading
        ? [0.069, 0.039, 0.016, 0.012, 0.014]
        : day
          ? (gentle ? [0.061, 0.038, 0.014, 0.021, 0.026] : [0.104, 0.068, 0.035, 0.044, 0.051])
          : [0.097, 0.064, 0.024, 0.036, 0.052]
      wash.colors = tints.map { hue.withAlphaComponent($0).cgColor }
      let alphas: [CGFloat] =
        mode == .reading
        ? (day
          ? [0.055, 0.055, 0.048, 0.041, 0.043, 0.055, 0.046]
          : [0.08, 0.07, 0.064, 0.059, 0.062, 0.075, 0.065])
        : gentle
          ? (day
            ? [0.075, 0.05, 0.055, 0.095, 0.151, 0.175, 0.166]
            : [0.11, 0.078, 0.092, 0.158, 0.246, 0.27, 0.25])
          : day
            ? [0.095, 0.072, 0.097, 0.114, 0.245, 0.30, 0.282]
            : [0.11, 0.078, 0.092, 0.158, 0.243, 0.26, 0.24]
      density.colors = alphas.map { NSColor.black.withAlphaComponent($0).cgColor }
    }
    updateFrame(w)
    let b = panel.contentView!.bounds
    if !visible { panel.orderFrontRegardless() }
    if !visible || last != w.number {
      note("wallpaper visible clip=\(name) size=\(Int(b.width))x\(Int(b.height))")
    }
    visible = true
    last = w.number
  }
  func hide() {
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
