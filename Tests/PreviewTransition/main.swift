import AppKit

var checks = 0
func expect(_ ok: Bool, _ msg: String) {
  guard ok else {
    print("FAIL", msg)
    exit(1)
  }
  checks += 1
}

let pid: pid_t = 71234
let h: CGFloat = 956
let frame = CGRect(x: 1699, y: -454, width: 2303, height: 1327)
func row(_ id: Int, _ rect: CGRect) -> [String: Any] {
  [
    kCGWindowOwnerPID as String: pid, kCGWindowNumber as String: id,
    kCGWindowLayer as String: 0, kCGWindowBounds as String: rect.dictionaryRepresentation,
  ]
}
let main = row(51, frame)
let big = row(53, CGRect(x: frame.maxX - 490, y: frame.minY - 22, width: 892, height: 817))
let little = row(53, CGRect(x: frame.maxX - 490, y: frame.minY - 22, width: 532, height: 457))
let adjacent = row(56, CGRect(x: frame.minX + 50, y: frame.minY + 200, width: 892, height: 817))
let peer = row(57, frame.offsetBy(dx: 20, dy: 20))
expect(Target.focus(pid, [big, main], height: h).previewHost?.number == 51, "overhanging shell")
expect(Target.focus(pid, [little, main], height: h).previewHost?.number == 51, "settled shell")
expect(Target.focus(pid, [main, big], height: h).main?.number == 51, "normal z order")
expect(Target.focus(pid, [adjacent, main], height: h).main?.number == 56, "ordinary editor")
expect(Target.focus(pid, [peer, main], height: h).main?.number == 57, "peer main")
let button = CGPoint(x: frame.width - 19, y: 18)
var saved = WebSplit(0.31)!
saved.useSavedSidebar(240)
func read(_ g: inout PaneGuard, _ t: Double, _ mode: Pane, _ p: CGPoint? = nil)
  -> (waiting: Bool, split: WebSplit?)
{
  g.resolve(
    mode, split: mode == .webpage ? saved : nil, width: frame.width, sidebar: 240, pointer: p,
    now: t, cursor: .ordinary, windowOrigin: frame.origin)
}
var stale = 0
for hz in [14.0, 30.0, 60.0] {
  for duration in [0.21, 1.96, 2.1, 12, 60] {
    for delay in [0.0, 0.05, 0.48, 0.66, 0.73] {
      for intercepted in [false, true] {
        var gate = PaneGuard()
        for base in [1.55, 6.55 + duration] {
          let layout = read(&gate, base - 0.15, .webpage)
          expect(!layout.waiting && layout.split != nil, "expected web layout")
          if intercepted {
            _ = read(&gate, base - 0.04, .webpage, button)
            _ = read(&gate, base - 0.01, .standard)
          }
          let end = base + duration
          for t in stride(from: base, to: end, by: 1 / hz) {
            gate.coveredByPreview(now: t, down: false)
            gate.cancelPress()
          }
          gate.dismissedPreview(now: end, down: false)
          for t in stride(from: end, to: end + delay, by: 1.0 / 90) {
            let s = read(&gate, t, .standard)
            if !s.waiting { stale += 1 }
            expect(s.waiting, "stale full chat on reopen")
          }
          let result = read(&gate, end + delay, .webpage)
          expect(!result.waiting && result.split == layout.split, "wrong first restored divider")
          let done = read(&gate, end + delay + 1, .webpage)
          expect(done.split == layout.split && !done.waiting, "never restored")
        }
      }
    }
  }
}
var idle = PaneGuard()
_ = read(&idle, 1, .standard)
for i in 0..<600 { idle.coveredByPreview(now: 2 + Double(i) * 0.1, down: false) }
idle.dismissedPreview(now: 62, down: false)
expect(!read(&idle, 62, .standard).waiting, "hover without clicks must not blink on exit")
idle.coveredByPreview(now: 64, down: true)
idle.coveredByPreview(now: 64.5, down: false)
expect(read(&idle, 65.1, .standard).waiting, "click on preview")
expect(!read(&idle, 65.45, .standard).waiting, "bounded recovery in chat")
var tap = PaneGuard()
_ = read(&tap, 1, .standard)
tap.coveredByPreview(now: 2, down: false)
expect(tap.previewPresent, "missing preview")
tap.dismissedPreview(now: 2.02, down: true)
expect(!tap.previewPresent, "dismissed preview still active")
expect(read(&tap, 2.65, .standard).waiting, "first click seen after dismissal")
expect(!read(&tap, 2.91, .standard).waiting, "normal chat restored after dismissal")
tap.coveredByPreview(now: 3, down: false)
tap.dismissedPreview(now: 3.16, down: true)
expect(!read(&tap, 3.17, .standard).waiting, "late unrelated click must not hide wallpaper")
var afterWeb = PaneGuard()
_ = read(&afterWeb, 1, .webpage)
afterWeb.coveredByPreview(now: 2, down: false)
expect(read(&afterWeb, 2.01, .standard).waiting, "reopen transition starts held")
expect(!read(&afterWeb, 2.90, .standard).waiting, "closed web always returns to chat")
print("PASS 300 reopen cycles, 14/30/60 Hz, hover 0.21–60s, delayed writes 0–730ms")
print("PASS hold only stale full chat, stale frames", stale, "checks", checks)

// Generate regular grids and gestures directly from the layout rules.
let initialCount = checks
for width: CGFloat in [1280, 1440, 1920, 2560] {
  let bounds = CGRect(x: 0, y: 0, width: width, height: 1024)
  for (cardWidth, firstHeight) in [(532, 384), (892, 768)] {
    for height in stride(from: firstHeight, through: firstHeight + 128, by: 32) {
      for gap in stride(from: 0, through: 256, by: 32) {
        let card = CGRect(x: Int(width) - gap - cardWidth, y: 0, width: cardWidth, height: height)
        let result = Target.focus(pid,[row(2,card),row(1,bounds)],height:1024,retaining:1)
        expect(result.previewHost?.number == 1 && result.main == nil, "grid lost host")
      }
    }
  }
  for side: CGFloat in [192, 256, 320] {
    for fraction in [0.25, 0.5, 0.75] {
      var original = WebSplit(fraction)!
      original.useSavedSidebar(side)
      var narrow = WebSplit(0)!
      narrow.useSavedSidebar(side)
      var state = PaneGuard()
      let edge = width - 320
      let size = bounds.size
      var mask = SplitMask()
      func tick(_ time:Double, _ saved: WebSplit, _ x:CGFloat? = nil) -> WebSplit? {
        let next = state.resolve(.webpage,split:saved,width:width,sidebar:side,
          pointer:x.map{CGPoint(x:$0,y:128)},now:time,cursor:.resize)
        return mask.render(next.split,size:size,now:time,enabled:true,dragging:state.dragging)
      }
      let start = original.divider(width, side)
      expect(tick(0,original,start)?.width(in:width) == original.width(in:width),"press")
      for i in 1...8 {
        let x = start + (edge - start) * CGFloat(i) / 8
        let next = tick(Double(i)/120,original,x)
        expect(next?.width(in:width) == original.width(in:width),"early expansion")
      }
      _ = tick(0.1,narrow)
      state.coveredByPreview(now:0.125,down:false)
      state.cancelPress()
      expect(mask.finishFold(size:size,now:0.25)?.width(in:width) == edge-8,"fold settle")
      state.dismissedPreview(now:0.5,down:false)
      expect(tick(1,original)?.width(in:width) == edge-8,"old ratio")
      _ = tick(2,original,edge)
      expect(tick(2.5,original,start)?.width(in:width) == original.width(in:width),"reverse")
      expect(mask.render(nil,size:size,now:3,enabled:false,dragging:false) == nil && !mask.catchingUp,"reset")
    }
  }
}
print("PASS generated layout checks",checks-initialCount)
