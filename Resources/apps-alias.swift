import AppKit

let applications = URL(fileURLWithPath: "/Applications", isDirectory: true)
let destination = URL(fileURLWithPath: CommandLine.arguments[1])
let bookmark = try applications.bookmarkData(options: .suitableForBookmarkFile)
try URL.writeBookmarkData(bookmark, to: destination)
let icon = NSWorkspace.shared.icon(forFile: applications.path)
guard NSWorkspace.shared.setIcon(icon, forFile: destination.path, options: []) else {
    fatalError("Could not set the Applications shortcut icon")
}
