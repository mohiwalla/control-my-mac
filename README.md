# Control My Mac

Let an agent operate apps in your signed-in Mac session from one command line. You watch its cursor work while you keep your own mouse, keyboard and front window.

[Cua Driver](https://github.com/trycua/cua) sends the input and holds the macOS permissions. This project adds the `cmm` command, the cursor and the settings that keep agents out of your way.

## Install

Tell your agent, on the Mac you want it to use:

```text
Install this: https://raw.githubusercontent.com/mohiwalla/control-my-mac/main/llms.txt
```

It does the rest, including the skill that teaches agents to use it. You turn on **CuaDriver** in System Settings when macOS asks, for Accessibility and Screen Recording. Then ask any agent for something like "open Notes and read my latest note".

<details>
<summary>Install it yourself</summary>

```bash
git clone https://github.com/mohiwalla/control-my-mac ~/.local/share/control-my-mac
~/.local/share/control-my-mac/install.sh
~/.local/bin/cmm permissions
```

To update, run `git -C ~/.local/share/control-my-mac pull` and then the installer again. `uninstall.sh` removes everything except Cua Driver.

</details>

Any program running as you can send commands to Cua Driver once it has these permissions. Install it only on a Mac where you trust what runs. Cua Driver also sends anonymous usage data unless you run `cua-driver telemetry disable`.

For pages in the Chrome you are signed in to, add [Control My Browser](https://github.com/mohiwalla/control-my-browser).

## Use

```bash
cmm windows --app Calculator
cmm inspect --pid 501 --window 1234
cmm click --token s1:4
cmm finish
```

[The agent skill](skill/SKILL.md) describes the full workflow.

## From another computer

If another computer can already reach the Mac over SSH, agents there can use it too. Copy `bin/cmm-remote` to that computer as `cmm`, copy the `skill` folder to its agent's skills, and set `CMM_HOST` to the Mac's SSH name (the default is `mac`).

## Your own cursor

Put an image at `~/.config/control-my-mac/cursor.png`. It should point up and left, and fit in 24 by 24 points.

## Test

```bash
python3 -m unittest discover -s tests   # anywhere
python3 tests/mac/live.py               # on the Mac, with real windows
```

Tested on macOS 27.4 with Cua Driver 0.82.1 and one display. Read [how it works and what it cannot do](docs/design.md).

## License

[MIT](LICENSE)
