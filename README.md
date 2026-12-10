# scrapeoff action

**Your scrapers, graded every week. CI fails the day one gets worse.**

A GitHub Action that runs [scrapeoff](https://github.com/benchmarked-hq/scrapeoff) on a schedule: your scrapers on the
same inputs, an A–F grade each, a check against the last good report, the report table in the job summary, the full
report as an artifact, and a README badge that stays fresh.

```yaml
- uses: actions/checkout@v4
- uses: benchmarked-hq/scrapeoff-action@v2
  with:
    config: bench/scrapeoff.toml
```

## A weekly benchmark with a fresh badge

```yaml
name: scrapeoff
on:
  schedule:
    - cron: "0 6 * * 1"        # Mondays 06:00 UTC
  workflow_dispatch:
permissions:
  contents: write              # to commit the badge and the baseline
jobs:
  bench:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: benchmarked-hq/scrapeoff-action@v2
        with:
          config: bench/scrapeoff.toml
          baseline: bench/baseline.json     # the last good report; missing on the first run, which passes
          update-baseline: true             # a passing run becomes the next baseline
          min-grade: B
          badge-dir: badges                 # commits badges/badge-<scraper>.json after every clean run
          max-cost: 1                       # USD for the whole test, enforced by Apify
          apify-token: ${{ secrets.APIFY_TOKEN }}   # only if the config has Apify actors
```

Then, in your README (one line per scraper):

```markdown
![scrapeoff](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/OWNER/REPO/main/badges/badge-my-scraper.json)
```

Only command scrapers, no Apify, no commits, just a gate on pull requests:

```yaml
on: pull_request
jobs:
  bench:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: benchmarked-hq/scrapeoff-action@v2
        with:
          config: bench/scrapeoff.toml
          baseline: bench/baseline.json
          min-grade: B
```

## Inputs

| input | default | what |
|---|---|---|
| `config` | `scrapeoff.toml` | the config to run; scraper commands run in its folder |
| `scrapeoff-version` | `3.1.0` | the scrapeoff version installed from PyPI |
| `python-version` | `3.12` | set up with `actions/setup-python` (3.11 or newer) |
| `max-cost` | scrapeoff's 5 | money cap for the whole test, USD |
| `apify-token` | | `${{ secrets.APIFY_TOKEN }}`, only when the config has Apify actors. Never write a token here |
| `baseline` | | an earlier `report.json`; the check fails when a grade, score or coverage fell since |
| `min-grade` | | fail below this letter (ungraded scrapers fail too) |
| `max-drop` | scrapeoff's 5 | score or coverage points a scraper may lose against the baseline |
| `update-baseline` | `false` | `true`: when the check passes, the new report replaces the baseline and is committed |
| `badge-dir` | | folder to commit the shields.io endpoint badges to after every clean run |
| `out` | `scrapeoff-report` | the report folder |
| `artifact-name` | `scrapeoff-report` | name of the uploaded report artifact; empty = no upload |

## Outputs

| output | what |
|---|---|
| `report` | path to `report.json` |
| `grades` | grade per scraper as JSON, e.g. `{"api": "A", "page": "B"}` (`null` = ungraded) |
| `passed` | `true` when `scrapeoff check` passed |
| `run-exit-code` | exit code of `scrapeoff run`: 0 ok, 2 config error, 3 refused to write a secret, 4 report failed, 130 interrupted |

## How it behaves

- The job summary, the artifact and the badge happen even when the run or the check fails; the job fails at the end.
- Badges are committed after every run that finished cleanly, good or bad: they show today's result. The baseline is
  replaced only when the check passed, so a worse run never becomes the bar the next run is measured against.
- Commits are made as `github-actions[bot]` with `[skip ci]`, and only on a branch (not on a pull request's merge
  commit). They need `permissions: contents: write`.
- The artifact holds `rows.jsonl.gz`, every row your scrapers returned. If they scrape personal data, so does the
  artifact; a committed `report.json` holds a few example values too.
- scrapeoff refuses to write any file that contains the value of a secret environment variable, so the token cannot
  end up in the report, the artifact or the badge.
- Runner addresses belong to a data centre: some sites block them where they would not block you. That is a real
  result for a scraper that runs in the cloud, and worth knowing for one that does not.

## Moving from @v1 to @v2

`@v2` installs scrapeoff 3.1 (harsher grades, sub-grades, fit grades); `@v1` stays on scrapeoff 2.0.0. `check` will
not compare a 2.x baseline with a 3.x report, so delete your old baseline file once when you switch: the first `@v2`
run writes a new one.

## Also

- The command line and the measures: [scrapeoff](https://github.com/benchmarked-hq/scrapeoff)
- Block pages and fake "200 OK" content in CI: [falseok-action](https://github.com/benchmarked-hq/falseok-action)

MIT licence. Made by [Benchmarked](https://benchmarked.website).
