# Working on Control My Mac

Read [the project overview](README.md) and [the design and test plan](docs/design.md) before changing the architecture. The project targets the user's existing signed-in Mac session.

- Keep desktop permissions in one native app. Running GUI operations in a shell or SSH helper can cause macOS to request a second set of grants.
- Prefer background control. A focus change and a takeover of the user's pointer or keyboard are distinct operations.
- Keep the cursor scoped to the target window. A globally floating cursor can appear over unrelated work.
- Verify effects in the target app. Never turn an uncertain result into an automatic second click.
- Cua Driver is the engine. Keep our own code to Apple frameworks, system tools and the Python standard library. Keep the public build independent of personal installations, profiles, private assets and machine names.
- Keep private research, transcripts and screenshots out of Git, distribution archives and public issue reports. Use original or appropriately licensed artwork.
- Keep the driver settings in `install.sh` and the fallback in `bin/cmm` the same. Without them the driver undoes the user's own app switches.
- Run `python3 -m unittest discover -s tests` anywhere and `python3 tests/mac/live.py` on the Mac. The live run switches apps, so it waits until the user pauses.
- Keep `cmm-cursor watch` starting before each click, and keep it running after `finish`. Without it, a user who switches to an app the agent clicked in gets its keyboard but not its window. Raising the window directly is not enough: it comes up without the keyboard.
- [Control My Browser](https://github.com/mohiwalla/control-my-browser) loads `bin/cmm` as a module and uses its functions. Run that project's tests after renaming or changing one.
- `llms.txt` is what users paste to their agent. Keep it, `install.sh` and `skill/SKILL.md` free of anyone's own setup: no host names, remote access or personal paths. `.github/workflows/install.yml` runs the installer on a clean Mac.
