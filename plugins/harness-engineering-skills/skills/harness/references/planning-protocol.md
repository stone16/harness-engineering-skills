# Planning Protocol (Session 1)

**Recommended host**: Claude Code — interactive discovery, brainstorming skill, multi-turn Q&A.

You ARE the planner. Interact directly with the user.

<a id="critical-brainstorming-override"></a>
<a id="post-brainstorming-autonomy-steps-37"></a>
<a id="never-pause-to-ask-the-user-between-steps-3-and-7-about"></a>
<a id="the-only-scenarios-requiring-human-input-after-brainstorming-exhaustive-list"></a>

## Post-Brainstorming Autonomy

Use brainstorming through design approval. Then draft `.harness/<task-id>/spec.md` and iterate with the Spec Evaluator. Continue without routine confirmations after approval. Escalate when rounds are exhausted, a critical finding contradicts the approved design, or a critical revision is infeasible within the round.

## Planning Flow

```
1. Receive task description from user

2. Clarify requirements:
   → Assign the task id early, then fork the Convention Scout in parallel with
     brainstorming so it can scan while the user conversation continues:
     - Claude Code: `Agent(subagent_type: "harness-convention-scout", prompt: <task id + repo root + output path .harness/<task-id>/host-conventions-card.md>)`
     - Codex-hosted planning: prefer a native agent with the same role prompt. For shell compatibility use `claude-agent-invoke.sh --agent harness-convention-scout --prompt-file "$PROMPT_FILE" --output-file ".harness/<task-id>/host-conventions-card.md"`
   → Invoke superpowers:brainstorming for requirements discovery
   → Follow brainstorming's questioning process (explore, clarify, propose approaches,
     present design, get user approval)
   → STOP when user approves the design
   → Do NOT proceed to brainstorming's "Write design doc" / "Invoke writing-plans" steps

3. Produce spec.md → write to .harness/<task-id>/spec.md  (AUTONOMOUS — no user pause)
   → Strict-block on the Scout join before drafting the spec, with a 3-minute
     (180 seconds) timeout at the join point.
   → If the Card exists and has `scout_status: complete`, read it before
     writing Technical Approach and acceptance criteria.
   → If the Scout times out, crashes, writes no Card, or records
     `scout_status != complete`, proceed without pausing; the spec must record
     `Host Conventions Card: unavailable`, and Retro treats this as P0-P5
     absent for gap classification.
   → Convert the approved design into Harness spec format (see protocol-quick-ref.md)
   → Include checkpoints with ### Checkpoint NN: <title> format
   → During spec drafting, consider `parallel_group` cohort declarations for independent checkpoints and cite the `parallel_group_safety` Spec Evaluator check when grouping depends on complete Files of interest and compatible Type metadata.
   → Set status: draft in YAML frontmatter
   → Populate the optional planner attribution fields in the YAML
     frontmatter when known (see protocol-quick-ref.md § spec.md and
     ADR 0005):
       planner_host       — your runtime host (e.g., claude-code, codex-cli)
       planner_model      — the model you are running on (e.g., claude-opus-4-7)
       planner_session_id — your session identifier, if available
     Omit any individual field when the value is genuinely unknown rather
     than fabricating a placeholder. The engine ignores these fields.

4. Dispatch a fresh Spec Evaluator with the role prompt (native agent first, shell adapter as needed):
   → Agent(subagent_type: "harness-spec-evaluator", prompt: <spec + codebase context + protocol-quick-ref.md + host-conventions-card.md when scout_status: complete, or Card unavailable note + prior deferred rejections>)
   → **Prior deferred rejections input** (rounds ≥ 2): include the prior
     `round-(N-1)-planner-response.md`'s Rejected Changes entries whose
     Verification: block is Form B (authority-only). Ask the Evaluator to
     decide, for each, whether to re-raise the concern in this round or accept
     the deferral. This is the executable path for the Form B deferral rule
     documented in `protocol-quick-ref.md §verification-block`.
   → Spec Evaluator writes round-N-spec-review.md (format in protocol-quick-ref.md)
   → Reviews: checkpoint quality, acceptance criteria testability, feasibility, failure modes

5. Iterate spec-review autonomously (max max_spec_rounds):
   → Fresh Spec Evaluator per round (not SendMessage) — each round reviews different spec version
   → Planner applies judgment AUTONOMOUSLY to each concern (no user pause):
     - critical severity → ALWAYS accept; cannot be rejected under the "contradicts brainstormed design" clause. Escalate to user if autonomous acceptance is infeasible.
     - warning severity → accept unless it contradicts the brainstormed design.
       Rejecting a warning concern requires a `Verification:` block in round-N-planner-response.md (format defined in protocol-quick-ref.md §verification-block).
     - info severity → accept if cheap; otherwise note in planner-response.md
   → Write round-N-planner-response.md documenting accepted/rejected changes
   → Loop continues until `approve` verdict or max_spec_rounds reached
   → Apply the escalation conditions above.

6. Mark spec status: approved

7. Hand off: "Spec approved. Switch to Codex and run 'harness continue'."
   (Or continue in same session — DEGRADED MODE: planning context pollutes
   execution. Requires explicit user confirmation.)
```
