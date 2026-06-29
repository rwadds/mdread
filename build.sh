#!/usr/bin/env bash
#
# build.sh — clean and/or build mdread via Xcode.
#
# Usage:
#   ./build.sh --clean            # clean Debug AND Release build products only
#   ./build.sh --release          # build the Release configuration only
#   ./build.sh --debug            # build the Debug configuration only
#   ./build.sh --clean --release  # clean everything, then build Release
#
set -euo pipefail

# Always operate from the directory that holds the .xcodeproj, regardless of
# where the script is invoked from.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

PROJECT="mdread.xcodeproj"
SCHEME="mdread"

usage() {
  cat <<'EOF'
Usage: ./build.sh [--clean] [--release] [--debug]

  --clean     Clean both Debug and Release build products (no build)
  --release   Build the Release configuration
  --debug     Build the Debug configuration

Examples:
  ./build.sh --clean             # clean Debug + Release only
  ./build.sh --release           # build Release only
  ./build.sh --clean --release   # clean everything, then build Release
EOF
}

do_clean=false
build_configs=()

if [[ $# -eq 0 ]]; then
  usage
  exit 1
fi

for arg in "$@"; do
  case "$arg" in
    --clean)    do_clean=true ;;
    --release)  build_configs+=("Release") ;;
    --debug)    build_configs+=("Debug") ;;
    -h|--help)  usage; exit 0 ;;
    *)          echo "Unknown argument: $arg" >&2; usage; exit 1 ;;
  esac
done

# Clean cleans BOTH configurations and nothing else.
if $do_clean; then
  for cfg in Debug Release; do
    echo "==> Cleaning ${SCHEME} (${cfg})"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$cfg" clean
  done
fi

# Build only the explicitly requested configuration(s).
if [[ ${#build_configs[@]} -gt 0 ]]; then
  for cfg in "${build_configs[@]}"; do
    echo "==> Building ${SCHEME} (${cfg})"
    xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$cfg" build

    app_path="$(
      xcodebuild -project "$PROJECT" -scheme "$SCHEME" -configuration "$cfg" \
        -showBuildSettings 2>/dev/null \
        | awk -F' = ' '/ BUILT_PRODUCTS_DIR /{print $2}'
    )/${SCHEME}.app"

    echo "==> Build succeeded (${cfg})"
    echo "    ${app_path}"
  done
fi
