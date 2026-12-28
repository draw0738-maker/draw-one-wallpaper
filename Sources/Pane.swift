import Foundation
import SQLite3

enum Pane: Int {
  case standard = 0
  case webpage = 1
  case start = 2
  case reading = 3
}

// The v3 preference is a fraction of the resizable span, not of the window.
// Assume a collapsed sidebar and the smaller minimum chat width. Both choices
// move the boundary left. Leave extra room for rounding and the divider.
struct WebSplit: Equatable {
  let ratio: CGFloat
  var dragLimit: CGFloat?
  init?(_ fraction: Double) {
    guard fraction.isFinite, (0...1).contains(fraction) else { return nil }
    ratio = CGFloat(fraction)
  }
  func width(in window: CGFloat) -> CGFloat {
    guard window >= 720 else { return 0 }
    let right = 320 + ratio * (window - 640)
    return max(0, min(floor(window - right - 48), dragLimit ?? window))
  }
}

// The app saves a new ratio on mouse-up. Until that write arrives, only
// allow a drag near the divider to shrink the last known safe area.
struct DividerGuard {
  private var tracking = false
  private var pressed = false
  private var limit: CGFloat?
  private var until: Double = 0
  mutating func constrain(_ split: WebSplit, width: CGFloat, pointerX: CGFloat?, now: Double)
    -> WebSplit
  {
    if let x = pointerX {
      if !pressed {
        tracking = x >= split.width(in: width) - 80 && x <= width - 220
      }
      pressed = true
      if tracking {
        limit = max(0, floor(x - 56))
        until = now + 0.5
      }
    } else {
      pressed = false
      tracking = false
      if now >= until { limit = nil }
    }
    var result = split
    result.dragLimit = limit
    return result
  }
}

// Only the layout classification and a validated ratio leave SQLite. No page URL, title, tab ID,
// thread ID, or document is returned to the helper or written to logs.
final class PaneReader {
  static let query = """
    WITH current AS (
      SELECT 'thread-tab-routes-v1:' || substr(json_extract(value,'$.route'),8) AS k
      FROM settings
      WHERE scope='electron-owner-atoms:signed-out' AND key='desktop-last-route-v1'
      AND json_extract(value,'$.route') LIKE '/local/%'
    )
    , active AS (
      SELECT s.value AS layout, CASE json_extract(r.value,'$.kind')
             WHEN 'browser' THEN 1 WHEN 'workspace-new-tab' THEN 2
             WHEN 'text-file-editor' THEN 3 WHEN 'workspace-file' THEN 3
             WHEN 'review' THEN 3 WHEN 'artifact' THEN 3 ELSE 0 END AS mode
      FROM settings AS s, json_each(s.value,'$.routes') AS r
      WHERE s.scope='atom' AND s.key=(SELECT k FROM current)
        AND json_extract(s.value,'$.topology.right.open')=1
        AND json_extract(s.value,'$.topology.tabsHidden') IS NOT 1
        AND json_extract(r.value,'$.tabId')=json_extract(s.value,'$.topology.right.activeTabId')
      LIMIT 1
    )
    SELECT coalesce((SELECT mode FROM active),0),
      (SELECT CASE WHEN json_valid(p.value) THEN
        CASE WHEN json_type(p.value) IN ('integer','real') THEN json_extract(p.value,'$') END
       END FROM active a JOIN settings p
       ON p.scope='electron-owner-atoms:signed-out' AND p.key='app-shell:right-panel-width:v3'
       WHERE a.mode=1 AND json_extract(a.layout,'$.topology.layoutMode')='split'
         AND json_extract(a.layout,'$.topology.rightPanelFullWidth')=0
         AND coalesce(json_extract(a.layout,'$.topology.selectedSurface'),'chat')='chat'
         AND coalesce(json_extract(a.layout,'$.topology.sidePanelSelectedSurface'),'content')='content')

    """
  static func read(_ db: OpaquePointer) -> (mode: Pane, split: WebSplit?)? {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt = stmt else {
      return nil
    }
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    guard let mode = Pane(rawValue: Int(sqlite3_column_int(stmt, 0))) else { return nil }
    let ratio =
      sqlite3_column_type(stmt, 1) == SQLITE_NULL ? nil : WebSplit(sqlite3_column_double(stmt, 1))
    return (mode, ratio)
  }
  let file: URL
  private var stamp: [Date?]?
  private(set) var split: WebSplit?
  private var last = Pane.standard
  init(
    file: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
      ".codex/.codex-global-state.sqlite")
  ) {
    self.file = file
  }
  func current() -> Pane {
    guard
      let attrs = try? file.resourceValues(forKeys: [
        .contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey,
      ]),
      attrs.isRegularFile == true, attrs.isSymbolicLink != true,
      let date = attrs.contentModificationDate
    else {
      split = nil
      stamp = nil
      return last
    }
    let wal = URL(fileURLWithPath: file.path + "-wal")
    let dates = [
      date, try? wal.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
    ]
    guard dates != stamp else { return last }
    split = nil
    var ptr: OpaquePointer?
    defer { if let p = ptr { sqlite3_close(p) } }
    guard
      sqlite3_open_v2(file.path, &ptr, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        == SQLITE_OK,
      let db = ptr, sqlite3_db_readonly(db, "main") == 1
    else { return last }
    sqlite3_busy_timeout(db, 2)
    guard let updated = Self.read(db) else { return last }
    last = updated.mode
    split = updated.split
    stamp = dates
    return last
  }
}
