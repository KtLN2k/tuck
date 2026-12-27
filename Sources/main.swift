// Tuck: sticky notes, to-do lists and tasks that tuck into the edge of your Mac screen.
//
//   tuck              runs the app (normally started from Tuck.app)
//   tuck selftest     checks the parts that don't need a screen
//   tuck uitest       runs the app and types into a note
//   tuck render --out shots
//   tuck icon --out Tuck.iconset
//   tuck login on|off

import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "selftest":
    exit(runSelfTest())
case "uitest":
    runUITest()
case "render":
    exit(runRender(Array(arguments.dropFirst())))
case "icon":
    exit(runIcon(Array(arguments.dropFirst())))
case "login":
    LoginItem.set(arguments.dropFirst().first != "off")
    exit(0)
case "--version", "version":
    print(appVersion)
    exit(0)
default:
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
