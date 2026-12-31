#!/usr/bin/env bash
#
# Deletes the compiled objects of the targets that import Ghostty from a SwiftPM scratch folder, ahead
# of `swift test`: drop-ghostty-objects.sh SCRATCH
#
# SwiftPM can keep its build when the link to the Ghostty artifact moves to another one, and test the
# library the link named before. With the objects gone it compiles the two targets against the header
# the link names now, and links again. Linking alone would not do, since the objects hold the struct
# layouts of the header they were compiled from.
#
# The targets' folders stay, since the build fails without the output-file-map.json each one holds.

set -euo pipefail

scratch="$1"

[[ -e "$scratch" ]] || exit 0

# The build folders of every target and dependency. A scratch folder with none holds no build.
# -H follows a scratch folder that is itself a link.
folders="$(find -H "$scratch" -mindepth 1 \
  \( -name checkouts -o -name repositories -o -name artifacts -o -name index-build \) -prune \
  -o -type d -name '*.build' -print)"

[[ -n "$folders" ]] || exit 0

targets=()
suffixed=""
while IFS= read -r folder; do
  case "${folder##*/}" in
    TerminalSurface.build | TerminalSurfaceTests.build) targets+=("$folder") ;;
    TerminalSurface-*.build | TerminalSurfaceTests-*.build) suffixed="$folder" ;;
  esac
done <<<"$folders"

# SwiftPM's other build system names a target's folder with a suffix, and keeps its objects elsewhere.
if [[ -n "$suffixed" || ${#targets[@]} -eq 0 ]]; then
  echo "error: the build layout changed, so this step no longer protects the run from a stale Ghostty." >&2
  echo "$scratch holds a build, but not under TerminalSurface.build and TerminalSurfaceTests.build alone." >&2
  echo "Update $0 for the new layout. A layout left by another toolchain goes away with the folder." >&2
  exit 1
fi

find "${targets[@]}" -type f -name '*.o' -delete
