#!/usr/bin/env bash
set -euo pipefail
#
# Spectacle 2: build the Debug app, install it as ~/Applications/Spectacle 2 Debug.app and launch it.
#
# Usage: bash scripts/run.sh <build-number> <commit-date>
#
#   git rev-list --count HEAD                            # prints e.g. 812
#   git log -1 --format=%cI                              # prints e.g. 2026-12-08T16:55:11+08:00
#   bash scripts/run.sh 812 2026-12-08T16:55:11+08:00    # then, as its own command
#
# or in one line: bash scripts/run.sh "$(git rev-list --count HEAD)" "$(git log -1 --format=%cI)"
#
# The build number and commit date come in as arguments, so the script itself never runs git.
# A sandboxed caller that refuses git on the same command line as a build and file writes can
# read both values with git in one call, then pass them to this script as literals in the next.

# Spectacle 2 — local debug build. Per the dragon-mac-ops convention the debug build gets its
# OWN identity ("Spectacle 2 Debug" / a .debug bundle id) so its TCC (Accessibility) grant and
# settings never collide with an installed release copy (brew install --cask ...).
APP_NAME="Spectacle 2 Debug"
BIN_NAME="Spectacle2"                 # SwiftPM product name (what `swift build` produces)
# The executable *inside* the bundle is renamed to match the app, so Activity Monitor, `ps`, and
# the pkill below can tell this build apart from the installed release copy — both used to be
# called "Spectacle2", which meant this script's pkill also killed the user's release app.
EXEC_NAME="Spectacle 2 Debug"
DEBUG_ID="com.dragonapp.spectacle-2.debug"
# TCC binds a grant to the bundle id plus the designated requirement. Ad-hoc, that requirement is
# the cdhash, so every rebuild is a new app and Accessibility must be granted again. Signed with a
# stable self-signed certificate it is "this identifier + this certificate", which survives
# rebuilds and reinstalls. "ClipMenu Dev" is the one shared Debug signing identity of the Dragon
# apps (clipmenu-2 and ice-2 sign with it too); the bundle id keeps each app's grant separate.
# This script never falls back to ad-hoc.
SIGN_IDENTITY="ClipMenu Dev"
# Where the bundle inputs are READ from. DragonKit CONFORMANCE §R16 puts Info.plist and
# AppIcon.icns in App/ at the repo root — capital A, in every Dragon app whatever builds it —
# while Package.swift stays here. One variable rather than the path repeated at each read: the
# two files moved together and the next thing §R16 adds (an entitlements file) will be read from
# the same place. release.yml passes the same directory to dragon-release-ci as
# swiftpm_bundle_inputs_directory, so the debug bundle and the released one are assembled from
# exactly these files.
INPUTS="App"

# Run from the repository root. The script doesn't cd there itself: a sandboxed caller has to see
# which checkout swift build builds, and a directory computed at run time hides that.
if [[ ! -f Package.swift || ! -f scripts/run.sh || ! -d "$INPUTS" ]]; then
  echo "error: run this from the repository root: bash scripts/run.sh …" >&2
  exit 2
fi

if [[ $# -ne 2 ]]; then
  echo "usage: bash scripts/run.sh <build-number> <commit-date>" >&2
  echo "       the commit count and the commit's ISO 8601 date; see the Usage note at the top." >&2
  exit 2
fi
BUILD="$1"
COMMIT_DATE="$2"
if [[ ! "$BUILD" =~ ^[0-9]+$ ]]; then
  echo "error: build number must be the git commit count, got '$BUILD'." >&2
  exit 2
fi
# The whole of git's %cI form: 2026-12-08T16:55:11+08:00, or Z for UTC.
commit_date_form='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(Z|[+-][0-9]{2}:[0-9]{2})$'
if [[ ! "$COMMIT_DATE" =~ $commit_date_form ]]; then
  echo "error: commit date must be the commit's ISO 8601 timestamp (git log -1 --format=%cI), got '$COMMIT_DATE'." >&2
  exit 2
fi

# The install goes under $HOME, so an empty or relative HOME must not turn it into /Applications
# or a path under the checkout, a . or .. component (/Users/..) could climb out of it, and a
# symlinked ~/Applications could point anywhere. The install step also refuses a folder that is
# /Applications under another name.
absolute_path_form='^[/][^/]'
if [[ ! "$HOME" =~ $absolute_path_form ]]; then
  echo "error: HOME must be set to an absolute path." >&2
  exit 2
fi
dot_component_form='(^|[/])[.][.]?([/]|$)'
if [[ "$HOME" =~ $dot_component_form ]]; then
  echo "error: HOME must not hold a . or .. path component." >&2
  exit 2
fi
if [[ -L "$HOME/Applications" ]]; then
  echo "error: refusing to install through a symlinked Applications folder." >&2
  exit 2
fi

# Checked before the build so a missing identity fails fast. No -v: a self-signed certificate is
# not trusted for code signing by default, codesign still signs with it, and -v would hide it.
# Captured first, not piped into grep -q: grep would exit on the first match, and under pipefail
# the SIGPIPE that gives security would read as "identity missing".
identities=$(security find-identity -p codesigning 2>/dev/null || true)
if [[ "$identities" != *"\"$SIGN_IDENTITY\""* ]]; then
  echo "error: code-signing identity '$SIGN_IDENTITY' not found in the keychain." >&2
  echo "       Import the shared '$SIGN_IDENTITY' certificate and its key. This script never signs" >&2
  echo "       ad-hoc, because an ad-hoc build loses its Accessibility grant on every rebuild." >&2
  exit 1
fi

swift build -c debug
BIN_DIR="$(swift build -c debug --show-bin-path)"

APP="$BIN_DIR/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/$BIN_NAME" "$APP/Contents/MacOS/$EXEC_NAME"
cp "$INPUTS/Info.plist" "$APP/Contents/Info.plist"

# Re-id the main bundle to the .debug identity so it runs safely beside an installed release.
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $DEBUG_ID" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleName $APP_NAME" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $APP_NAME" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleDisplayName string $APP_NAME" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleExecutable $EXEC_NAME" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string $EXEC_NAME" "$APP/Contents/Info.plist"

# Build number = git commit count (monotonic, passed in as the first argument) so About shows a
# real per-build number.
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $BUILD" "$APP/Contents/Info.plist"

# The commit's own timestamp (the second argument), stamped beside the build number so both halves
# of About's version line describe the SAME commit: `v2.4.2 (762) · 2026-Aug-08 05:17:28 UTC`.
# DragonAbout reads this key and shows no timestamp at all when it is missing — there is
# deliberately no fallback to the executable's mtime, which is what the line used to mean and what
# drifted.
/usr/libexec/PlistBuddy -c "Set :DragonCommitDate $COMMIT_DATE" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :DragonCommitDate string $COMMIT_DATE" "$APP/Contents/Info.plist"

# The version field stays the numeric candidate for the next public release. This script used to
# append " (Debug)" to it, reasoning that the version is what gets read off a screenshot — right
# problem, wrong field. MAC-APP-RELEASE-LIFECYCLE.md makes CFBundleShortVersionString the sole
# source of truth for the app's semantic version and forbids a channel label inside it; release.yml
# runs with `assert_tag_matches_plist: true`, so that field is exactly what a `vX.Y.Z` tag is
# compared against. Assert it rather than trust it: clipmenu-2 and ice-2 had grown the same
# mutation, so the shape is one a debug script drifts back into.
SHORT=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")
if [[ ! "$SHORT" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "error: CFBundleShortVersionString must be a numeric X.Y.Z candidate, got '$SHORT'" >&2
  exit 1
fi

# The word "Debug" lives here instead, as build-channel metadata. DragonAbout (kit 3.3.0+) reads
# this key and renders "v$SHORT Debug ($BUILD)", so the build is still identifiable from a
# screenshot or a bug report — what the version mutation above was reaching for — without the
# version field ever carrying a non-numeric value.
/usr/libexec/PlistBuddy -c "Set :DragonBuildChannel Debug" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :DragonBuildChannel string Debug" "$APP/Contents/Info.plist"

# Belt and braces with AppDelegate's `isDebugBuild()` guard, which withholds the menu's route into
# Sparkle: this makes the plist say so too, so no scheduled check against the production appcast
# can start even if that guard is ever removed. The repo Info.plist already ships false; stamped
# unconditionally so the guarantee does not depend on it staying that way.
/usr/libexec/PlistBuddy -c "Set :SUEnableAutomaticChecks false" "$APP/Contents/Info.plist" 2>/dev/null \
  || /usr/libexec/PlistBuddy -c "Add :SUEnableAutomaticChecks bool false" "$APP/Contents/Info.plist"

# And drop the production feed outright — this, not the toggle above, is what makes the remaining
# routes inert, and it is the one that closes the Updates *pane*. The pane stays in the sidebar
# because its position is DragonKit canon (CONFORMANCE §R9), so removing it is not on the table;
# instead it is disarmed at the data layer. `DragonUpdater` builds its `SPUUpdater` lazily and does
# `try instance.start()` (DragonKitUpdates/Updates.swift:144-166), which throws with no feed, so the
# property stays nil — `canCheckForUpdates` is `updater?.canCheckForUpdates ?? false` (:184) and the
# pane's button is `.disabled(!updater.canCheckForUpdates)` (:248). Toggle, button and menu item all
# go dead. yahoo-keykey-2 and ice-2 arrived at this independently; it is now the Dragon standard.
/usr/libexec/PlistBuddy -c "Delete :SUFeedURL" "$APP/Contents/Info.plist" 2>/dev/null || true

# Copy every SwiftPM resource bundle into Contents/Resources: DragonKit_DragonKit.bundle (the kit's
# strings) AND Spectacle2_Spectacle2.bundle (the app's own strings, resolved at runtime via
# LocalizationManager.appStringsBundle = AppResources.stringsBundle). Both lookups, and SwiftPM's
# own Bundle.module, check Bundle.main.resourceURL first; next to the binary they found nothing and
# the app trapped at launch.
cp -R "$BIN_DIR"/*.bundle "$APP/Contents/Resources/" 2>/dev/null || true

# App icon: CFBundleIconFile = "AppIcon" → macOS reads Contents/Resources/AppIcon.icns.
# The checked-in .icns is the build's input and lives in App/ with the plist (§R16); Icon/ holds
# the SOURCE ART that generates it (AppIcon-1024.png, make-appicon.swift) and is not a bundle
# input, so it did not move.
cp "$INPUTS/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

# Embed Sparkle.framework (linked by DragonKitUpdates) so the relocated .app finds it at
# runtime — SwiftPM otherwise leaves it in the artifacts dir, which the moved app can't reach.
# Without it the app dies at launch, so a missing framework stops here, before the installed
# copy is replaced.
SPARKLE_FW=$(find "$PWD/.build" -type d -name 'Sparkle.framework' -path '*macos*' -print -quit 2>/dev/null || true)
if [[ -z "$SPARKLE_FW" ]]; then
  echo "error: Sparkle.framework not found under .build; the app cannot launch without it." >&2
  exit 1
fi
cp -R "$SPARKLE_FW" "$APP/Contents/Frameworks/"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$EXEC_NAME" 2>/dev/null || true

# Always the stable identity, so the designated requirement (and with it every TCC grant) is the
# same for every build. Deep: the bundle carries Sparkle.framework. A failure stops the script.
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP"
echo "Signed with '$SIGN_IDENTITY' (grants persist across rebuilds)."

# Every running copy, wherever it was started from (an older install, a build folder), found by its
# exact process name "Spectacle 2 Debug", so the installed release (process "Spectacle2") is never
# touched. The guards keep the pkill and rm -rf below from ever naming a non-Debug bundle.
if [[ "$APP_NAME" != "Spectacle 2 Debug" || "$EXEC_NAME" != "Spectacle 2 Debug" ]]; then
  echo "error: refusing to stop or replace a non-Debug name: $APP_NAME / $EXEC_NAME" >&2
  exit 1
fi
if [[ "$DEBUG_ID" != "com.dragonapp.spectacle-2.debug" ]]; then
  echo "error: refusing to stop or replace a non-Debug bundle id: $DEBUG_ID" >&2
  exit 1
fi
echo "==> Quitting any running ${APP_NAME}…"
if pgrep -x "$EXEC_NAME" >/dev/null; then
  pkill -x "$EXEC_NAME" || true
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    pgrep -x "$EXEC_NAME" >/dev/null || break
    sleep 0.5
  done
  pkill -9 -x "$EXEC_NAME" 2>/dev/null || true
fi

# Installed like any other app: the previous copy is deleted outright (no backup), then the freshly
# signed bundle is copied in. ditto keeps the signature intact. It goes in the user's own
# ~/Applications, which needs no admin rights, apart from the release copy in /Applications.
INSTALLED="$HOME/Applications/$APP_NAME.app"
echo "==> Installing $INSTALLED"
mkdir -p "$HOME/Applications"
if [[ "$HOME/Applications" -ef /Applications ]]; then
  echo "error: HOME/Applications resolves to the system Applications folder; refusing to install there." >&2
  exit 2
fi
# Only ever replace a previous Debug copy: whatever sits at this path must carry the Debug id.
if [[ -e "$INSTALLED" ]]; then
  installed_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INSTALLED/Contents/Info.plist" 2>/dev/null || true)
  if [[ "$installed_id" != "$DEBUG_ID" ]]; then
    echo "error: $INSTALLED has bundle id '$installed_id', not '$DEBUG_ID'; refusing to replace it." >&2
    exit 1
  fi
fi
rm -rf "$INSTALLED"
ditto "$APP" "$INSTALLED"
APP="$INSTALLED"
# -n forces a new instance of the bundle at exactly this path, rather than letting LaunchServices
# resolve the .debug id to some other copy it has seen.
open -n "$INSTALLED"

# Never report success without showing the identity actually shipped in the bundle.
PLIST="$APP/Contents/Info.plist"
echo
echo "Launched \"$APP_NAME\""
echo "  id:          $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$PLIST")"
echo "  name:        $(/usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$PLIST")"
echo "  displayName: $(/usr/libexec/PlistBuddy -c 'Print :CFBundleDisplayName' "$PLIST")"
echo "  version:     $(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
echo "  build:       $(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
echo "  commit date: $(/usr/libexec/PlistBuddy -c 'Print :DragonCommitDate' "$PLIST")"
echo "  channel:     $(/usr/libexec/PlistBuddy -c 'Print :DragonBuildChannel' "$PLIST")"
echo "  executable:  $(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$PLIST")"
if codesign --verify --deep --strict "$APP" 2>/dev/null; then
  echo "  signature:   OK"
else
  echo "  signature:   FAILED"
fi
echo "  requirement: $(codesign -d -r - "$APP" 2>&1 | sed -n 's/^designated => //p')"
echo "  path:        $APP"
echo
echo "Accessibility must be granted to \"$APP_NAME\" separately from the installed release copy."
