#!/usr/bin/env python3
"""Live checks against this Mac's desktop. Run on the Mac: python3 tests/mac/live.py

Opens small disposable windows behind your work. It does not touch your apps.
The switching check brings a test window forward for a few seconds and then
puts your app back.
"""
import json, os, pathlib, re, signal, subprocess, sys, tempfile, time

HERE = pathlib.Path(__file__).resolve().parent
CMM = str(pathlib.Path.home() / ".local/bin/cmm")
TMP = pathlib.Path(tempfile.mkdtemp(prefix="cmm-live-"))
results = []


def sh(*cmd, check=True, stdin=""):
    r = subprocess.run(cmd, text=True, capture_output=True, input=stdin)
    if check and r.returncode:
        raise RuntimeError(f"{cmd[:4]} -> {r.stderr.strip() or r.stdout.strip()}")
    return r.stdout.strip()


def cmm(session, *args, **kw):
    return sh(CMM, args[0], "--session", session, *map(str, args[1:]), **kw)


def check(name, ok, detail=""):
    results.append(ok)
    print(("PASS " if ok else "FAIL ") + name + (f"  {detail}" if detail else ""), flush=True)


def front():
    info = sh("lsappinfo", "info", sh("lsappinfo", "front"))
    return re.search(r'"(.*?)"', info)[1], re.search(r'bundle path="(.*?)"', info)[1]


def app(name):
    """Build the fixture as an app bundle and start it in the background."""
    root = TMP / f"{name}.app/Contents"
    (root / "MacOS").mkdir(parents=True)
    exe = root / "MacOS" / name
    if not (TMP / "fixture").exists():
        sh("swiftc", "-O", str(HERE / "BackgroundTest.swift"), "-o", str(TMP / "fixture"))
    exe.write_bytes((TMP / "fixture").read_bytes()); exe.chmod(0o755)
    (root / "Info.plist").write_text(
        '<?xml version="1.0"?><plist version="1.0"><dict><key>CFBundleIdentifier</key>'
        f"<string>io.controlmymac.test.{name}</string><key>CFBundleExecutable</key><string>{name}</string>"
        "<key>CFBundlePackageType</key><string>APPL</string></dict></plist>")
    out = TMP / f"{name}.txt"; out.write_text("")
    sh("open", "-g", str(TMP / f"{name}.app"), "--args", str(out), name)
    for _ in range(50):
        if out.read_text().strip():
            w, p = map(int, out.read_text().split("\n")[0].split())
            return {"window": w, "pid": p, "out": out, "path": str(TMP / f"{name}.app"), "name": name}
        time.sleep(0.1)
    raise RuntimeError("test window did not open")


def idle():
    out = sh("ioreg", "-c", "IOHIDSystem")
    return int(re.search(r'"HIDIdleTime" = (\d+)', out)[1]) / 1e9


def wait_idle(seconds=30):
    """These checks switch apps, so real input would both disturb you and spoil the result."""
    if idle() < seconds:
        print("waiting for 30 seconds without mouse or keyboard input...", flush=True)
    while idle() < seconds:
        time.sleep(1)


def presses(f):
    return f["out"].read_text().strip().split("\n")[1:]


def token(session, f, text):
    tree = cmm(session, "inspect", "--pid", f["pid"], "--window", f["window"])
    snap = re.search(r"snapshot=(\S+)", tree)[1]
    return f"{snap}:" + re.search(rf"\[(\d+)\].*{text}", tree)[1]


def stack():
    """On-screen normal windows, front to back, as (window id, owner pid, owner name)."""
    return json.loads(sh(str(TMP / "stack")))


def cursors():
    return [w for w in stack() if w[2] == "cmm-cursor"]


def main():
    (TMP / "stack.swift").write_text('''
import CoreGraphics; import Foundation
func list() -> [[String: Any]] { CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as! [[String: Any]] }
if CommandLine.arguments.count > 1 {
    // blink <window> <pid>: raise the window repeatedly and count samples where the cursor is missing or buried.
    let id = Int(CommandLine.arguments[1])!, pid = Int32(CommandLine.arguments[2])!
    var bad = 0, all = 0
    for _ in 0..<20 {
        kill(pid, SIGHUP)
        for _ in 0..<40 {
            let l = list(); all += 1
            let t = l.firstIndex { $0[kCGWindowNumber as String] as? Int == id } ?? -1
            let c = l.firstIndex { $0[kCGWindowOwnerName as String] as? String == "cmm-cursor" } ?? Int.max
            if c > t { bad += 1 }
            usleep(2000)
        }
    }
    print("\\(bad)/\\(all)"); exit(0)
}
let r = list().filter { $0[kCGWindowLayer as String] as? Int == 0 || $0[kCGWindowOwnerName as String] as? String == "cmm-cursor" }.map { [$0[kCGWindowNumber as String]!, $0[kCGWindowOwnerPID as String]!, $0[kCGWindowOwnerName as String] ?? ""] }
print(String(data: try! JSONSerialization.data(withJSONObject: r), encoding: .utf8)!)
''')
    sh("swiftc", "-O", str(TMP / "stack.swift"), "-o", str(TMP / "stack"))
    sh("swiftc", "-O", str(HERE / "FocusLog.swift"), "-o", str(TMP / "FocusLog"))
    user_app, user_path = front()
    a = app("cmmtesta")
    try:
        time.sleep(0.5)
        log = subprocess.Popen([str(TMP / "FocusLog"), "12"], stdout=subprocess.PIPE, text=True)
        for i in range(3):
            cmm("live-a", "set-value", "--token", token("live-a", a, "Test input"), "--text", "-", stdin=f"run {i}")
            cmm("live-a", "click", "--token", token("live-a", a, "Check value"))
        check("field and button, one press each", presses(a) == [f"Received run {i}" for i in range(3)], str(presses(a)))
        ids = [w[0] for w in stack()]
        cur = [w[0] for w in cursors()]
        check("cursor sits directly above its window", len(cur) == 1 and ids.index(a["window"]) - ids.index(cur[0]) == 1)

        r = subprocess.run([CMM, "click", "--session", "live-a", "--token", "s0:1"], text=True, capture_output=True)
        check("stale control is refused with an error", r.returncode == 1 and "stale" in r.stderr and len(presses(a)) == 3)

        token("live-b", a, "Check value"); time.sleep(0.3)
        orders = set()
        for _ in range(15):
            orders.add(tuple(w[0] for w in cursors())); time.sleep(0.05)
        check("two agents on one window do not fight", len(orders) == 1 and len(next(iter(orders))) == 2, f"{len(orders)} order(s)")
        cmm("live-b", "finish")

        os.kill(a["pid"], signal.SIGUSR1); time.sleep(1.5)
        hidden = not cursors()
        time.sleep(16)  # Longer than the old build kept a cursor without a window.
        os.kill(a["pid"], signal.SIGUSR2); time.sleep(1.5)
        check("cursor hides with a minimized window and returns with it", hidden and len(cursors()) == 1, f"hidden={hidden} back={len(cursors())}")
        log.wait()
        seen = [l for l in log.stdout.read().splitlines() if "cmmtest" in l and "activated" in l]
        check("background work never activated the test app", not seen, "; ".join(seen))

        # Switch into the controlled app while the agent keeps clicking, with no key or mouse press.
        wait_idle()
        began = time.time()
        user_app, user_path = front()
        bad = []
        for delay in (0, 0.1, 0.3, 0.8, 1.2):
            if idle() < time.time() - began:
                break  # You are back. Stop switching apps under you.
            t = token("live-a", a, "Check value")
            n = len(presses(a))
            p = subprocess.Popen([CMM, "click", "--session", "live-a", "--token", t], stdout=subprocess.DEVNULL)
            time.sleep(delay); sh("open", a["path"]); time.sleep(1)
            got = stack(); top = next(w for w in got if w[2] != "cmm-cursor")
            p.wait()
            if front()[0] != a["name"] or top[0] != a["window"] or len(presses(a)) != n + 1:
                bad.append(f"{delay}s: front={front()[0]} top={top[2]} presses=+{len(presses(a)) - n}")
            t = token("live-a", a, "Check value")
            p = subprocess.Popen([CMM, "click", "--session", "live-a", "--token", t], stdout=subprocess.DEVNULL)
            time.sleep(delay); sh("open", user_path); time.sleep(1); p.wait()
            top = next(w for w in stack() if w[2] != "cmm-cursor")
            if front()[0] != user_app or top[0] == a["window"]:
                bad.append(f"back {delay}s: front={front()[0]} top={top[2]}")
        disturbed = "" if idle() > time.time() - began else "INVALID, you used the Mac during this check. "
        check("switching to and from the controlled app sticks during clicks", not bad and not disturbed, disturbed + "; ".join(bad))

        # The app must still come up after the agent has left, and take the keyboard.
        wait_idle(5)
        cmm("live-c", "click", "--token", token("live-c", a, "Check value"))
        cmm("live-c", "finish"); time.sleep(1)
        sh("open", a["path"]); time.sleep(1)
        top = next(w for w in stack() if w[2] != "cmm-cursor")
        os.kill(a["pid"], signal.SIGWINCH); time.sleep(0.2)
        keyed = a["out"].with_suffix(".key").read_text()
        check("switching after the agent finished raises the window with the keyboard", top[0] == a["window"] and keyed == "true", f"top={top[2]} key={keyed}")
        sh("open", user_path); time.sleep(1)

        sh("open", a["path"]); time.sleep(1)
        blinks = sh(str(TMP / "stack"), str(a["window"]), str(a["pid"]))
        sh("open", user_path); time.sleep(1)
        check("raising the window does not hide the cursor", blinks.startswith("0/"), blinks + " samples without it")

        cmm("live-a", "finish"); time.sleep(0.5)
        check("finish removes the cursor", not cursors())
    finally:
        for s in ("live-a", "live-b", "live-c"):
            subprocess.run([CMM, "finish", "--session", s], capture_output=True, text=True)
        os.kill(a["pid"], signal.SIGTERM)
        sh("rm", "-rf", str(TMP))
    print(f"{sum(results)}/{len(results)} passed")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())
