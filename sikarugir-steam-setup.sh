#!/usr/bin/env bash
#
# Windows Steam on Apple Silicon via Sikarugir — automated setup.
#
# Builds a self-contained Sikarugir wrapper running the Windows Steam client with
# D3DMetal (DirectX 11 + 12 on Metal). Everything is done from the CLI; the
# Sikarugir GUI is never needed.
#
# THE ONE THING THAT MATTERS: use engine WS12WineSikarugir10.0_6.
# The CrossOver-derived WS12WineCX24.0.7_7 fails with "Unexpected Transport
# Error (0x3008)" — its Steam client rejects its own steamwebhelper during the
# local handshake. Same wrapper, same prefix, same Steam install: only the
# engine matters.
#
# D3DMetal is NOT shipped by any Sikarugir engine — Apple's licence forbids
# redistributing it. WS12WineSikarugir10.0_6 has stock wined3d DLLs, and the
# engine that advertises D3DMetal (WS12WineGPTK1.1_3) carries only a 1-byte
# `d3dmetal_force` marker, so D3DMETAL=1 is a no-op on both. This script
# therefore downloads Apple's Game Porting Toolkit and grafts D3DMetal onto the
# Wine 10.0 engine (step 6). That works because D3DMetal reaches Wine across the
# versioned __wine_unix_call boundary, not through Wine internals, so Apple's
# binaries are portable across Wine versions — no patching, no rebuild.
#
# Requirements: Apple Silicon, macOS 14+ (Sonoma), Rosetta 2, Homebrew, ~14 GB free.
# NOT required: Python, Node, Xcode, CLT, Vulkan SDK, MoltenVK, winetricks,
# CrossOver license. The wrapper ships its own Wine and MoltenVK.
#
# Verified on: MacBook Air (Mac14,2), Apple M2, 16 GB, macOS 26.5.2 (arm64),
# Homebrew 6.0.12, Sikarugir Creator 1.0.1, Template-1.0.11, Steam build
# 1784778118 (July 2026). Heroes of Might & Magic: Olden Era installs and plays
# on this setup (FPS numbers: will add).
#
# The D3DMetal graft (step 6) and the silent Steam install (step 7) were
# verified on: MacBook Pro 14" (Mac16,1), Apple M4, 24 GB, macOS 26.5.2,
# Homebrew 6.0.18, Steam build 1785799196 (August 2026). d3d11.dll loads as
# builtin with a clean process_attach; D3DMetal.framework, libmetalirconverter
# (DXIL -> Metal IR) and libdxccontainer all load; no get_builtin_unix_funcs
# failures; Steam still runs with a single steamwebhelper and no 0x3008.
# Counter-Strike 2 installs, launches and renders.
#
# Verification status, precisely: steps 1-5 were run from scratch into a
# throwaway wrapper (fresh assembly + fresh prefix, both fine); the remaining
# steps and a full idempotent re-run were verified against a working wrapper;
# every command here was also executed by hand first. The one path not
# machine-verified is a single uninterrupted run on a machine with no Sikarugir
# at all.
#
# Only one step needs mouse clicks: the Steam login. The installer now runs
# unattended.
#
# Usage:  ./sikarugir-steam-setup.sh
# Re-runnable: existing downloads are reused; an existing wrapper is left alone
# unless you pass --rebuild.
#
# You must already own the game on Steam. This makes a game you bought run on
# hardware it was not built for; it does not obtain games and does not touch
# payment, DRM, anti-cheat or region locks.
#
# Nobody supports the result: not the author, not the Wine project, not Valve,
# not Ubisoft or the game's developers, not Sikarugir. A Steam, game, macOS or
# engine update can break it at any time, with no one obliged to fix it. If you
# need something that keeps working, buy CrossOver.
#
# Licensed under CC0 / public domain. No warranty. That covers this script and
# the accompanying docs only — it grants nothing regarding Sikarugir, Wine,
# Steam or any game. Sikarugir itself currently ships without a licence file.

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

# Engine and template versions. Current lists:
#   https://raw.githubusercontent.com/Sikarugir-App/Engines/main/EngineList.txt
#   https://raw.githubusercontent.com/Sikarugir-App/Wrapper/main/NewestVersion.txt
ENGINE="WS12WineSikarugir10.0_6"
TEMPLATE="Template-1.0.11"

# Where the wrapper is built. One wrapper = one self-contained Windows install,
# so override this to keep several side by side:
#   WRAPPER=~/Applications/Sikarugir/Steam2.app ./sikarugir-steam-setup.sh
WRAPPER="${WRAPPER:-$HOME/Applications/Sikarugir/Steam.app}"

# Sikarugir Creator's own cache dir; putting downloads here means the GUI also
# sees them as already fetched.
CACHE="$HOME/Library/Application Support/Sikarugir"

ENGINE_URL="https://github.com/Sikarugir-App/Engines/releases/download/v1.0/${ENGINE}.tar.xz"
TEMPLATE_URL="https://github.com/Sikarugir-App/Wrapper/releases/download/v1.0/${TEMPLATE}.tar.xz"
STEAM_URL="https://cdn.akamai.steamstatic.com/client/installer/SteamSetup.exe"
STEAM_SETUP="$HOME/Applications/Sikarugir/SteamSetup.exe"

# Apple's Game Porting Toolkit, repackaged by Gcenx as a plain archive (Apple's
# own copy is behind a developer login). Only D3DMetal is taken from it.
GPTK="game-porting-toolkit-3.0-3"
GPTK_URL="https://github.com/Gcenx/game-porting-toolkit/releases/download/Game-Porting-Toolkit-3.0-3/${GPTK}.tar.xz"

# Thin PE stubs that forward to D3DMetal instead of wined3d.
D3DMETAL_PE=(d3d10.dll d3d10_1.dll d3d10core.dll d3d11.dll d3d12.dll dxgi.dll)
# Unix-side modules. All eight are required — they are the same dylib under
# different names, and omitting any one fails the load. dxgi is easy to miss.
D3DMETAL_UNIX=(atidxx64 d3d10 d3d11 d3d12 dxgi nvapi64 nvngx nvngx-on-metalfx)

REBUILD=0
case "${1:-}" in
  --rebuild) REBUILD=1 ;;
  "")        ;;
  *)         printf 'Usage: %s [--rebuild]\n' "$0" >&2; exit 2 ;;
esac

say()  { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }
# Waits for Enter when run interactively; with no terminal on stdin (CI, a pipe,
# an agent shell) it just prints the note and carries on — the GUI steps it
# guards are blocking anyway.
pause() {
  printf '\n\033[1;35m[?]\033[0m %s\n' "$*"
  if [[ -t 0 ]]; then
    printf '    Press Enter when done… '
    read -r _ || true
  else
    printf '    (non-interactive: continuing)\n'
  fi
}

# ---------------------------------------------------------------------------
# Step 1 — Prerequisites
# ---------------------------------------------------------------------------

say "Step 1/8 — checking prerequisites"

[[ "$(uname -m)" == "arm64" ]] || die "Apple Silicon required (got $(uname -m))."

# macOS 14+ (the cask declares depends_on macos: :sonoma).
macos_major="$(sw_vers -productVersion | cut -d. -f1)"
(( macos_major >= 14 )) || die "macOS 14 (Sonoma) or later required (got $(sw_vers -productVersion))."

command -v brew >/dev/null || die "Homebrew required: https://brew.sh"

# Wine executes x86 code, so Rosetta 2 is mandatory even though the wrapper
# binary itself is universal. oahd is the Rosetta daemon.
if ! /usr/bin/pgrep -q oahd; then
  warn "Rosetta 2 not detected — installing (needs your password)."
  /usr/sbin/softwareupdate --install-rosetta --agree-to-license
fi

# Wrapper ~1.2 GB + GPTK download ~228 MB + Steam ~1.5 GB + a 6.5 GB game.
free_gb="$(df -g / | awk 'NR==2 {print $4}')"
(( free_gb >= 14 )) || warn "Only ${free_gb} GB free; 14 GB recommended (game alone is 6.56 GB)."

printf '    arch=%s  macOS=%s  free=%sGB  rosetta=ok\n' \
  "$(uname -m)" "$(sw_vers -productVersion)" "$free_gb"

# ---------------------------------------------------------------------------
# Step 2 — Install Sikarugir Creator
# ---------------------------------------------------------------------------

say "Step 2/8 — installing Sikarugir Creator"

if [[ -d "/Applications/Sikarugir Creator.app" ]]; then
  echo "    already installed"
else
  # Homebrew 6.x refuses third-party taps until they are explicitly trusted.
  # The cask itself is minimal: it strips the quarantine flag, ad-hoc re-signs
  # the bundle and creates ~/Applications/Sikarugir. No pkg, no sudo, no launch
  # agents. Note the app is NOT notarized (ad-hoc signature, no Team ID), which
  # is why quarantine has to go — you are trusting the project, not Apple.
  brew trust Sikarugir-App/sikarugir
  brew install --cask Sikarugir-App/sikarugir/sikarugir
fi

# ---------------------------------------------------------------------------
# Step 3 — Fetch engine + template
# ---------------------------------------------------------------------------

say "Step 3/8 — fetching engine and wrapper template"

mkdir -p "$CACHE/Engines" "$CACHE/Template" "$HOME/Applications/Sikarugir"

fetch() {  # fetch <url> <dest>  — skip if already present and non-empty
  local url="$1" dest="$2"
  if [[ -s "$dest" ]]; then
    echo "    cached: $(basename "$dest")"
  else
    echo "    downloading: $(basename "$dest")"
    curl -fL --progress-bar -o "$dest" "$url"
  fi
}

fetch "$ENGINE_URL"   "$CACHE/Engines/${ENGINE}.tar.xz"     # ~159 MB
fetch "$TEMPLATE_URL" "$CACHE/Template/${TEMPLATE}.tar.xz"  # ~81 MB
fetch "$GPTK_URL"     "$CACHE/Engines/${GPTK}.tar.xz"       # ~228 MB

# ---------------------------------------------------------------------------
# Step 4 — Assemble the wrapper
# ---------------------------------------------------------------------------

say "Step 4/8 — assembling the wrapper"

if [[ -d "$WRAPPER" && $REBUILD -eq 0 ]]; then
  echo "    $WRAPPER exists — keeping it (pass --rebuild to start over)"
else
  [[ $REBUILD -eq 1 ]] && { warn "--rebuild: deleting $WRAPPER"; rm -rf "$WRAPPER"; }

  # A wrapper is just a directory: the template .app with a Wine engine dropped
  # into Contents/SharedSupport/wine.
  tmp="$(mktemp -d)"
  tar -xf "$CACHE/Template/${TEMPLATE}.tar.xz" -C "$tmp"
  cp -R "$tmp/${TEMPLATE}.app" "$WRAPPER"
  tar -xf "$CACHE/Engines/${ENGINE}.tar.xz" -C "$WRAPPER/Contents/SharedSupport"
  mv "$WRAPPER/Contents/SharedSupport/wswine.bundle" "$WRAPPER/Contents/SharedSupport/wine"
  rm -rf "$tmp"

  echo "    engine: $(cat "$WRAPPER/Contents/SharedSupport/wine/version")"
fi

LAUNCH="$WRAPPER/Contents/MacOS/Sikarugir"

# The launcher is a full CLI, which is why no GUI is needed:
#   WSS-wineprefixcreate   create/refresh the prefix
#   WSS-installer <file>   run a Windows installer inside the wrapper
#   WSS-winecfg            winecfg
#   WSS-winetricks <verb>  winetricks
#   WSS-wineserverkill     kill all wine processes in this wrapper
#   config                 the GUI config app
#   debug                  run and keep logs

# ---------------------------------------------------------------------------
# Step 5 — Create the Wine prefix
# ---------------------------------------------------------------------------

say "Step 5/8 — creating the Wine prefix"

if [[ -d "$WRAPPER/Contents/drive_c/windows" ]]; then
  echo "    prefix already present"
else
  # A wineboot window may flash; that is normal.
  "$LAUNCH" WSS-wineprefixcreate
fi

# You need BOTH Program Files trees: the Steam client is 32-bit, games are
# 64-bit, so this must be a 64-bit prefix with WoW64.
[[ -d "$WRAPPER/Contents/drive_c/Program Files (x86)" ]] \
  || die "Prefix looks wrong: no 'Program Files (x86)'."

# ---------------------------------------------------------------------------
# Step 6 — Graft Apple's D3DMetal onto the engine
# ---------------------------------------------------------------------------

say "Step 6/8 — grafting Apple D3DMetal onto the Wine 10.0 engine"

ENG="$WRAPPER/Contents/SharedSupport/wine"

# D3DMetal talks to Wine through the versioned __wine_unix_call boundary:
#
#   d3d11.dll (106K PE stub) -> __wine_unix_call -> d3d11.so
#                                                     | (symlink)
#                                           libd3dshared.dylib
#                                                     |
#                                           D3DMetal.framework
#
# That is a stable public interface, so Apple's binaries load on Wine 10.0
# unmodified. Detect an existing graft by the stub size: wined3d's d3d11.dll is
# ~438K, D3DMetal's is ~106K.
if [[ -d "$ENG/lib/external/D3DMetal.framework" ]]; then
  echo "    D3DMetal already grafted"
else
  gptk_tmp="$(mktemp -d)"
  # Only two paths are needed out of a 228 MB archive.
  tar -xf "$CACHE/Engines/${GPTK}.tar.xz" -C "$gptk_tmp" \
      "Game Porting Toolkit.app/Contents/Resources/wine/lib/external" \
      "Game Porting Toolkit.app/Contents/Resources/wine/lib/wine/x86_64-windows"
  G="$gptk_tmp/Game Porting Toolkit.app/Contents/Resources/wine"

  [[ -d "$G/lib/external/D3DMetal.framework" ]] \
    || die "D3DMetal.framework missing from the GPTK archive — layout changed?"

  # Keep the wined3d originals so the graft can be reverted.
  mkdir -p "$ENG/wined3d-backup"
  for dll in "${D3DMETAL_PE[@]}"; do
    [[ -f "$ENG/lib/wine/x86_64-windows/$dll" ]] \
      && cp -n "$ENG/lib/wine/x86_64-windows/$dll" "$ENG/wined3d-backup/$dll"
    cp "$G/lib/wine/x86_64-windows/$dll" "$ENG/lib/wine/x86_64-windows/$dll"
  done

  mkdir -p "$ENG/lib/external"
  cp -R "$G/lib/external/D3DMetal.framework" "$ENG/lib/external/"
  cp    "$G/lib/external/libd3dshared.dylib" "$ENG/lib/external/"

  for mod in "${D3DMETAL_UNIX[@]}"; do
    ln -sf ../../external/libd3dshared.dylib "$ENG/lib/wine/x86_64-unix/${mod}.so"
  done

  rm -rf "$gptk_tmp"
  echo "    ${#D3DMETAL_PE[@]} PE stubs, ${#D3DMETAL_UNIX[@]} unix modules, D3DMetal.framework"
  echo "    originals backed up to $ENG/wined3d-backup/"
fi

# ---------------------------------------------------------------------------
# Step 7 — Install the Windows Steam client
# ---------------------------------------------------------------------------

say "Step 7/8 — installing the Windows Steam client"

# This is the WINDOWS client. A native macOS Steam does not help: Windows-only
# games have no macOS depots, so they cannot even be installed by it. You will
# log in again and download games again inside this wrapper.

if [[ -f "$WRAPPER/Contents/drive_c/Program Files (x86)/Steam/steam.exe" ]]; then
  echo "    Steam already installed in the wrapper"
else
  fetch "$STEAM_URL" "$STEAM_SETUP"
  file "$STEAM_SETUP" | grep -q 'PE32 executable' \
    || die "SteamSetup.exe is not a Windows binary — download failed?"

  # SteamSetup.exe is an NSIS installer, so /S runs it unattended and keeps the
  # default path. No wizard, no clicks, no chance of picking a wrong directory.
  # WSS-installer does not forward flags, so call the engine's wine directly;
  # DYLD_FALLBACK_LIBRARY_PATH is what the launcher would normally set up.
  echo "    installing silently (NSIS /S)"
  (
    export WINEPREFIX="$WRAPPER/Contents/SharedSupport/prefix"
    export DYLD_FALLBACK_LIBRARY_PATH="$WRAPPER/Contents/Frameworks:$ENG/lib:$WRAPPER/Contents/Frameworks/GStreamer.framework/Libraries:/usr/lib"
    export WINEDEBUG=-all
    "$ENG/bin/wine" "$STEAM_SETUP" /S >/dev/null 2>&1 || true
  )

  # The installer returns before it has finished writing.
  for _ in $(seq 1 30); do
    [[ -f "$WRAPPER/Contents/drive_c/Program Files (x86)/Steam/steam.exe" ]] && break
    sleep 2
  done

  [[ -f "$WRAPPER/Contents/drive_c/Program Files (x86)/Steam/steam.exe" ]] \
    || die "steam.exe not found after silent install."
fi

# ---------------------------------------------------------------------------
# Step 8 — Configure the wrapper
# ---------------------------------------------------------------------------

say "Step 8/8 — configuring the wrapper (target EXE)"

# All wrapper settings live in Contents/Info.plist, so plutil replaces the GUI.
PLIST="$WRAPPER/Contents/Info.plist"
# Keep the pristine template plist: on a re-run the current file is already modified.
[[ -f "$PLIST.bak" ]] || cp "$PLIST" "$PLIST.bak"

# The grafted DLLs ARE D3DMetal, so the launcher's D3DMETAL flag is not used:
# all it does is point CX_D3DMETALPATH at an engine/d3dmetal folder, which this
# layout does not have. Leave it at 0. DXVK/DXMT must also stay off — either
# would override d3d11.dll and undo the graft. MOLTENVKCX / WINEESYNC /
# WINEMSYNC are already on in the template; leave them alone.
plutil -replace "D3DMETAL" -integer 0 "$PLIST"
plutil -replace "DXVK"     -integer 0 "$PLIST"
plutil -replace "DXMT"     -integer 0 "$PLIST"

# Target EXE. Paths are relative to drive_c (the default is "/nothing.exe").
plutil -replace "Program Name and Path" -string "/Program Files (x86)/Steam/Steam.exe" "$PLIST"

# Suppress two useless installer prompts; Steam needs neither.
plutil -replace "Skip Gecko" -integer 1 "$PLIST"
plutil -replace "Skip Mono"  -integer 1 "$PLIST"

# NOT set on purpose: Program Flags. Old forum posts recommend
# "-allosarches -cef-force-32bit"; -cef-force-32bit no longer exists in
# steam.exe at all, so it is a no-op, not a fix.

# `|| true`: a non-matching grep would abort the script under `set -e`.
plutil -p "$PLIST" | grep -Ei 'D3DMETAL|DXVK|DXMT|Program Name|Skip ' || true

# ---------------------------------------------------------------------------
# Done
# ---------------------------------------------------------------------------

# A stale wineserver would keep the old configuration alive, so kill it before
# launching. Only when one is actually running: otherwise the launcher prints a
# harmless but alarming `ERROR: "lockfile" couldn't be removed.` (on stdout).
if pgrep -qf "$WRAPPER/Contents/SharedSupport/wine/.*wineserver"; then
  "$LAUNCH" WSS-wineserverkill >/dev/null 2>&1 || true
fi

say "Done — launching Steam"

cat <<EOF

  First run takes a few minutes: the 2024 bootstrapper downloads the current
  client (the Steam folder grows ~9 MB -> ~110 MB+). The window may look
  frozen. Then log in.

  Recommended in Steam, both are common crash sources under Wine:
    Settings > Interface  -> disable "Enable GPU accelerated rendering in web views"
    Game Properties       -> disable Steam Overlay

  Launch later with:   open "$WRAPPER"
  Logs / debugging:    "$LAUNCH" debug
                       tail -30 "$WRAPPER/Contents/drive_c/Program Files (x86)/Steam/logs/transport_client.txt"
                       tail -30 "$WRAPPER/Contents/drive_c/Program Files (x86)/Steam/logs/connection_log.txt"

EOF

pause "Ready to launch?"
open "$WRAPPER"
