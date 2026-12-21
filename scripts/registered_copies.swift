// Lists the copies of an app that macOS has registered, the list app updaters such as
// Stein read: more than one copy of a bundle ID makes them stop.
//
// Usage: swift scripts/registered_copies.swift <bundle id> [allowed path …]
// Prints every existing copy except the allowed ones; exits 1 when there is any.
import AppKit

let arguments = CommandLine.arguments.dropFirst()
guard let bundleID = arguments.first else {
    FileHandle.standardError.write(Data("Usage: registered_copies.swift <bundle id> [allowed path …]\n".utf8))
    exit(2)
}
func canonical(_ path: String) -> String {
    URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
}
let allowed = Set(arguments.dropFirst().map(canonical))
let others = Set(NSWorkspace.shared.urlsForApplications(withBundleIdentifier: bundleID).map { canonical($0.path) })
    .filter { FileManager.default.fileExists(atPath: $0) && !allowed.contains($0) }
    .sorted()
others.forEach { print($0) }
exit(others.isEmpty ? 0 : 1)
