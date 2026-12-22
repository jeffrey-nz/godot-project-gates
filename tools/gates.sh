#!/bin/bash
# Every gate, in one command. Imports the project (so class_name scripts are registered), checks
# that every script compiles and every file is where the code looks for it, runs the test layers in
# tests/layers, and, when the project has an export_presets.cfg, checks that every path the code
# names is inside the exported pack.
#
#   tools/gates.sh                   every gate, every default layer
#   tools/gates.sh unit scenarios    just those layers (a group name works too)
#   tools/gates.sh --no-assets ...   skip the asset check (a project not ready for it)
#   tools/gates.sh --no-export ...   skip the export check
#   tools/gates.sh -h | --help       this text, and nothing is run
#
#   GODOT=/path/to/godot     the Godot 4 binary (default: `godot`, then `godot4`, on PATH)
#   PROJ=/path/to/project    the project (default: the current folder if it holds a project.godot,
#                            else the first folder above this script that does)
#   PYTHON=python3           the Python 3 for the export check (default: python3, then python)
#   RUNNER=res://tests/run.gd      the project's own test runner instead of the layers (the words
#                                  go to it as they are)
#   RUNNER_ARGS="--fixed-fps 60"   Godot flags for the runner's run only
#   IMPORT_TIMEOUT=180       seconds one import may take before it is stopped and tried again
#   IMPORT_TRIES=2           how many times the import is tried
#
# Exit 0: every gate passed. 1: a gate failed. 2: it could not run (no Godot, no project, an
# unknown layer name).
#
# Why it reads the output as well as the exit code: a SCRIPT ERROR inside a layer ends that layer's
# run() where it happened. The checks after it never run, nothing counts as failed, and the summary
# says PASS. So any script error fails the run. The log goes to a temp file and is removed. Godot's
# stdin is /dev/null: after a script error a headless Godot can wait at the debugger prompt for ever.
set -uo pipefail
for a in "$@"; do case "$a" in -h|--help) sed -n '2,29p' "$0"; exit 0 ;; esac; done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [ -z "${PROJ:-}" ]; then
  if [ -f "$PWD/project.godot" ]; then
    PROJ="$PWD"
  else
    _d="$HERE"
    while [ "$_d" != "/" ] && [ "$_d" != "." ] && [ -n "$_d" ]; do
      _up="$(dirname "$_d")"
      [ "$_up" = "$_d" ] && break
      _d="$_up"
      if [ -f "$_d/project.godot" ]; then PROJ="$_d"; break; fi
    done
    unset _d _up
  fi
fi
if [ -z "${PROJ:-}" ] || [ ! -f "$PROJ/project.godot" ]; then
  echo "no project.godot found; run from the project's folder or set PROJ=/path/to/project" >&2
  exit 2
fi
if [ -z "${GODOT:-}" ]; then
  for cand in godot godot4; do
    if command -v "$cand" >/dev/null 2>&1; then GODOT="$(command -v "$cand")"; break; fi
  done
fi
if [ -z "${GODOT:-}" ]; then
  echo "no Godot found; set GODOT=/path/to/godot" >&2
  exit 2
fi

ASSETS=1
EXPORT=1
ARGS=()
for a in "$@"; do
  case "$a" in
    --no-assets) ASSETS=0 ;;
    --no-export) EXPORT=0 ;;
    *) ARGS+=("$a") ;;
  esac
done
ADDON="res://addons/project_gates"
RUN="${RUNNER:-$ADDON/run_tests.gd}"
read -r -a RARGS <<< "${RUNNER_ARGS:-}"
IMPORT_TIMEOUT="${IMPORT_TIMEOUT:-180}"
IMPORT_TRIES="${IMPORT_TRIES:-2}"

# The first import of a fresh project can hang: give it a time limit and try again.
try=0
while [ "$try" -lt "$IMPORT_TRIES" ]; do
  try=$((try + 1))
  "$GODOT" --headless --path "$PROJ" --import < /dev/null >/dev/null 2>&1 &
  pid=$!
  waited=0
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$waited" -ge "$IMPORT_TIMEOUT" ]; then
      kill -9 "$pid" 2>/dev/null
      echo "the import did not finish in ${IMPORT_TIMEOUT} s (try $try of $IMPORT_TRIES)" >&2
      waited=-1
      break
    fi
    sleep 1
    waited=$((waited + 1))
  done
  wait "$pid" 2>/dev/null
  [ "$waited" -ge 0 ] && break
done

"$GODOT" --headless --path "$PROJ" --script "$ADDON/check_scripts.gd" < /dev/null || exit 1
if [ "$ASSETS" = 1 ]; then
  "$GODOT" --headless --path "$PROJ" --script "$ADDON/check_assets.gd" < /dev/null || exit 1
fi
log="$(mktemp "${TMPDIR:-/tmp}/project-gates.XXXXXX")"
"$GODOT" --headless ${RARGS[@]+"${RARGS[@]}"} --path "$PROJ" --script "$RUN" -- ${ARGS[@]+"${ARGS[@]}"} < /dev/null 2>&1 | tee "$log"
status=${PIPESTATUS[0]}
if grep -q "SCRIPT ERROR" "$log"; then
  echo "FAIL  a script error stopped a layer part-way (above); its later checks never ran"
  status=1
fi
rm -f "$log"
[ "$status" = 0 ] || exit "$status"

if [ "$EXPORT" = 1 ] && [ -f "$PROJ/export_presets.cfg" ]; then
  PY=""
  for cand in "${PYTHON:-}" python3 python; do
    [ -n "$cand" ] || continue
    if "$cand" -c "import sys; sys.exit(0 if sys.version_info[0] == 3 else 1)" >/dev/null 2>&1; then PY="$cand"; break; fi
  done
  if [ -z "$PY" ]; then
    echo "the project has an export_presets.cfg and no Python 3 was found for the export check; set PYTHON=, or pass --no-export" >&2
    exit 2
  fi
  GODOT="$GODOT" "$PY" "$HERE/check_export.py" --project "$PROJ" || exit $?
fi
exit 0
