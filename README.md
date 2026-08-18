# Windows Steam on Apple Silicon

Run the **Windows** Steam client, and Windows-only games, on an Apple Silicon Mac.
One script builds a self-contained [Sikarugir](https://github.com/Sikarugir-App/Sikarugir)
wrapper with D3DMetal (DirectX 11 and 12 on Metal). No GUI needed.

Tested on a MacBook Air M2, 16 GB, macOS 26.5.2, July 2026.
*Heroes of Might & Magic: Olden Era* installs and plays on it.

## Two ways to install

**Option 1 — run the script.**

```bash
curl -fLO https://raw.githubusercontent.com/mirpo/windows-steam-on-apple-silicon/main/sikarugir-steam-setup.sh
chmod +x sikarugir-steam-setup.sh
./sikarugir-steam-setup.sh
```

Run it from a file, not through a pipe. Running it again is safe — downloads are reused.
`--rebuild` starts the wrapper over. `WRAPPER=…` builds a second wrapper next to the first.

**Option 2 — type the commands yourself.** Same seven steps, no script to trust: copy them
from [`AGENTS.md`](AGENTS.md#the-whole-procedure). The script adds nothing but preflight
checks and safe re-runs. This is also the file to point an LLM at — it carries the log
locations and a list of plausible fixes that do **not** work.

Either way, the [install order](#install-order) below is what happens, and two steps need
your mouse.

## Before you start

**You must already own the game on Steam.** Buy it there first. This guide only makes a
game you own run on hardware it was not built for. It does nothing about payment, DRM,
anti-cheat or region locks. You log into your own Steam account inside the wrapper, like
you would on a PC.

You also need Apple Silicon, macOS 14 (Sonoma) or later, [Homebrew](https://brew.sh),
about 12 GB free (wrapper 1.2 + Steam 1.5 + game 6.5), and Rosetta 2 — the script installs
that one for you.

You do **not** need Python, Node, Xcode, command line tools, Vulkan SDK, MoltenVK,
winetricks or a CrossOver license. The wrapper brings its own Wine, MoltenVK and D3DMetal.

## What it uses

- **[Sikarugir](https://github.com/Sikarugir-App/Sikarugir)** — the wrapper tool. Wineskin's
  successor, formerly Kegworks, maintained by Gcenx. Installed with Homebrew. Not notarized
  (ad-hoc signed), so the cask strips the quarantine flag — you are trusting the project,
  not Apple.
- **Engine [`WS12WineSikarugir10.0_6`](https://github.com/Sikarugir-App/Engines/releases/download/v1.0/WS12WineSikarugir10.0_6.tar.xz)**
  (Wine 10.0) — use exactly this one. The CrossOver-derived `WS12WineCX24.0.7_7` installs
  fine and then dies with `0x3008` every time.
- **[`Template-1.0.11`](https://github.com/Sikarugir-App/Wrapper/releases/download/v1.0/Template-1.0.11.tar.xz)** —
  the empty wrapper `.app` the engine is dropped into.
- **[SteamSetup.exe](https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe)** —
  the official Windows Steam installer, run inside the wrapper.
- **[Game Porting Toolkit](https://github.com/Gcenx/game-porting-toolkit)** — Apple's
  **D3DMetal**, the only backend with DirectX 12 on Apple Silicon. No Sikarugir engine
  ships it (Apple's licence forbids redistribution), so it is downloaded and grafted onto
  the engine.

Those two download links point at fixed release tags. Newer versions are listed in
[`EngineList.txt`](https://raw.githubusercontent.com/Sikarugir-App/Engines/main/EngineList.txt)
and [`NewestVersion.txt`](https://raw.githubusercontent.com/Sikarugir-App/Wrapper/main/NewestVersion.txt).

## Install order

1. Check Apple Silicon, macOS version, Homebrew, Rosetta 2, free disk space.
2. `brew install` Sikarugir Creator.
3. Download the engine and the template into Sikarugir's own cache folder.
4. Build the wrapper: copy the template `.app`, unpack the engine into
   `Contents/SharedSupport/wine`.
5. Create the Wine prefix. It must end up 64-bit with WoW64 — both `Program Files` and
   `Program Files (x86)` have to exist, because the Steam client is 32-bit and games are
   64-bit.
6. Graft Apple's D3DMetal onto the engine: six PE stubs, eight unix modules and
   `D3DMetal.framework`. The wined3d originals are kept in `engine/wined3d-backup/`.
7. Install the Windows Steam client, unattended (`SteamSetup.exe` is NSIS, so `/S`
   installs silently at the default path).
8. Set the target `.exe` in `Contents/Info.plist`, then launch.
   **You click here:** log into Steam.

First launch takes a few minutes — the bootstrapper downloads the current client and the
window may look frozen. Then, inside Steam, turn off *Settings → Interface → Enable GPU
accelerated rendering in web views* and the Steam Overlay for the game. Both crash often
under Wine.

Launch it later with `open "$HOME/Applications/Sikarugir/Steam.app"`.

## Issues I hit

`LAUNCH` below is `$HOME/Applications/Sikarugir/Steam.app/Contents/MacOS/Sikarugir`.

| Symptom | What it is | Fix |
|---|---|---|
| `Unexpected Transport Error (0x3008)` at startup | Wrong engine. The client rejects its own `steamwebhelper`. Not a proxy, firewall or cache problem. | Use `WS12WineSikarugir10.0_6` |
| "NO CONNECTION" right after a successful login | `Session Replaced` — your account is logged in elsewhere, usually the native macOS Steam starting at login. Steam will not reconnect on its own. | Quit the other client, then `"$LAUNCH" WSS-wineserverkill` and relaunch |
| Settings changes do nothing | A stale `wineserver` keeps the old config | `"$LAUNCH" WSS-wineserverkill` |
| The *Restart Steam* button loses your settings | It starts `steam.exe` directly, bypassing the wrapper | Use *Exit Steam*, then relaunch the wrapper |
| Wrapper won't start after swapping the engine | The prefix needs a refresh | `"$LAUNCH" WSS-wineboot` — keeps everything installed |

Logs live in `Steam.app/Contents/drive_c/Program Files (x86)/Steam/logs/`.
[`AGENTS.md`](AGENTS.md) has the full list, the log lines behind each failure, the harmless
noise you can ignore, and how to swap the engine without reinstalling anything.

## Uninstall

```bash
rm -rf "$HOME/Applications/Sikarugir/Steam.app"        # wrapper, prefix, Steam, games
rm -rf "$HOME/Library/Application Support/Sikarugir"   # cached engines and templates
rm -f  "$HOME/Applications/Sikarugir/SteamSetup.exe"
brew uninstall --cask sikarugir
```

## Free to use, nobody supports it

These files are CC0 / public domain, no warranty. That covers the four files here only —
it grants you nothing regarding Sikarugir, Wine, Steam or any game.

Nobody owes you a fix if it breaks: not me (I wrote down what worked on one Mac on one
day), not the Wine project (this is a third-party build in a wrapper), not Valve (do not
open Steam tickets about it), not the game's developers (macOS is not a supported platform
— reproduce on Windows before reporting a game bug), not Sikarugir (volunteers, and *"not
a replacement for CrossOver or Whisky"* by its own README).

A Steam update, a game patch, a macOS update or a new engine build can break all of this
at any time. Issues and PRs are welcome — with your engine version and the relevant log
lines — but answers are not guaranteed.

If you need something that keeps working, buy
[CrossOver](https://www.codeweavers.com/crossover) (14-day trial). CodeWeavers patch Wine
for Steam's webhelper specifically, and they are paid to care.

## Credits

[Sikarugir](https://github.com/Sikarugir-App/Sikarugir) by **Gcenx**, who also maintains
the main macOS Wine and DXVK builds.

If you fork or redistribute Sikarugir itself, note that it currently ships **without a
licence file**, so no rights are formally granted by it. Linking to it and running its
official installer, as this guide does, is unaffected.
