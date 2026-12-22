# Control My Mac

Let an agent operate apps in your signed-in Mac session from one command line. You watch its cursor work while you keep your own mouse, keyboard and front window.

[Cua Driver](https://github.com/trycua/cua) sends the input and holds the macOS permissions. This project adds the `cmm` command, the cursor and the settings that keep agents out of your way.

## Install

On the Mac, install Cua Driver and the Xcode command line tools, then:

```bash
./install.sh
```

Allow **CuaDriver** under Privacy & Security for both Accessibility and Screen Recording. Nothing else needs a grant, including SSH.

To let agents use pages in your running Chrome, install with `./install.sh --signed-in-chrome`. Any program running as you can then ask Cua Driver for access to your logged-in pages, and Chrome asks you to approve the first connection. On macOS 27 this also needs Full Disk Access for CuaDriver, because Chrome's connection file is in a protected folder. If attaching fails to turn on remote debugging, tick the box at `chrome://inspect/#remote-debugging`.

To use the Mac from another machine that can already SSH to it, install `bin/cmm-remote` there as `cmm`. Set `CMM_HOST` if the SSH host is not called `mac`.

## Use

```bash
cmm windows --app Calculator
cmm inspect --pid 501 --window 1234
cmm click --token s1:4
cmm finish
```

`cmm web` does the same for Chrome pages, including tabs you are not looking at. [The agent skill](skill/SKILL.md) describes the full workflow.

## Test

```bash
python3 -m unittest discover -s tests   # anywhere
python3 tests/mac/live.py               # on the Mac, with real windows
```

Read [how it works and what it cannot do](docs/design.md).

## License

[MIT](LICENSE)
