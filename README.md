# Deck for Claude

Run several Claude Desktop accounts side by side on a Mac, each with its own login, chats, settings
and Claude Code setup.

> An independent project. Not made, endorsed or supported by Anthropic. "Claude" is a trademark of
> Anthropic. It relies on how Claude Desktop behaves today, so an update to Claude can break it.
> Use your accounts within Anthropic's terms.

<p align="center">
  <img src="docs/demo.gif" alt="The Profiles window: your regular Claude is running, then Work, Studio and Research are opened one after another and each card turns to Running" width="700">
</p>

## What it does

- **One isolated Claude per profile**, all open at once, with a coloured Dock icon. Your regular
  Claude sits first in the list so you can open or bring it forward too; Deck for Claude never
  changes it.
- **Sign-ins come back to the right window.** Google and connector sign-ins return through a
  `claude://` link that macOS would otherwise hand to your main Claude.
- **Claude Code too:** an optional `claude-<profile>` terminal command with its own config folder,
  seeded from your existing setup (never your history or sign-in).
- **Repairs itself:** puts a profile back if an update relaunches it on your main account, and
  restores its colour.
- **Dock-safe launchers**, a menu bar panel, health checks, and a `deck` command-line tool.

Making a profile takes a name and a colour. The switches below it are optional:

<p align="center">
  <img src="docs/new-profile.png" alt="The New profile sheet with a name field, eight colours and four switches" width="420">
</p>

<sub>Screenshots use made-up demo profiles. The first card is a real, running Claude.</sub>

## Requirements

- macOS 14 or later (developed and used on macOS 27; older versions are untested)
- Claude Desktop in `/Applications`
- To build: Xcode 26 or later

## Install

**Download:** get `Deck-for-Claude-0.1.0.dmg` from the
[latest release](https://github.com/uniteddevil/deck-for-claude/releases/latest), open it and drag
the app to Applications. It is signed and notarized by Apple, so it opens without a warning. macOS
lists the developer as Osira Labs, Inc., the team the build is signed under.

**Or build it yourself:**

```sh
./scripts/build.sh
cp -R "build/Deck for Claude.app" /Applications/
```

`./scripts/dmg.sh` makes a disk image. With a "Developer ID Application" certificate and
`NOTARY_PROFILE` set (see `xcrun notarytool store-credentials`) it also notarizes it. Without them
it signs ad hoc and each recipient approves the app once in Privacy & Security.

## First use

1. **New profile**: pick a name and a colour.
2. Turn on **Route sign-in links** before signing in.
3. **Open** the profile and sign in inside that window.

To keep a profile in your Dock, use **Create Dock launcher** in the card's menu and pin that. Don't
pin the running Claude window: the Dock would open it on your main account.

To let the Dock colour be restored after Claude updates, allow Deck for Claude under
System Settings → Privacy & Security → App Management. This is optional.

## How it works

| Need | Mechanism |
|---|---|
| Separate login and chats | Claude runs with its own `--user-data-dir` |
| Separate Claude Code state | `CLAUDE_CONFIG_DIR` per profile |
| Telling profiles apart | An APFS clone of `Claude.app` per profile (near-zero disk), with a Finder custom icon |
| Sign-in links | While a profile is open, Deck for Claude owns `claude://` and forwards each link to the Claude you used last |
| Update relaunches | A 3-second check spots a copy running without its data folder and relaunches it |

Profile data lives in `~/Library/Application Support/ClaudeDeck`. Your main Claude's data is only
read, and only when you ask to import history or copy connectors.

## Known limitations

- The profile's window is still titled "Claude".
- A pinned launcher and the running window show as two Dock icons.
- Link routing goes by the Claude you used last. If that can't be told, your main Claude gets it.
- The custom icon passes `codesign --verify` but not `--strict`.
- **Copying connectors copies their secrets.** "Copy my Desktop connectors" duplicates your
  connector settings into the new profile, and those can include API keys or tokens. The copy stays
  on your Mac in that profile's folder, but you now have the keys in two places. Skip the option and
  set the connectors up again if you would rather not.
- Not yet tried: Intel Macs, macOS before 27, and importing history from a live install.

## Development

```sh
swift test
DECK_HOME=/tmp/deck-play swift run deck add Work --color blue   # throwaway data, not your home
```

## Removing it

Turn off **Route sign-in links**, quit Deck for Claude and the profile windows, and delete the app. Also
delete any launchers in `~/Applications` and `claude-*` commands in `~/.local/bin`. Delete
`~/Library/Application Support/ClaudeDeck` only if you want the profiles and their sign-ins gone.

## Credits

Deck for Claude is a Swift app written from scratch, built on ideas worked out by two MIT-licensed
projects, including the cloned-app, tinted-icon approach and the colour set:

- [claude-multiprofile](https://github.com/jmdarre-v/claude-multiprofile), Copyright (c) 2026 Juan Darré
- [claude-desktop-profiles](https://github.com/odahcam/claude-desktop-profiles), Copyright (c) 2026 odahcam

## License

MIT. See [LICENSE](LICENSE).
