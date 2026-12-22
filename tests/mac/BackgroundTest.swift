import AppKit
// A disposable window that counts its own button presses, so tests can tell a missed click from a double one.
// Appends each press to the file given as the first argument. The first line is "<window id> <pid>".
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let output = FileHandle(forWritingAtPath: CommandLine.arguments[1])!
func write(_ s: String) { output.write((s + "\n").data(using: .utf8)!) }
let window = NSWindow(contentRect: NSRect(x: 60, y: 80, width: 440, height: 200), styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
window.title = "cmm test " + CommandLine.arguments[2]
let field = NSTextField(string: "")
field.setAccessibilityLabel("Test input")
field.frame = NSRect(x: 40, y: 130, width: 360, height: 26)
let label = NSTextField(labelWithString: "Waiting")
label.frame = NSRect(x: 40, y: 36, width: 360, height: 24)
final class Action: NSObject {
    @MainActor @objc func press() {
        label.stringValue = "Received " + field.stringValue
        write(label.stringValue)
    }
}
let action = Action()
let button = NSButton(title: "Check value", target: action, action: #selector(Action.press))
button.frame = NSRect(x: 40, y: 76, width: 140, height: 34)
for v in [field, label, button] { window.contentView!.addSubview(v) }
window.orderBack(nil)
write("\(window.windowNumber) \(ProcessInfo.processInfo.processIdentifier)")
// SIGUSR1 minimizes the window, SIGUSR2 restores it and SIGHUP raises it as a mouse press would.
// SIGWINCH writes whether the window has the keyboard to <output>.key.
var sources: [DispatchSourceSignal] = []
for (sig, act) in [(SIGUSR1, { window.miniaturize(nil) }), (SIGUSR2, { window.deminiaturize(nil); window.orderBack(nil) }), (SIGHUP, { window.orderFrontRegardless() }),
                   (SIGWINCH, { try! "\(window.isKeyWindow)".write(toFile: (CommandLine.arguments[1] as NSString).deletingPathExtension + ".key", atomically: true, encoding: .utf8) })] {
    signal(sig, SIG_IGN)
    let s = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    s.setEventHandler { MainActor.assumeIsolated { act() } }
    s.resume(); sources.append(s)
}
app.run()
