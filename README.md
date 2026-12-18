<p align="center">
  <img src="assets/banner.png" alt="notch-limits — Claude Code & Codex usage limits, right at your Mac's notch" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-14%2B-black?logo=apple" alt="macOS 14+">
  <img src="https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white" alt="Swift 5.9">
  <img src="https://img.shields.io/badge/SwiftUI-native-0A84FF" alt="SwiftUI">
  <img src="https://img.shields.io/badge/dependencies-none-success" alt="No dependencies">
  <img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT License">
</p>

# notch-limits

**[Website](https://notch-limits.vercel.app)** · **[Download for macOS](https://github.com/matheusm/notch-limits/releases/latest/download/NotchLimits.dmg)** · [Guides](https://notch-limits.vercel.app/guides) · [Releases](https://github.com/matheusm/notch-limits/releases)

**A tiny native macOS app that shows your Claude Code and OpenAI Codex usage limits around the MacBook notch.** It covers the 5-hour session limit, the weekly limit and per-model limits, for as many accounts as you use.

The notch area becomes a Dynamic Island-style pill with one progress ring per account. Hover over it and it expands to show every rate-limit window, its percentage and when it resets. On Macs without a notch it falls back to a menu bar item.

If you juggle **multiple Claude Code accounts** (for example personal Max and a work Team plan via `CLAUDE_CONFIG_DIR`) and a **ChatGPT/Codex** plan, you can see at a glance which one still has quota left, without running `/usage` in each terminal.

<p align="center">
  <img src="assets/screenshot-collapsed.png" alt="Collapsed: progress rings next to the MacBook notch" width="520"><br>
  <img src="assets/screenshot-expanded.png" alt="Expanded: per-account usage bars, percentages and reset times" width="520">
</p>

## Features

- **Notch HUD:** progress rings attached to the notch that expand on hover, like a Dynamic Island for your AI quotas.
- **Menu bar fallback:** the menu bar icon appears automatically when no screen has a notch (for example clamshell mode with an external monitor) or when notch mode is off. Clicking it opens the same black panel as the expanded notch, in light mode too.
- **Claude Code limits:** session (5h), weekly (all models) and weekly per-model limits (e.g. Opus/Fable), with exact reset times.
- **Codex limits:** primary and secondary rate-limit windows for ChatGPT plans (Plus, Pro, Team…).
- **Multiple accounts:** any number of Claude Code config dirs plus Codex homes, found automatically in `~/.claude*` and `~/.codex*` and managed in a Settings window.
- **Colors only when needed:** neutral gray rings, orange at 70% and red at 90%.
- **Pace projection:** each bar in the notch panel (and the menu bar panel) has a subtle tick where usage would be if spread evenly over the window, and "At this pace: limit today 16:20" appears under any window you are on track to hit before it resets. It is a linear projection from the current snapshot, with no stored history, and only shows once 15% of the window has passed.
- **Best account now:** with two or more accounts of the same provider, the expanded panel tags the one with the most headroom "Best now".
- **Optional notifications:** a heads-up when a limit reaches 90%, and another when a limit you hit resets ("Claude Work is available again"). Off by default; turn them on in Settings.
- **Read-only and local:** it reuses the credentials your CLIs already store. It never refreshes, rewrites or uploads tokens anywhere other than the official usage endpoint.
- **Local-first:** it reads the usage snapshots Claude Code and Codex already write to disk and only calls the API when they are more than 10 minutes old.
- **Small and dependency-free:** pure Swift + SwiftUI.
- **Launch at login** toggle built in.
- **English, Português and Español:** the UI follows your macOS language order and falls back to English.

## Requirements

- macOS 14 Sonoma or later (the notch HUD needs a MacBook with a notch)
- Xcode Command Line Tools (`xcode-select --install`)
- Logged in to [Claude Code](https://docs.anthropic.com/en/docs/claude-code) with a Claude subscription (Pro/Max/Team) and/or [Codex CLI](https://github.com/openai/codex) with ChatGPT sign-in

## Install

**One line** (installs into `~/Applications`, no Gatekeeper prompt):

```bash
curl -fsSL https://raw.githubusercontent.com/matheusm/notch-limits/main/install.sh | bash
```

**Or download the app:** grab [`NotchLimits.dmg`](https://github.com/matheusm/notch-limits/releases/latest/download/NotchLimits.dmg) (or the [`.zip`](https://github.com/matheusm/notch-limits/releases/latest/download/NotchLimits.zip)), open it and drag Notch Limits to Applications. The app is not notarized yet, so on first launch open **System Settings → Privacy & Security → Open Anyway**.

Both downloads are universal builds for Apple Silicon and Intel.

### Build from source

```bash
git clone https://github.com/matheusm/notch-limits.git
cd notch-limits
./build.sh          # build, install to ~/Applications and launch
./build.sh --dist   # universal NotchLimits.dmg + .zip in dist/
swift test          # run the test suite
```

### Contributing

Code must pass the same checks CI runs on every push and pull request:

```bash
brew install swiftlint
swiftlint lint --strict   # strict style rules (.swiftlint.yml); any warning fails
swift build               # compiler warnings are errors
swift test
```

The website in `site/` deploys to [notch-limits.vercel.app](https://notch-limits.vercel.app) automatically on every push to `main` that changes it.

## Configuration

Accounts are found automatically. At launch, and whenever you open Settings, the app looks at the folders directly inside your home folder:

| Account | Found when | Default name |
| --- | --- | --- |
| Default Claude Code account | `~/.claude.json` exists | Claude |
| Other Claude Code config dirs | a `~/.claude<suffix>` folder contains a `.claude.json` file | Claude Work (for `~/.claude-work`) |
| Codex | a `~/.codex` or `~/.codex<suffix>` folder contains an `auth.json` file | Codex, Codex Team (for `~/.codex-team`) |

Discovery only checks that these files exist. It does not read them, your shell configuration or the Keychain. If nothing is found, the app shows the default Claude Code (`~/.claude`) and Codex (`~/.codex`) accounts with a hint to log in.

### Settings

Open **Settings** at the bottom of the expanded notch or the menu bar panel. The notch collapses to make room for the window and expands again after you move the pointer away and back.

The notch opens and closes around the same top-center point. With macOS Reduce Motion on, both states switch immediately.

On macOS 26, the notch and floating panel use a Liquid Glass background. It is nearly black when collapsed and lightens as the panel opens. **Settings → Notch → Appearance** switches the notch, floating panel, and Settings window between **Liquid Glass** and **Classic black** immediately and saves your choice. These surfaces use Classic black on earlier macOS versions or while Reduce Transparency is enabled.

Both appearances use the same text sizes for navigation, options, and quota details. A checkmark identifies the selected option.

The expanded panel and Settings share a capsule-shaped tab bar. Click a tab to switch, or hold the mouse or trackpad button and drag the lens to another tab, then release to select it. On macOS 26, Liquid Glass gives Settings a translucent window background, glass navigation, and native switches. Classic black uses an opaque background and neutral controls throughout Settings.

The expanded panel starts on **Quotas**. The notch and floating panel reopen on the last selected tab until you quit the app. Use **Pomodoro**, **Clipboard**, and **Tools** to find the other controls. The **More actions** menu contains launch-at-login, notch visibility when available, and quit.

The rounded Settings window has native close and minimize controls in its header, with the section tabs directly below. **Accounts** manages quota data and notifications. **Notch** controls opening, display placement, the clock, and the global shortcut. **Pomodoro** and **Clipboard** contain the respective tools and their options. **Tools** contains shortcuts and favorites, Calendar, media, Mac status, presentation, and developer options.

In **Accounts**, every account, found or configured, has a row where you can:

- show or hide it with its **Shown** / **Hidden** chip (the last visible account cannot be hidden),
- pick its icon by clicking the icon at the start of the row,
- rename it (click the name, then press Return or click elsewhere to apply; an empty name keeps the previous one),
- move it up or down.

Changes apply immediately, without a restart and without any network request, and are saved to `~/.config/notch-limits/accounts.json`.

The following options are off by default and apply immediately.

- **Notch → Open notch more slowly** gives you 600 ms of hover time instead of 150 ms to avoid accidental openings.
- **Notch → Float on displays without a notch** puts the quota rings below the menu bar on the primary display when no eligible hardware notch is available. The hardware notch takes priority. On a Mac with a hardware notch, disabling it brings back the menu bar icon.
- **Notch → Show notch clock** displays the local time beside the highest quota percentage. Use the globe button in Settings to pin UTC, São Paulo, New York, London, and Tokyo. The focus countdown takes precedence while an interval is running or paused.
- **Notch → Global quota shortcut** enables **Control–Option–Command–U** by default. Use the keyboard button to choose **U**, **J**, or **K** for the same modifiers. The shortcut opens and closes the quota window. **Escape** also closes it. If the menu bar panel is already open, it stays in place. The shortcut uses no Accessibility or Input Monitoring permission. Settings reports registration conflicts.
- **Quota readings → Restore last readings on startup** keeps the most recent validated quota windows and timestamps in `~/Library/Caches/dev.martins.notchlimits/quota-readings.json`. The panel labels these readings until the app gets live data. Restored readings never drive alerts, pace, Best now, or history. Turning off restoration clears the cache.
- **Quota history → Keep local history** shows each visible account's highest quota percentage for each of the last seven UTC calendar days. Empty days appear as dashes. The history lives in `~/.config/notch-limits/quota-history.json`. The trash button clears it and starts a new collection period. Turning history off clears it and stops collection.

### Live activities

The collapsed notch and optional floating pill show the highest quota beside one activity. A running or paused focus timer takes precedence, followed by an upcoming or active meeting, then the selected player’s active track, then the optional local clock. With none of these active, the account rings return. Your preferred focus timer wins when it is active. Other timers continue in **Pomodoro**.

Enable Calendar in **Settings → Tools → Workflow** and grant Calendar access. An event with a supported meeting link appears up to five minutes before it starts and stays until it ends. **Join** opens the validated link. Enable **Media and audio** and select Apple Music or Spotify. After you grant Automation permission from that tool, the app can show the playing track while the notch, floating pill, menu panel, or keyboard panel is visible. Use the shared playback buttons or the existing controls in **Tools**. The app checks the selected player while it is already running.

The meeting, playback, and optional **Notification inbox** controls sit below the tabs in all four panels. Enable the inbox under **Settings → Tools → In-app alerts and presentation**. Your existing inbox setting carries over. The inbox holds up to six recent app events in memory from quota warnings and resets, armed internal battery alerts, a command you explicitly watch, and downloads you finish in File Actions. A small dot can appear for up to 15 seconds for an unread event. Open the inbox to mark the displayed events as read. Events expire even if the panel stays closed. Inbox actions can show the associated quota or command result, open the battery view, or reveal a validated file in Finder.

The menu bar and keyboard panels keep their black backgrounds in both appearances. Their shared controls follow the saved appearance. Reduce Transparency uses opaque controls and Reduce Motion makes the notch reveal immediate.

### Optional tools

- **Pomodoro** opens the timer. Choose a focus duration of 15, 25, or 45 minutes and a break of 3, 5, or 10 minutes in Settings. Starting a session puts the countdown and highest quota percentage on the collapsed notch or floating pill. **Quotas** shows the active timer and compact account rows. Use **Quota details** to expand the rows while the timer runs. You can pause, resume, or reset from the panel. When the interval ends, the usual layout returns and the timer offers the next interval.
- **Clipboard → Show file shelf** adds space for up to five local files. Drop files into the shelf, use **Drop files** in the panel footer, or use the plus button in the shelf. Files can then be dragged out or revealed in Finder. The shelf keeps references for the current app session. Removing a reference leaves the original file in place.
- **Clipboard → Keep clipboard history** keeps up to 20 recent text copies in memory. Open **Clipboard** in the panel to copy a previous entry again or clear the list. Capture starts with the next copy after you enable it. Entries marked private by the source app are skipped. Turning off the option or quitting clears the list.
- **Focus tools** adds a standalone countdown, stopwatch, quick notes, checklist, break reminders, ambient sound, and **Keep Awake**. Choose the preferred timer for the compact notch in Settings. Notes and checklist are saved locally in `~/.config/notch-limits/focus-utility/notebook.json`. Keep Awake prevents idle system sleep for the current session. The display can still sleep.
- **Clipboard → Show file actions** adds a workspace for text cleanup, OCR and QR codes, file exports, archives, sharing, screenshots, downloads, and drive eject. GIF export supports image sequences and the first 10 seconds of a MOV, MP4, or M4V. Scroll capture stitches frames you explicitly add as you scroll. On macOS 15 or later, screen recording saves up to 60 seconds of silent video. Select inputs and destinations explicitly. Outputs have separate names so conversions leave originals intact.
- **Clipboard → Text Tools** opens an editable text workspace with on-device dictation for supported speech locales. Polish and Shorten need an available Apple Intelligence model on macOS 26 or later. Both tools keep the draft in the window until you close it.
- **Developer tools** adds sampled local token totals, estimates for supported Claude models, a command completion watcher, and read-only Terminal, Homebrew and TCP listener inspectors. **Open quotas from Settings** also opens the quota panel with **⌘U** while that window has focus.
- **Workstation tools** adds application launch, favorites and a searchable command palette with saved snippets, conversion, color sampling and shortcuts. **Opening style** controls hover or clicking. **Choose display** selects the display for the notch or floating panel. Window tiling needs explicit macOS Accessibility permission.
- **Workflow** adds upcoming events, recognized meeting links, meeting alerts, and Apple Reminders from accounts configured in macOS. Enable each source and grant its permission. Run a Focus shortcut you created in Shortcuts or explicitly start an app activity session to track active foreground time and set a 15-, 25-, or 50-minute goal. You can pause or clear the totals in memory at any time.
- **In-app alerts and presentation** adds the optional notification inbox, independent sounds for quota warnings and resets, a manual meeting timer, a teleprompter, and camera preview. Camera preview requires a separate grant and start action. The microphone mute control affects the default input device when that device supports system-wide mute.
- **Media and audio** adds transport controls for running Apple Music and Spotify desktop apps after Automation permission. The local player accepts an audio file and optional LRC lyrics, with speed and 15-second skip controls. The audio section can select an output and change volume or mute when the device supports them. Reading a connected Bluetooth device's standard battery level is a separate action.
- **Mac status** shows CPU, RAM, storage, network, thermal pressure, power, display, and connected USB details. The wrench opens Mac tools for settings handoffs, a manual update check, battery alerts, file permission inspection, and an optional desktop companion. The app-removal tool moves an eligible bundle to Trash after you review and confirm it.

The **Notify at 90% and when a limit resets** switch is off by default. Turning it on asks macOS for permission. If you deny permission or macOS has no answer on record when you open Settings, the switch shows off. Once it is on you get, per account:

- **"… is close to its limit"** when a limit window reaches 90%, once per window period (going back under 90% and over it again before the reset does not repeat it);
- **"… is available again"** when a window that was at 90% or more resets and no other window of that account is still at 90% or more. It arrives within about a minute of the reset time, without waiting for the API.

System notifications are text-only banners without a badge and make no extra network requests. The separate in-app sound preferences apply to the same quota events. Alerts only use data less than 15 minutes old, and the first reading after launch never notifies. The preferences live in macOS app settings.

### accounts.json

The file is still supported, and Settings now writes it too. You only need to edit it by hand for config folders outside your home folder or not named `.claude*` / `.codex*`:

```json
[
  { "name": "Claude Personal", "provider": "claude", "path": "~/.claude", "icon": "claude" },
  { "name": "Claude Work", "provider": "claude", "path": "~/.claude-work", "icon": "briefcase.fill" },
  { "name": "Codex", "provider": "codex", "path": "~/.codex", "icon": "codex" }
]
```

| Field | Description |
| --- | --- |
| `name` | Label shown in the expanded panel |
| `provider` | `claude` or `codex` |
| `path` | Claude: the `CLAUDE_CONFIG_DIR` of that account (default `~/.claude`). Codex: the `CODEX_HOME` (default `~/.codex`) |
| `icon` | `claude`, `codex`, or any [SF Symbol](https://developer.apple.com/sf-symbols/) name (`leaf.fill`, `briefcase.fill`, `building.2.fill`…) |
| `enabled` | Optional. `false` hides the account; missing means shown. Settings writes it only on hidden accounts |

When the file exists, it is the source of truth: accounts found later that are not in it are added hidden, so your setup stays as it was, and you turn them on in Settings. Before Settings first overwrites a file that was written or edited by hand (not one it saved itself), it copies it to `accounts.json.bak`; an existing backup is never replaced. If `accounts.json` is a symlink (for example into a dotfiles repo), Settings writes through it and keeps the link. Entries with an unknown `provider` are ignored, and Settings drops them when it saves. If the file is empty or invalid, the app uses the accounts it finds.

The accounts are split between the two sides of the notch in order: the first half on the left, the rest on the right. After editing the file by hand, restart the app or click **Settings** in the panel to re-read the file and your home folder.

### Multiple Claude Code accounts

Claude Code keeps one login per config directory. A common setup is one alias per account:

```bash
# ~/.zshrc
alias claude-work='CLAUDE_CONFIG_DIR=$HOME/.claude-work claude'
```

Log in once with `claude-work`. The `~/.claude-work` folder is found automatically as "Claude Work" the next time the app starts or you open Settings. If you already have an `accounts.json`, it appears there hidden: turn it on in Settings. You only need to add an `accounts.json` entry for config folders outside your home folder or not named `.claude*`.

The [multiple accounts guide](https://notch-limits.vercel.app/guides/multiple-claude-code-accounts) covers the whole setup, including how to switch accounts without logging out.

## Usage

| Action | Result |
| --- | --- |
| Hover the notch | Expands the panel with every limit window and reset time |
| Move the mouse away | Collapses back to the rings |
| **Notch** chip | Turn the notch HUD off and use the menu bar item instead |
| **Login** chip | Launch at login |
| ⚙ | Settings: show, hide, rename, reorder and pick icons for accounts; turn on notifications |
| ↻ / ⏻ | Refresh now / quit |

Each ring shows the **highest** usage among that account's windows, since that is the limit you will hit first.

In the expanded panel (and the menu bar panel), when a provider has two or more accounts with fresh data, the one with the lowest of those numbers gets a neutral **Best now** tag: it has the most headroom right now. Claude and Codex accounts are ranked separately. There is no tag when the lowest values tie, when every account is at 100%, or when fewer than two accounts of that provider have data less than 15 minutes old. The collapsed rings do not change.

## How it works

notch-limits is **local-first**: it reads the usage snapshot your CLIs already keep on disk, and only calls the usage API when that snapshot is more than 10 minutes old.

| Provider | Local snapshot (no network) | API fallback | Credentials (read-only) |
| --- | --- | --- | --- |
| Claude Code | `cachedUsageUtilization` in `~/.claude.json` (or `$CLAUDE_CONFIG_DIR/.claude.json`), written by Claude Code itself | `GET https://api.anthropic.com/api/oauth/usage` | Keychain item `Claude Code-credentials` (or `Claude Code-credentials-<sha256(config dir)[:8]>` for a custom `CLAUDE_CONFIG_DIR`) |
| Codex | Latest `rate_limits` event in `$CODEX_HOME/sessions/**/*.jsonl`, written on every Codex response | `GET https://chatgpt.com/backend-api/wham/usage` | `$CODEX_HOME/auth.json` |

- Local files are re-read every minute and whenever you open the notch or the menu. **Opening the panel never makes a network request.**
- The API is only called when the newest data is more than 10 minutes old, or when you press ↻. When Claude Code or Codex are in use, their own snapshots keep the app up to date with zero extra requests.
- Each account shows how old its data is ("updated 3 min ago"). The age turns orange after 15 minutes.
- If the API answers `429`, the app waits for the `Retry-After` delay and keeps showing the last snapshot in the meantime.

These are the same endpoints that Claude Code's `/usage` and Codex's `/status` use. The Keychain is read through `/usr/bin/security`, which is already on the item's access list, so there is no permission prompt.

## Troubleshooting

- **"Token expired — open the CLI to renew it":** access tokens are short-lived, and notch-limits never refreshes them on purpose, to avoid racing your CLI. Run `claude` (or `claude-work`, `codex`…) once and the account comes back on the next refresh.
- **"API rate limited — retrying in N min":** the usage endpoint only allows a few requests per minute (shared with Claude Code's `/usage`). The app honors the `Retry-After` header, keeps showing the last good data and retries automatically.
- **A Codex account doesn't show up:** notch-limits reads the login Codex keeps in `auth.json` in its home folder (`~/.codex` by default), which is where Codex stores it unless you changed `cli_auth_credentials_store`. With `keyring` or `auto` in `~/.codex/config.toml`, Codex keeps the login in the system credential store instead, and notch-limits can't see it.
- **Nothing next to the notch:** check that the built-in display is active. In clamshell mode the app automatically switches to the menu bar.
- **No notifications:** check that the toggle is on in Settings → Notifications, then open **System Settings → Notifications → Notch Limits** and allow notifications (banner style). Notifications only work in the installed app, not when it runs unbundled with `swift run`.

## Guides

Short, sourced guides on the site:

- [How to check Claude Code usage limits on a Mac](https://notch-limits.vercel.app/guides/check-claude-code-usage-limits-mac): the 5-hour session and weekly limits, when they reset, and where to see them.
- [Claude Code usage limit reached? What to do](https://notch-limits.vercel.app/guides/claude-code-usage-limit-reached): what each limit message means and which errors are not your plan limit.
- [How to check Codex usage limits on a ChatGPT plan](https://notch-limits.vercel.app/guides/codex-usage-limits): the usage dashboard, `/status` and `/statusline` in the Codex CLI.
- [Use multiple Claude Code accounts with CLAUDE_CONFIG_DIR](https://notch-limits.vercel.app/guides/multiple-claude-code-accounts): personal and work accounts side by side, one login each.

## Notes

- The UI is available in English, Portuguese and Spanish (System Settings → General → Language & Region). PRs adding more languages are welcome; all strings live in `tr(en, pt, es)` calls (see `Sources/NotchLimits/L10n.swift`).
- The endpoints above are undocumented and may change without notice.
- This is an unofficial community project. It is not affiliated with or endorsed by Anthropic or OpenAI. "Claude" and "Codex" are trademarks of their respective owners.

## License

[MIT](LICENSE)
