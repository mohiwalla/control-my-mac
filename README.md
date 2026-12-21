# Control My Mac

Control My Mac aims to let an agent operate apps in your signed-in Mac session through one command-line interface. You should be able to watch the agent work without giving up your mouse for routine tasks.

**Project status** — Design and test planning. There is no installable app yet.

## How it should work

1. Install one native Swift app on the Mac and grant it the macOS permissions it needs.
2. Run the CLI on that Mac, either locally or through an SSH connection you already trust.
3. Choose a window. The agent can inspect its controls, point to a target, click and enter text. Its cursor stays with that window.
4. Verify what changed. If the result of a click is uncertain, the CLI should say so before the agent tries again.

The app should work in the background when possible and bring a window forward when needed. Taking over the system pointer or keyboard is a separate, explicit choice.

The planned implementation uses Apple frameworks and system tools, with no third-party runtime dependencies. It requires no cloud service, agent-specific integration or new network listener.

Read the [design and test plan](docs/design.md) for the first milestone and known limits.

## License

[MIT](LICENSE)
