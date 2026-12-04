# Models Usage

A native macOS app that tracks AI coding-tool token usage across three
sources:

- **KIX** — usage pulled from a KIX Models Manager HTTP API.
- **Claude Code** — parsed from local session logs in `~/.claude/projects`.
- **Codex** — parsed from local rollout logs in `~/.codex/sessions`.

It shows a dashboard window (Summary plus a tab per source, with
day/month/year tables and totals) and a menu-bar item for a quick
glance. Live cards show your current usage windows: Claude's rolling
5-hour block, Codex's current window, and KIX's "today so far". When
the KIX server reports resource limits for your account, the KIX card
also shows a gauge per limit period (cost and/or requests used, and when
the window resets), and the menu bar shows the limit closest to its cap.

![Summary tab — live KIX, Claude Code, and Codex usage-window cards above a per-source, per-model table with Today / This Week / This Month / This Year totals](app-example-summary.png)

![Claude Code tab — the live 5-hour window, token stat cards (requests, input, output, cached, reasoning), a Top Models table, and a per-day series](app-example-claude.png)

## Install

### Homebrew

```sh
brew install --cask catokolas/tap/modelsusage
```

If Homebrew refuses with *"unavailable"* or *"untrusted tap"* (when
`HOMEBREW_REQUIRE_TAP_TRUST` is set), trust the tap once, then install:

```sh
brew trust catokolas/tap
brew install --cask catokolas/tap/modelsusage
```

Trust is per-machine (stored in `~/.homebrew/trust.json`), so each new
Mac needs it once. It covers every cask in the tap.

Upgrades come through Homebrew the usual way:
`brew upgrade --cask modelsusage`.

The build is ad-hoc signed (no paid Apple Developer account), so the
first launch needs a one-time Gatekeeper allow — see
[First launch](#first-launch).

### Download the latest release

Grab `ModelsUsage-x.y.z.zip` from
[Releases](https://github.com/catokolas/ModelsUsage/releases), unzip it,
and drag `ModelsUsage.app` into `/Applications`. Then follow
[First launch](#first-launch).

### Build from source

See [Build & run](#build--run) below (needs Xcode).

## First launch

The build is ad-hoc signed, so macOS Gatekeeper flags it the first time.

- **macOS Sonoma (14) and earlier:** right-click (or two-finger click)
  the app → **Open**, then click **Open** in the dialog. macOS
  remembers the choice.
- **macOS Sequoia (15) / Tahoe (26+):** double-click, click **Done**,
  then **System Settings → Privacy & Security → "Open Anyway"**.

Faster alternative that works on every version:

```sh
xattr -dr com.apple.quarantine /Applications/ModelsUsage.app
open /Applications/ModelsUsage.app
```

`brew install --cask` strips the quarantine flag for you, so the red
"app is damaged" dialog generally doesn't appear via Homebrew.

## Build & run

Requires Xcode (for the Swift toolchain and SwiftUI).

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build
swift test

# Or open in Xcode:
open Package.swift

# Produce a shareable .app (ad-hoc signed):
./tools/build-app.sh
open build/ModelsUsage.app
```

The first time you open an ad-hoc-signed build, right-click the app and
choose **Open** to get past Gatekeeper.

## Configuration

Open **Settings** in the app to set the KIX base URL / endpoint /
Bearer token / key filter, the Claude and Codex quota estimates, and
the number format. The bearer token is stored in the macOS Keychain;
everything else lives in
`~/Library/Application Support/ModelsUsage/settings.json`.

Claude Code writes no limit data locally, so the Claude card's 5-hour
gauge is measured against a quota you set. To line it up with your real
limit, run `/usage` in Claude Code and enter its "Current session"
percentage under **Calibrate from /usage** in the Claude settings. The
quota is ignored for usage-based Enterprise seats, which have no session
limit; seat-based plans (Pro, Max, Team, and Enterprise Standard,
Premium and Education seats) use it.

Use the menu-bar **Active sources** submenu to toggle KIX / Claude
Code / Codex — the selection controls which tabs and summary rows show.

## Releasing

Cutting a release and maintaining the Homebrew cask is documented in
[Distribution.md](Distribution.md).

## License

MIT © Cato Kolås
