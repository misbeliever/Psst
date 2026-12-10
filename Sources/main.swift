import AppKit

let launcher = Launcher()
NSApplication.shared.setActivationPolicy(.accessory)
NSApplication.shared.delegate = launcher
NSApplication.shared.run()
