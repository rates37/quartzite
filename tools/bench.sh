#!/usr/bin/env bash
# Times the four loops of working on quartzite and prints one Markdown table:
#
#   1. dune build with nothing to do
#   2. dune runtest --force
#   3. quartzite check on board_tour, per board
#   4. a full Quartus compile of board_tour, per board
#
# Then it builds and tests the whole tree once more from an empty build directory with
# the dune cache off, under --trace-file, and lists the ten processes that ran longest.
# The trace shows linking a test runner and running it as separate processes.
#
# Run it from anywhere in the repository:
#
#     tools/bench.sh              everything, including a Quartus compile per board
#     tools/bench.sh -no-quartus  only the dune rows and the trace

set -u

usage() {
  echo "usage: tools/bench.sh [-no-quartus]" >&2
  exit 2
}

quartus=true
case "${1:-}" in
  "") ;;
  -no-quartus) quartus=false ;;
  *) usage ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root" || exit 1

# Under WSL, a checkout on a Windows drive (/mnt/...) cannot hold dune's build directory
# from dune 3.25 on: dune opens a Unix socket in _build, and those drives do not support
# Unix sockets. In that case, build in a directory on the Linux file system, named from
# a hash of the checkout's path. An existing _build or DUNE_BUILD_DIR takes precedence.
if [ -z "${DUNE_BUILD_DIR:-}" ] && [ ! -e _build ] && [[ "$root" == /mnt/* ]]; then
  DUNE_BUILD_DIR="$HOME/.cache/dune/$(printf '%s' "$root" | sha256sum | cut -c1-12)"
  export DUNE_BUILD_DIR
fi
build_dir=${DUNE_BUILD_DIR:-$root/_build}

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT

rows=()

# Runs a command with its output in a log, and adds a table row with its wall clock,
# user and system time.
measure() {
  local label=$1
  shift
  local log="$scratch/log" status
  echo "timing: $label" >&2
  local TIMEFORMAT='%R %U %S'
  { time "$@" >"$log" 2>&1; } 2>"$scratch/time"
  status=$?
  read -r real user sys <"$scratch/time"
  local result=ok
  [ "$status" -eq 0 ] || result="exit $status"
  rows+=("| $label | $(seconds "$real") | $(seconds "$user") | $(seconds "$sys") | $result |")
}

seconds() {
  awk -v s="$1" 'BEGIN {
    if (s >= 60) printf "%d min %d s", s / 60, s % 60
    else if (s >= 10) printf "%d s", s
    else printf "%.1f s", s }'
}

echo "building once so the timed build has nothing to do" >&2
dune build 2>/dev/null

measure '`dune build`, nothing to do' dune build
measure '`dune runtest --force`' dune runtest --force

if $quartus; then
  boards=$(dune exec bin/main.exe -- boards 2>/dev/null | sed -n 's/^\([a-z0-9_]*\): .*/\1/p')
  main="$build_dir/default/examples/common/board_tour/main.exe"
  cli="$build_dir/default/bin/main.exe"
  for board in $boards; do
    # The directory 'make compile BOARD=...' uses. It is in the source tree, so a Windows
    # Quartus driven from WSL can read it when the checkout is on a Windows drive.
    dir="$root/examples/common/board_tour/build/$board"
    BOARD=$board dune build examples/common/board_tour/main.exe 2>/dev/null
    "$main" -project board_tour -emit-project "$dir" >/dev/null 2>&1
    measure "\`quartzite check\`, board_tour, $board" \
      "$cli" check -dir "$dir" -project board_tour
    measure "full compile, board_tour, $board" \
      "$main" -project board_tour -emit-project "$dir" -compile -force
  done
fi

trace="$scratch/trace"
measure '`dune runtest` from an empty build directory, cache off' \
  env DUNE_BUILD_DIR="$scratch/build" DUNE_CACHE=disabled \
  dune build @runtest --trace-file "$trace"

echo
echo "| Command | Wall clock | User | System | Result |"
echo "| --- | --- | --- | --- | --- |"
printf '%s\n' "${rows[@]}"
echo
echo "The ten processes that ran longest in the last row:"
echo
dune trace cat --trace-file "$trace" | python3 -c '
import json, re, sys

def where(dir):
    # Strip the build or sandbox directory, leaving the path in the source tree.
    return re.sub(r"^.*?/default/?", "", dir) or "."

rows = []
for line in sys.stdin:
    e = json.loads(line)
    if e.get("cat") != "process" or e.get("name") != "finish":
        continue
    a = e["args"]
    args = a["process_args"]
    prog = a["prog"].rsplit("/", 1)[-1]
    if prog == "inline-test-runner.exe":
        what = "run the inline tests in " + where(a["dir"])
    elif "-o" in args:
        out = args[args.index("-o") + 1]
        verb = "link" if out.endswith(".exe") else "compile"
        what = "%s %s (%s)" % (verb, out, prog)
    else:
        what = "%s in %s" % (prog, where(a["dir"]))
    rows.append((e["dur"], what))

rows.sort(reverse=True)
print("| Process | Seconds |")
print("| --- | --- |")
for dur, what in rows[:10]:
    print("| %s | %.1f |" % (what, dur))
'
