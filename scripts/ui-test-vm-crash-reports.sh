#!/usr/bin/env bash
#
# Looks after the UI test VM's crash reports on each side of one run.
#
# macOS may write no report for a crash of a process that already has 25 of one kind in the reports
# folder. So the old ones move out before the run, and are kept. Those in subfolders do not count, and stay.
#
# macOS also changes old reports long after it writes them, which moves their modification time. So a
# run's own reports are picked by when each file was created.
#
# Usage: ui-test-vm-crash-reports.sh set-aside <reports folder> <folder to keep them in>
#        ui-test-vm-crash-reports.sh collect <reports folder> <marker made at the run's start> <destination>
#
# The VM's system bash 3.2 runs this script.

set -euo pipefail

# Fails when an old report stays behind, since a crash in this run could then go unreported.
set_aside() {
  local reports="$1" kept="$2" old report folder left=0

  [[ -d "$reports" ]] || return 0
  old="$(find "$reports" -maxdepth 1 -type f -name '*.ips')"
  [[ -n "$old" ]] || return 0

  # A folder for each run, so no kept report is overwritten by a later one of the same name.
  mkdir -p "$kept"
  folder="$(mktemp -d "$kept/$(date +%Y%m%d-%H%M%S).XXXXXX")"
  echo "Moving the VM's old crash reports to $folder."

  # macOS retires reports on its own, so one that is gone by now is not a failure.
  while IFS= read -r report; do
    mv "$report" "$folder/" || true

    if [[ -e "$report" ]]; then
      left=$((left + 1))
    fi
  done <<<"$old"

  if [[ "$left" -gt 0 ]]; then
    echo "error: could not move $left old crash reports out of $reports." >&2
    return 1
  fi
}

collect() {
  local reports="$1" marker="$2" destination="$3" report

  [[ -d "$reports" ]] || return 0
  find "$reports" -type f -name '*.ips' -newerBm "$marker" | while IFS= read -r report; do
    mkdir -p "$destination"
    cp "$report" "$destination/"
  done
}

case "${1:-}" in
  set-aside) set_aside "$2" "$3" ;;
  collect) collect "$2" "$3" "$4" ;;
  *)
    echo "error: expected set-aside or collect, not '${1:-}'." >&2
    exit 2
    ;;
esac
