import AppKit

// termstats-desktop: the termstats dashboard as the desktop background. An accessory app
// (no Dock icon, no menu bar); the bundle's Info.plist says the same with LSUIElement.
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
