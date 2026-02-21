# up-down-verify

**Verify codebase integrity by inferring design from code, then checking code against design.**

The core insight: by excluding existing design docs during inference, you get an unbiased view of what the code *actually does* vs what was *intended*. Every pass re-infers the design from scratch — no accumulated assumptions, no inherited blind spots.

This is not a linter. It is not a test framework. It catches the class of bugs that pass all tests and linting because the code is internally consistent — just consistent with the wrong design.

---

## What It Catches vs What It Doesn't

**Catches:**
- **Semantic bugs** — code that calls correctly but with the wrong argument structure for its actual use (e.g., tokenizer receiving wrong sentence-pair format, silently degrading quality)
- **Design drift** — implementation has diverged from intent; no single file tells the full story
- **Hidden coupling** — undocumented cross-component dependencies, shared globals, implicit ordering
- **Incomplete implementations** — stubs, half-wired features, TODOs that became permanent

**Does not replace:**
- Unit tests (behavioral coverage)
- Static analysis / type checking
- Linting (style, syntax)

**Expected findings per run:**
- 0–2 real bugs (logic errors, boundary mismatches)
- 2–5 coupling/consistency issues (maintenance risks)
- 5–15 advisories (dead code, accidental behavior, ambiguous intent)

---

## The Flow

```
PREPARE → UP (infer design) → DOWN (verify) → loop until converged → OUTPUT → DESIGN GATE → APPLY
```

**UP phase:** Explore the codebase systematically (entry points → dependency graph → orphaned files). Write a design document to `_updown/design.md`. Source: code only — no `.md` files, no docs, no existing design.

**DOWN phase:** Walk through the inferred design section by section. Verify every claim — every invariant, every interface, every interaction arrow — against the actual code. Fix `HIGH` priority findings in place (each fix is a separate git commit). Flag `LOW` priority findings as advisories.

**Convergence check:** Count code-changing commits between passes (excluding `_updown/`). Zero → converged. Non-zero → repeat UP→DOWN, up to 3 iterations.

**OUTPUT phase:** Generate a structured change proposal from git history + advisories. Clear context — no bias from the UP/DOWN exploration process.

**Design Gate:** Validate every proposed change against the inferred design document before touching the original codebase. Locally correct fixes can still violate cross-component invariants. The gate classifies each change as `APPROVED` or `FLAGGED`. User resolves conflicts.

**Apply:** `cleanup.sh` patches only `APPROVED` changes into the original repo, then deletes the temp directory.

---

## Quick Start

```bash
# 1. Prepare an isolated working copy
WORKDIR=$(bash scripts/prepare.sh /path/to/your/codebase)
cd "$WORKDIR"

# 2. UP: infer design (Claude Code in plan mode — spawns sub-agents)
claude --permission-mode plan -p \
  "Explore this codebase systematically. Write a design doc to _updown/design.md \
  following _updown/design-template.md. Remove all placeholder comments. \
  Do NOT read any .md files."

# 3. Commit the design
[[ -s _updown/design.md ]] || { echo "ERROR: design.md not produced"; exit 1; }
git add _updown/design.md && git commit -m "UP pass 1: design inference"

# 4. DOWN: verify design against code
claude -p \
  "Read _updown/design.md and _updown/categories.md. Walk through design.md \
  section by section, verifying every claim against code. \
  HIGH priority findings: fix in place, git commit each fix individually. \
  LOW priority findings: append to _updown/advisories.md. \
  When done: git add -A && git tag pass-1"

# 5. Check convergence
COMMITS=$(git rev-list --count baseline..pass-1 -- ':!_updown/')
echo "Code-changing commits: $COMMITS"
# 0 → converged; >0 → repeat from step 2 (max 3 iterations)

# 6. OUTPUT: generate proposal (clear-context prompt)
claude -p \
  "Ignore prior conversation. Read git log --all --oneline and git diff baseline..HEAD. \
  Also read _updown/advisories.md. Write a structured change proposal to _updown/proposal.md."

# 7. Design Gate: validate proposals against design intent
claude -p \
  "Read _updown/design.md (source of truth) and _updown/proposal.md. \
  For each change: classify as APPROVED (comports with design) or FLAGGED (conflicts). \
  Write results to _updown/design-gate.md. When in doubt, flag."

# 8. Review, then apply approved changes
cat _updown/design-gate.md
bash scripts/cleanup.sh "$WORKDIR" /path/to/original --yes
```

---

## Prerequisites

- **bash** ≥ 4.0
- **git** (with `user.name` / `user.email` configured, or the script sets defaults)
- **rsync**
- **GNU find**
- An LLM with code-reading capability (Claude Code works; any capable LLM CLI will do)

---

## Repo Contents

```
SKILL.md              Full protocol specification (all phases, edge cases, agent mode)
scripts/
  prepare.sh          Creates isolated temp copy, strips design docs, inits git
  cleanup.sh          Applies approved changes to original, deletes temp dir
references/
  categories.md       Inconsistency taxonomy (code-bug, hidden-coupling, dead-code, ...)
templates/
  design-template.md  Format for the inferred design document (UP phase output)
```

---

## When to Use This

**Sweet spot:** Production systems with 20–100 files, 3+ months of accumulated drift, or unfamiliar codebases you're onboarding to.

**Not recommended for:** Tiny scripts (<10 files — just read them), massive monorepos (>200 files — partition first), or actively developed code with solid CI (tests + PR reviews are cheaper).

**Monorepos:** Run on logical subsystems independently (`services/api/`, `services/worker/`), not the whole repo.

**Cost reference:** A 40-file project, 2 full passes: ~25 min wall time, ~700K tokens (~$2 Sonnet / ~$20 Opus). A senior engineer doing the same systematic review: 3–4 hours, $300–600.

---

## Observations from Practice

Invariants are where bugs hide. The most impactful findings consistently come from invariant verification, not interface or interaction checks. Write invariants concretely — "handles errors gracefully" is not an invariant; "catches `IndexError` from FAISS and returns empty list" is.

The 512KB file size ceiling catches more junk than all extension-based filters combined. Source code is almost never >512KB; data files almost always are.

Convergence is fast. Two passes are usually sufficient: pass 1 finds real bugs, pass 2 finds precision issues in the design doc (zero code changes = converged).

---

## License

MIT — see [LICENSE](LICENSE).
