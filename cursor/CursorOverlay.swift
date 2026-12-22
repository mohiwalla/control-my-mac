import AppKit
import Foundation

struct CursorError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { self.description = message }
}

struct CursorEvent: Codable {
    let owner: Int
    let window: Int
    let x: Double?
    let y: Double?
    let nx: Double?
    let ny: Double?
    let click: Bool
}

struct CursorRequest: Codable {
    let id: UUID
    let event: CursorEvent?
    let sent: Date
}

struct CursorReply: Codable {
    let id: UUID
    let overlay: Int
    let failure: String?
}

/// How long a session may go without a request before its cursor removes itself,
/// so an agent that crashed or forgot to finish does not leave one behind. The next
/// request starts it again, so an agent that was only thinking loses nothing.
let idleLimit = 120.0

struct TargetWindow {
    let bounds: CGRect
    /// False while the window is minimized, hidden or on another Space.
    let visible: Bool
}

/// Nil when the window no longer exists or belongs to another process.
func targetWindow(_ window: Int, owner: Int) -> TargetWindow? {
    guard let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window)) as? [[String: Any]],
          let info = list.first,
          info[kCGWindowOwnerPID as String] as? Int == owner,
          info[kCGWindowLayer as String] as? Int == 0,
          let rect = info[kCGWindowBounds as String] as? [String: Double],
          let bounds = CGRect(dictionaryRepresentation: rect as CFDictionary),
          bounds.width > 1, bounds.height > 1 else {
        return nil
    }
    return TargetWindow(bounds: bounds, visible: info[kCGWindowIsOnscreen as String] as? Bool == true)
}

/// One level above normal windows, below real floating panels.
let raisedLevel = NSWindow.Level(rawValue: 1)

struct Stacking {
    /// Nothing covers the target. The cursor can then sit one level up, where a click
    /// that makes macOS raise the target cannot bury the cursor for a few frames.
    let targetOnTop: Bool
    /// The cursor is above the target with no other app's window between them.
    let cursorInPlace: Bool
}

func stacking(overlay: Int, target: Int, owner: Int, bounds targetBounds: CGRect) -> Stacking {
    guard let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]],
          let targetIdx = windows.firstIndex(where: { $0[kCGWindowNumber as String] as? Int == target }) else {
        return Stacking(targetOnTop: false, cursorInPlace: false)
    }
    // Another agent's cursor on the same window is not covering it. Counting it
    // would make the two cursors reorder above each other forever.
    func covers(_ w: [String: Any]) -> Bool {
        guard let layer = w[kCGWindowLayer as String] as? Int, (0...3).contains(layer),
              (w[kCGWindowOwnerName as String] as? String) != ProcessInfo.processInfo.processName,
              let rect = w[kCGWindowBounds as String] as? [String: Double],
              let bounds = CGRect(dictionaryRepresentation: rect as CFDictionary),
              bounds.width > 1, bounds.height > 1 else { return false }
        return bounds.intersects(targetBounds)
    }
    let onTop = !windows[..<targetIdx].contains(where: covers)
    var inPlace = false
    if let overlayIdx = windows.firstIndex(where: { $0[kCGWindowNumber as String] as? Int == overlay }), overlayIdx < targetIdx {
        inPlace = !windows[(overlayIdx + 1)..<targetIdx].contains {
            covers($0) && ($0[kCGWindowOwnerPID as String] as? Int) != owner
        }
    }
    return Stacking(targetOnTop: onTop, cursorInPlace: inPlace)
}

struct CursorSession {
    let key: String
    let directory: URL

    init(key: String) throws {
        guard key.range(of: "^[a-zA-Z0-9._-]{1,64}$", options: .regularExpression) != nil else {
            throw CursorError("Invalid cursor session name")
        }
        self.key = key
        self.directory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".cache/control-my-mac/cursors/" + key)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }

    func file(_ name: String) -> URL { directory.appendingPathComponent(name) }

    func lock(_ name: String, wait: Bool) throws -> Int32 {
        let fd = open(file(name).path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CursorError("Cannot open cursor lock") }
        if flock(fd, LOCK_EX | (wait ? 0 : LOCK_NB)) != 0 {
            close(fd)
            return -1
        }
        return fd
    }

    @discardableResult
    func send(_ event: CursorEvent?) throws -> Int {
        let client = try lock("client", wait: true)
        guard client >= 0 else { throw CursorError("Cursor session is busy") }
        defer { close(client) }

        let server = try lock("server", wait: false)
        if server >= 0 {
            close(server)
            if event == nil { return 0 }
            let process = Process()
            process.executableURL = Bundle.main.executableURL
            process.arguments = ["--daemon", "--session", key]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
        }

        let request = CursorRequest(id: UUID(), event: event, sent: Date())
        let input = file("request")
        let output = file("reply")
        defer {
            try? FileManager.default.removeItem(at: input)
            try? FileManager.default.removeItem(at: output)
        }
        try JSONEncoder().encode(request).write(to: input, options: .atomic)

        for _ in 0..<250 {
            if let data = try? Data(contentsOf: output),
               let reply = try? JSONDecoder().decode(CursorReply.self, from: data),
               reply.id == request.id {
                if let failure = reply.failure { throw CursorError(failure) }
                if event == nil {
                    let finished = try lock("server", wait: true)
                    if finished >= 0 { close(finished) }
                }
                return reply.overlay
            }
            usleep(20_000)
        }
        throw CursorError("Cursor overlay daemon timed out")
    }
}

@MainActor final class CursorRenderer {
    let session: CursorSession
    let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let pointer = AgentPointer(frame: .zero)

    var activeOwner: Int?
    var activeWindow: Int?
    var activeBounds: CGRect?
    var lastNormalized = CGPoint(x: 0.5, y: 0.5)
    var lastEvent = ProcessInfo.processInfo.systemUptime
    var lastCheck = 0.0
    /// Checks run every tick for a moment after the window moves, to follow a drag.
    var lastMoved = 0.0
    var busy = false

    init(session: CursorSession) {
        self.session = session
        panel.ignoresMouseEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.level = .normal
        panel.collectionBehavior = [.stationary, .ignoresCycle, .transient]
        pointer.persistent = true
        pointer.autoresizingMask = [.width, .height]
        panel.contentView = pointer

        // Re-pin directly above the target window whenever any app activates,
        // so raising the target window never buries the cursor behind it,
        // while raising an unrelated app still cleanly covers the cursor.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.repinIfActive()
            }
        }
    }

    func repinIfActive() {
        guard let owner = activeOwner, let window = activeWindow,
              let target = targetWindow(window, owner: owner), target.visible else {
            return
        }
        place(target.bounds, window: window, owner: owner)
    }

    func place(_ rect: CGRect, window: Int, owner: Int) {
        guard let primary = NSScreen.screens.first else { return }
        let frame = CGRect(
            x: rect.minX,
            y: primary.frame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
        if panel.frame != frame {
            pointer.resizeViewport(to: SIMD2(rect.width, rect.height))
            panel.setFrame(frame, display: true)
            pointer.frame = CGRect(origin: .zero, size: rect.size)
        }
        let state = stacking(overlay: panel.windowNumber, target: window, owner: owner, bounds: rect)
        let level: NSWindow.Level = state.targetOnTop ? raisedLevel : .normal
        guard !panel.isVisible || panel.level != level || !state.cursorInPlace else { return }
        panel.level = level
        if state.targetOnTop {
            panel.orderFrontRegardless()
        } else {
            panel.order(.above, relativeTo: window)
        }
    }

    func reply(_ request: CursorRequest, error: Error? = nil) {
        let result = CursorReply(id: request.id, overlay: panel.windowNumber, failure: error.map { String(describing: $0) })
        try? JSONEncoder().encode(result).write(to: session.file("reply"), options: .atomic)
        busy = false
    }

    func finish(_ request: CursorRequest?) {
        busy = true
        pointer.finish()
        CATransaction.flush()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.27) { [self] in
            panel.orderOut(nil)
            if let request { reply(request) }
            exit(0)
        }
    }

    func poll() {
        guard !busy else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let input = session.file("request")

        if let data = try? Data(contentsOf: input),
           let request = try? JSONDecoder().decode(CursorRequest.self, from: data) {
            try? FileManager.default.removeItem(at: input)
            guard -request.sent.timeIntervalSinceNow < 5 else { return }
            busy = true
            lastEvent = now

            guard let event = request.event else {
                finish(request)
                return
            }

            guard let target = targetWindow(event.window, owner: event.owner) else {
                reply(request, error: CursorError("Target window does not exist"))
                return
            }
            let bounds = target.bounds
            let switchedWindow = activeWindow != event.window || activeOwner != event.owner

            let nx: Double
            let ny: Double
            if let enx = event.nx, let eny = event.ny {
                nx = min(max(enx, 0.01), 0.99)
                ny = min(max(eny, 0.01), 0.99)
            } else if let x = event.x, let y = event.y {
                nx = min(max((x - bounds.minX) / bounds.width, 0.01), 0.99)
                ny = min(max((y - bounds.minY) / bounds.height, 0.01), 0.99)
            } else {
                // Position unknown: stay where the cursor already is in this window.
                nx = switchedWindow ? 0.5 : lastNormalized.x
                ny = switchedWindow ? 0.5 : lastNormalized.y
            }

            activeOwner = event.owner
            activeWindow = event.window
            activeBounds = bounds
            lastNormalized = CGPoint(x: nx, y: ny)

            // An off-screen target still becomes the active one. poll() shows the cursor
            // at this point once the window is back.
            guard target.visible else {
                panel.orderOut(nil)
                _ = pointer.move(to: lastNormalized)
                reply(request)
                return
            }

            place(bounds, window: event.window, owner: event.owner)
            // Without a position there is nothing to point at. Moving anyway would replay the
            // landing wiggle on every key an agent types.
            let staying = event.nx == nil && event.x == nil && !switchedWindow && pointer.isShown
            let delay = staying ? 0 : pointer.move(to: lastNormalized)
            CATransaction.flush()

            // Extra slight pause only on initial window switch so appear fade settles cleanly.
            let wait = max(delay, switchedWindow ? 0.12 : 0.02)
            DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in
                repinIfActive()
                if event.click {
                    pointer.click()
                    CATransaction.flush()
                }
                reply(request)
            }
        } else if now - lastEvent > idleLimit {
            finish(nil)
        } else if let owner = activeOwner, let window = activeWindow, now - lastCheck >= (now - lastMoved < 0.5 ? 0 : 0.033) {
            lastCheck = now
            guard let target = targetWindow(window, owner: owner), target.visible else {
                // Keep the session. The cursor returns with the window.
                if panel.isVisible { panel.orderOut(nil) }
                return
            }
            let frame = target.bounds
            if frame != activeBounds { lastMoved = now }
            activeBounds = frame
            place(frame, window: window, owner: owner)
        }
    }

    static func serve(_ session: CursorSession) throws {
        let fd = try session.lock("server", wait: false)
        guard fd >= 0 else { return }
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let renderer = CursorRenderer(session: session)
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(2))
        timer.setEventHandler { renderer.poll() }
        timer.resume()
        withExtendedLifetime(timer) { NSApp.run() }
        close(fd)
    }
}

@main
enum CursorCLI {
    static func main() {
        do {
            let args = Array(CommandLine.arguments.dropFirst())
            guard let cmd = args.first else {
                throw CursorError("Usage: cmm-cursor {show|finish|watch|hold|--daemon} --session <id> [--pid <pid> --window <wid> --x <x> --y <y> --click]")
            }

            func opt(_ name: String) -> String? {
                guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
                return args[i + 1]
            }

            if cmd == "watch" {
                guard let pid = opt("--pid").flatMap(Int32.init) else { throw CursorError("watch requires --pid") }
                try MainActor.assumeIsolated { try RaiseWatch.run(pid: pid) }
                return
            }

            if cmd == "hold" {
                guard let pid = opt("--pid").flatMap(Int32.init) else { throw CursorError("hold requires --pid") }
                MainActor.assumeIsolated { FrontHold.run(pid: pid, seconds: 2.5) }
                return
            }

            let sessionKey = opt("--session") ?? ProcessInfo.processInfo.environment["CMM_SESSION"] ?? "default"
            let session = try CursorSession(key: sessionKey)

            switch cmd {
            case "--daemon":
                try MainActor.assumeIsolated {
                    try CursorRenderer.serve(session)
                }
            case "show":
                guard let pidStr = opt("--pid"), let pid = Int(pidStr),
                      let widStr = opt("--window"), let wid = Int(widStr) else {
                    throw CursorError("show requires --pid and --window")
                }
                let x = opt("--x").flatMap(Double.init)
                let y = opt("--y").flatMap(Double.init)
                let nx = opt("--nx").flatMap(Double.init)
                let ny = opt("--ny").flatMap(Double.init)
                let click = args.contains("--click")
                let overlay = try session.send(CursorEvent(owner: pid, window: wid, x: x, y: y, nx: nx, ny: ny, click: click))
                print("{\"ok\":true,\"overlay\":\(overlay)}")
            case "finish":
                try session.send(nil)
                print("{\"ok\":true}")
            default:
                throw CursorError("Unknown command: \(cmd)")
            }
        } catch {
            fputs("cmm-cursor error: \(error)\n", stderr)
            exit(1)
        }
    }
}
