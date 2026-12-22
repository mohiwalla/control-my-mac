import AppKit

/// Finishes the user's switch into an app an agent has pressed a control in.
///
/// Before a background press, Cua Driver tells the target app it is active and never
/// takes that back (0.82.1 and 0.83.0). When the user later switches to the app, AppKit
/// sees no change, so the app gets the keyboard while its window stays underneath.
/// This waits for that switch, raises the window through the driver if it is buried,
/// and exits. Until the user switches, it does nothing.
@MainActor enum RaiseWatch {
    /// The app the user was in before switching.
    static var previous: Int32?

    static func run(pid: Int32) throws {
        let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".cache/control-my-mac/watch")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        // One watcher per app. The lock goes away with the process.
        let lock = open(directory.appendingPathComponent("\(pid)").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0, flock(lock, LOCK_EX | LOCK_NB) == 0 else { return }

        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let center = NSWorkspace.shared.notificationCenter
        @Sendable func pidOf(_ note: Notification) -> Int32? {
            (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
        }
        center.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let active = pidOf(note) else { return }
            if active != pid {
                MainActor.assumeIsolated { previous = active }
                return
            }
            // Give AppKit a moment to raise the window itself.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) { MainActor.assumeIsolated { settle(pid) } }
        }
        center.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { note in
            if pidOf(note) == pid { exit(0) }
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        previous = front == pid ? nil : front
        guard kill(pid, 0) == 0 else { return }
        NSApp.run()
    }

    static func settle(_ pid: Int32) {
        // The driver can make the app look active without a real switch. Raising it then
        // would take the user's screen, so ask WindowServer which app is really in front.
        guard isFront(pid) else { return }
        guard buriedWindow(of: pid) != nil else { exit(0) }
        if let previous { reenter(pid, from: previous) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            MainActor.assumeIsolated {
                // The driver takes about a second, so it is only the fallback.
                if isFront(pid), let window = buriedWindow(of: pid) { raiseThroughDriver(window, of: pid) }
                exit(0)
            }
        }
    }

    static func raiseThroughDriver(_ window: Int, of pid: Int32) {
        let driver = Process()
        driver.executableURL = URL(fileURLWithPath: "/Applications/CuaDriver.app/Contents/MacOS/cua-driver")
        driver.arguments = ["call", "bring_to_front", "{\"pid\":\(pid),\"window_id\":\(window)}"]
        driver.standardInput = FileHandle.nullDevice
        driver.standardOutput = FileHandle.nullDevice
        driver.standardError = FileHandle.nullDevice
        try? driver.run()
        driver.waitUntilExit()
    }

    static func symbol<T>(_ name: String, _ library: String, as type: T.Type) -> T? {
        guard let handle = dlopen("/System/Library/\(library)", RTLD_NOW), let address = dlsym(handle, name) else { return nil }
        return unsafeBitCast(address, to: type)
    }

    static let skyLight = "PrivateFrameworks/SkyLight.framework/SkyLight"

    /// WindowServer's id for a process.
    static func serial(of pid: Int32) -> UInt64? {
        typealias Lookup = @convention(c) (Int32, UnsafeMutableRawPointer) -> Int32
        var psn: UInt64 = 0
        guard let lookup = symbol("GetProcessForPID", "Frameworks/ApplicationServices.framework/ApplicationServices", as: Lookup.self),
              lookup(pid, &psn) == 0 else { return nil }
        return psn
    }

    static func isFront(_ pid: Int32) -> Bool {
        typealias Front = @convention(c) (UnsafeMutableRawPointer) -> Int32
        var front: UInt64 = 0
        guard let get = symbol("_SLPSGetFrontProcess", skyLight, as: Front.self), get(&front) == 0 else { return false }
        return front == serial(of: pid)
    }

    /// Give the previous app the front for an instant and return, which clears the stale
    /// state. Nothing visible changes in between: that app's window is still on top.
    /// Raising the window directly would leave it without the keyboard. Needs no permission.
    static func reenter(_ pid: Int32, from previous: Int32) {
        typealias SetFront = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Int32
        guard var target = serial(of: pid), var other = serial(of: previous),
              let set = symbol("_SLPSSetFrontProcessWithOptions", skyLight, as: SetFront.self) else { return }
        _ = set(&other, 0, 0x400)  // Moves no windows.
        usleep(20_000)
        _ = set(&target, 0, 0)
    }

    /// Bring an app forward with its windows. Needs no permission.
    static func bringForward(_ pid: Int32) {
        typealias SetFront = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> Int32
        guard var target = serial(of: pid), let set = symbol("_SLPSSetFrontProcessWithOptions", skyLight, as: SetFront.self) else { return }
        _ = set(&target, 0, 0)
    }

    /// The app's front window when another app's normal window is above it.
    static func buriedWindow(of pid: Int32) -> Int? {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let normal = list.filter { w in
            guard w[kCGWindowLayer as String] as? Int == 0,
                  w[kCGWindowOwnerName as String] as? String != ProcessInfo.processInfo.processName,
                  let b = w[kCGWindowBounds as String] as? [String: Double] else { return false }
            return b["Width"] ?? 0 > 1 && b["Height"] ?? 0 > 1
        }
        func owned(_ w: [String: Any]) -> Bool { w[kCGWindowOwnerPID as String] as? Int32 == pid }
        guard let first = normal.first, !owned(first) else { return nil }
        return normal.first(where: owned)?[kCGWindowNumber as String] as? Int
    }
}

/// Keeps the user's app in front while an agent opens a Chrome tab. Chrome brings itself
/// forward for every way of opening one (link, New Tab button, Cmd+T).
/// Prints "ready" once it is watching.
@MainActor enum FrontHold {
    static func run(pid: Int32, seconds: Double) {
        guard let previous = NSWorkspace.shared.frontmostApplication?.processIdentifier, previous != pid,
              RaiseWatch.isFront(previous) else {
            print("ready")
            return
        }
        print("ready")
        fflush(stdout)
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if RaiseWatch.isFront(pid) {
                // A key or mouse press just before means the user switched here. Leave them.
                if userPressedRecently() { return }
                RaiseWatch.bringForward(previous)
            }
            usleep(4_000)
        }
    }

    static func userPressedRecently() -> Bool {
        // Hardware events only, so the driver's own input does not count.
        [CGEventType.keyDown, .flagsChanged, .leftMouseDown, .leftMouseUp].contains {
            CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < 0.5
        }
    }
}
