#!/usr/bin/env bash
# Runs the action's shell steps (run.sh) the way action.yml calls them, on the scrapeoff App Store example, in a
# throwaway git repository with a local "remote", and checks outputs, summary, badge commit and the baseline gate.
# Usage: tests/local.sh <scrapeoff source folder>   (needs network: the example reads the public App Store; ~1 min)
set -euo pipefail

SRC="$(cd "${1:?usage: tests/local.sh <scrapeoff source folder>}" && pwd)"
ACTION="$(cd "$(dirname "$0")/.." && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fails=0

# Run one action step, with the STATE_* values earlier steps left in $GITHUB_ENV (the runner does this on GitHub).
step() { (set -a; . "$GITHUB_ENV"; set +a; bash "$ACTION/run.sh" "$@"); }
# Print a pass/fail line and count failures.
expect() { if eval "$2"; then echo "PASS $1"; else echo "FAIL $1"; fails=$((fails + 1)); fi; }

python3 -m venv "$T/venv"
export PATH="$T/venv/bin:$PATH"
git init --quiet --bare "$T/remote.git"
git clone --quiet "$T/remote.git" "$T/repo" 2>/dev/null
cp -r "$SRC/examples/app-store" "$T/repo/bench"
cd "$T/repo"
git -c user.name=t -c user.email=t@example.com commit --quiet --allow-empty -m init
git -c user.name=t -c user.email=t@example.com add bench && git -c user.name=t -c user.email=t@example.com commit --quiet -m bench
git push --quiet -u origin HEAD 2>/dev/null

export GITHUB_OUTPUT="$T/output" GITHUB_ENV="$T/env" GITHUB_STEP_SUMMARY="$T/summary"
: > "$GITHUB_OUTPUT"; : > "$GITHUB_ENV"; : > "$GITHUB_STEP_SUMMARY"
export INPUT_OUT=scrapeoff-report INPUT_CONFIG=bench/scrapeoff.toml INPUT_MAX_COST=1
export INPUT_BASELINE=bench/baseline.json INPUT_MIN_GRADE=B INPUT_BADGE_DIR=bench/badges INPUT_UPDATE_BASELINE=true
echo scrapeoff-report/ > .gitignore

# 1. a first run: no baseline yet, so the check passes and the baseline + badges are committed
SCRAPEOFF_PIP_SPEC="$SRC" step install
step run 2> "$T/run.log"
step summary
step check
step commit
step result
expect "run exit code 0" "grep -qx 'run-exit-code=0' '$GITHUB_OUTPUT'"
expect "grades output" "grep -Eq '^grades=\\{\"lookup-api\": \"[A-F]\", \"app-page\": \"[A-F]\"\\}' '$GITHUB_OUTPUT'"
# the live App Store page can wobble between runs: remember the grade the first run really got
FIRST=$(python -c 'import json; print(json.load(open("bench/baseline.json"))["scrapers"]["app-page"]["grade"]["letter"])')
expect "summary has the report table" "grep -q '^| lookup-api | A' '$GITHUB_STEP_SUMMARY'"
expect "check passed" "grep -qx 'passed=true' '$GITHUB_OUTPUT'"
expect "first run notes the missing baseline" "grep -q 'not found: first run' '$GITHUB_STEP_SUMMARY'"
expect "badges and baseline pushed" "git --git-dir='$T/remote.git' show --stat HEAD | grep -q 'bench/badges/badge-app-page.json' && git --git-dir='$T/remote.git' show --stat HEAD | grep -q 'bench/baseline.json'"
expect "badge is shields.io endpoint JSON" "python -c 'import json; d=json.load(open(\"bench/badges/badge-lookup-api.json\")); assert d[\"schemaVersion\"] == 1 and __import__(\"re\").match(r\"A\\??\\s\", d[\"message\"])'"

# 2. a worse report against that baseline: the check fails, the job fails, the baseline is not replaced
python - <<'EOF'
import json
p = "scrapeoff-report/report.json"
r = json.load(open(p))
g = r["scrapers"]["app-page"]["grade"]
g["letter"], g["score"] = "C", 72.0
json.dump(r, open(p, "w"))
EOF
: > "$GITHUB_OUTPUT"
step check
step commit
expect "worse grade fails the check" "grep -qx 'passed=false' '$GITHUB_OUTPUT' && grep -q \"grade fell from $FIRST to C\" '$GITHUB_STEP_SUMMARY'"
expect "failed check keeps the old baseline" "python -c 'import json; assert json.load(open(\"bench/baseline.json\"))[\"scrapers\"][\"app-page\"][\"grade\"][\"letter\"] == \"$FIRST\"'"
expect "result step fails the job" "! step result"

# 3. a config error: the run exit code is kept, the job fails, nothing is committed
: > "$GITHUB_OUTPUT"; rm -rf scrapeoff-report
INPUT_CONFIG=bench/missing.toml step run 2>/dev/null
step check
expect "missing config: exit code 2" "grep -qx 'run-exit-code=2' '$GITHUB_OUTPUT'"
expect "missing config: result fails" "! step result"

echo "$fails failure(s)"
[ "$fails" = 0 ]
