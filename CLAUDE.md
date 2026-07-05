# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A Crystal CLI that scans a GitHub user's followers against configurable
criteria and blocks the ones that match — cleans up follow-for-follow /
star-farming spam accounts. See README.md for the full behavior spec
(criteria semantics, usage, flags); it's accurate and worth reading in full
before changing scan/block logic.

## Commands

```sh
shards install                                    # fetch dependencies (writes lib/, shard.lock)
crystal build src/spamblock.cr -o bin/spamblock    # build the binary
crystal spec                                       # run the full spec suite
crystal spec spec/spamblock_spec.cr                # run one spec file
crystal spec spec/spamblock_spec.cr -e "trivial"   # run specs matching a name/description
```

There's no lint/format task configured beyond `crystal tool format` (not
currently wired into CI or a script — run it manually if reformatting).

## Architecture

Four files under `src/spamblock/`, each with a single responsibility, wired
together by `src/spamblock.cr` (`Spamblock.run` = arg parsing + orchestration,
`Spamblock.scan` = the actual scan loop):

- **`gh_api.cr`** — the only place that shells out to the `gh` CLI (via
  `Process.run`). Deliberately not a direct HTTPS/token client: `gh` already
  solves auth, pagination (`--paginate`), and rate-limit backoff. Every method
  degrades gracefully (returns `nil`/`false`/`[]`) rather than raising, since
  scanning hundreds of followers shouldn't abort on one missing/deactivated
  account.
- **`criteria.cr`** — pure logic, no I/O. `Criteria#bio_match?` and
  `Criteria#trivial_repos?` are the two independent signals a follower can
  trip; `Criteria.load` reads them from YAML (default
  `src/spamblock/patterns.yml`, overridable via `--config`).
- **`report.cr`** — pure rendering of `ReportEntry` records to Markdown.
  `blocked : Bool?` is `nil` for a dry-run scan and `true`/`false` once
  `block` has actually run, kept separate from the scan `Match` type so scan
  logic doesn't need to know whether a report will ever be written.
- **`spamblock.cr`** — CLI entrypoint (`OptionParser`), the `Match` record,
  and `Spamblock.scan`, which ties `GhApi` + `Criteria` together and is the
  one thing `run` actually needs to test manually (specs don't cover it — see
  below).

Data flow for a scan: `GhApi.followers` → for each login, `GhApi.bio` +
`Criteria.bio_match?`, and `GhApi.own_repo_names` + `GhApi.language_bytes`
per repo + `Criteria.trivial_repos?` → accumulate reasons into a `Match` →
CLI prints them and optionally renders a `Report`.

## Testing notes

Specs (`spec/spamblock_spec.cr`) cover `Criteria` and `Report` directly —
both are pure and fast. `GhApi` is intentionally *not* unit-tested: it needs
a live authenticated `gh` session. Exercise changes to it (or to
`Spamblock.scan`) manually with `./bin/spamblock scan` (read-only, safe)
before trusting `./bin/spamblock block` (mutates the authenticated user's
block list).
