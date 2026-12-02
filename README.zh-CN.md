<p align="center"><a href="README.md">English</a> | <a href="README.zh-CN.md">中文</a></p>

# Harness 工程化技能集

Stometa 对外公开的 Claude Code 精选技能集 —— 一套我们自己每天在用、并按批次对外发布的小而克制的技能。

[![License](https://img.shields.io/badge/License-Apache_2.0-blue.svg)](https://opensource.org/licenses/Apache-2.0)
[![Claude Code](https://img.shields.io/badge/Claude_Code-Plugin-blueviolet)](https://claude.ai/claude-code)
[![Peer: Codex](https://img.shields.io/badge/peer-Codex_CLI-74aa9c)](https://github.com/openai/codex)
[![Peer: Gemini](https://img.shields.io/badge/peer-Gemini_CLI-4285F4)](https://github.com/google-gemini/gemini-cli)

## 一眼看清

**是什么**：Claude Code 插件，包含两个工程化技能——`review-loop`（跨模型代码审查）和 `harness`（多智能体任务编排）。本仓库是这两个 Skill 的 public canonical source，所有变更都在这里 review 与发布。

**做什么**：把规划 → 生成 → 评审 → 复盘串成一条流水线。规划与执行分开，每个 checkpoint 使用新的评审上下文，过关由引擎判定，代码由独立 peer 复审。

**解决什么**：

| 痛点 | 现象 | Harness 的解法 |
|------|------|----------------|
| **上下文漂移** | 规划→编码→评审共用一个越积越长的上下文，模型越写越偏 | 双会话强制隔离 + 每 checkpoint 全新子智能体（eigenbehavior 重置） |
| **自我盖章** | LLM 给自己的产出下结论，无法客观评判 | 引擎脚本拒绝 session id 重复的自评；evaluator 必须是独立进程 |
| **回音壁评审** | 同一个模型自审自改，容易漏掉自身盲区 | 换一个模型独立复审，终审用全新会话 |

## 极简 Harness

模型越强，Harness 越应该收敛到三件事。

1. **确定性门禁。** 跑测试、构建、契约校验，以及范围和安全约束等红线检查。记录命令和结果，必跑项失败就停止推进。
2. **跨模型复审。** 把准确的 diff 或 commit、验收标准交给另一个模型，用新上下文独立审查。每条 finding 给出位置、影响和证据，记录处理结果，再用全新会话审最终 commit。沿用仓库的[评审模板](plugins/harness-engineering-skills/skills/review-loop/references/prompt-templates.md)和[裁决协议](plugins/harness-engineering-skills/skills/review-loop/references/synthesis-protocol.md)。
3. **上下文卫生。** 在项目 `AGENTS.md` 放一张短的 “Where things live” 地图表，指向权威路径、规则和验证命令。路径或规则变更时同步更新，规划、实现、评审分别开上下文，减少漂移。

宿主能用新上下文派发指定模型时，优先用原生多 Agent 编排。能通过 MCP 接上独立评审者，就把同一份 brief 交过去，也可以直接开另一个模型会话。原生编排和 MCP 可以减少跨宿主维护 CLI 参数、超时和 provider 配置的成本。每条路径都要交回评审证据和终审裁决。

## 工作流总览

两个阶段，**上下文严格隔离**。每个阶段内部都有独立子智能体的迭代回路，引擎脚本是唯一的闸门持有者。

```mermaid
flowchart TB
    YOU(["你"])

    subgraph P["① 规划阶段  ·  Session 1"]
        direction LR
        PL["规划者"] <-->|"草稿 ↔ 修订"| SE["Spec 评审者\n独立子智能体"]
    end

    subgraph E["② 执行阶段  ·  Session 2（每 Checkpoint 独立）"]
        direction TB
        GN["生成者\n独立子智能体"] <-->|"实现 ↔ 验证"| EV["评审者\n独立子智能体"]
        EV -->|"全部 CP 通过"| RL["跨模型同行评审\nCodex ∣ Gemini"]
    end

    PR[/"PR 合入"/]
    RT[("持久化复盘\n经验沉淀 → 下次任务")]

    YOU -->|"harness plan"| P
    P -. "上下文隔离" .-> E
    RL --> PR --> RT
    RT -.->|"经验反哺"| YOU

    classDef fresh stroke:#d97706,stroke-width:2px
    class SE,GN,EV fresh
```

**图例** —— 橙色描边节点：**全新独立子智能体**（防漂移防火墙）；虚线箭头：跨会话/跨任务的信息流，不共享上下文。

### 角色与宿主对照

每个角色由谁来扮演，与会话宿主是哪个 LLM 解耦 —— 这正是同一套流水线在 Claude Code 起手和在 Codex 起手都能跑通的原因。

| 角色 | 由谁扮演 | 说明 |
|---|---|---|
| **编排宿主**（Session 1 + 2） | Claude Code CLI **或** Codex CLI | 对称可换。推荐拆法：Session 1 用 Claude Code，Session 2 用 Codex。 |
| **Spec Evaluator** | Claude（子智能体或通过 `claude-agent-invoke.sh`） | 跨宿主稳定不变。 |
| **Generator** | 当前宿主 LLM（Claude 或 Codex） | 跟随宿主。 |
| **Evaluator / E2E / Retro** | Claude（子智能体或通过 `claude-agent-invoke.sh`） | 引擎拒绝同上下文自评。 |
| **`review-loop` peer**（跨模型门禁） | 另一个评审模型 | 内置 Shell 路径支持 `codex`、`claude`、`gemini`，也可能回退到其他已安装的 CLI。确认实际运行的评审模型。 |

## 这套 Harness 与常见多智能体方案的差异

| 关注点 | 常见多智能体回路 | 本仓库的 Harness |
|---|---|---|
| **上下文漂移** | 规划 → 编码 → 评审共用一个不断膨胀的上下文 | 双会话拆分 + 每个 checkpoint 全新子智能体（eigenbehavior 重置） |
| **自我盖章** | LLM 给自己产出的代码下结论 | `harness-engine.sh` 在最新 `evaluation.md` 不是 `verdict: PASS`、且 evaluator session id 与历史 checkpoint 重复时，直接拒绝 `pass-checkpoint` |
| **回音壁式评审** | 同模型自评自审 | 评审协议要求换模型独立复审，并在最终通过前用**全新会话**终审 |
| **黑盒状态** | 状态隐式藏在聊天上下文里 | 全部状态落盘（`.harness/<task-id>/`、`git-state.json`），单一引擎脚本掌管阶段机，每次状态迁移都可审计 |
| **任务间无记忆** | 每个任务从零开始 | 持久化的 `.harness/retro/`（纳入 git）累积错误模式、规则提案、技能缺陷 —— 闭合控制论反馈环 |
| **工具锁定** | 强绑定单一 CLI / 单一厂商 | 编排宿主和评审 peer 各自可换；同一套引擎和闸门在 Claude Code 与 Codex 上都能跑 |

## 技能清单

### `review-loop`

跨模型的迭代式代码审查。宿主评估独立审查的 findings，修复采纳项，再把更新后的改动送审。走内置 CLI 流程时，可在 `.review-loop/<session>/summary.md` 查看进度。

### `harness`

面向复杂任务的多智能体编排。按 **Planner → Generator → Evaluator → Retro** 推进，每个 checkpoint 使用新的子智能体，跨任务保留复盘记录。双宿主流程由 Claude Code 规划 spec，Codex 执行，发 PR 前做独立复审。

## 安装

```bash
claude plugin marketplace add https://github.com/stone16/harness-engineering-skills
claude plugin install harness-engineering-skills@stometa
```

验证安装：

```bash
claude plugin list | grep harness-engineering-skills
```

## 前置条件

- **必需**：`git`、`python3`，以及已安装 [`superpowers`](https://github.com/anthropics/claude-code) 插件的 Claude Code。
- **Shell 兼容路径。** 按需安装 `codex`、`claude` 或 `gemini` CLI。Codex 源目录里有 `config.toml` 时，筛选配置需要 Python 3.11+。
- **可选**：`gh` CLI，用于按 PR 范围检测审查上下文。

## 使用

### `review-loop`（独立使用）

插件安装好后，在 Claude Code 会话里：

```
/review-loop
```

变体：`review loop with gemini`、`review loop, max 3 rounds`、`review loop for PR 42`、`review loop for commit abc123`。

走内置 CLI 流程时，在项目的 `.review-loop/config.json` 中设置 `peer_reviewer` 为 `codex`、`claude` 或 `gemini`，也可以在调用时指定。Peer 与宿主达成 `CONSENSUS` 后，用全新会话终审，再写入 `summary.md`。

### Shell peer wrapper

`peer-invoke.sh` 是调用本地同行 CLI 的可选兼容层。在待审仓库中运行 skill 安装目录下的脚本。

```bash
bash /path/to/review-loop/scripts/peer-invoke.sh --peer codex \
  --prompt-file prompt.md --output-file peer-output.md --timeout 600
```

- **macOS 超时。** 优先使用 `timeout` 或 `gtimeout`。Homebrew 的 `brew install coreutils` 提供 `gtimeout`。Bash fallback 同样从 stdin 传递 prompt，超时返回 124。
- **Codex 非默认 provider。** 检查 `$CODEX_HOME/config.toml`（默认 `~/.codex/config.toml`）的顶层 `model_provider`、自定义 provider 对应的 `[model_providers.<name>]` 表，以及配置采用的认证方式。使用 `env_key` 时，确认对应的环境变量对 peer 进程可用。Wrapper 会把 provider 选择和对应表复制到临时配置，默认移除继承的 `CODEX_API_KEY`。TOML 解析失败会在启动 Codex 前报错。

### `harness`（编排任务）

两种推荐入口 —— 都对应上方流程图里同一条流水线：

**模式 A —— Claude Code 负责规划，Codex 负责执行（推荐）：**

```
# Session 1，在 Claude Code 中
harness plan <task-id>          # 交互式产出 spec 并完成 spec 评审

# Session 2，在 Codex 中（全新进程，规划上下文按设计被丢弃）
harness execute <task-id>       # checkpoints → E2E → review-loop → full-verify → PR → retro
```

**模式 B —— 单一宿主（Claude Code 或 Codex）跑完整流程：**

```
harness plan <task-id>
harness continue                # 同一宿主跑完两个阶段
```

跨模型 peer 在 `.harness/config.json` 里一次性指定：

```json
{ "cross_model_review": true, "cross_model_peer": "gemini" }
```

只要对应产物缺失或裁决不是 PASS，`harness` 就不会让 `pass-checkpoint`、`pass-e2e`、`pass-review-loop`、`pass-full-verify` 通过 —— 守门人是引擎，不是 LLM。

## 许可证

Apache-2.0 —— 详见 [LICENSE](LICENSE)。

## 来源与相关项目

本仓库维护公开的 `review-loop` 与 `harness` 实现。未来 Stometa Skills 的 placement、evidence 与 Promotion 原则记录在 [`stometa-skills`](https://github.com/stone16/stometa-skills)。Issue 和 PR 欢迎提到 [GitHub tracker](https://github.com/stone16/harness-engineering-skills/issues)。
