import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = Service()
app.delegate = delegate
app.run()
