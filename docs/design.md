# Design and test plan

## First milestone

On an unlocked Mac, use one CLI from a second authorized device to locate a disposable window, set a field, press a button exactly once and read back the result. Keep an independent cursor visible between the actions. The target app must record the value and press count so the test can detect both missed and duplicated clicks.

This is a proposed design. The observations below come from earlier experiments with other tools.

## One application owns desktop access

A signed Swift app runs in the logged-in user session. It owns Accessibility access, window capture and event delivery. macOS treats Accessibility and Screen Recording as separate grants even for a single application. Verify that the app retains access after restart and upgrade with a stable signing identity.

A small CLI sends requests to the app over a local, user-restricted IPC channel. Verify the peer's identity and restrict access to the intended user. An authorized SSH client can run that same CLI. Keep screen capture and input inside the app so the SSH service and CLI do not need their own GUI grants. Test this on a system with no preexisting grants to the shell or SSH service.

The app should show when an agent is active and let the user stop it. Avoid capturing unrelated windows, persisting screen contents or logging typed values. Do not put secrets in process arguments. Respect login screens, system authentication and protected content.

## Targeting and input

- Use Accessibility to inspect and operate controls. A window title or a button label alone is insufficient to establish identity. Recheck process identity, window ID, current geometry and the selected element before input. Reject ambiguous or stale targets.
- Use ScreenCaptureKit for a window image when needed. Distinguish logical window points from screenshot pixels and screen coordinates. Core Graphics can deliver events, but the receiving application decides how to handle them.
- Prefer background actions. If an action needs focus, bring the intended window forward within the user's authorization. Restore prior focus only when the user has not moved on. Do not silently move the system pointer, use the clipboard or redirect keystrokes.
- Keep one non-activating, click-through AppKit cursor panel per agent session. Order it directly above the target and below covering windows. Track movement, resizing and visibility. Hide it when the target disappears. Keep the cursor alive between steps and remove it on completion, cancellation or timeout.
- Pointing at a known location requires valid window geometry. It should still work when a full Accessibility traversal fails. The cursor animation never proves an action succeeded.

## Delivery and verification

Three earlier test clicks reached their target even though the caller received an error. In a separate WebKit test, a window received mouse events at the intended position while the page recorded no click. Both are reasons to inspect the application's resulting state.

| Outcome | Evidence | What the caller should do |
| --- | --- | --- |
| No input sent | The app refused the request before dispatch | Resolve the cause and inspect again |
| Effect verified | An explicit postcondition was observed | Continue |
| Effect unknown | Input may have reached the target, or the connection broke during delivery | Inspect current state before any retry |

Give each request a unique ID and each agent a session ID. Serialize conflicting input on the Mac across all clients. A reconnect must never replay a mutation automatically. Return structured delivery and retry information, including when an operation fails. Distinguish an unreachable Mac, a locked session, an unavailable app, missing access, a stale target and an unknown effect.

## Regression checks

| Scenario | Evidence to collect |
| --- | --- |
| Native field and button | Field readback, one application-side press, foreground app and physical pointer before and after |
| Partial and full overlap | Cursor visible only on exposed parts of the target, including after moving either window |
| Title change, duplicate label, modal or replaced window | Correct target or explicit refusal, with zero misdirected input |
| Browser form and canvas | Page-side event log and resulting state, tested both behind another window and with focus |
| Multiple displays and scale factors | Intended point matches the application's reported location |
| Two agents, cancellation and reconnect | Distinct cursors, no interleaved conflicting actions, no duplicate press, no orphaned panel |
| Sleep, relaunch, upgrade and revoked access | Clear diagnostic, safe recovery and no replay of pending actions |

A background canvas click, remote desktop interaction or protected control may require different handling. A successful native button test establishes only that path. Keep the first release's support claims limited to demonstrated behavior.
