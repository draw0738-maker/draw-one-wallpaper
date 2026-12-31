import AppKit
import SQLite3

// A cursor hint is sampled only on a foreground press. System cursors may
// be copies, so object identity is insufficient. No screen capture needed.
enum PointerRole {
  case ordinary, resize, unknown

  static func classify(_ cursor: NSCursor?) -> PointerRole {
    guard let cursor = cursor else { return .unknown }
    func matches(_ standard: NSCursor) -> Bool {
      cursor == standard
        || (cursor.image.size == standard.image.size && cursor.hotSpot == standard.hotSpot)
    }
    if matches(.arrow) || matches(.iBeam) || matches(.pointingHand)
      || matches(.openHand) || matches(.closedHand)
    {
      return .ordinary
    }
    if #available(macOS 15.0, *) {
      if matches(.columnResize) || matches(.frameResize(position: .left, directions: .all)) {
        return .resize
      }
    } else if matches(.resizeLeftRight) {
      return .resize
    }
    return .unknown
  }
}

// WindowServer can report the previous frame while the user pulls an outer
// edge inward. Only trim the affected edge, never extend beyond the host.
// Confirmation and release always come from the window server.
struct EdgeDrag {
  private let xEdge: CGFloat?
  private let yEdge: CGFloat?
  private let fromLeft: Bool
  private let fromBottom: Bool
  private let initial: CGSize
  private(set) var previous: CGPoint
  private var movedAt: Double
  init?(_ rect: CGRect, point: CGPoint, now: Double) {
    guard rect.insetBy(dx: -8, dy: -8).contains(point) else { return nil }
    fromLeft = point.x < rect.midX
    fromBottom = point.y < rect.midY
    let x = (fromLeft ? rect.minX : rect.maxX) - point.x
    let y = (fromBottom ? rect.minY : rect.maxY) - point.y
    xEdge = abs(x) <= 8 ? x : nil
    yEdge = abs(y) <= 8 ? y : nil
    guard xEdge != nil || yEdge != nil else { return nil }
    initial = rect.size
    previous = point
    movedAt = now
  }
  mutating func clipped(_ host: CGRect, point: CGPoint, now: Double) -> CGRect {
    if point != previous {
      previous = point
      movedAt = now
    }
    guard now - movedAt < 0.055 else { return host }
    var box = host
    if let offset = xEdge, host.width != initial.width {
      let x = point.x + offset
      if fromLeft {
        let cut = min(max(0, ceil(x - host.minX)), max(0, host.width - 500))
        box.origin.x += cut
        box.size.width -= cut
      } else {
        box.size.width = min(host.width, max(500, floor(x - host.minX)))
      }
    }
    if let offset = yEdge, host.height != initial.height {
      let y = point.y + offset
      if fromBottom {
        let cut = min(max(0, ceil(y - host.minY)), max(0, host.height - 340))
        box.origin.y += cut
        box.size.height -= cut
      } else {
        box.size.height = min(host.height, max(340, floor(y - host.minY)))
      }
    }
    return box
  }
}

enum Pane: Int {
  case standard = 0
  case webpage = 1
  case start = 2
  case reading = 3
}

// A validated stored sidebar width gives the initial split its left origin.
// Explicit sidebar toggles and measured divider drags take precedence.
struct WebSplit: Equatable {
  let ratio: CGFloat
  var inset: CGFloat = 0
  var clearance: CGFloat = 48
  var sidebar: CGFloat = 0
  init?(_ fraction: Double) {
    guard fraction.isFinite, (0...1).contains(fraction) else { return nil }
    ratio = CGFloat(fraction)
  }
  mutating func useSavedSidebar(_ width: CGFloat) {
    sidebar = width
    clearance = 8
  }
  func divider(_ w: CGFloat, _ left: CGFloat) -> CGFloat {
    w - 320 - ratio * max(0, w - left - 640)
  }
  func width(in window: CGFloat) -> CGFloat {
    let edge = floor(divider(window, sidebar) - clearance)
    return window >= 720 && edge >= sidebar + 120 ? edge : 0
  }
}

// Offsets are window-local, measured from its top left. A drag must
// originate at a plausible divider and move horizontally before it can
// enlarge the mask. Store the final fraction, not an absolute pixel cap.
struct DividerGuard {
  private var anchor: CGPoint?
  private var candidate: CGFloat = 0
  private(set) var side: CGFloat?
  private var pending: WebSplit?
  private(set) var dragging = false
  private var offset: CGFloat = 0
  private static let minimum: CGFloat = 320
  private(set) var collapsed = false
  private(set) var atRightStop = false

  mutating func reopenRight() {
    atRightStop = true
    pending = WebSplit(0)
  }

  mutating func release() {
    anchor = nil
    dragging = false
  }
  mutating func restore() {
    release()
    collapsed = false
    atRightStop = false
    pending = WebSplit(1)
  }
  mutating func resolve(
    _ saved: WebSplit, width w: CGFloat, sidebar: CGFloat,
    down: Bool, pointer p: CGPoint?, cursor: PointerRole = .unknown
  ) -> WebSplit? {
    guard !collapsed || dragging else { return nil }
    // Pending ratios (including a fold/restore) use the same coordinate
    // system as the saved split, even before the first divider gesture.
    let initialLeft = w >= saved.sidebar + 2 * Self.minimum ? saved.sidebar : 0
    let left = side ?? initialLeft
    // Accept persistence only when it agrees with the observed release.
    // A fold may briefly persist zero before writing the old ratio again.
    // A new drag or navigation supersedes this measured endpoint.
    if !dragging, !atRightStop, let held = pending,
      abs(held.divider(w, left) - saved.divider(w, left)) < 8
    {
      pending = nil
    }
    let layout = pending ?? saved
    if down, cursor == .resize, let p = p, p.y > 44 {
      // A release can be saved late. Allow a new drag to start at the
      // stored position, the observed position, or either minimum stop.
      // Never infer a drag from location alone, even at the minimum stops.
      let sides: [CGFloat] = [side ?? sidebar, 0, sidebar]
      var distance = CGFloat.infinity
      for left in sides where w > left + 2 * Self.minimum {
        let stops: [(CGFloat, CGFloat)] = [
          (layout.divider(w, left), 24), (saved.divider(w, left), 16),
          (left + Self.minimum, 10), (w - Self.minimum, 10),
        ]
        for (edge, tolerance) in stops {
          let delta = abs(edge - p.x)
          if delta <= tolerance && delta < distance {
            distance = delta
            anchor = p
            candidate = left
            offset = abs(edge - p.x) <= 10 ? edge - p.x : 0
          }
        }
      }
    }
    if let origin = anchor, let p = p {
      let left = candidate
      if !dragging {
        if abs(p.y - origin.y) > max(8, abs(p.x - origin.x)) {
          release()
        } else if abs(p.x - origin.x) > 4 {
          dragging = true
          side = left
        }
      }
      if dragging {
        // Both panes clamp at their minimum before the shell folds one.
        // Keep the gesture alive so reversing direction also restores it.
        let chat = p.x + offset - left
        atRightStop = p.x + offset >= w - Self.minimum
        collapsed = chat < Self.minimum / 2
        if collapsed { return nil }
        let span = max(1, w - left - 2 * Self.minimum)
        let progress = (chat - Self.minimum) / span
        pending = WebSplit(Double(1 - min(1, max(0, progress))))
      }
    }
    var result = pending ?? saved
    result.sidebar = side ?? initialLeft
    // Keep the conservative margin for missing widths and folded layouts.
    result.clearance = initialLeft > 0 && result.sidebar > 0 ? saved.clearance : 48
    result.inset = min(
      side ?? (initialLeft > 0 ? initialLeft : sidebar), max(0, result.width(in: w) - 120))
    return result.width(in: w) > 0 ? result : nil
  }
}

// The resize cursor can be ahead of the web view. Keep an independent
// paint boundary so a visual delay never replaces the measured release.
// Crop immediately on a left drag. On expansion use the narrowest layout
// still in the last 125 ms, including the sample straddling the cutoff.
struct SplitMask {
  private var size: CGSize?
  private var samples: [(time: Double, split: WebSplit)] = []
  private var previous: WebSplit?
  var catchingUp: Bool { !samples.isEmpty }
  // The hover may start while the paint boundary is still behind the
  // measured stop. Finish that drag even when input sampling has paused.
  mutating func finishFold(size: CGSize, now: Double) -> WebSplit? {
    guard size == self.size, let end = previous, end.ratio == 0,
      let last = samples.last else { self = SplitMask(); return nil }
    guard now - last.time >= 0.125 else { return nil }
    self = SplitMask()
    return end
  }
  mutating func render(_ current: WebSplit?, size: CGSize, now: Double,
                       enabled: Bool, dragging: Bool) -> WebSplit? {
    guard enabled, let current = current else {
      self = SplitMask()
      return current
    }
    defer { previous = current; self.size = size }
    guard let prior = previous, size == self.size, prior.sidebar == current.sidebar,
      prior.clearance == current.clearance, dragging || catchingUp else {
      samples.removeAll(keepingCapacity: true)
      return current
    }
    if prior != current {
      if current.ratio > prior.ratio {
        // Remove wider positions on reversal, keeping any narrower guard.
        samples.removeAll { $0.split.ratio <= current.ratio }
      } else {
        samples.append((now, prior))
      }
    }
    samples.removeAll { now - $0.time >= 0.125 }
    return samples.first?.split ?? current
  }
}

struct PaneGuard {
  private var divider = DividerGuard()
  private var pressed = false
  private var last: Pane?
  private var lastSidebar: CGFloat?
  // Sidebar visibility belongs to the window, not to a thread or tab.
  private var sidebarHidden = false
  private var titlePress: (point: CGPoint, origin: CGPoint, moved: Bool, toggle: Bool)?
  private static let sidebarButton = CGRect(x: 90, y: 10, width: 30, height: 24)
  private var protectUntil = 0.0
  // A preview can outlive both the click and the saved tab transition. The
  // first snapshot after it vanishes can still say "chat" during a reopen.
  // Only delay that stale full-width state. Ordinary hovering over an
  // established chat must not make the wallpaper blink on pointer exit.
  private var previewUntil = 0.0
  private var lastPreview: Double?
  var previewPresent: Bool { lastPreview != nil }
  var dragging: Bool { divider.dragging }
  var foldInProgress: Bool { closedAtRight || reopeningUntil != nil }
  mutating func dismissedPreview(now: Double, down: Bool) {
    if let lastPreview = lastPreview, now - lastPreview <= 0.15, down {
      previewUntil = now + 0.85
    }
    if lastPreview != nil && closedAtRight {
      reopeningUntil = now + 2
      previewUntil = now + 0.85
    }
    lastPreview = nil
  }
  func leavingPreview(now: Double) -> Bool { now < previewUntil }
  mutating func coveredByPreview(now: Double, down: Bool) {
    lastPreview = now
    if divider.atRightStop { closedAtRight = true }
    if closedAtRight || last == nil || last == .webpage || down || now < protectUntil || now < previewUntil {
      previewUntil = now + 0.85
    }
  }
  // A confirmed right-panel toggle can finish before a generic navigation
  // timeout. Do not apply this shortcut to sidebar navigation or a drag.
  private var rightButtonFrom: Pane?
  private var rightPressStarted = 0.0
  var togglingRight: Bool { rightButtonFrom != nil }
  static func rightButton(_ p: CGPoint, width: CGFloat) -> Bool {
    (7...43).contains(width - p.x) && (5...41).contains(p.y)
  }
  private var navigationHeld = false
  private var restoring = false
  private var closedAtRight = false
  private var reopeningUntil: Double?
  private var beforeDrag: WebSplit?

  mutating func cancelPress() {
    pressed = false
    titlePress = nil
    navigationHeld = false
    divider.release()
  }
  mutating func resolve(
    _ mode: Pane, split: WebSplit?, width: CGFloat, sidebar: CGFloat,
    pointer: CGPoint?, now: Double, cursor: PointerRole = .unknown, windowOrigin: CGPoint = .zero,
    confirmedClosed: Bool = false
  ) -> (waiting: Bool, split: WebSplit?) {
    let down = pointer != nil && !pressed
    pressed = pointer != nil
    if !pressed { divider.release() }
    if last == .webpage && mode == .standard && divider.atRightStop {
      closedAtRight = true
    }
    // A closing snapshot may briefly lose the sidebar or report a
    // placeholder width. Check it against the next actual web layout.
    let deferWidth = mode == .standard && foldInProgress && pointer == nil
    if (!deferWidth && sidebar != lastSidebar) || mode == .reading || mode == .start {
      closedAtRight = false
      reopeningUntil = nil
    }
    if !deferWidth && sidebar != lastSidebar {
      sidebarHidden = false
      if !divider.collapsed { divider = DividerGuard() }
    }
    if !deferWidth { lastSidebar = sidebar }
    // A title-bar press may move the whole window. Defer navigation until
    // release (or a page change), so a move keeps the measured divider.
    var navigation = down ? pointer : nil
    if down, let p = pointer, p.y >= 0 && p.y <= 44 {
      rightPressStarted = now
      titlePress = (p, windowOrigin, false, Self.sidebarButton.contains(p))
      navigation = nil
    }
    if var start = titlePress {
      if windowOrigin != start.origin { start.moved = true }
      if let p = pointer, abs(p.x - start.point.x) > 5 || abs(p.y - start.point.y) > 5 {
        start.toggle = false
        if Self.rightButton(start.point, width: width) { start.moved = true }
      }
      if !pressed || last != mode {
        if Self.rightButton(start.point, width: width) && now-rightPressStarted > 0.60 && last == mode {
          start.moved = true
        }
        if !start.moved {
          navigation = start.point
          if !pressed && start.toggle { sidebarHidden.toggle() }
        }
        titlePress = nil
      } else {
        titlePress = start
      }
    }
    if let p = navigation, p.x >= 0, p.x < width, p.y >= 0,
      p.x < sidebar || p.y <= 44
    {
      rightButtonFrom = Self.rightButton(p, width: width) ? last : nil
      // Keep the last right-edge fold across a host resize. Consume it
      // on a toolbar reopen, or discard it on unrelated navigation.
      let returning = closedAtRight || (reopeningUntil.map { now <= $0 } ?? false)
        || (divider.atRightStop && (now < previewUntil || last == .webpage))
      if returning && p.y <= 44 && width - p.x <= 80 {
        reopeningUntil = now + 2
      } else {
        reopeningUntil = nil
        previewUntil = 0
      }
      closedAtRight = false
      navigationHeld = true
      if divider.collapsed {
        // The exit-full-view control restores the minimum chat width.
        restoring = p.y <= 44 && width - p.x <= 112
      } else {
        divider = DividerGuard()
      }
    }
    if navigationHeld {
      protectUntil = now + 0.78
      navigationHeld = pressed
    }
    // Cover delayed writes as well as intermediate non-browser layouts.
    if last == .webpage && mode != .webpage {
      protectUntil = max(protectUntil, now + 0.18)
    }
    if let from = rightButtonFrom {
      if now >= protectUntil {
        rightButtonFrom = nil
      } else if mode != from && !foldInProgress && now >= previewUntil
        && (mode != .standard || confirmedClosed) {
        protectUntil = 0
        navigationHeld = false
        rightButtonFrom = nil
      }
    }
    last = mode
    // A prompt return to a known split is already safe. Do not blank
    // the clipped artwork again for the remaining toolbar click delay.
    if mode == .webpage && (now < previewUntil || (reopeningUntil.map { now <= $0 } ?? false)) {
      protectUntil = 0
      navigationHeld = false
    }
    if mode != .standard { previewUntil = 0 }
    if let until = reopeningUntil, now > until { reopeningUntil = nil }
    if now < protectUntil || now < previewUntil {
      return (true, nil)
    }
    if restoring {
      if divider.collapsed { divider.restore() }
      restoring = false
    }
    if mode != .webpage { divider = DividerGuard() }
    guard mode == .webpage, var layout = split else {
      return (false, nil)
    }
    // The original ratio and a temporary zero can arrive out of order.
    // A third, different saved position means the host moved again even
    // if input monitoring missed that press (for example on activation).
    if !divider.dragging, divider.atRightStop || reopeningUntil != nil,
      let original = beforeDrag,
      abs(layout.divider(width, sidebar) - original.divider(width, sidebar)) >= 8,
      width - 320 - layout.divider(width, sidebar) >= 8
    {
      divider = DividerGuard()
      reopeningUntil = nil
      beforeDrag = nil
    }
    if let until = reopeningUntil, now <= until { divider.reopenRight() }
    reopeningUntil = nil
    closedAtRight = false
    if sidebarHidden { layout.sidebar = 0 }
    let wasDragging = divider.dragging
    var clipped = divider.resolve(
      layout, width: width, sidebar: sidebar, down: down, pointer: pointer, cursor: cursor)
    if !wasDragging && divider.dragging { beforeDrag = layout }
    if let measured = divider.side { sidebarHidden = measured == 0 }
    if sidebarHidden { clipped?.inset = 0 }
    return (false, clipped)
  }
}

// Only layout type and validated dimensions leave SQLite. No page URL, title, tab ID,
// thread ID, or document is returned to the helper or written to logs.
final class PaneReader {
  static let query = """
    WITH route AS (
      SELECT substr(json_extract(value,'$.route'),8) AS path FROM settings
      WHERE scope='electron-owner-atoms:signed-out' AND key='desktop-last-route-v1'
        AND json_extract(value,'$.route') LIKE '/local/%'
    ), current AS (
      SELECT 'thread-tab-routes-v1:' || rtrim(substr(path,1,
        min(instr(path || '?','?'),instr(path || '#','#'))-1),'/') AS k FROM route
    ), opened AS (
      SELECT value AS layout FROM settings
      WHERE scope='atom' AND key=(SELECT k FROM current)
        AND json_extract(value,'$.topology.right.open')=1
        AND json_extract(value,'$.topology.tabsHidden') IS NOT 1
    ), selected AS (
      SELECT a.layout, (
        SELECT CASE WHEN count(*)=1 THEN max(json_extract(r.value,'$.kind')) END
        FROM json_each(a.layout,'$.routes') AS r
        WHERE json_extract(r.value,'$.tabId')=json_extract(a.layout,'$.topology.right.activeTabId')
      ) AS kind FROM opened a
    ), active AS (
      -- A loaded browser can still be recorded as workspace-new-tab. Its
      -- split is usable, but its contents cannot be assumed to be blank.
      SELECT layout, kind='subagents' AS agents, kind='workspace-new-tab' AS placeholder,
        kind IN ('browser','subagents','workspace-new-tab') AS resolved,
        CASE WHEN kind IN ('text-file-editor','workspace-file','review','artifact')
             THEN 3 ELSE 1 END AS mode
      FROM selected
    )
    SELECT coalesce((SELECT mode FROM active),0),
      (SELECT CASE WHEN json_valid(p.value) THEN
        CASE WHEN json_type(p.value) IN ('integer','real') THEN json_extract(p.value,'$') END
       END FROM active a JOIN settings p
       ON p.scope='electron-owner-atoms:signed-out' AND p.key='app-shell:right-panel-width:v3'
       WHERE a.mode=1 AND a.resolved=1 AND json_extract(a.layout,'$.topology.layoutMode')='split'
         AND json_extract(a.layout,'$.topology.rightPanelFullWidth')=0
         AND coalesce(json_extract(a.layout,'$.topology.selectedSurface'),'chat')='chat'
         AND coalesce(json_extract(a.layout,'$.topology.sidePanelSelectedSurface'),'content')='content'),
      (SELECT CASE WHEN json_valid(value) THEN
         CASE WHEN json_type(value) IN ('integer','real') THEN json_extract(value,'$') END
       END FROM settings WHERE scope='electron-owner-atoms:signed-out' AND key='sidebar-width'),
      coalesce((SELECT agents FROM active),0),
      coalesce((SELECT json_extract(value,'$.topology.right.open')=0
          FROM settings WHERE scope='atom' AND key=(SELECT k FROM current)),0),
      coalesce((SELECT resolved IS NOT 1 AND mode=1 FROM active),0),
      coalesce((SELECT placeholder FROM active),0)

    """
  static func read(_ db: OpaquePointer) -> (mode: Pane, split: WebSplit?, sidebar: CGFloat, measured: Bool, agents: Bool, closed: Bool, pending: Bool, placeholder: Bool)? {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt = stmt else {
      return nil
    }
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    guard let mode = Pane(rawValue: Int(sqlite3_column_int(stmt, 0))) else { return nil }
    var ratio =
      sqlite3_column_type(stmt, 1) == SQLITE_NULL ? nil : WebSplit(sqlite3_column_double(stmt, 1))
    let width = sqlite3_column_double(stmt, 2)
    // A default menu width is not evidence for moving the web mask.
    let agents = sqlite3_column_int(stmt, 3) != 0
    let closed = sqlite3_column_int(stmt, 4) != 0
    let pending = sqlite3_column_int(stmt, 5) != 0
    let placeholder = sqlite3_column_int(stmt, 6) != 0
    guard (180...620).contains(width) else { return (mode, ratio, 280, false, agents, closed, pending, placeholder) }
    ratio?.useSavedSidebar(CGFloat(width))
    return (mode, ratio, CGFloat(width), true, agents, closed, pending, placeholder)
  }
  let file: URL
  // URL.resourceValues may cache a previous result across reads of the same
  // URL. Read both database and WAL attributes afresh without following links.
  private struct Revision: Equatable {
    let inode: ino_t
    let seconds: Int
    let nanos: Int
    init?(_ path: String) {
      var info = stat()
      guard lstat(path, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else { return nil }
      inode = info.st_ino
      seconds = info.st_mtimespec.tv_sec
      nanos = info.st_mtimespec.tv_nsec
    }
  }
  private var stamp: [Revision?]?
  private var checkedAt = -Double.infinity
  private var missingSince: Double?
  private(set) var awaitingLayout = false
  private(set) var split: WebSplit?
  private(set) var sidebar: CGFloat = 280
  private(set) var agents = false
  private(set) var placeholder = false
  private(set) var confirmedClosed = false
  private var last = Pane.standard
  init(
    file: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      ".codex/.codex-global-state.sqlite")
  ) {
    self.file = file
  }
  // A missed update must not leave a chat-strength overlay on a browser.
  // Always revalidate on menu actions, even if the file stamp is unchanged.
  func current(force: Bool = false, now: Double = uptimeNow()) -> Pane {
    func unavailable() -> Pane {
      stamp = nil
      confirmedClosed = false
      split = nil
      agents = false
      placeholder = false
      awaitingLayout = true
      return .webpage
    }
    guard let dbRevision = Revision(file.path) else {
      // Clients without a local layout store still support a plain chat.
      if checkedAt == -Double.infinity { return .standard }
      return unavailable()
    }
    let dates = [dbRevision, Revision(file.path + "-wal")]
    if !force && dates == stamp && now - checkedAt < 0.50 { return last }
    confirmedClosed = false
    split = nil
    var ptr: OpaquePointer?
    defer { if let p = ptr { sqlite3_close(p) } }
    guard
      sqlite3_open_v2(file.path, &ptr, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        == SQLITE_OK,
      let db = ptr, sqlite3_db_readonly(db, "main") == 1
    else { return unavailable() }
    sqlite3_busy_timeout(db, 2)
    guard let updated = Self.read(db) else { return unavailable() }
    // New routes can arrive before their pane records. Never carry an old
    // split into a different thread, or indefinitely suppress a real chat.
    if last == .webpage && updated.mode == .standard && !updated.closed {
      if missingSince == nil { missingSince = now }
      if let start = missingSince, now - start < 0.45 { return unavailable() }
    }
    missingSince = nil
    checkedAt = now
    awaitingLayout = updated.pending
    last = updated.mode
    agents = updated.agents
    placeholder = updated.placeholder
    confirmedClosed = updated.closed
    split = updated.split
    // Keep the last valid width for navigation only. A split without
    // measured sidebar metadata still uses the conservative 48 pt gap.
    if updated.measured { sidebar = updated.sidebar }
    stamp = dates
    return last
  }
}
