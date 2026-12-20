---
name: verify
description: Verify stone16/harness-engineering-skills end-to-end with isolated plugin manifest validation, script syntax checks, the full 26-script check/test suite, and positive/negative runtime probes for harness-engine.sh, phase-guard.mjs, and peer-invoke.sh. Use after editing plugin skills, hooks, scripts, or protocol docs, or before opening a PR.
---

# Verify `stone16/harness-engineering-skills`

Project-local verification workflow for `stone16/harness-engineering-skills`, a documentation and Claude Code plugin repository (`harness` and `review-loop` skills, Bash/Python/Node.js runtime scripts, and shell integration fixtures). There is no web UI, HTTP server, separate build target, or checked-in GitHub Actions workflow.

## Non-Negotiable Rules

1. **Zero `exit 2` / `unverified` tolerance.** Every step must end with an observed `PASS` or `FAIL` backed by real command output. Never mark a check verified if it exited `2`, was skipped, or lacked captured output; report missing tools or environment gaps explicitly.
2. **Never delete or weaken assertions to turn green.** Fix the root cause or report the failure. Never strip required tokens, relax `check-*.sh` / `test-*.sh` assertions, or pass `--no-verify` to Git.
3. **Re-read persisted state after writes.** When a verification step writes state to disk (for example `harness-engine.sh init` creating `.harness/<task>/git-state.json` or fixture updates read by `phase-guard.mjs`), re-read the persisted file from disk in a separate step/process to verify what was actually written rather than trusting stdout alone. Browser page refresh is N/A because this repository has no web frontend or server.
4. **Strict isolation and safety.** Never touch production data, real PII, external messaging, paid model APIs, live GitHub issues/PRs, deployments, or Git push configuration. Never run `scripts/file-retro-issue.sh` directly against GitHub; exercise it only via `scripts/test-file-retro-issue.sh` with stubbed `gh`. Always run fixture suites with an isolated temporary `HOME`, `GIT_CONFIG_NOSYSTEM=1`, and unset `BASH_ENV`, `ENV`, `GIT_CONFIG_GLOBAL`, `GIT_DIR`, and `GIT_WORK_TREE`.

## 1. Doctor (Read-Only Preflight)

Confirm the repository root, required toolchain (`git`, `bash`, `python3` >= 3.11, `node`), and working tree status before running checks.

```bash
git rev-parse --show-toplevel
git rev-parse --short HEAD
git status -sb
bash --version | head -n 1
python3 --version
node --version
git --version
```

Ready criteria:
- Working directory is the repository root (contains `.claude-plugin/marketplace.json`, `plugins/harness-engineering-skills/`, and `scripts/`).
- `python3` is 3.11+ (required by Codex TOML config filtering in `peer-invoke.sh` and `test-peer-invoke.sh`).
- `node` is available (required to syntax-check and drive `phase-guard.mjs`).
- If any prerequisite is missing, stop and report the exact environment gap; do not mark affected steps as passed.

## 2. Plugin Manifest, Frontmatter, and Script Syntax Check

Validate marketplace/plugin JSON contracts, skill YAML frontmatter (`harness`, `review-loop`), and syntax across all Bash, Node.js, and Python entry points. Compile Python bytecode into a temporary directory so no `__pycache__` artifacts pollute the checkout.

```bash
python3 - <<'PY'
import json, pathlib

root = pathlib.Path(".")
marketplace = json.loads((root / ".claude-plugin/marketplace.json").read_text())
assert marketplace["name"] == "stometa", marketplace
assert len(marketplace["plugins"]) >= 1

for p in marketplace["plugins"]:
    src = (root / p["source"]).resolve()
    assert src.is_dir(), f"missing plugin source: {src}"
    pj = json.loads((src / ".claude-plugin/plugin.json").read_text())
    assert pj["name"] == p["name"], (pj["name"], p["name"])
    assert pj["version"] == p["version"], (pj["version"], p["version"])
    for rel_skill_dir in pj.get("skills", []):
        sdir = (src / rel_skill_dir).resolve()
        assert sdir.is_dir(), f"missing skills dir: {sdir}"
        skill_files = sorted(sdir.glob("*/SKILL.md"))
        assert skill_files, f"no SKILL.md under {sdir}"
        for sf in skill_files:
            text = sf.read_text()
            assert text.startswith("---\n"), f"missing frontmatter in {sf}"
            end = text.find("\n---\n", 4)
            assert end != -1, f"unclosed frontmatter in {sf}"
            fm = text[4:end]
            assert "name:" in fm and "description:" in fm, f"incomplete frontmatter in {sf}"

cfg = json.loads((root / ".harness/config.json").read_text())
assert isinstance(cfg, dict)
print(f"MANIFEST_OK marketplace={marketplace['name']} plugin={pj['name']}@{pj['version']} skills={[sf.parent.name for sf in skill_files]}")
PY

for sh in scripts/*.sh scripts/lib/*.sh plugins/harness-engineering-skills/skills/*/scripts/*.sh; do
  bash -n "$sh"
done
echo "BASH_SYNTAX_OK"

node --check plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs
echo "NODE_SYNTAX_OK"

python3 - <<'PY'
import pathlib, py_compile, tempfile
with tempfile.TemporaryDirectory() as tmp:
    for py in sorted(pathlib.Path("plugins").rglob("*.py")):
        py_compile.compile(str(py), cfile=str(pathlib.Path(tmp) / (py.name + "c")), doraise=True)
        print(f"PY_SYNTAX_OK {py}")
PY
```

Expected markers: `MANIFEST_OK`, `BASH_SYNTAX_OK`, `NODE_SYNTAX_OK`, and `PY_SYNTAX_OK` for each `.py` file.

## 3. Full Repository Contract & Integration Suite

Run every `scripts/check-*.sh` (5 protocol/wiring checks) and `scripts/test-*.sh` (21 local-fixture integration tests) in an isolated temporary `HOME`, matching `scripts/README.md`.

```bash
(
  set -euo pipefail
  fixture_home="$(mktemp -d)"
  trap 'rm -rf -- "$fixture_home"' EXIT
  export HOME="$fixture_home"
  export GIT_CONFIG_NOSYSTEM=1
  unset BASH_ENV ENV GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE
  pass=0
  for check in scripts/check-*.sh scripts/test-*.sh; do
    printf '=== %s ===\n' "$check"
    bash "$check"
    pass=$((pass + 1))
  done
  printf 'ALL_PASSED=%d\n' "$pass"
)
```

Expected marker: exit `0` and `ALL_PASSED=26` (or the current count of `scripts/check-*.sh` + `scripts/test-*.sh` if tests were added).

## 4. Isolated Runtime & Negative-Path Probes

Prove that rule checks actually catch regressions (not vacuously green) and that real runtime entry points (`phase-guard.mjs`, `harness-engine.sh`, `peer-invoke.sh`) enforce both positive and failure paths in disposable temp directories.

```bash
(
  set -euo pipefail
  repo_root="$(pwd)"
  tmp="$(mktemp -d)"
  trap 'rm -rf -- "$tmp"' EXIT
  export HOME="$tmp/home"
  mkdir -p "$HOME"
  export GIT_CONFIG_NOSYSTEM=1
  unset BASH_ENV ENV GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE

  # 1. Negative rule check: removing CREATE_PR_OK from a temp copy must fail non-zero
  bad_engine="$tmp/harness-engine-bad.sh"
  grep -v 'CREATE_PR_OK' "$repo_root/plugins/harness-engineering-skills/skills/harness/scripts/harness-engine.sh" > "$bad_engine"
  if HARNESS_ENGINE_SCRIPT="$bad_engine" bash "$repo_root/scripts/check-create-pr-protocol-wiring.sh" >"$tmp/neg1.out" 2>&1; then
    echo "FAIL: check-create-pr-protocol-wiring.sh unexpectedly passed on mutated engine" >&2
    exit 1
  fi
  echo "NEG_CHECK_CREATE_PR_OK: $(tail -n 1 "$tmp/neg1.out")"

  # 2. Negative rule check: stripping required section from review-loop SKILL.md temp copy must fail non-zero
  bad_rl="$tmp/review-loop-bad.md"
  printf '# Broken review-loop\n' > "$bad_rl"
  if HARNESS_REVIEW_LOOP_SKILL="$bad_rl" bash "$repo_root/scripts/check-review-loop-fullverify-rules.sh" >"$tmp/neg2.out" 2>&1; then
    echo "FAIL: check-review-loop-fullverify-rules.sh unexpectedly passed on mutated skill" >&2
    exit 1
  fi
  echo "NEG_CHECK_REVIEW_LOOP_OK: $(tail -n 1 "$tmp/neg2.out")"

  # 3. phase-guard.mjs runtime probe: active execute warns on git push; pr phase & malformed JSON allow silently
  pg_dir="$tmp/phase-guard-fixture"
  mkdir -p "$pg_dir/.harness/demo-task"
  printf '{"task_id":"demo-task","phase":"execute"}\n' > "$pg_dir/.harness/demo-task/git-state.json"
  out_warn="$(cd "$pg_dir" && printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/demo"}}\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["decision"]=="allow" and "demo-task" in d["message"] and "phase: execute" in d["message"], d' "$out_warn"
  echo "PHASE_GUARD_WARN_OK: $out_warn"

  printf '{"task_id":"demo-task","phase":"pr"}\n' > "$pg_dir/.harness/demo-task/git-state.json"
  out_pr="$(cd "$pg_dir" && printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/demo"}}\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"decision":"allow"}, d' "$out_pr"
  echo "PHASE_GUARD_PR_ALLOW_OK: $out_pr"

  out_bad="$(cd "$pg_dir" && printf 'not-json\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
  python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"decision":"allow"}, d' "$out_bad"
  echo "PHASE_GUARD_MALFORMED_OK: $out_bad"

  # 4. harness-engine.sh runtime: init -> re-read persisted git-state.json -> negative pass-checkpoint blocked
  eng_repo="$tmp/eng-repo"
  mkdir -p "$eng_repo"
  git -C "$eng_repo" init -q -b main
  git -C "$eng_repo" config user.email "verify@example.com"
  git -C "$eng_repo" config user.name "Verify Bot"
  printf 'hello\n' > "$eng_repo/README.md"
  git -C "$eng_repo" add README.md
  git -C "$eng_repo" commit -q -m "init"
  (cd "$eng_repo" && bash "$repo_root/plugins/harness-engineering-skills/skills/harness/scripts/harness-engine.sh" init --task-id verify-smoke) >"$tmp/eng-init.out"
  test -f "$eng_repo/.harness/verify-smoke/git-state.json"
  re_read="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["task_id"], d["phase"])' "$eng_repo/.harness/verify-smoke/git-state.json")"
  test "$re_read" = "verify-smoke init"
  echo "ENGINE_INIT_REREAD_OK: $re_read"

  if (cd "$eng_repo" && bash "$repo_root/plugins/harness-engineering-skills/skills/harness/scripts/harness-engine.sh" pass-checkpoint --task-id verify-smoke --checkpoint 01) >"$tmp/eng-neg.out" 2>&1; then
    echo "FAIL: pass-checkpoint unexpectedly succeeded without evaluator evidence" >&2
    exit 1
  fi
  echo "ENGINE_NEG_PASS_CP_OK: $(head -n 1 "$tmp/eng-neg.out")"

  # 5. peer-invoke.sh negative path: invalid TOML rejected before launching any peer CLI
  bad_codex="$tmp/bad-codex-home"
  mkdir -p "$bad_codex"
  printf 'model_provider = "broken\n' > "$bad_codex/config.toml"
  printf 'review prompt\n' > "$tmp/prompt.md"
  if CODEX_HOME="$bad_codex" bash "$repo_root/plugins/harness-engineering-skills/skills/review-loop/scripts/peer-invoke.sh" --peer codex --prompt-file "$tmp/prompt.md" --output-file "$tmp/peer.out" --timeout 10 >"$tmp/peer-neg.out" 2>&1; then
    echo "FAIL: peer-invoke.sh unexpectedly succeeded on invalid TOML" >&2
    exit 1
  fi
  echo "PEER_INVOKE_NEG_TOML_OK: $(head -n 1 "$tmp/peer-neg.out")"
)
```

Expected markers: `NEG_CHECK_CREATE_PR_OK`, `NEG_CHECK_REVIEW_LOOP_OK`, `PHASE_GUARD_WARN_OK`, `PHASE_GUARD_PR_ALLOW_OK`, `PHASE_GUARD_MALFORMED_OK`, `ENGINE_INIT_REREAD_OK`, `ENGINE_NEG_PASS_CP_OK`, and `PEER_INVOKE_NEG_TOML_OK`.

## 5. Cleanup & Evidence Checklist

- All temporary directories are created via `mktemp -d` and deleted by `trap 'rm -rf -- "$tmp"' EXIT`. No background services or ports are started.
- Confirm no untracked scratch files or `__pycache__` directories were introduced:
  ```bash
  git status -sb
  ```
- Include in the verification report or PR body:
  - Target repo, branch, and `HEAD` SHA.
  - Toolchain versions (`bash`, `python3`, `node`, `git`).
  - Exact commands run and key output markers from Steps 2–4.
  - Explicit manual boundaries and any environment gaps.

## Manual Boundaries (Not Automated Here)

- **Live Claude Code marketplace install** (`claude plugin marketplace add` / `claude plugin install harness-engineering-skills@stometa`): requires an interactive Claude Code host and GitHub network access.
- **Live cross-model peer execution** (`codex`, `claude`, `gemini` via `peer-invoke.sh`) and **live GitHub issue filing** (`scripts/file-retro-issue.sh`): intentionally excluded to avoid paid API calls, external side effects, and personal credentials; covered locally via stubbed CLIs in `scripts/test-peer-invoke.sh` and `scripts/test-file-retro-issue.sh`.
- **Browser / HTTP reload checks**: N/A — this repository ships no web UI or server.
