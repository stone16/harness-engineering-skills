<p align="center"><a href="README.md">English</a> | <a href="README.zh-CN.md">中文</a></p>

# Harness Engineering Skills

Stometa's public curated Claude Code skillset — a small, opinionated set of skills we use ourselves, published periodically.

[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)
[![Claude Code](https://img.shields.io/badge/Claude_Code-Plugin-blueviolet)](https://claude.ai/claude-code)
[![Peer: Codex](https://img.shields.io/badge/peer-Codex_CLI-74aa9c)](https://github.com/openai/codex)
[![Peer: Gemini](https://img.shields.io/badge/peer-Gemini_CLI-4285F4)](https://github.com/google-gemini/gemini-cli)

## At a glance

**What it is**: A Claude Code plugin with two engineering skills — `review-loop` (cross-model code review) and `harness` (multi-agent task orchestration). This repository is their public canonical source; changes are reviewed and released here.

**What it does**: Coordinates a Plan → Generate → Evaluate → Retro pipeline with isolated planning and execution sessions, a fresh evaluator context per checkpoint, engine-enforced gates, and independent peer review.

**What problems it solves**:

| Failure mode | How it shows up | What Harness does |
|---|---|---|
| **Context drift** | Planning, coding, and review share one growing context — the model drifts further with each turn | Two-session split + fresh sub-agent per checkpoint (eigenbehavior reset) |
| **Self-certification** | The LLM that wrote the code also judges whether it passes | Engine script rejects any `pass-checkpoint` where the evaluator session id matches a prior checkpoint in the same task |
| **Echo-chamber review** | The same model reviews its own work and misses its own blind spots | Choose a different model for independent review and use a fresh session for final approval |

## Minimal Harness

As models become stronger, keep the Harness focused on three jobs.

1. **Deterministic gates.** Run tests, builds, contract checks, and checks for explicit red lines such as scope or security constraints. Record the commands and results, and block advancement when a required gate fails.
2. **Cross-model review.** Give a different model a fresh context, the exact diff or commit, and the acceptance criteria. Require findings with a location, impact, and evidence. Record how each finding was resolved, then ask a fresh reviewer to assess the final commit. Use the repository's [review prompt](plugins/harness-engineering-skills/skills/review-loop/references/prompt-templates.md) and [synthesis protocol](plugins/harness-engineering-skills/skills/review-loop/references/synthesis-protocol.md).
3. **Context hygiene.** Start with a short “Where things live” table in the project's `AGENTS.md`. Point agents to canonical paths, rules, and verification commands. Update the map when those change, and keep planning, implementation, and review in separate contexts to limit drift.

Prefer host-native multi-agent orchestration when it can dispatch the intended reviewer model in a fresh context. Use MCP when it can connect to an independent reviewer, or hand the same review brief to a different model directly. Native orchestration and MCP reduce the need to maintain local CLI flags, timeouts, and provider configuration across hosts. Each path still needs the review evidence and final verdict.

## Workflow at a glance

Two phases, **hard context boundary** between them. Each phase contains its own fresh-sub-agent iteration loop. The engine script is the only entity that can advance phase state — the LLM cannot self-certify.

```mermaid
flowchart TB
    YOU(["You"])

    subgraph P["① Plan  ·  Session 1"]
        direction LR
        PL["Planner"] <-->|"draft ↔ revise"| SE["Spec Evaluator\nfresh sub-agent"]
    end

    subgraph E["② Execute  ·  Session 2 (one fresh sub-agent per checkpoint)"]
        direction TB
        GN["Generator\nfresh sub-agent"] <-->|"implement ↔ verify"| EV["Evaluator\nfresh sub-agent"]
        EV -->|"all CPs pass"| RL["Cross-model peer review\nCodex ∣ Gemini"]
    end

    PR[/"Open PR"/]
    RT[("Persistent retro\nlearnings → next task")]

    YOU -->|"harness plan"| P
    P -. "context isolation" .-> E
    RL --> PR --> RT
    RT -.->|"accumulated learnings"| YOU

    classDef fresh stroke:#d97706,stroke-width:2px
    class SE,GN,EV fresh
```

**Legend** — orange-bordered nodes are **fresh independent sub-agents** (drift firewall); dashed arrows are cross-session / cross-task information flows that carry no shared context.

### Hosts and roles

The model running each role is decoupled from the model hosting the session — that's why the same pipeline works whether you start in Claude Code or Codex.

| Role | Who plays it | Notes |
|---|---|---|
| **Orchestrator host** (Session 1 + 2) | Claude Code CLI **or** Codex CLI | Symmetric. Recommended split: Claude Code for Session 1, Codex for Session 2. |
| **Spec Evaluator** | Claude (sub-agent or via `claude-agent-invoke.sh`) | Stable across hosts. |
| **Generator** | Active host LLM (Claude or Codex) | Inherits the host. |
| **Evaluator / E2E / Retro** | Claude (sub-agent or via `claude-agent-invoke.sh`) | Engine rejects same-context self-evaluation. |
| **`review-loop` peer** (cross-model gate) | Different reviewer model | The bundled shell path accepts `codex`, `claude`, or `gemini` and can fall back to another installed CLI. Verify the actual reviewer model. |

## What makes Harness different

| Concern | Typical multi-agent loop | This Harness skill |
|---|---|---|
| **Context drift** | One growing context across plan → code → review | Two-session split + fresh sub-agent per checkpoint (eigenbehavior reset) |
| **Self-certification** | LLM judges its own output | `harness-engine.sh` blocks `pass-checkpoint` until the latest `evaluation.md` has `verdict: PASS` **and** the evaluator session id was not reused by any prior checkpoint. The same self-certification gate applies to `pass-cohort`: cohort status (`passed` / `partial-pass`) is computed from per-CP `evaluation.md` verdicts and engine-side state, never from LLM claims about cohort completion. |
| **Echo-chamber review** | Same model reviews itself | The review protocol calls for a different reviewer model and a **fresh-session final approval pass** |
| **Black-box state** | State implicit in chat history | All state on disk (`.harness/<task-id>/`, `git-state.json`), one engine script owns the phase machine, every transition is auditable |
| **No memory across tasks** | Each task starts cold | Persistent `.harness/retro/` (git-tracked) accumulates error patterns, rule proposals, and skill defects — closes the cybernetic feedback loop |
| **Tool-use bias** | Lock-in to one CLI / one vendor | Orchestrator host and review peer are independently swappable; the same engine and gates run on Claude Code or Codex |

## Skills

### `review-loop`

Cross-model iterative code review. The host evaluates independent findings, implements accepted fixes, and sends the updated changes for review. With the bundled CLI workflow, progress is recorded in `.review-loop/<session>/summary.md`.

### `harness`

Multi-agent orchestration for complex tasks. Coordinates a **Planner → Generator → Evaluator → Retro** pipeline with fresh sub-agents per checkpoint and lessons recorded across tasks. The split-host workflow uses Claude Code to plan the spec, Codex to execute it, and independent review before PR.

## Install

```bash
claude plugin marketplace add https://github.com/stone16/harness-engineering-skills
claude plugin install harness-engineering-skills@stometa
```

Verify:

```bash
claude plugin list | grep harness-engineering-skills
```

## Prerequisites

- **Required**: `git`, `python3`, Claude Code with the [`superpowers`](https://github.com/anthropics/claude-code) plugin installed.
- **Shell compatibility path**. Install the chosen peer CLI (`codex`, `claude`, or `gemini`). Codex config filtering requires Python 3.11+ when a source `config.toml` exists.
- **Optional**: `gh` CLI for PR-scoped review detection.

## Usage

### `review-loop` (standalone)

Inside a Claude Code session, once the plugin is installed:

```
/review-loop
```

Variants: `review loop with gemini`, `review loop, max 3 rounds`, `review loop for PR 42`, `review loop for commit abc123`.

For the bundled CLI workflow, set `peer_reviewer` to `codex`, `claude`, or `gemini` in the project's `.review-loop/config.json` or select it per invocation. The loop iterates until peer and host reach `CONSENSUS`, then runs a fresh-session final approval pass before writing `summary.md`.

### Shell peer wrapper

`peer-invoke.sh` is an optional compatibility layer for running a local peer CLI. From the repository under review, use the wrapper at its installed skill path.

```bash
bash /path/to/review-loop/scripts/peer-invoke.sh --peer codex \
  --prompt-file prompt.md --output-file peer-output.md --timeout 600
```

- **macOS timeout.** The wrapper uses `timeout` or `gtimeout` when available. Homebrew's `brew install coreutils` provides `gtimeout`. The Bash fallback also passes the prompt on stdin and returns 124 on timeout.
- **Non-default Codex provider.** Check `$CODEX_HOME/config.toml` (default `~/.codex/config.toml`) for the top-level `model_provider`, its matching `[model_providers.<name>]` table for a custom provider, and the credential mechanism it expects. If it uses `env_key`, verify that the named variable is available to the peer process. The wrapper copies the provider selection and matching table into a temporary config and strips inherited `CODEX_API_KEY` by default. Invalid TOML stops the wrapper before Codex starts.

### `harness` (orchestrated task)

Two recommended entry patterns — both produce the identical pipeline shown in the diagram above:

**Pattern A — Claude Code drives planning, Codex drives execution (recommended):**

```
# Session 1, in Claude Code
harness plan <task-id>          # interactive spec creation + spec review

# Session 2, in Codex (fresh process, planning context discarded by design)
harness execute <task-id>       # checkpoints → E2E → review-loop → full-verify → PR → retro
```

**Pattern B — single host (Claude Code or Codex) for everything:**

```
harness plan <task-id>
harness continue                # same host runs both phases
```

Pick the cross-model peer once in `.harness/config.json`:

```json
{ "cross_model_review": true, "cross_model_peer": "gemini" }
```

`harness` will not let `pass-checkpoint`, `pass-e2e`, `pass-review-loop`, or `pass-full-verify` succeed unless the corresponding artifacts exist with the right verdict — the engine is the gatekeeper, not the LLM.

## License

Apache-2.0 — see [LICENSE](LICENSE).

## Origin and related

This repository owns the public `review-loop` and `harness` implementations. Placement, evidence, and Promotion principles for future Stometa Skills are documented in [`stometa-skills`](https://github.com/stone16/stometa-skills). Issues and pull requests are welcome on the [GitHub tracker](https://github.com/stone16/harness-engineering-skills/issues).
