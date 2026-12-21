# Working on Control My Mac

Read [the project overview](README.md) and [the design and test plan](docs/design.md) before changing the architecture. The project targets the user's existing signed-in Mac session.

- Keep desktop permissions in one native app. Running GUI operations in a shell or SSH helper can cause macOS to request a second set of grants.
- Prefer background control. A focus change and a takeover of the user's pointer or keyboard are distinct operations.
- Keep the cursor scoped to the target window. A globally floating cursor can appear over unrelated work.
- Verify effects in the target app. Never turn an uncertain result into an automatic second click.
- Use Apple frameworks and system tools. Keep the public build independent of personal installations, profiles, private assets and machine names.
- Keep private research, transcripts and screenshots out of Git, distribution archives and public issue reports. Use original or appropriately licensed artwork.
