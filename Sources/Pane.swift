import Foundation
import SQLite3

enum Pane: Int {
  case standard = 0
  case webpage = 1
  case start = 2
  case reading = 3
}

// Only the layout classification leaves SQLite. No page URL, title, tab ID,
// thread ID, or document is returned to the helper or written to logs.
final class PaneReader {
  static let query = """
    WITH current AS (
      SELECT 'thread-tab-routes-v1:' || substr(json_extract(value,'$.route'),8) AS k
      FROM settings
      WHERE scope='electron-owner-atoms:signed-out' AND key='desktop-last-route-v1'
      AND json_extract(value,'$.route') LIKE '/local/%'
    )
    SELECT coalesce((
      SELECT CASE json_extract(r.value,'$.kind')
             WHEN 'browser' THEN 1 WHEN 'workspace-new-tab' THEN 2
             WHEN 'text-file-editor' THEN 3 WHEN 'workspace-file' THEN 3
             WHEN 'review' THEN 3 WHEN 'artifact' THEN 3 ELSE 0 END
      FROM settings AS s, json_each(s.value,'$.routes') AS r
      WHERE s.scope='atom' AND s.key=(SELECT k FROM current)
        AND json_extract(s.value,'$.topology.right.open')=1
        AND json_extract(s.value,'$.topology.tabsHidden') IS NOT 1
        AND json_extract(r.value,'$.tabId')=json_extract(s.value,'$.topology.right.activeTabId')
      LIMIT 1
    ),0)
    """
  static func read(_ db: OpaquePointer) -> Pane? {
    var stmt: OpaquePointer?
    guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK, let stmt = stmt else {
      return nil
    }
    defer { sqlite3_finalize(stmt) }
    guard sqlite3_step(stmt) == SQLITE_ROW else { return nil }
    return Pane(rawValue: Int(sqlite3_column_int(stmt, 0)))
  }
  let file: URL
  private var stamp: Date?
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
    else { return last }
    guard date != stamp else { return last }
    var ptr: OpaquePointer?
    defer { if let p = ptr { sqlite3_close(p) } }
    guard
      sqlite3_open_v2(file.path, &ptr, SQLITE_OPEN_READONLY | SQLITE_OPEN_NOMUTEX, nil)
        == SQLITE_OK,
      let db = ptr, sqlite3_db_readonly(db, "main") == 1
    else { return last }
    sqlite3_busy_timeout(db, 2)
    guard let updated = Self.read(db) else { return last }
    last = updated
    stamp = date
    return last
  }
}
