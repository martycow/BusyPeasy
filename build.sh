#!/bin/zsh
# BusyPeasy: build, test, install.
#
#   ./build.sh gen              regenerate BusyPeasy.xcodeproj (XcodeGen)
#   ./build.sh build            Debug build (fast check that everything compiles)
#   ./build.sh test             unit tests
#   ./build.sh app [--install]  Release build; --install copies it to /Applications and launches it
#   ./build.sh sheet [dir]      draw every widget at every size into PNG sheets (default: build/sheets)
#   ./build.sh shots [names]    save a picture of each section of the window into build/shots
#   ./build.sh clean            remove build/
#
# DD=<path> overrides the DerivedData folder (use a separate one per parallel build).
set -euo pipefail
cd "$(dirname "$0")"
[ -d /Applications/Xcode.app ] && export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

PROJECT=BusyPeasy.xcodeproj
SCHEME=BusyPeasy
DD="${DD:-build/DerivedData}"
APP_NAME="BusyPeasy"
mkdir -p build
# BP_LANG=en (or ru) runs sheet and shots in that language, whatever the system language is.
LANGARGS=()
[ -n "${BP_LANG:-}" ] && LANGARGS=(-AppleLanguages "($BP_LANG)")

tmo() {
  local limit=$1; shift
  perl -e 'my $l = shift; my $pid = fork(); if ($pid == 0) { exec @ARGV or exit 127 } $SIG{ALRM} = sub { print STDERR "TIMEOUT after ${l}s: $ARGV[0]\n"; kill "TERM", $pid; sleep 3; kill "KILL", $pid; exit 124 }; alarm $l; waitpid($pid, 0); exit($? >> 8)' "$limit" "$@"
}

gen() { xcodegen generate --quiet; }

XCB=(xcodebuild -project "$PROJECT" -scheme "$SCHEME" -derivedDataPath "$DD")
ok_log() { grep -q "$2" "$1" || { echo "FAILED: no '$2' in $1"; grep -E "error:|TIMEOUT" "$1" | sort -u | head -40; return 1; }; }

cmd_build() {
  gen
  local log="build/$(basename "$DD")-debug.log"
  tmo 900 $XCB -destination 'platform=macOS' -configuration Debug CODE_SIGN_IDENTITY=- build > "$log" 2>&1 || true
  grep -E "error:|\*\* BUILD" "$log" | sed -E 's#^/Users/[^ ]*/BusyPeasy/##' | sort -u | head -60
  ok_log "$log" "BUILD SUCCEEDED"
}

cmd_test() {
  gen
  local log="build/$(basename "$DD")-test.log"
  tmo 900 $XCB -destination 'platform=macOS' -configuration Debug CODE_SIGN_IDENTITY=- -testLanguage ru -testRegion RU test > "$log" 2>&1 || true
  grep -E "error:|\*\* TEST|Executed [0-9]+ tests|failed -|✘|recorded an issue|Test run with" "$log" | sed -E 's#^/Users/[^ ]*/BusyPeasy/##' | sort -u | head -60
  ok_log "$log" "TEST SUCCEEDED"
}

cmd_app() {
  gen
  tmo 900 $XCB -destination 'platform=macOS' -configuration Release build > build/release.log 2>&1 || true
  grep -E "error:|\*\* BUILD" build/release.log | sort -u | head -40
  ok_log build/release.log "BUILD SUCCEEDED"
  local app="$DD/Build/Products/Release/$APP_NAME.app"
  [ -d "$app" ] || { echo "build failed, see build/release.log"; exit 1; }
  tmo 60 codesign --verify --deep --strict "$app" && echo "signature ok"
  echo "Built $app"
  if [[ "${1:-}" == "--install" ]]; then
    pkill -x "$APP_NAME" 2>/dev/null || true
    sleep 1
    rm -rf "/Applications/$APP_NAME.app"
    ditto "$app" "/Applications/$APP_NAME.app"
    open "/Applications/$APP_NAME.app"
    echo "Installed and launched /Applications/$APP_NAME.app"
  fi
}

# Runs the Debug app headless: it draws all widgets with sample data and quits.
cmd_sheet() {
  local out="${1:-$PWD/build/sheets}"
  [[ "$out" = /* ]] || out="$PWD/$out"
  mkdir -p "$out"
  local app="$DD/Build/Products/Debug/$APP_NAME.app/Contents/MacOS/$APP_NAME"
  [ -x "$app" ] || cmd_build
  tmo 120 "$app" --sheet "$out" "${LANGARGS[@]}"
}

# Runs the Debug app, saves a picture of each section of the window, quits. Optional: section names (screen widgets editor lights …).
cmd_shots() {
  local out="$PWD/build/shots"
  mkdir -p "$out"
  local app="$DD/Build/Products/Debug/$APP_NAME.app/Contents/MacOS/$APP_NAME"
  [ -x "$app" ] || cmd_build
  caffeinate -u -t 3 &
  BUSYPEASY_NO_SEND=1 tmo 180 "$app" --shots "$out" "$@" "${LANGARGS[@]}" 2>/dev/null | grep -E "saved|no window|renders in" || true
}

case "${1:-}" in
  gen) gen ;;
  shots) shift; cmd_shots "$@" ;;
  build) cmd_build ;;
  test) cmd_test ;;
  app) cmd_app "${2:-}" ;;
  sheet) cmd_sheet "${2:-}" ;;
  clean) rm -rf build ;;
  *) sed -n '2,12p' "$0" ;;
esac
