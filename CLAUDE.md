# Repo notes for Claude / agents

Native macOS SwiftUI app that tracks AI coding-tool token usage across
three sources — **KIX** (HTTP API), **Claude Code** (local session
logs), and **Codex** (local rollout logs). It's a from-scratch native
reimplementation of `ModelsUsage.spoon` (the Hammerspoon Spoon in
`../HS_SpoonsContrib/ModelsUsage.spoon`), modelled architecturally on
the sibling app `../MacSpoonsTweaks` (Kit + SwiftUI split,
protocol-abstracted I/O, Swift Testing, ad-hoc-signed `.app`).

## Quick start

```sh
# CommandLineTools doesn't ship Swift Testing — point at Xcode's toolchain:
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
swift build
swift test

# Run in Xcode (also where SwiftUI previews work):
open Package.swift

# Build a real .app bundle (ad-hoc signed, no Apple account needed):
./tools/build-app.sh
open build/ModelsUsage.app
```

## Layout

Two SPM targets:

- `Sources/ModelsUsageKit/` — pure data + I/O, no SwiftUI. Models, the
  three `UsageSource`s, the `HTTPClient` / `SessionLogStore`
  abstractions, the summary builder, settings + caches. **Everything
  testable lives here.**
- `Sources/ModelsUsage/` — SwiftUI `@main` app. `ModelsUsageApp.swift`
  builds the one `UsageModel`. `Views/` holds the dashboard window
  (Summary / KIX / Claude / Codex tabs), the live cards, and the
  menu-bar content.

Plus `tools/` (release build script + Info.plist template) and
`Tests/ModelsUsageKitTests/` (sibling tests + `Fixtures/`).

## Data sources (where usage comes from)

- **KIX** — HTTP GET `<baseURL><usagePath>` with a Bearer token;
  decodes `{ series[], by_model[], rlimits[], ... }`. `rlimits` (per-user
  resource limits, see `ResourceLimit.swift`) is optional — older servers
  omit it. See `KixSource.swift`.
- **Claude** — `~/.claude/projects/*/*.jsonl`, assistant `usage`
  events. 5h rolling-window card is cost-weighted. See `ClaudeSource.swift`.
- **Codex** — `~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl`. Model
  comes from the `session_meta` line; usage from `token_count` events
  (sum `last_token_usage` deltas). See `CodexSource.swift`.

## Where to add things

- **New source.** Implement `UsageSource` in Kit, add a `SourceKind`
  case, wire it into `UsageModel`. Keep all I/O behind `HTTPClient` /
  `SessionLogStore` so it stays testable.
- **New live card.** Pure computation in the source
  (`claudeSessionWindow()` / `codexUsageWindow()`), a struct in the
  snapshot, a SwiftUI view under `Views/Cards/`.

## Conventions

- **Every Kit file has a sibling test file** in
  `Tests/ModelsUsageKitTests/`. Swift Testing (`import Testing`,
  `@Test`, `#expect`) — not XCTest.
- **All I/O goes through a protocol** (`HTTPClient`, `SessionLogStore`)
  with a production impl + an in-memory mock, so parsers test offline.
- **The KIX bearer token lives in the Keychain**, not in
  `settings.json`. Other settings persist to
  `~/Library/Application Support/ModelsUsage/settings.json`.
- **No auto-commit.** Commits happen only when the user asks.
- **Distribution.** No paid Apple Developer membership;
  `tools/build-app.sh` defaults to ad-hoc signing.

## Sibling repos

- `../HS_SpoonsContrib/ModelsUsage.spoon/init.lua` — the original Spoon
  this app reimplements. Good reference for parsing/aggregation logic.
- `../MacSpoonsTweaks` — the architectural template (Kit/app split,
  process/IO abstraction pattern, build script).
