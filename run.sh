#!/usr/bin/env bash
# scrapeoff-action: the shell steps of action.yml, one per subcommand (install, run, summary, check, commit, result).
# Settings come from the action's inputs as INPUT_* environment variables; results go to $GITHUB_OUTPUT and to
# STATE_* lines in $GITHUB_ENV, so later steps see what earlier ones did. tests/local.sh runs the same steps.
set -uo pipefail

step="${1:?usage: run.sh install|run|summary|check|commit|result}"
OUT_DIR="${INPUT_OUT:-scrapeoff-report}"
REPORT="$OUT_DIR/report.json"

# Write one step output.
output() { echo "$1=$2" >> "$GITHUB_OUTPUT"; }
# Remember a value for the later steps of this job.
remember() { echo "$1=$2" >> "$GITHUB_ENV"; export "$1=$2"; }

case "$step" in
  install)
    # SCRAPEOFF_PIP_SPEC is for tests/local.sh only (install from a source folder); the action installs from PyPI.
    spec="${SCRAPEOFF_PIP_SPEC:-scrapeoff==${INPUT_VERSION:?scrapeoff-version is empty}}"
    python -m pip install --quiet --disable-pip-version-check "$spec" || exit 1
    scrapeoff --version
    ;;

  run)
    # The run's own exit code is kept, not raised: the summary, the artifact and the badge still happen on a bad run.
    args=(run "${INPUT_CONFIG:?config is empty}" --out "$OUT_DIR")
    [ -n "${INPUT_MAX_COST:-}" ] && args+=(--max-cost "$INPUT_MAX_COST")
    scrapeoff "${args[@]}"
    rc=$?
    remember STATE_RUN_RC "$rc"
    output run-exit-code "$rc"
    output report "$REPORT"
    if [ -f "$REPORT" ]; then
      grades=$(python -c 'import json,sys; r=json.load(open(sys.argv[1])); print(json.dumps({n: s["grade"]["letter"] for n, s in r["scrapers"].items()}))' "$REPORT")
      output grades "$grades"
    fi
    exit 0
    ;;

  summary)
    [ -f "$OUT_DIR/report.md" ] || { echo "no report.md: the run wrote no report (exit code ${STATE_RUN_RC:-?})" >> "$GITHUB_STEP_SUMMARY"; exit 0; }
    cat "$OUT_DIR/report.md" >> "$GITHUB_STEP_SUMMARY"
    ;;

  check)
    [ -f "$REPORT" ] || { remember STATE_CHECK_RC 2; output passed false; exit 0; }
    args=(check "$REPORT")
    [ -n "${INPUT_BASELINE:-}" ] && args+=(--baseline "$INPUT_BASELINE")
    [ -n "${INPUT_MIN_GRADE:-}" ] && args+=(--min-grade "$INPUT_MIN_GRADE")
    [ -n "${INPUT_MAX_DROP:-}" ] && args+=(--max-drop "$INPUT_MAX_DROP")
    result=$(scrapeoff "${args[@]}" 2>&1)
    rc=$?
    echo "$result"
    { echo; echo "### scrapeoff check"; echo; echo '```'; echo "$result"; echo '```'; } >> "$GITHUB_STEP_SUMMARY"
    remember STATE_CHECK_RC "$rc"
    output passed "$([ "$rc" = 0 ] && echo true || echo false)"
    exit 0
    ;;

  commit)
    # Commit the shields.io endpoint badges (always: they show today's truth) and, when the check passed, the new
    # baseline (a failed run never becomes the baseline, or the next run would compare against it and pass).
    [ -f "$REPORT" ] || { echo "no report: nothing to commit"; exit 0; }
    [ "${STATE_RUN_RC:-1}" = 0 ] || { echo "the run did not finish cleanly: nothing committed"; exit 0; }
    files=()
    if [ -n "${INPUT_BADGE_DIR:-}" ]; then
      mkdir -p "$INPUT_BADGE_DIR"
      scrapeoff badge "$REPORT" --endpoint --out "$INPUT_BADGE_DIR" >/dev/null || exit 1
      for f in "$INPUT_BADGE_DIR"/badge-*.json; do files+=("$f"); done
    fi
    if [ "${INPUT_UPDATE_BASELINE:-false}" = true ] && [ -n "${INPUT_BASELINE:-}" ] && [ "${STATE_CHECK_RC:-1}" = 0 ]; then
      mkdir -p "$(dirname "$INPUT_BASELINE")"
      cp "$REPORT" "$INPUT_BASELINE"
      files+=("$INPUT_BASELINE")
    fi
    [ ${#files[@]} -gt 0 ] || exit 0
    git symbolic-ref -q HEAD >/dev/null || { echo "::warning::not on a branch (a pull request?): badges not committed"; exit 0; }
    git add -- "${files[@]}" || exit 1
    if git diff --cached --quiet; then
      echo "badges and baseline unchanged: nothing to commit"
      exit 0
    fi
    git -c user.name="github-actions[bot]" -c user.email="41898282+github-actions[bot]@users.noreply.github.com" \
      commit --quiet -m "scrapeoff: update badges and baseline [skip ci]" || exit 1
    git push --quiet || { git pull --rebase --quiet && git push --quiet; } || exit 1
    echo "committed: ${files[*]}"
    ;;

  result)
    run_rc="${STATE_RUN_RC:-1}"; check_rc="${STATE_CHECK_RC:-1}"
    if [ "$run_rc" != 0 ]; then echo "::error::scrapeoff run ended with exit code $run_rc"; exit 1; fi
    if [ "$check_rc" != 0 ]; then echo "::error::scrapeoff check failed (see the job summary)"; exit 1; fi
    echo "scrapeoff: run and check passed"
    ;;

  *)
    echo "run.sh: unknown step $step" >&2
    exit 2
    ;;
esac
