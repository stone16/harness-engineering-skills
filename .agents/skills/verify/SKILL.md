---
name: verify
description: Verify stone16/harness-engineering-skills end-to-end with fail-closed plugin manifest and script syntax checks, the full 26-script check/test suite (exit 2 on zero/missing cases), and positive/negative runtime probes for harness-engine.sh, phase-guard.mjs, and peer-invoke.sh. Use after editing plugin skills, hooks, scripts, or protocol docs, or before opening a PR.
---

# Verify `stone16/harness-engineering-skills`

Project-local verification workflow for `stone16/harness-engineering-skills`, a documentation and Claude Code plugin repository (`harness` and `review-loop` skills, Bash/Python/Node.js runtime scripts, and shell integration fixtures). There is no web UI, HTTP server, separate build target, or checked-in GitHub Actions workflow.

Entry points:
- Canonical skill: `.agents/skills/verify/SKILL.md`
- Claude Code project skill symlink: `.claude/skills/verify -> ../../.agents/skills/verify`
- **Independent child-process execution required:** Every step below invokes `bash <<'VERIFY_...'` so it runs in a fresh `bash` process (never an inline subshell `( set -e ... )`). Outer `zsh`, `eval`, or `&&` tool wrappers suppress `set -e` inside inline subshells and lack Bash's `shopt`; running each block in an independent `bash` process preserves `set -euo pipefail` and propagates the exact exit code (`0`, `1`, `2`, `127`). Run Steps 1–5 in order from the repository root and stop on any non-zero exit.

## Non-Negotiable Rules

1. **Zero `exit 2` / `unverified` tolerance.** Every step must end with an observed `PASS` or `FAIL` backed by real command output. Never mark a check verified if it exited `2`, was skipped, or lacked captured output; zero or missing test/script cases or missing prerequisites must fail with `exit 2` (unverified), never pass silently.
2. **Fail closed; never delete or weaken assertions to turn green.** Run every verification block in an independent `bash` process with `set -euo pipefail`. Never print an `OK` marker after a failed check, never strip required tokens, never relax `check-*.sh` / `test-*.sh` assertions, and never pass `--no-verify` to Git.
3. **Negative probes must prove both exit code and failure reason.** Every negative probe must assert `exit 1` (never `0`, `2`, or `127`) and match the specific error marker for the rule under test so missing tools or unrelated crashes cannot pass as expected failures.
4. **Re-read persisted state after writes.** When a verification step writes state to disk (for example `harness-engine.sh init` creating `.harness/<task>/git-state.json` or fixture updates read by `phase-guard.mjs`), re-read the persisted file from disk in a separate process to verify what was actually written rather than trusting stdout alone. Browser page refresh is N/A because this repository has no web frontend or server.
5. **Strict isolation and safety.** Never touch production data, real PII, external messaging, paid model APIs, live GitHub issues/PRs, deployments, or Git push configuration. Never run `scripts/file-retro-issue.sh` directly against GitHub; exercise it only via `scripts/test-file-retro-issue.sh` with stubbed `gh`. Always run fixture suites with an isolated temporary `HOME`, `GIT_CONFIG_NOSYSTEM=1`, stubbed external CLIs on `PATH`, and unset `BASH_ENV`, `ENV`, `GIT_CONFIG_GLOBAL`, `GIT_DIR`, and `GIT_WORK_TREE`.

## 1. Doctor (Read-Only Preflight)

Confirm the repository root, `origin` remote, required toolchain (`git`, `bash`, `python3` >= 3.11, `node`), and working tree status before running checks. Missing prerequisites exit `2` (`UNVERIFIED`).

```bash
bash <<'VERIFY_STEP_1'
set -euo pipefail
for cmd in git bash python3 node; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    printf 'UNVERIFIED: required tool missing on PATH: %s\n' "$cmd" >&2
    exit 2
  fi
done
git rev-parse --show-toplevel
git rev-parse HEAD
git remote get-url origin
git status -sb
bash --version | head -n 1
python3 --version
python3 - <<'PY'
import sys
if sys.version_info < (3, 11):
    print(f"UNVERIFIED: Python 3.11+ required, got {sys.version.split()[0]}", file=sys.stderr)
    sys.exit(2)
PY
node --version
git --version
echo "DOCTOR_OK"
VERIFY_STEP_1
```

Ready criteria:
- Working directory is the repository root (contains `.claude-plugin/marketplace.json`, `plugins/harness-engineering-skills/`, and `scripts/`).
- `origin` remote is configured and points to `stone16/harness-engineering-skills` (required by `scripts/check-harness-target-repo.sh`).
- `python3` is 3.11+ (required by Codex TOML config filtering in `peer-invoke.sh` and `test-peer-invoke.sh`).
- `node` is available (required to syntax-check and drive `phase-guard.mjs`).
- If any prerequisite is missing, the block exits `2`; stop and report the exact environment gap.

## 2. Plugin Manifest, Frontmatter, and Script Syntax Check (Fail-Closed)

Validate marketplace/plugin JSON contracts, skill YAML frontmatter (`harness`, `review-loop`), and syntax across all Bash, Node.js, and Python entry points in an independent `bash` process with `set -euo pipefail`. Zero matching `SKILL.md`, `.sh`, or `.py` files exits `2`. Compile Python bytecode into a temporary directory so no `__pycache__` artifacts pollute the checkout.

```bash
bash <<'VERIFY_STEP_2'
set -euo pipefail
shopt -s nullglob

python3 - <<'PY'
import json, pathlib, sys

root = pathlib.Path(".")
marketplace = json.loads((root / ".claude-plugin/marketplace.json").read_text())
assert marketplace["name"] == "stometa", marketplace
assert len(marketplace["plugins"]) >= 1

def parse_frontmatter(path: pathlib.Path) -> dict[str, str]:
    text = path.read_text()
    assert text.startswith("---\n"), f"missing frontmatter in {path}"
    end = text.find("\n---\n", 4)
    assert end != -1, f"unclosed frontmatter in {path}"
    fm: dict[str, str] = {}
    lines = text[4:end].splitlines()
    i = 0
    while i < len(lines):
        raw = lines[i]
        line = raw.strip()
        i += 1
        if not line or line.startswith("#"):
            continue
        assert ":" in line, f"invalid frontmatter line in {path}: {raw!r}"
        key, val = line.split(":", 1)
        key, val = key.strip(), val.strip()
        assert key, f"empty frontmatter key in {path}: {raw!r}"
        if val in (">", ">-", "|", "|-"):
            block = []
            while i < len(lines) and (lines[i].startswith((" ", "\t")) or not lines[i].strip()):
                block.append(lines[i].strip())
                i += 1
            val = " ".join(x for x in block if x).strip()
            assert val, f"empty block scalar for {key} in {path}"
        else:
            assert val, f"empty frontmatter value for {key} in {path}"
            for open_ch, close_ch in (("[", "]"), ("{", "}")):
                if val.startswith(open_ch):
                    assert val.endswith(close_ch), f"unclosed {open_ch}{close_ch} in {path}: {raw!r}"
            quoted = False
            for q in ('"', "'"):
                if val.startswith(q):
                    assert len(val) >= 2 and val.endswith(q), f"unclosed quote in {path}: {raw!r}"
                    val = val[1:-1]
                    quoted = True
                    break
            if not quoted and key == "name":
                assert ": " not in val and not val.endswith(":"), f"invalid unquoted colon in name in {path}: {raw!r}"
        fm[key] = val
    assert fm.get("name") and fm.get("description"), f"missing name/description in {path}"
    assert fm["name"] == path.parent.name, f"frontmatter name {fm['name']!r} != dir {path.parent.name!r} in {path}"
    return fm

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
        if not skill_files:
            print(f"UNVERIFIED: no SKILL.md under {sdir}", file=sys.stderr)
            sys.exit(2)
        for sf in skill_files:
            parse_frontmatter(sf)

cfg = json.loads((root / ".harness/config.json").read_text())
assert isinstance(cfg, dict)
print(f"MANIFEST_OK marketplace={marketplace['name']} plugin={pj['name']}@{pj['version']} skills={[sf.parent.name for sf in skill_files]}")
PY

sh_files=(scripts/*.sh scripts/lib/*.sh plugins/harness-engineering-skills/skills/*/scripts/*.sh)
if [[ "${#sh_files[@]}" -eq 0 ]]; then
  echo "UNVERIFIED: no shell scripts matched syntax check" >&2
  exit 2
fi
for sh in "${sh_files[@]}"; do
  bash -n "$sh"
done
printf 'BASH_SYNTAX_OK count=%d\n' "${#sh_files[@]}"

node --check plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs
echo "NODE_SYNTAX_OK"

python3 - <<'PY'
import pathlib, py_compile, sys, tempfile

py_files = sorted(pathlib.Path("plugins").rglob("*.py"))
if not py_files:
    print("UNVERIFIED: no Python scripts found under plugins/", file=sys.stderr)
    sys.exit(2)
with tempfile.TemporaryDirectory() as tmp:
    for py in py_files:
        py_compile.compile(str(py), cfile=str(pathlib.Path(tmp) / (py.name + "c")), doraise=True)
        print(f"PY_SYNTAX_OK {py}")
PY
VERIFY_STEP_2
```

Expected markers: `MANIFEST_OK`, `BASH_SYNTAX_OK count=<N>`, `NODE_SYNTAX_OK`, and `PY_SYNTAX_OK` for each `.py` file. Any failure exits non-zero immediately without printing subsequent `OK` markers.

## 3. Full Repository Contract & Integration Suite

Run every `scripts/check-*.sh` (>= 5 protocol/wiring checks) and `scripts/test-*.sh` (>= 21 local-fixture integration tests) in an isolated temporary `HOME`, matching `scripts/README.md`. Zero or fewer-than-expected scripts exits `2` (unverified); any child script exiting non-zero (including `exit 2`) immediately propagates that exact exit code without printing `ALL_PASSED`.

```bash
bash <<'VERIFY_STEP_3'
set -euo pipefail
shopt -s nullglob

checks=(scripts/check-*.sh)
tests=(scripts/test-*.sh)
if [[ "${#checks[@]}" -lt 5 || "${#tests[@]}" -lt 21 ]]; then
  printf 'UNVERIFIED: expected >=5 check-*.sh and >=21 test-*.sh, got checks=%d tests=%d\n' "${#checks[@]}" "${#tests[@]}" >&2
  exit 2
fi

fixture_home="$(mktemp -d)"
trap 'rm -rf -- "$fixture_home"' EXIT
export HOME="$fixture_home"
export GIT_CONFIG_NOSYSTEM=1
unset BASH_ENV ENV GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE

pass=0
for script in "${checks[@]}" "${tests[@]}"; do
  printf '=== %s ===\n' "$script"
  rc=0
  bash "$script" || rc=$?
  if [[ "$rc" -ne 0 ]]; then
    printf 'FAIL: %s exited with %d\n' "$script" "$rc" >&2
    exit "$rc"
  fi
  pass=$((pass + 1))
done
printf 'ALL_PASSED=%d (checks=%d tests=%d)\n' "$pass" "${#checks[@]}" "${#tests[@]}"
VERIFY_STEP_3
```

Expected marker: exit `0` and `ALL_PASSED=26 (checks=5 tests=21)` (or higher if new checks/tests were added).

## 4. Isolated Runtime & Negative-Path Probes

Prove that rule checks catch regressions (not vacuously green) and that real runtime entry points (`phase-guard.mjs`, `harness-engine.sh`, `peer-invoke.sh`) enforce both positive and failure paths in disposable temp directories. Every negative probe asserts `exit 1` and its exact error marker; `harness-engine.sh` exercises both missing `evaluation.md` and `verdict: FAIL` at the evaluator gate; `peer-invoke.sh` uses a local stub `codex` binary on `PATH` and asserts the stub is never called.

```bash
bash <<'VERIFY_STEP_4'
set -euo pipefail
repo_root="$(pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1
unset BASH_ENV ENV GIT_CONFIG_GLOBAL GIT_DIR GIT_WORK_TREE

assert_neg_exit1() {
  local label="$1" rc="$2" out_file="$3" expected="$4"
  if [[ "$rc" -ne 1 ]]; then
    printf 'FAIL (%s): expected exit 1, got %d\n' "$label" "$rc" >&2
    cat "$out_file" >&2
    exit 1
  fi
  if ! grep -Fq -- "$expected" "$out_file"; then
    printf 'FAIL (%s): output missing expected marker: %s\n' "$label" "$expected" >&2
    cat "$out_file" >&2
    exit 1
  fi
}

# 1. Negative rule check: removing CREATE_PR_OK from a temp copy must exit 1 with token error
bad_engine="$tmp/harness-engine-bad.sh"
grep -v 'CREATE_PR_OK' "$repo_root/plugins/harness-engineering-skills/skills/harness/scripts/harness-engine.sh" > "$bad_engine"
rc=0
HARNESS_ENGINE_SCRIPT="$bad_engine" bash "$repo_root/scripts/check-create-pr-protocol-wiring.sh" >"$tmp/neg1.out" 2>&1 || rc=$?
assert_neg_exit1 "check-create-pr" "$rc" "$tmp/neg1.out" "missing token: CREATE_PR_OK"
echo "NEG_CHECK_CREATE_PR_OK (exit=$rc): $(tail -n 1 "$tmp/neg1.out")"

# 2. Negative rule check: stripping required section from review-loop SKILL.md temp copy must exit 1 with section error
bad_rl="$tmp/review-loop-bad.md"
printf '# Broken review-loop\n' > "$bad_rl"
rc=0
HARNESS_REVIEW_LOOP_SKILL="$bad_rl" bash "$repo_root/scripts/check-review-loop-fullverify-rules.sh" >"$tmp/neg2.out" 2>&1 || rc=$?
assert_neg_exit1 "check-review-loop" "$rc" "$tmp/neg2.out" "missing Documentation / Protocol Scope Rule section"
echo "NEG_CHECK_REVIEW_LOOP_OK (exit=$rc): $(tail -n 1 "$tmp/neg2.out")"

# 3. phase-guard.mjs runtime probe: execute warns on git push & gh pr create; pr/done/malformed allow silently
pg_dir="$tmp/phase-guard-fixture"
mkdir -p "$pg_dir/.harness/demo-task"
printf '{"task_id":"demo-task","phase":"execute"}\n' > "$pg_dir/.harness/demo-task/git-state.json"
out_warn="$(cd "$pg_dir" && printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/demo"}}\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["decision"]=="allow" and "demo-task" in d["message"] and "phase: execute" in d["message"], d' "$out_warn"
echo "PHASE_GUARD_WARN_OK: $out_warn"

out_pr_cmd="$(cd "$pg_dir" && printf '{"tool_name":"Bash","tool_input":{"command":"gh pr create --base main"}}\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d["decision"]=="allow" and "demo-task" in d["message"], d' "$out_pr_cmd"
echo "PHASE_GUARD_GH_PR_WARN_OK: $out_pr_cmd"

printf '{"task_id":"demo-task","phase":"pr"}\n' > "$pg_dir/.harness/demo-task/git-state.json"
out_pr="$(cd "$pg_dir" && printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/demo"}}\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"decision":"allow"}, d' "$out_pr"
echo "PHASE_GUARD_PR_ALLOW_OK: $out_pr"

printf '{"task_id":"demo-task","phase":"done"}\n' > "$pg_dir/.harness/demo-task/git-state.json"
out_done="$(cd "$pg_dir" && printf '{"tool_name":"Bash","tool_input":{"command":"git push origin feat/demo"}}\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"decision":"allow"}, d' "$out_done"
echo "PHASE_GUARD_DONE_ALLOW_OK: $out_done"

out_bad="$(cd "$pg_dir" && printf 'not-json\n' | node "$repo_root/plugins/harness-engineering-skills/skills/harness/hooks/phase-guard.mjs")"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"decision":"allow"}, d' "$out_bad"
echo "PHASE_GUARD_MALFORMED_OK: $out_bad"

# 4. harness-engine.sh runtime: init -> re-read git-state.json -> begin-checkpoint + end-iteration -> evaluator gate (missing eval + verdict FAIL)
eng_repo="$tmp/eng-repo"
mkdir -p "$eng_repo"
git -C "$eng_repo" init -q -b main
git -C "$eng_repo" config user.email "verify@example.com"
git -C "$eng_repo" config user.name "Verify Bot"
printf 'hello\n' > "$eng_repo/README.md"
git -C "$eng_repo" add README.md
git -C "$eng_repo" commit -q -m "init"

engine_bin="$repo_root/plugins/harness-engineering-skills/skills/harness/scripts/harness-engine.sh"
(cd "$eng_repo" && bash "$engine_bin" init --task-id verify-smoke) >"$tmp/eng-init.out"
test -f "$eng_repo/.harness/verify-smoke/git-state.json"
re_read="$(python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(d["task_id"], d["phase"])' "$eng_repo/.harness/verify-smoke/git-state.json")"
test "$re_read" = "verify-smoke init"
echo "ENGINE_INIT_REREAD_OK: $re_read"

(cd "$eng_repo" && bash "$engine_bin" begin-checkpoint --task-id verify-smoke --checkpoint 01) >"$tmp/eng-begin.out"
iter1_dir="$eng_repo/.harness/verify-smoke/checkpoints/01/iter-1"
mkdir -p "$iter1_dir"
printf '# Output summary\n' > "$iter1_dir/output-summary.md"
(cd "$eng_repo" && bash "$engine_bin" end-iteration --task-id verify-smoke --checkpoint 01) >"$tmp/eng-iter.out"

rc=0
(cd "$eng_repo" && bash "$engine_bin" pass-checkpoint --task-id verify-smoke --checkpoint 01) >"$tmp/eng-neg.out" 2>&1 || rc=$?
assert_neg_exit1 "pass-checkpoint-eval-missing" "$rc" "$tmp/eng-neg.out" "PHASE_BLOCKED"
assert_neg_exit1 "pass-checkpoint-eval-missing-reason" "$rc" "$tmp/eng-neg.out" "evaluation.md not found"
echo "ENGINE_NEG_EVAL_MISSING_OK (exit=$rc): $(grep -m1 '^REASON=' "$tmp/eng-neg.out")"

printf -- '---\nverdict: FAIL\n---\n\n# Evaluation\nFailed check.\n' > "$iter1_dir/evaluation.md"
printf 'eval-session-fail-01\n' > "$iter1_dir/evaluator-session-id.txt"
rc=0
(cd "$eng_repo" && bash "$engine_bin" pass-checkpoint --task-id verify-smoke --checkpoint 01) >"$tmp/eng-fail.out" 2>&1 || rc=$?
assert_neg_exit1 "pass-checkpoint-eval-fail" "$rc" "$tmp/eng-fail.out" "PHASE_BLOCKED"
assert_neg_exit1 "pass-checkpoint-eval-fail-reason" "$rc" "$tmp/eng-fail.out" "verdict is FAIL; checkpoint pass requires PASS"
echo "ENGINE_NEG_EVAL_FAIL_OK (exit=$rc): $(grep -m1 '^REASON=' "$tmp/eng-fail.out")"

# 5. peer-invoke.sh negative path: local stub codex on PATH; invalid TOML must exit 1 before stub runs
stub_bin="$tmp/stub-bin"
mkdir -p "$stub_bin"
cat > "$stub_bin/codex" <<'STUB'
#!/usr/bin/env bash
printf 'CALLED: %s\n' "$*" > "${STUB_CODEX_LOG:?}"
exit 99
STUB
chmod +x "$stub_bin/codex"

bad_codex="$tmp/bad-codex-home"
mkdir -p "$bad_codex"
printf 'model_provider = "broken\n' > "$bad_codex/config.toml"
printf 'review prompt\n' > "$tmp/prompt.md"
rc=0
PATH="$stub_bin:$PATH" STUB_CODEX_LOG="$tmp/codex.called" CODEX_HOME="$bad_codex" \
  bash "$repo_root/plugins/harness-engineering-skills/skills/review-loop/scripts/peer-invoke.sh" \
  --peer codex --prompt-file "$tmp/prompt.md" --output-file "$tmp/peer.out" --timeout 10 \
  >"$tmp/peer-neg.out" 2>&1 || rc=$?
assert_neg_exit1 "peer-invoke-invalid-toml" "$rc" "$tmp/peer-neg.out" "Cannot parse Codex config"
if [[ -e "$tmp/codex.called" ]]; then
  echo "FAIL (peer-invoke-invalid-toml): stub codex was unexpectedly invoked" >&2
  cat "$tmp/codex.called" >&2
  exit 1
fi
echo "PEER_INVOKE_NEG_TOML_OK (exit=$rc, stub_called=false): $(head -n 1 "$tmp/peer-neg.out")"
VERIFY_STEP_4
```

Expected markers: `NEG_CHECK_CREATE_PR_OK`, `NEG_CHECK_REVIEW_LOOP_OK`, `PHASE_GUARD_WARN_OK`, `PHASE_GUARD_GH_PR_WARN_OK`, `PHASE_GUARD_PR_ALLOW_OK`, `PHASE_GUARD_DONE_ALLOW_OK`, `PHASE_GUARD_MALFORMED_OK`, `ENGINE_INIT_REREAD_OK`, `ENGINE_NEG_EVAL_MISSING_OK`, `ENGINE_NEG_EVAL_FAIL_OK`, and `PEER_INVOKE_NEG_TOML_OK`.

## 5. Cleanup & Evidence Checklist

- All temporary directories are created via `mktemp -d` and deleted by `trap 'rm -rf -- "$tmp"' EXIT`. No background services or ports are started.
- Confirm no untracked or ignored scratch remnants (including `.harness/*/` task dirs, `.review-loop/`, or `__pycache__`) were introduced:

```bash
bash <<'VERIFY_STEP_5'
set -euo pipefail
git status -sb --ignored
leaks="$(git status --porcelain --ignored | grep -E '^(!!|\?\?) (\.review-loop/|.*__pycache__/|\.harness/[^/]+/)' | grep -v '^\!\! \.harness/retro/' || true)"
if [[ -n "$leaks" ]]; then
  printf 'FAIL: verification scratch remnants detected:\n%s\n' "$leaks" >&2
  exit 1
fi
echo "CLEANUP_OK"
VERIFY_STEP_5
```
- Include in the verification report or PR body:
  - Target repo, branch, baseline SHA, and `HEAD` SHA.
  - Toolchain versions (`bash`, `python3`, `node`, `git`).
  - Exact commands run and key output markers from Steps 1–5.
  - Explicit manual boundaries and any environment gaps.

## Manual Boundaries (Not Automated Here)

- **Live Claude Code marketplace install** (`claude plugin marketplace add` / `claude plugin install harness-engineering-skills@stometa`): requires an interactive Claude Code host and GitHub network access.
- **Live cross-model peer execution** (`codex`, `claude`, `gemini` via `peer-invoke.sh`) and **live GitHub issue filing** (`scripts/file-retro-issue.sh`): intentionally excluded to avoid paid API calls, external side effects, and personal credentials; covered locally via stubbed CLIs in `scripts/test-peer-invoke.sh`, `scripts/test-file-retro-issue.sh`, and Step 4.
- **Browser / HTTP reload checks**: N/A — this repository ships no web UI or server.
