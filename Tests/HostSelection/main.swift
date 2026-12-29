import AppKit
import Foundation

// Synthetic WindowServer rows only. No NSApplication, live windows, CGWindow
// enumeration, input monitoring, screen capture, or access to user settings.
typealias Row = [String: Any]
let owner: pid_t = 93001
let height: CGFloat = 956
let appID = 101
let paperID = 102
let previewID = 103
let hostBox = CGRect(x: 1550, y: -450, width: 2303, height: 1327)
func row(_ id: Int, _ box: CGRect, pid: pid_t = owner, level: Int = 0, alpha: Double = 1) -> Row {
  [
    kCGWindowOwnerPID as String: NSNumber(value: pid),
    kCGWindowNumber as String: NSNumber(value: id),
    kCGWindowLayer as String: NSNumber(value: level),
    kCGWindowAlpha as String: NSNumber(value: alpha),
    kCGWindowBounds as String: box.dictionaryRepresentation,
  ]
}
func appKit(_ box: CGRect) -> CGRect {
  CGRect(x: box.minX, y: height - box.maxY, width: box.width, height: box.height)
}
let host = row(appID, hostBox)
let paper = row(paperID, hostBox, pid: getpid(), level: 1)
let parkedPaper = row(paperID, hostBox, pid: getpid())
let anchor = Target(number: appID, rect: appKit(hostBox))
func front(_ rows: [Row]) -> Target? {
  Target.front(owner, rows, height: height)
}
var fail = 0
var checks = 0
func check(_ value: Bool, _ message: String) {
  checks += 1
  if !value {
    fail += 1
    print("FAIL", message)
  }
}
func isMain(_ value: Target?) -> Bool {
  value?.number == appID && value?.rect == anchor.rect
}
// Width and height match the observed dimensions. Popover coordinates are
// synthetic. Normal content has 19 pt right inset and 46 pt top inset.
// Larger transparent shells are modeled both within and across host bounds.
func popover(_ w: CGFloat, _ h: CGFloat, _ crossing: Bool) -> CGRect {
  let inset: CGFloat = crossing ? -48 : 19
  return CGRect(x: hostBox.maxX - w - inset, y: hostBox.minY + 46, width: w, height: h)
}
let cases: [(CGFloat, CGFloat, Bool)] = [
  (892, 817, true), (532, 457, true), (532, 384, true),
  (892, 817, false), (532, 457, false), (532, 384, false), (320, 260, false),
]
var mistakes = 0
var breaches = 0
for (w, h, crossing) in cases {
  let r = popover(w, h, crossing)
  let pop = row(previewID, r)
  let label = "\(Int(w))x\(Int(h)) outside=\(crossing)"
  check(isMain(front([paper, host])), "initial host \(label)")
  // In this service a nil foreground means park the previous paper BELOW
  // an occluding popover, retaining its geometry. Returning the main target
  // here would instead raise paper above the preview, so nil is mandatory.
  let hoverRows = [paper, pop, host]
  let selection = front(hoverRows)
  let pinned = Target.find(owner, appID, hoverRows, height: height)
  let overflow = selection.map { max(0, $0.rect.maxX - anchor.rect.maxX) } ?? 0
  print(
    "case \(label) foreground=\(selection?.number.description ?? "park") pinned=\(pinned?.number.description ?? "none") spillRight=\(Int(overflow))"
  )
  if selection?.number == previewID { mistakes += 1 }
  if overflow > 0 { breaches += 1 }
  check(selection == nil, "same-app preview should park, never retarget or raise \(label)")
  check(isMain(pinned), "pinned host lost while covered \(label)")
  check(
    !Target.seated(paperID, anchor, [parkedPaper, pop, host], height: height),
    "paper above preview unsafe \(label)")
  check(
    Target.seated(paperID, anchor, [pop, parkedPaper, host], height: height),
    "paper below preview safe \(label)")
  check(isMain(front([parkedPaper, host])), "must resume on main after pointer leaves \(label)")
  check(isMain(front([host, pop])), "background popover must not block main \(label)")
}

var sequence: [String] = []
for i in 0..<4 {
  let pop = row(200 + i, popover(892, 817, true))
  for visible in [false, true, false] {
    let rows = visible ? [paper, pop, host] : [parkedPaper, host]
    let current = front(rows)
    sequence.append(current?.number.description ?? "park")
    if visible {
      check(current == nil, "hover #\(i+1) must keep previous window parked")
    } else {
      check(isMain(current), "resume #\(i+1) must restore the same main id")
    }
  }
}
print("four cycles", sequence.joined(separator: " → "))
let obstruct = row(700, popover(892, 817, true), pid: 93002)
check(front([obstruct, host]) == nil, "unrelated overlapping app must occlude")
let compactBox = CGRect(x: -1350, y: 42, width: 1280, height: 720)
for top in [CGFloat(32), -54] {
  let overhang = CGRect(
    x: compactBox.maxX - 892 + 48, y: compactBox.minY + top, width: 892, height: 817)
  let focus = Target.focus(
    owner, [row(previewID, overhang), row(appID, compactBox)], height: height)
  check(
    focus.main == nil && focus.previewHost?.number == appID, "large shell on small host, top \(top)"
  )
  check(focus.previewHost?.rect == appKit(compactBox), "small host dimensions unchanged")
}
let small = row(710, popover(532, 384, true))
let large = row(711, popover(892, 817, true))
let stacked = Target.focus(owner, [small, large, host], height: height, retaining: appID)
check(stacked.main == nil && isMain(stacked.previewHost), "stacked previews keep tracked host")
let obscured = Target.focus(
  owner, [obstruct, small, large, host], height: height, retaining: appID)
check(
  obscured.main == nil && obscured.previewHost == nil, "other app takes precedence over previews")
let away = row(701, CGRect(x: 90, y: 50, width: 860, height: 740), pid: 93002)
check(isMain(front([away, host])), "unrelated nonoverlapping app must not hide target")
let tiny = popover(532, 384, false)
check(
  front([row(previewID, tiny)])?.number == previewID, "standalone 532x384 main window is allowed")
let independent = row(702, CGRect(x: 90, y: 50, width: 892, height: 817))
check(front([independent, host])?.number == 702, "independent foreground main window is allowed")
let floating = row(703, popover(892, 817, true), level: 3)
check(isMain(front([floating, host])), "higher-level panel never becomes wallpaper target")
check(front([paper]) == nil, "no host")

// The tab can sit at an internal divider. The observed 400 x 228 card
// has a 66 pt transparent margin and ends 24 pt left of the divider.
// With a divider at x=1190 the full shell runs from x=700 to x=1232.
let innerCases: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
  (700, 4, 532, 360), (180, 4, 532, 360), (700, 4, 532, 384),
  (700, 4, 532, 457), (700, 4, 892, 817), (700, 10, 534, 362),
]
let hosts = [hostBox, CGRect(x: -2420, y: -90, width: 2303, height: 1327)]
for box in hosts {
  let parent = row(appID, box)
  let layer = row(paperID, box, pid: getpid())
  let tracked = Target(number: appID, rect: appKit(box))
  for (x, y, w, h) in innerCases {
    let rect = CGRect(x: box.minX + x, y: box.minY + y, width: w, height: h)
    let pop = row(previewID, rect)
    let label = "internal shell \(rect) over \(box)"
    for retained in [nil, Optional(appID)] {
      let focus = Target.focus(owner, [pop, layer, parent], height: height, retaining: retained)
      if focus.main?.number == previewID { mistakes += 1 }
      check(focus.main == nil && focus.previewHost?.number == appID, label)
      check(focus.previewHost?.rect == tracked.rect, "changed host frame \(label)")
    }
    check(!Target.seated(paperID, tracked, [layer, pop, parent], height: height),
          "paper above internal preview \(label)")
    check(Target.seated(paperID, tracked, [pop, layer, parent], height: height),
          "paper below internal preview \(label)")
    check(front([layer, parent])?.number == appID, "did not resume \(label)")
  }
}
// An ordinary same-app editor may overlap the same host. Vary one trait
// per case, including a nearly matching width/height, and a top offset.
let editors: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
  (700, 4, 535, 360), (700, 4, 532, 363), (700, 11, 532, 360),
  (700, 4, 892, 720), (700, 180, 532, 360), (700, 4, 760, 520),
  (hostBox.width - 532 - 120, 4, 532, 360),
]
for (x, y, w, h) in editors {
  let rect = CGRect(x: hostBox.minX + x, y: hostBox.minY + y, width: w, height: h)
  let editor = row(801, rect)
  for retained in [nil, Optional(appID)] {
    let result = Target.focus(owner, [editor, host], height: height, retaining: retained)
    check(result.main?.number == 801 && result.previewHost == nil, "ordinary editor \(rect)")
  }
}
let internalRect = CGRect(x: hostBox.minX + 700, y: hostBox.minY + 4, width: 532, height: 360)
check(front([row(802, internalRect)])?.number == 802, "standalone 532x360 editor")
let otherApp = row(803, internalRect, pid: 93002)
let blocked = Target.focus(owner, [otherApp, host], height: height, retaining: appID)
check(blocked.main == nil && blocked.previewHost == nil, "different process cannot supply preview")
print("internal geometries=\(innerCases.count * hosts.count) ordinary editors=\(editors.count)")
print(
  "SUMMARY geometry=\(cases.count + innerCases.count * hosts.count) wrongPreviewTargets=\(mistakes) syntheticSpills=\(breaches) assertions=\(checks) failures=\(fail)"
)
exit(fail == 0 ? 0 : 1)
