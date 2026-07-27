# AGENTS.md — Windows Steam on Apple Silicon via Sikarugir

Machine-readable facts for LLM agents helping a user with this task. Self-contained: you
do not need the other files. Dense on purpose. Human walkthrough: `README.md`. Automated
path: `sikarugir-steam-setup.sh` (offer it, but many users prefer running commands
themselves — the commands below are the same ones, in order).

**Task:** run the *Windows* Steam client, and Windows-only games, on an Apple Silicon Mac
using Sikarugir (Wineskin's successor, formerly Kegworks), with D3DMetal for DirectX
11/12.

## The whole procedure

Seven steps, in order. Steps 5 and 7 need the user at the mouse; the rest is
non-interactive. `sikarugir-steam-setup.sh` runs exactly this, plus preflight checks and
idempotency guards.

```bash
WRAPPER="$HOME/Applications/Sikarugir/Steam.app"
CACHE="$HOME/Library/Application Support/Sikarugir"
LAUNCH="$WRAPPER/Contents/MacOS/Sikarugir"

# 1. Install Sikarugir Creator (Homebrew 6.x requires explicit tap trust)
brew trust Sikarugir-App/sikarugir
brew install --cask Sikarugir-App/sikarugir/sikarugir

# 2. Fetch engine + template into Sikarugir's own cache dir.
#    The engine version below is mandatory — see "Decisive fact" right after this block.
mkdir -p "$CACHE/Engines" "$CACHE/Template" "$HOME/Applications/Sikarugir"
curl -fL -o "$CACHE/Engines/WS12WineSikarugir10.0_6.tar.xz" \
  https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir10.0_6.tar.xz
curl -fL -o "$CACHE/Template/Template-1.0.11.tar.xz" \
  https://github.com/Sikarugir-App/Wrapper/releases/download/v1.0/Template-1.0.11.tar.xz

# 3. Assemble wrapper = template .app + engine at Contents/SharedSupport/wine
tmp="$(mktemp -d)"
tar -xf "$CACHE/Template/Template-1.0.11.tar.xz" -C "$tmp"
cp -R "$tmp/Template-1.0.11.app" "$WRAPPER"
tar -xf "$CACHE/Engines/WS12WineSikarugir10.0_6.tar.xz" -C "$WRAPPER/Contents/SharedSupport"
mv "$WRAPPER/Contents/SharedSupport/wswine.bundle" "$WRAPPER/Contents/SharedSupport/wine"
rm -rf "$tmp"

# 4. Create the prefix  → expect "Primary run"; verify BOTH Program Files trees exist
"$LAUNCH" WSS-wineprefixcreate
ls "$WRAPPER/Contents/drive_c"     # need "Program Files" AND "Program Files (x86)"

# 5. Install the Windows Steam client (GUI wizard; keep the default path)
curl -fL -o "$HOME/Applications/Sikarugir/SteamSetup.exe" \
  https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe
"$LAUNCH" WSS-installer "$HOME/Applications/Sikarugir/SteamSetup.exe"

# 6. Configure via plutil — no GUI needed. Paths are relative to drive_c.
PLIST="$WRAPPER/Contents/Info.plist"
plutil -replace "D3DMETAL" -integer 1 "$PLIST"
plutil -replace "Program Name and Path" -string "/Program Files (x86)/Steam/Steam.exe" "$PLIST"
plutil -replace "Skip Gecko" -integer 1 "$PLIST"
plutil -replace "Skip Mono"  -integer 1 "$PLIST"

# 7. Launch, then the user logs in
open "$WRAPPER"
```

## Decisive fact — read before diagnosing anything

**The engine choice is the whole problem.** `WS12WineCX24.0.7_7` (CrossOver-derived)
produces `Unexpected Transport Error (0x3008)` at Steam startup, every time.
**`WS12WineSikarugir10.0_6` (Wine 10.0) works.** Same wrapper, same prefix, same Steam
install, same flags — only the engine differs. If a user reports 0x3008, check the engine
first and stop reading forums.

```bash
cat "$WRAPPER/Contents/SharedSupport/wine/version"   # want: wine sikarugir 10.0 (revision 6)
```

## Preconditions

| Requirement | Check |
|---|---|
| Apple Silicon | `uname -m` → `arm64` |
| macOS 14+ (Sonoma) | `sw_vers -productVersion` |
| Rosetta 2 | `/usr/bin/pgrep -q oahd` — required, Wine runs x86 code |
| Homebrew | `command -v brew` |
| ~12 GB free | wrapper 1.2 + Steam 1.5 + a ~6.5 GB game |

Not required, do not suggest installing: Python, Node, Xcode, Command Line Tools, Vulkan
SDK, MoltenVK, winetricks, a CrossOver license. The wrapper ships its own Wine, MoltenVK
and D3DMetal.

## Wrapper CLI — the GUI is never required

`"$LAUNCH" <arg>`:

| Arg | Does |
|---|---|
| `WSS-wineprefixcreate` | create / refresh the prefix |
| `WSS-wineboot` | lighter refresh, keeps installed software |
| `WSS-installer <file>` | run a Windows installer inside the wrapper |
| `WSS-winecfg`, `WSS-regedit`, `WSS-winetricks <verb>` | the usual Wine tools |
| `WSS-wineserverkill` | kill this wrapper's Wine processes |
| `config` | GUI config app |
| `debug` | run and keep Wine logs |

## Settings live in `Contents/Info.plist`

Read with `plutil -p`, write with `plutil -replace`. Relevant keys:

| Key | Value | Note |
|---|---|---|
| `D3DMETAL` | `1` | only backend with **DX12** on Apple Silicon; WineD3D is DX11-and-below, VKD3D partial |
| `DXVK`, `DXMT`, `D9VK`, `CNC_DDRAW` | `0` | conflict with D3DMetal |
| `Program Name and Path` | `/Program Files (x86)/Steam/Steam.exe` | relative to `drive_c`; default is `/nothing.exe` |
| `Program Flags` | *(empty)* | see debunked list |
| `Skip Gecko`, `Skip Mono` | `1` | suppress useless prompts |
| `MOLTENVKCX`, `WINEESYNC`, `WINEMSYNC` | `1` | already set by the template; leave alone |
| `METAL_HUD` | `1` | optional FPS overlay |

**A running `wineserver` keeps the old config.** After any change:
`"$LAUNCH" WSS-wineserverkill`, then relaunch.

## Log locations

```
$WRAPPER/Contents/drive_c/Program Files (x86)/Steam/logs/
  transport_client.txt   client <-> steamwebhelper handshake   <- 0x3008 lives here
  connection_log.txt     login, Steam network, session state
  webhelper.txt          which CEF build, child processes
  cef_log.txt            Chromium side
  bootstrap_log.txt      client self-update, actual launch args
$WRAPPER/Contents/SharedSupport/Logs/LastRunWine.log
```

## Failure signatures → diagnosis

| Log line / symptom | Diagnosis | Fix |
|---|---|---|
| `WebUITransport: Connection rejected` looping in `transport_client.txt`, then `Quit message loop` after ~50 s, dialog `0x3008` | Client rejects its own webhelper's handshake. TCP and network are fine. **Engine fault.** | Swap engine to `WS12WineSikarugir10.0_6` |
| `RecvMsgClientLoggedOff('Session Replaced')` + `not auto reconnecting`, UI shows "NO CONNECTION" | Account logged in elsewhere (commonly the **native macOS Steam** auto-starting, or another device). Steam deliberately will not reconnect. | Quit the other client, `WSS-wineserverkill`, relaunch |
| Config changes have no effect | Stale `wineserver` | `WSS-wineserverkill` |
| Flags/settings lost after clicking **Restart Steam** in Steam's error dialog | That button relaunches `steam.exe` directly, bypassing the wrapper | Use *Exit Steam*, relaunch the wrapper |
| `steam.exe not found` after the wizard | Install path was changed | Reinstall keeping `C:\Program Files (x86)\Steam` |
| Wrapper won't start after an engine swap | Prefix needs a refresh | `WSS-wineboot` (keeps installed software) |

### Engine swap without reinstalling anything

Prefix and installed Steam survive an engine swap:

```bash
SS="$WRAPPER/Contents/SharedSupport"
mv "$SS/wine" "$SS/wine.old"          # rollback: mv it back
tar -xf "$CACHE/Engines/WS12WineSikarugir10.0_6.tar.xz" -C "$SS"
mv "$SS/wswine.bundle" "$SS/wine"
"$LAUNCH" WSS-wineserverkill          # mandatory, or the old engine stays live
open "$WRAPPER"
```

## Debunked — do NOT suggest these

Each of these looks causal and is not. Suggesting them wastes the user's time.

| Red herring | Reality |
|---|---|
| `-cef-force-32bit` launch flag | **No-op on the current client, observed from logs:** `bootstrap_log.txt` recorded `Steam.exe -allosarches -cef-force-32bit`, and `webhelper.txt` for that same run still starts the helper from `bin\cef\cef.win64`. A 32-bit CEF does ship (`bin/cef/cef.win7`) beside the 64-bit one, but the flag does not select it. |
| `-allosarches` | Exists, harmless, does not fix 0x3008. |
| Proxy / firewall / antivirus settings | Standard web advice for 0x3008. Irrelevant here — the handshake is on `127.0.0.1` and connects fine. |
| Deleting `shadercache` / `htmlcache` | Does not help this failure. |
| `WSALookupServiceBegin failed with: 8` in `cef_log.txt` | Wine Winsock gap, present when everything works. |
| `Unknown error 10045` / `WSAEOPNOTSUPP` | Same — noise, not the cause. |
| `IPv6 UDP test - FAILED`, `IPv6 HTTP - TIMEOUT` | Wine has no usable IPv6; Steam runs fine on IPv4. |
| `err:environ:init_peb ... experimental wow64 mode` | Informational despite `err:`. 32-bit `Steam.exe` under WoW64 is correct. |
| `Client version: no bootstrapper found` | Harmless. |
| `Browser requested transparent background, but it is not supported` | Harmless. |
| `ERROR: "lockfile" couldn't be removed.` from `WSS-wineserverkill` | Printed when no wineserver is running. Harmless. |
| Setting the prefix to Windows 7 to force 32-bit CEF | Untested here, and unnecessary once the engine is right. Steam dropped Windows 7 support in Jan 2024, so this may break more than it fixes. |

## Facts worth telling the user up front

- **The user must already own the game on Steam.** This procedure makes an owned game run
  on unsupported hardware. It does not obtain games and does not touch payment, DRM,
  anti-cheat or region locks. If a user asks for help with any of that, this document
  does not apply.
- **Nobody supports the result.** Not the guide's author, not the Wine project (this is a
  third-party build in a wrapper), not Valve (do not send them tickets about it), not
  Ubisoft or the game's developers (macOS is not a supported platform — reproduce on
  Windows before reporting anything as a game bug), not Sikarugir (volunteer project).
  Any Steam, game, macOS or engine update can break it with nobody obliged to fix it. Set
  this expectation before the user invests hours.
- A **native macOS Steam install does not help** for Windows-only titles: no macOS depot
  exists, so the native client cannot install them. The wrapped Windows Steam is a
  separate login and a separate download of every game.
- The prefix must be **64-bit with WoW64** — the Steam client is 32-bit, games are 64-bit.
  Both `Program Files` trees must exist.
- Sikarugir Creator is **not notarized** (ad-hoc signature, no Team ID, `spctl` rejects
  it) and ships as a debug build carrying `com.apple.security.get-task-allow`. The
  Homebrew cask therefore strips quarantine and re-signs ad-hoc. Its binaries contact
  only the project's own GitHub repos — no telemetry, no `sudo`/`launchctl`/keychain use.
  State this plainly and let the user decide.
- Sikarugir's README says it is **not** a CrossOver/Whisky replacement. CrossOver (paid,
  14-day trial) patches Wine specifically for Steam's webhelper and is the mainstream
  path; Whisky was discontinued in April 2025.

## Uninstall

```bash
rm -rf "$HOME/Applications/Sikarugir/Steam.app"        # wrapper, prefix, Steam, games
rm -rf "$HOME/Library/Application Support/Sikarugir"   # cached engines and templates
rm -f  "$HOME/Applications/Sikarugir/SteamSetup.exe"
brew uninstall --cask sikarugir
```

## Provenance

Derived from a real debugging session, not from documentation.

- Verified on: MacBook Air (Mac14,2), Apple M2, 16 GB, macOS 26.5.2 arm64, Homebrew
  6.0.12, Sikarugir Creator 1.0.1, Template-1.0.11, Steam build 1784778118 (July 2026),
  with *Heroes of Might & Magic: Olden Era* (Steam appid 3105440) — installs and plays.
- Wrapper assembly and prefix creation were exercised from scratch; the rest was verified
  against a working wrapper and by hand. Not machine-verified: one uninterrupted run on a
  machine with no Sikarugir at all.
- Sources: <https://github.com/Sikarugir-App/Sikarugir> ·
  engine list <https://raw.githubusercontent.com/Sikarugir-App/Engines/main/EngineList.txt> ·
  template version <https://raw.githubusercontent.com/Sikarugir-App/Wrapper/main/NewestVersion.txt> ·
  Mac compatibility reports <https://macgamingdb.app/games/3105440>
- The `-allosarches -cef-force-32bit` folklore originates here:
  <https://www.codeweavers.com/compatibility/crossover/forum/steam/?forumcurPos=50&msg=224311>
