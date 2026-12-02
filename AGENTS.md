# Harness Engineering Skills

## Where things live

| Task | Canonical path |
|---|---|
| Installation, public usage, and supported hosts | `README.md`, `README.zh-CN.md`, `llms.txt` |
| Public plugin registration | `.claude-plugin/marketplace.json`, `plugins/harness-engineering-skills/.claude-plugin/plugin.json` |
| Checkpoint workflow and on-disk contracts | `plugins/harness-engineering-skills/skills/harness/` |
| Independent review protocol and shell compatibility | `plugins/harness-engineering-skills/skills/review-loop/` |
| Role prompts | `plugins/harness-engineering-skills/agents/` |
| Repository verification and fixtures | `scripts/` |
| Current project settings | `.harness/config.json` |
| Decisions and historical retrospectives | `docs/adr/`, `.harness/retro/` |

Run the local suite in [scripts/README.md](scripts/README.md). Preserve plugin names, install commands, CLI flags, output markers, artifact schemas, and existing links. Update both READMEs, llms.txt, and the relevant protocol when public behavior changes. Update this map with moved entry points or changed verification commands. Keep historical records in their original context.

Hand off independent review with the exact diff or commit, acceptance criteria, and test results. Keep reviewer context separate from implementation.
