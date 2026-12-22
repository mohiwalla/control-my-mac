# Control My Mac

Let an agent operate apps in your signed-in Mac session from one command line. You watch its cursor work while you keep your own mouse, keyboard and front window.

[Cua Driver](https://github.com/trycua/cua) sends the input and holds the macOS permissions. This project adds the `cmm` command, the cursor and the settings that keep agents out of your way.

## Install

On the Mac, install Cua Driver and the Xcode command line tools, then:

```bash
./install.sh
```

Allow **CuaDriver** under Privacy & Security for both Accessibility and Screen Recording. Nothing else needs a grant, including SSH.

Any program running as you can send commands to Cua Driver once it has these permissions. Install it only on a Mac where you trust what runs.

For pages in the Chrome you are signed in to, add [Control My Browser](https://github.com/mohiwalla/control-my-browser).

To use the Mac from another machine that can already SSH to it, install `bin/cmm-remote` there as `cmm`. Set `CMM_HOST` if the SSH host is not called `mac`.

## Use

```bash
cmm windows --app Calculator
cmm inspect --pid 501 --window 1234
cmm click --token s1:4
cmm finish
```

[The agent skill](skill/SKILL.md) describes the full workflow.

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
