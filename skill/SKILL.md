---
name: control-my-mac
description: See and operate apps on the user's real, signed-in Mac with the `cmm` command. Use when a task needs a Mac app's window, a click or typing on the Mac, or a Mac screenshot. For web pages in the user's signed-in Chrome, use control-my-browser.
---

# control-my-mac

`cmm` works in the background with its own visible cursor. The user keeps their mouse, keyboard and front window. Run `cmm <command> --help` for options.

Use a normal shell for files, builds and commands. For public pages that need no login, use your own browser or web tools.

If `cmm` is not found, try `~/.local/bin/cmm`. If it is not there either, follow https://raw.githubusercontent.com/mohiwalla/control-my-mac/main/llms.txt. If it reports a missing permission, run `cmm permissions` and tell the user which switch to turn on.

## Loop

Choose one short session name per task and use it on every call: `export CMM_SESSION=<task>`.

1. `cmm windows --app Slack` gives `pid` and `window`. If the app is closed, `cmm launch <App>`.
2. `cmm inspect --pid P --window W` lists controls and shows the cursor. Add `--query text` for large windows, `--screenshot out.png` to look.
3. Act on a row: `cmm click --token s1:4`, `cmm set-value --token T --text "..."`, `cmm type --text -` (stdin, for anything private), `cmm key cmd+s`, `cmm scroll down`. Use `--x --y` in screenshot pixels only when the control has no row.
4. Inspect again to confirm the effect. Tokens expire on every new inspect.
5. `cmm finish` always, including after a failure. It removes the cursor.

## Rules

- Never click again because a result was unclear. Inspect first: the first click may have worked.
- `cmm focus`, `--mode foreground` and `open -a` interrupt the user. Use them only when background input failed and the task allows it.
- This is the user's real account. Get their approval before sending, buying, deleting or publishing.
- "stale" means inspect again. A window that is not on screen may be minimized or on another Space.
