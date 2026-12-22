import AppKit
// Logs every app activation and every change of the frontmost normal window, for finding interruptions.
// Prints: <seconds since start> <kind> <app> [window id]
let start = ProcessInfo.processInfo.systemUptime
func log(_ kind: String, _ detail: String) {
    print(String(format: "%.3f", ProcessInfo.processInfo.systemUptime - start), kind, detail)
    fflush(stdout)
}
func top() -> String {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    for w in list where w[kCGWindowLayer as String] as? Int == 0 {
        let name = w[kCGWindowOwnerName as String] as? String ?? "?"
        guard let b = w[kCGWindowBounds as String] as? [String: Double], (b["Width"] ?? 0) > 1, name != "cmm-cursor" else { continue }
        return "\(name) \(w[kCGWindowNumber as String] as? Int ?? 0)"
    }
    return "none"
}
NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
    let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
    log("activated", "\(app?.localizedName ?? "?") \(app?.processIdentifier ?? 0)")
}
var last = ""
log("start", NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")
Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { _ in
    let now = top()
    if now != last { last = now; log("top", now) }
}
let seconds = CommandLine.arguments.dropFirst().first.flatMap(Double.init) ?? 30
RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
