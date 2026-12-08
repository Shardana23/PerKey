import Foundation
import AppKit
import PerKeyCore

let arguments = CommandLine.arguments
let command = arguments.count > 1 ? arguments[1] : ""
let isAppBundle = Bundle.main.bundlePath.hasSuffix(".app")

// When the app is opened from Finder or the Dock, LaunchServices passes a
// hidden argument such as "-psn_0_12345". It is not a CLI command: it must
// simply start the interface, otherwise double-clicking would quit at once.
let launchedBySystem = arguments.dropFirst().contains { $0.hasPrefix("-psn_") }

if launchedBySystem || command == "app" {
    AppController.launch(args: arguments)
} else if CLI.commands.contains(command) {
    CLI.run(arguments)
} else if command.isEmpty {
    if isAppBundle {
        AppController.launch(args: arguments)
    } else {
        CLI.printUsage()
        exit(0)
    }
} else if command == "--help" || command == "-h" {
    CLI.printUsage()
    exit(0)
} else if command.hasPrefix("-") {
    // Unknown launch-system flag: prefer opening the interface when running
    // from the app bundle.
    if isAppBundle {
        AppController.launch(args: arguments)
    } else {
        CLI.printUsage()
        exit(1)
    }
} else {
    CLI.die("unknown command: \(command)\nTry: perkey help")
}
