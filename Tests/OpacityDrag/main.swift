import AppKit

// Post to the fixture's own NSApplication queue. No global pointer events,
// screen contents, running helper or user preferences are involved.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
func require(_ ok:Bool, _ reason:String) {
  if !ok { print("FAIL",reason); exit(1) }
}
func run() throws {
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at:dir, withIntermediateDirectories:false)
  defer { try? FileManager.default.removeItem(at:dir) }
  let menu = StyleMenu(directory:dir)
  let group = menu.menu.items.first { $0.view != nil }!.view!
  let slider = group.subviews.compactMap { $0 as? OpacitySlider }.first!
  let screen = NSScreen.main!.visibleFrame
  for choice in [0,1] {
    menu.menu.performActionForItem(at:choice)
    let file = dir.appendingPathComponent("opacity-" + menu.selection.rawValue)
    for forward in [true,false] {
      let oldOpacity = menu.opacityPercent
      menu.menu.performActionForItem(at:3)
      require(menu.webWallpaper == forward && menu.opacityPercent == oldOpacity, "toggle must preserve slider")
      let previous = try? Data(contentsOf:file)
      let expected = forward ? 200 : 0
      var samples = [Int]()
      var premature = false
      menu.onOpacity = { value in
        samples.append(value)
        if (try? Data(contentsOf:file)) != previous { premature = true }
      }
      let action = Timer(timeInterval:0.15,repeats:false) { _ in
        guard let window = slider.window, window.isVisible else {
          menu.menu.cancelTracking()
          return
        }
        func event(_ type:NSEvent.EventType,_ fraction:CGFloat) -> NSEvent {
          let point = slider.convert(CGPoint(x:slider.bounds.width*fraction,y:slider.bounds.midY),to:nil)
          return NSEvent.mouseEvent(with:type,location:point,modifierFlags:[],timestamp:uptimeNow(),
            windowNumber:window.windowNumber,context:nil,eventNumber:1,clickCount:1,pressure:1)!
        }
        var positions:[CGFloat] = forward ? [0.25,0.48,0.67,0.77] : [0.71,0.51,0.3,0.13]
        let drag = Timer(timeInterval:0.025,repeats:true) { timer in
          if positions.isEmpty {
            timer.invalidate()
            app.postEvent(event(.leftMouseUp,forward ? 0.99 : 0.01),atStart:false)
          } else {
            app.postEvent(event(.leftMouseDragged, positions.removeFirst()),atStart:false)
          }
        }
        RunLoop.main.add(drag,forMode:.eventTracking)
        app.sendEvent(event(.leftMouseDown,forward ? 0.10 : 0.88))
        drag.invalidate()
        menu.menu.cancelTracking()
      }
      let stop = Timer(timeInterval:2,repeats:false) { _ in menu.menu.cancelTracking() }
      for timer in [action,stop] { RunLoop.main.add(timer,forMode:.eventTracking) }
      menu.menu.popUp(positioning:nil,at:CGPoint(x:screen.minX+100,y:screen.maxY-100),in:nil)
      action.invalidate()
      stop.invalidate()
      menu.onOpacity = nil
      print(menu.selection.rawValue,"drag",samples)
      require(menu.webWallpaper == forward && StyleMenu(directory:dir).webWallpaper == forward,
              "drag must preserve web preference")
      require(!premature && Set(samples).count == 6, "track all changes, save once on release")
      require(zip(samples,samples.dropFirst()).allSatisfy { forward ? $0 < $1 : $0 > $1 }, "direction")
      require(samples.last == expected && menu.opacityPercent == expected
        && slider.integerValue == expected && StyleMenu(directory:dir).opacityPercent == expected,
        "release, display and saved value must agree")
    }
    menu.menu.performActionForItem(at:6)
    require(StyleMenu(directory:dir).opacityPercent == 100, "reset")
  }
  print("PASS 4 native menu drags, 24 values, release position, persisted values and resets, independent web toggle")
}
DispatchQueue.main.async {
  do { try run(); exit(0) } catch { print("FAIL temporary test setup",error); exit(1) }
}
app.run()
