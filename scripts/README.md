# Repository checks

Run from the repository root with Git, Python 3.11+, and the Bash version you intend to verify on PATH. The child scripts also resolve Bash through PATH. Use an isolated home for fixtures. The repository has no checked-in GitHub Actions workflow or separate build target.

```bash
(
  set -e
  fixture_home="$(mktemp -d)"
  trap 'rm -r -- "$fixture_home"' EXIT
  export HOME="$fixture_home"
  export GIT_CONFIG_NOSYSTEM=1
  unset BASH_ENV ENV GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE
  for check in scripts/check-*.sh scripts/test-*.sh; do
    bash "$check"
  done
)
```

The suite uses local Git fixtures and fake model and GitHub CLIs. The standalone `file-retro-issue.sh` is an operator command.

- `check-create-pr-protocol-wiring.sh` — PR command and protocol wiring.
- `check-generator-prompt-guardrails.sh` — Generator commit hook rules.
- `check-harness-target-repo.sh` — Retro target repository defaults.
- `check-parallel-cohort-rules.sh` — Parallel checkpoint protocol wiring.
- `check-review-loop-fullverify-rules.sh` — Review-to-Full-Verify contract.
- `file-retro-issue.sh` — Retrospective issue routing operator command.
- `test-assemble-context.sh` — Checkpoint context extraction.
- `test-claude-agent-invoke-e2e.sh` — Fake Claude dispatch and output.
- `test-claude-artifact-frontmatter.sh` — Artifact normalization.
- `test-codex-mode-generator-default.sh` — Codex Generator dispatch defaults.
- `test-engine-autonomous-pr.sh` — Automatic and manual PR handling with fake gh.
- `test-engine-cohort-config.sh` — Cohort configuration.
- `test-engine-cohort-dispatch.sh` — Cohort admission and dispatch.
- `test-engine-cohort-end-to-end.sh` — Cohort state transitions.
- `test-engine-commit-lock.sh` — Commit serialization and timeout.
- `test-engine-coverage-gate.sh` — Coverage thresholds.
- `test-engine-drift-detector.sh` — Drift reporting.
- `test-engine-drift-fail-mode.sh` — Drift gate failure behavior.
- `test-execution-protocol-cohort-loop.sh` — Cohort execution protocol wiring.
- `test-extract-markdown-verdict-parse-error.sh` — Malformed verdict rejection.
- `test-file-retro-issue.sh` — Issue routing with fake gh.
- `test-peer-invoke.sh` — Peer invocation with fake CLIs.
- `test-preflight-scoped-staging.sh` — Preflight staging scope.
- `test-scope-check-base-fetch.sh` — Base refresh with local Git remotes.
- `test-spec-evaluator-coverage-criteria.sh` — Coverage predicate in the spec evaluator.
- `test-spec-evaluator-parallel-group.sh` — Cohort criteria in the spec evaluator.
- `test-spec-format-parallel-group.sh` — Cohort metadata contract.
- `lib/test-helpers.sh` — Shared fixture helpers.
