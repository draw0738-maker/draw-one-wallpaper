import AppKit

#if !FIXTURE || !PREVIEW
#error("This check must run offscreen.")
#endif

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
func require(_ ok: Bool, _ label: String) {
  if !ok { print("FAIL", label); exit(1) }
}
let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
defer { try? FileManager.default.removeItem(at: root) }
let menu = StyleMenu(directory: root)
let paper = Wallpaper()
let slider = menu.menu.items[5].view!.subviews.compactMap { $0 as? NSSlider }.first!
let reset = menu.menu.items[6]
require(slider.isContinuous && slider.minValue == 0 && slider.maxValue == 200, "slider bounds")
require(slider.integerValue == 100 && !reset.isEnabled, "defaults")
menu.onChange = { style in
  paper.style = style
  paper.webWallpaper = menu.webWallpaper
  paper.opacityPercent = menu.opacityPercent
}
menu.onOpacity = { value in paper.opacityPercent = value }
func setValue(_ n: Int) {
  slider.integerValue = n
  require(slider.sendAction(slider.action, to: slider.target), "slider action")
  require(menu.opacityPercent == n && paper.opacityPercent == n && slider.integerValue == n,
          "slider state")
  require(reset.isEnabled == (n != 100), "reset availability")
  if n == 0 { require(menu.menu.items.last!.title.contains("全透明"), "zero status") }
}
func restore() {
  menu.menu.performActionForItem(at: 6)
  require(slider.integerValue == 100 && paper.opacityPercent == 100 && !reset.isEnabled,
          "restore default")
}
setValue(63)
menu.menu.performActionForItem(at: 1)
require(slider.integerValue == 100 && reset.title.contains("插画版"), "independent default")
setValue(138)
let reload = StyleMenu(directory: root)
require(reload.opacityPercent == 138 && reload.selection == .illustration, "reload illustration")
menu.menu.performActionForItem(at: 0)
require(paper.opacityPercent == 63 && slider.integerValue == 63, "remember reading")
require(StyleMenu(directory: root).opacityPercent == 63, "reload reading")
restore()
menu.menu.performActionForItem(at: 1)
require(paper.opacityPercent == 138, "reset changes only selected style")
restore()
let w = 1110, h = 650
let host = Target(number: 31, rect: CGRect(x: 0, y: 0, width: w, height: h))
var split = WebSplit(0.6)!
split.useSavedSidebar(240)
let edge = Int(split.width(in: CGFloat(w)))
let hole = CGRect(x: 690, y: 310, width: 350, height: 280)
func sample(clearFrom: Int, mini: Bool) -> (Int, Data) {
  require(!paper.panel.isVisible, "offscreen")
  let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4,
    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  CATransaction.flush()
  if paper.visible { paper.panel.contentView!.layer!.render(in: ctx) }
  let bytes = ctx.data!.assumingMemoryBound(to: UInt8.self)
  var sum = 0, spill = 0
  for y in 0..<h {
    for x in 0..<w {
      let alpha = Int(bytes[4*(y*w+x)+3])
      sum += alpha
      if x >= clearFrom || (mini && hole.contains(CGPoint(x: x, y: h-1-y))) { spill += alpha }
    }
  }
  require(spill == 0, "opacity crossed original-color mask")
  return (sum, Data(bytes: bytes, count: w*h*4))
}
// Compare the same premultiplied wallpaper over light and dark web pages.
// The two text colors are fixtures, not colors sampled from a real user.
let linear = (0...255).map { n -> Double in
  let v = Double(n) / 255
  return v < 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
}
func luminance(_ r:Int, _ g:Int, _ b:Int) -> Double {
  0.2126 * linear[r] + 0.7152 * linear[g] + 0.0722 * linear[b]
}
func pageStats(_ data:Data) -> (light:Int, dark:Int, contrast:Double) {
  var light = 0, dark = 0, contrast = 100.0
  data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
    for i in stride(from:0,to:data.count,by:4) where (i/4)%w >= edge {
      let k = 255 - Int(bytes[i+3])
      let r = Int(bytes[i]), g = Int(bytes[i+1]), b = Int(bytes[i+2])
      func over(_ x:Int, _ y:Int, _ z:Int) -> Double {
        luminance(min(255,r+x*k/255), min(255,g+y*k/255), min(255,b+z*k/255)) + 0.05
      }
      light += 255-k-min(r,g,b)
      dark += max(abs(r+20*k/255-20),abs(g+25*k/255-25),abs(b+37*k/255-37))
      contrast = min(contrast, over(255,255,255)/over(25,45,66), over(230,235,246)/over(20,25,37))
    }
  }
  return (light,dark,contrast)
}
var cases = 0
for name in ["Day","Night"] {
  for style in [0,1] {
    menu.menu.performActionForItem(at: style)
    for surface in ["chat","start","document","split","full","mini"] {
      for through in [false,true] {
        if menu.webWallpaper != through { menu.menu.performActionForItem(at: 3) }
        let mini = surface == "mini"
        if mini {
          paper.showMini(host,name,.standard,split:nil,hole:hole)
        } else {
          let mode: Pane = surface == "chat" ? .standard : surface == "document" ? .reading
            : surface == "start" ? .start : .webpage
          paper.show(host,name,mode,split:surface == "split" ? split : nil, immediate:true)
        }
        let hidden = !through && (surface == "full" || (surface == "split" && style == 0))
        let limit = hidden ? 0 : !through && surface == "split" ? edge : w
        func capture() -> (Int, Data) { sample(clearFrom:limit,mini:mini && !through) }
        let baseline = capture()
        let decoded = paper.decodes, hides = paper.hideCount
        require(hidden == (baseline.0 == 0), "initial visibility")
        setValue(0)
        require(capture().0 == 0, "fully clear including wash")
        setValue(50)
        let half = capture().0
        setValue(150)
        let oldLimit = capture()
        let strong = oldLimit.0
        setValue(200)
        let full = capture()
        let maximum = full.0
        if through && surface == "split" {
          let a = pageStats(baseline.1), b = pageStats(oldLimit.1), c = pageStats(full.1)
          require(a.light < b.light && b.light < c.light && a.dark < b.dark && b.dark < c.dark,
                  "visible increase on both dark and light pages")
          print("Page contrast",name,paper.style, a.contrast,b.contrast,c.contrast)
          require(min(a.contrast,b.contrast,c.contrast) >= 4.5, "fixture body contrast")
        }
        require(hidden ? maximum == 0 : maximum > strong, "new maximum")
        require(hidden ? (half == 0 && strong == 0)
          : (0 < half && half < baseline.0 && baseline.0 < strong), "intensity ordering")
        restore()
        require(baseline.1 == capture().1 && paper.webWallpaper == through,
                "byte-identical restore and unchanged web toggle")
        require(paper.decodes == decoded && paper.hideCount == hides, "no reload or hide")
        cases += 1
      }
    }
  }
}
paper.hide()
for n in ["-1", "201", "invalid"] {
  try Data(n.utf8).write(to: root.appendingPathComponent("opacity-illustration"))
  require(StyleMenu(directory: root).opacityPercent == 100, "invalid storage")
}
print("PASS \(cases) opacity cases, zero, half, original, 1.5x, 2x, exact reset, no spills, independent storage")
