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
        return [json.loads(i) for n, a, i in log if n == "cua-driver" and a[0] == "call" and a[1] == tool]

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

    def test_missing_permission_points_to_the_command_that_asks(self):
        driver = self.home / ".local/bin/cua-driver"
        driver.write_text(FAKE.replace(
            'stdin = sys.stdin.read()',
            'if sys.argv[1] == "call":\n    sys.exit("permissions_pending: permission is still pending")\n'
            'if sys.argv[1:] == ["permissions", "grant"]:\n    import time; time.sleep(float(os.environ["USER_TAKES"])); sys.exit()\n'
            'stdin = sys.stdin.read()'))
        r = self.cmm("windows")
        self.assertEqual(r.returncode, 1)
        self.assertIn("cmm permissions", r.stderr)
        os.environ["USER_TAKES"] = "0"
        self.addCleanup(os.environ.pop, "USER_TAKES")
        self.assertEqual(self.cmm("permissions").returncode, 0)
        os.environ["USER_TAKES"] = "20"
        r = self.cmm("permissions", "--wait", "1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("run this again", r.stderr)

    def test_unknown_control_leaves_the_cursor_where_it_is(self):
        self.inspect()
        self.cmm("click", "--token", "s0:7")
        self.assertNotIn("--nx", self.cursor()[-1])

    def test_keys_point_at_the_matching_button_of_a_keypad(self):
        def window(labels):
            return {**WINDOW, "elements": WINDOW["elements"][:1] + [
                {"role": "AXButton", "label": l, "frame": {"x": 100 + 10 * i, "y": 140, "w": 10, "h": 10}}
                for i, l in enumerate(labels)]}
        self.replies({"get_window_state": [window([*"0123456789", "Clear"])]})
        for key, nx in (("3", "0.175000"), ("escape", "0.525000")):
            self.assertEqual(self.cmm("key", "--pid", "5", "--window", "9", key).returncode, 0)
            shown = self.cursor()[-1]
            self.assertEqual(shown[shown.index("--nx") + 1], nx)
            self.assertIn("--click", shown)
        self.assertEqual(len(self.calls("get_window_state")), 1)
        self.assertEqual([c["key"] for c in self.calls("press_key")], ["3", "escape"])
        # A Delete button without a number pad has nothing to do with the delete key.
        self.replies({"get_window_state": [window(["Delete"])]})
        self.cmm("key", "--session", "mail", "--pid", "5", "--window", "9", "delete")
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


if __name__ == "__main__":
    unittest.main()
