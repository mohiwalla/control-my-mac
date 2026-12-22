---
name: mac-control
description: See and operate apps on the user's real, signed-in Mac with the `cmm` command, including pages in Chrome tabs. Use when a task needs a Mac app's window, a click or typing on the Mac, a Mac screenshot, or the user's logged-in Chrome.
---

# mac-control

`cmm` works in the background with its own visible cursor. The user keeps their mouse, keyboard and front window. Run `cmm <command> --help` for options.

Use a normal shell (`ssh mac`) for files, builds and commands. For public pages that need no login, use your own browser or web tools.

## Loop

Choose one short session name per task and use it on every call: `export CMM_SESSION=<task>`.

1. `cmm windows --app Slack` gives `pid` and `window`. If the app is closed, `cmm launch <App>`.
2. `cmm inspect --pid P --window W` lists controls and shows the cursor. Add `--query text` for large windows, `--screenshot out.png` to look.
3. Act on a row: `cmm click --token s1:4`, `cmm set-value --token T --text "..."`, `cmm type --text -` (stdin, for anything private), `cmm key cmd+s`, `cmm scroll down`. Use `--x --y` in screenshot pixels only when the control has no row.
4. Inspect again to confirm the effect. Tokens expire on every new inspect.
5. `cmm finish` always, including after a failure. It removes the cursor.

## Chrome

`cmm web` acts on page elements in any tab, without selecting it.

1. `cmm web attach --pid P --window W` lists tabs. If it says to ask the user, ask, then repeat with `--foreground`: Chrome comes forward once for approval, which then lasts up to 8 hours.
2. `cmm web read --tab N`, then `cmm web click|type|select|scroll --tab N --ref p1:3`, `cmm web goto --tab N URL`, `cmm web screenshot --tab N out.png`.
3. Read again to confirm. Never navigate a tab the user has open for something else: `cmm web new URL` opens your own and prints its number. It shows for under a second before the user's tab returns, so open one and reuse it. Nothing closes it for you, so tell the user it is there.

## Rules

- Never click again because a result was unclear. Inspect first: the first click may have worked.
- `cmm focus`, `--mode foreground`, `web attach --foreground` and `open -a` interrupt the user. Use them only when background input failed and the task allows it.
- Do not start a second Chrome on the Mac. It jumps in front of the user.
- This is the user's real account. Get their approval before sending, buying, deleting or publishing.
- "stale" means inspect again. A window that is not on screen may be minimized or on another Space.
