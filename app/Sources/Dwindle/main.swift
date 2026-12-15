// Dwindle: flags secrets when they are copied and clears them after a timer.
//
// Swift owns the OS surfaces (pasteboard, menu bar); the decisions live in
// dwindle-core. Clipboard text is read, handed to the core for scanning and
// dropped. It is never logged, printed or stored.

import AppKit
import DwindleCore
import os

let app = NSApplication.shared
app.setActivationPolicy(.accessory)  // menu bar only, no Dock icon
let controller = AppController()
app.delegate = controller
controller.start()
app.run()
