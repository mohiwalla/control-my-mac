"""Checks for bin/cmm that need no Mac: the driver and cursor are replaced by small fakes."""
import json
import os
import pathlib
import subprocess
import tempfile
import time
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
WINDOW = {
    "snapshot_id": "s1", "window_title": "Demo", "tree_markdown": "- [1] AXButton \"Go\"",
    "elements": [
        {"role": "AXWindow", "element_token": "s1:0", "frame": {"x": 100, "y": 100, "w": 200, "h": 100}},
        {"role": "AXButton", "label": "Go", "element_token": "s1:1", "frame": {"x": 140, "y": 140, "w": 20, "h": 20}},
    ],
}
FAKE = '''#!/usr/bin/env python3
import json, os, pathlib, sys
home = pathlib.Path(os.environ["HOME"])
name = pathlib.Path(sys.argv[0]).name
if sys.argv[1:] == ["status"]:
    print("cua-driver daemon is running"); sys.exit()
stdin = sys.stdin.read()
with open(home / "log", "a") as f:
    f.write(json.dumps([name, sys.argv[1:], stdin]) + "\\n")
if name == "cua-driver":
    replies = json.loads((home / "replies").read_text())
    queue = replies.get(sys.argv[2], [{"status": "ok"}])
    out = queue.pop(0) if len(queue) > 1 else queue[0]
    (home / "replies").write_text(json.dumps(replies))
    print(json.dumps(out))
'''


def refusal(code):
    return {"status": "refused", "refusal": {"code": code, "message": code}}


class Cmm(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = pathlib.Path(self.tmp.name)
        bindir = self.home / ".local/bin"
        bindir.mkdir(parents=True)
        for name in ("cua-driver", "cmm-cursor"):
            (bindir / name).write_text(FAKE)
            (bindir / name).chmod(0o755)
        self.replies({})

    def replies(self, value):
        (self.home / "replies").write_text(json.dumps({"get_window_state": [WINDOW], **value}))

    def cmm(self, *args, stdin=""):
        env = {**os.environ, "HOME": str(self.home)}
        env.pop("CMM_SESSION", None)
        return subprocess.run([str(ROOT / "bin/cmm"), *args], env=env, input=stdin, text=True, capture_output=True)

    def calls(self, tool):
        log = [json.loads(l) for l in (self.home / "log").read_text().splitlines()]
        return [json.loads(i) for n, a, i in log if n == "cua-driver" and a[1] == tool]

    def cursor(self):
        log = [json.loads(l) for l in (self.home / "log").read_text().splitlines()]
        return [a for n, a, _ in log if n == "cmm-cursor" and a[0] not in ("watch", "hold")]

    def inspect(self):
        r = self.cmm("inspect", "--pid", "5", "--window", "9")
        self.assertEqual(r.returncode, 0, r.stderr)
        return r

    def test_click_points_at_the_control_and_acts_once(self):
        self.assertIn("s1", self.inspect().stdout)
        self.assertEqual(self.cmm("click", "--token", "s1:1").returncode, 0)
        shown = self.cursor()[-1]
        self.assertEqual(shown[shown.index("--nx") + 1], "0.250000")
        self.assertEqual(shown[shown.index("--ny") + 1], "0.500000")
        self.assertEqual(len(self.calls("click")), 1)

    def test_click_keeps_the_users_later_switch_working(self):
        self.inspect()
        self.cmm("click", "--token", "s1:1")
        want = json.dumps(["watch", "--pid", "5"])
        for _ in range(100):  # The watcher runs on its own, so its log line can come late.
            if want in (self.home / "log").read_text():
                return
            time.sleep(0.05)
        self.fail("no watcher was started")

    def test_unknown_control_leaves_the_cursor_where_it_is(self):
        self.inspect()
        self.cmm("click", "--token", "s0:7")
        self.assertNotIn("--nx", self.cursor()[-1])

    def test_refusal_is_an_error_and_is_not_retried(self):
        self.replies({"click": [refusal("stale_element_token")]})
        r = self.cmm("click", "--token", "s1:1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("stale_element_token", r.stderr)
        self.assertEqual(len(self.calls("click")), 1)

    def test_ended_session_is_restarted_once(self):
        self.replies({"click": [refusal("session_ended"), {"status": "ok"}]})
        self.assertEqual(self.cmm("click", "--token", "s1:1").returncode, 0)
        self.assertEqual(len(self.calls("start_session")), 1)
        self.assertEqual(len(self.calls("click")), 2)

    def test_typed_text_stays_out_of_process_arguments(self):
        self.inspect()
        self.cmm("type", "--text", "-", stdin="hunter2")
        self.assertEqual(self.calls("type_text")[0]["text"], "hunter2")
        for line in (self.home / "log").read_text().splitlines():
            self.assertNotIn("hunter2", json.dumps(json.loads(line)[1]))

    def test_session_name_cannot_leave_the_cache(self):
        self.assertEqual(self.cmm("finish", "--session", "../../x").returncode, 2)

    def test_chrome_is_not_brought_forward_without_the_flag(self):
        self.replies({
            "get_browser_state": [refusal("browser_consent_required")],
            "browser_prepare": [refusal("background_unavailable")],
        })
        r = self.cmm("web", "attach", "--pid", "5", "--window", "9")
        self.assertEqual(r.returncode, 1)
        self.assertIn("Ask the user first", r.stderr)
        self.assertEqual(self.calls("browser_prepare")[0]["delivery_mode"], "background")

    def test_new_tab_is_found_and_the_users_tab_is_shown_again(self):
        def state(*tabs):
            return {"mutation_allowed": True, "target_id": "b", "tabs": [
                {"tab_id": u, "url": u, "title": t, "active": on} for u, t, on in tabs]}
        mine, new = ("https://a.test/", "Mine", True), ("chrome://newtab/", "New Tab", True)
        self.replies({
            "get_browser_state": [state(mine), state(mine), state(new, (*mine[:2], False))],
            "get_window_state": [{"elements": [
                {"role": "AXRadioButton", "subrole": "AXTabButton", "label": "New Tab", "element_token": "s2:1"},
                {"role": "AXRadioButton", "subrole": "AXTabButton", "label": "Mine - Pinned", "element_token": "s2:2"},
                {"role": "AXButton", "label": "New Tab", "element_token": "s2:3"},
            ]}],
        })
        self.assertEqual(self.cmm("web", "attach", "--pid", "5", "--window", "9").returncode, 0)
        r = self.cmm("web", "new", "https://b.test/")
        self.assertEqual((r.returncode, r.stdout.strip()), (0, "tab 0"), r.stderr)
        self.assertEqual([c["element_token"] for c in self.calls("click")], ["s2:3", "s2:2"])
        self.assertEqual(self.calls("browser_navigate")[0]["tab_id"], "chrome://newtab/")

    def test_inexact_browser_window_is_not_used(self):
        self.replies({"get_browser_state": [{"status": "ok", "mutation_allowed": False, "tabs": [], "target_id": "t"}]})
        self.assertEqual(self.cmm("web", "attach", "--pid", "5", "--window", "9").returncode, 1)


if __name__ == "__main__":
    unittest.main()
