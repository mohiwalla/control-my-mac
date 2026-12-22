# How it works

## Parts

| Part | Job |
| --- | --- |
| `CuaDriver.app` | Holds Accessibility and Screen Recording. Reads windows and sends input. Started at login by a LaunchAgent. |
| `bin/cmm` | The command agents use. Keeps session state, prints short output and turns every refusal into an error. |
| `cursor/` | `cmm-cursor`, a small AppKit process per session that draws the agent's cursor. |
| `bin/cmm-remote` | Runs `cmm` (or `cmb`, when linked under that name) on the Mac over an SSH connection you already trust. |

The first plan was a new Swift driver. Cua Driver already covered input, capture and permissions, so this project builds on it and turns its own cursor off.

## Cursor

- It belongs to one window. Windows that cover the target also cover the cursor.
- It appears on the first `inspect` and stays until `finish`. It hides while the target is minimized or on another Space, then returns. After 2 minutes without a command it removes itself.
- While nothing covers the target it sits one window level higher. Otherwise a click makes macOS raise the target over the cursor for a few frames, which looks like a flicker.
- Positions are fractions of the window, so moving the window does not leave the cursor behind.
- Its motion is modelled on the cursor in OpenAI's Codex: a curved glide on springs, then a short wiggle.
- Keys have no position. In a window with a number pad, such as Calculator, the cursor moves to the button for each key. Elsewhere it stays where it is.
- It is feedback only. Its animation never proves that a click worked.

## Staying out of the way

Two Cua Driver safeguards undo an app that jumps forward during an action. They also undo you when you switch to the app the agent is using. `install.sh` therefore disables the first (`CUA_DRIVER_DISABLE_KEY_FOCUS_GUARD=1`) and shortens the second (`CUA_DRIVER_WINDOW_CHANGE_TIMEOUT_MS=150`). The cost is that an app which raises itself, or opens a menu, after a background click may stay in front.

A third problem has no setting. Before pressing a control in the background, the driver tells the app it is active and never takes that back (0.82.1; the code is unchanged in 0.83.0). When you later switch to the app it gets the keyboard, but its window stays underneath. Every click therefore starts `cmm-cursor watch`, one per app. It waits for you to switch there. If the window is buried, it hands the front to your previous app for 20 ms and returns, which clears the stale state, then exits. It can outlive the agent's session, because the problem does too.

`cmm-cursor hold` keeps the front app in place while another one is expected to jump forward. [Control My Browser](https://github.com/mohiwalla/control-my-browser) uses it when it opens a tab.

## Uncertain results

A click can land even when the caller sees an error. `cmm` never repeats an action by itself. The exception is a session the driver refused as ended, because it sent no input. Agents read the window again before deciding to retry.

## Known limits

- Some canvas, game and remote desktop views ignore background input.
- Nothing works while the Mac is locked.
