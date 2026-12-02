---
name: harness
version: 0.17.0
description: Run gated checkpoint workflows. Use when planning or executing a multi-step Harness task. Not for standalone peer review.
---

# Harness — Multi-Agent Orchestration

Run three controls throughout the task. Use repository tests, builds, contract checks, and explicit scope or security gates. Require independent review backed by evidence. Load the target repository map and keep planning, implementation, and review contexts separate.

## Protocol Loading

This skill splits into two protocol files to minimize context usage. **Read the one matching your intent before proceeding.**

| Intent | Trigger phrases | Action |
|--------|----------------|--------|
| **Planning** | "harness plan", "harness this task", "use harness", "harness spec" | Read [references/planning-protocol.md](references/planning-protocol.md) |
| **Execution** | "harness continue", "harness execute <task-id>", "harness <spec-name>" | Read [references/execution-protocol.md](references/execution-protocol.md) |

**After loading the protocol, follow it completely.** Do not proceed without reading the appropriate reference file.


## Recommended Workflow

Plan with the user and hand the approved spec to a fresh execution session. Run checkpoints → E2E → review-loop → full-verify → PR → retro. Either Claude Code or Codex can host both phases.

Use the host's agent runtime for isolated roles. For cross-model review, choose a different model through native dispatch, MCP, or a direct session. Use the bundled shell adapters for hosts that need CLI compatibility. The review and engine artifact contracts apply on every path.

## Prerequisites

- Git, Python 3, and a target Git repository.
- The five bundled role prompts in the plugin's `agents/` directory. Claude Code Generator setups can preload skills from `superpowers`.
- For shell dispatch, install the selected role or peer CLI. See [Codex-hosted execution](references/codex-mode.md).

## Engine Script

All deterministic state management is handled by `harness-engine.sh`. To locate it:

```bash
ENGINE="$(find ~/.claude/plugins/cache -path "*/harness/scripts/harness-engine.sh" -type f 2>/dev/null | head -1)"
```

If not found, try `find ~/.claude/skills -path "*/harness/scripts/harness-engine.sh"` or `find ~/.codex/skills -path "*/harness/scripts/harness-engine.sh"` as fallback. In a checked-out repo, `plugins/harness-engineering-skills/skills/harness/scripts/harness-engine.sh` is also valid.

Delegate ALL file-system and git bookkeeping to the engine.

## Configuration

| Setting | Default | Options |
|---------|---------|---------|
| `max_spec_rounds` | `3` | 1–5 |
| `max_eval_rounds` | `3` | 1–5 |
| `cross_model_review` | `true` | `true` → triggers `review-loop` after E2E, before PR |
| `cross_model_peer` | `codex` | `codex`, `claude`, `gemini` — use `claude` when Codex is the host |
| `cross_model_read_only` | `false` | `true` = report-only, `false` = iterative fix |
| `auto_retro` | `true` | `false` to skip retro |
| `claude_md_path` | `auto` | Path to CLAUDE.md. `auto` detects |
| `max_verify_rounds` | `3` | 1–5, max iterations for full-verify fix loop |
| `coverage_threshold` | `85` | Hard minimum — FAIL if below this % |
| `skip_full_verify` | `false` | `true` → skip full-verify phase |
| `autonomous_pr` | `true` | `false` → write `.harness/<task-id>/pr-handoff.md` instead of running `gh pr create` |
| `commit_lock_timeout_seconds` | `120` | 1-3600; 120s typical to absorb pre-commit hooks |
| `enable_parallel_cohorts` | `true` | `true`/`false`; false rejects multi-member cohorts |
| `max_parallel_cohort_size` | `4` | 1-16; 4 covers typical Agent-tool batch limits |

**Precedence**: defaults < `.harness/config.json` < invocation args

Read config: `$ENGINE read-config [--max-spec-rounds N] [--max-eval-rounds N] [--autonomous-pr true|false] ...`

## Architecture

The host coordinates the Planner, Convention Scout, Spec Evaluator, Generator, Evaluator, and Retro roles. Use a fresh Generator and Evaluator per checkpoint in Claude Code or Codex. The latest checkpoint verdict and evaluator session proof, E2E verdict, and review completion artifacts gate transitions. Use the engine for state changes.

<a id="file-system-layout"></a>

The engine stores task state under `.harness/<task-id>/` and adds ignore entries during init. Keep project config and retros under `.harness/config.json` and `.harness/retro/`. See the quick reference for artifact paths and schemas.

## Reference Files

- [references/planning-protocol.md](references/planning-protocol.md) — Session 1: spec creation and review (Claude Code recommended)
- [references/execution-protocol.md](references/execution-protocol.md) — Session 2: checkpoint execution through retro (Codex recommended)
- [references/protocol-quick-ref.md](references/protocol-quick-ref.md) — All file format specs (passed to agents via prompt)
- [references/checkpoint-definition.md](references/checkpoint-definition.md) — Checkpoint definition, numbering, granularity, scope constraint, and Planner guidance
- [references/codex-mode.md](references/codex-mode.md) — Codex-hosted sub-agent dispatch details
