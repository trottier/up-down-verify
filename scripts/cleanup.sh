#!/usr/bin/env bash
set -euo pipefail

# Usage: cleanup.sh /tmp/updown-XXXX /path/to/original/codebase [--yes] [--skip-gate]
# Applies approved changes from the temp repo back to the original codebase,
# then removes the temp directory.
#
# Design Validation Gate:
#   If _updown/design-gate.md exists, only APPROVED changes are applied.
#   FLAGGED changes are excluded from the patch and reported to the user.
#   Use --skip-gate to bypass this filtering (e.g., if gate was done manually).
#
# Options:
#   --yes         Skip interactive prompts (required for agent/CI mode)
#   --skip-gate   Apply all changes, ignoring design-gate.md filtering

# =========================================================================
# Validate bash version
# =========================================================================
if [[ -z "${BASH_VERSION:-}" ]] || [[ "${BASH_VERSINFO[0]}" -lt 4 ]]; then
  echo "ERROR: This script requires bash >= 4.0" >&2
  exit 1
fi

# =========================================================================
# Parse arguments
# =========================================================================
WORKDIR="${1:?Usage: cleanup.sh WORKDIR ORIGINAL_PATH [--yes] [--skip-gate]}"
ORIGINAL="${2:?Usage: cleanup.sh WORKDIR ORIGINAL_PATH [--yes] [--skip-gate]}"
AUTO_YES=false
SKIP_GATE=false

shift 2
while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes|-y)
      AUTO_YES=true
      shift
      ;;
    --skip-gate)
      SKIP_GATE=true
      shift
      ;;
    *)
      echo "ERROR: Unknown option: $1" >&2
      echo "Usage: cleanup.sh WORKDIR ORIGINAL_PATH [--yes] [--skip-gate]" >&2
      exit 1
      ;;
  esac
done

# =========================================================================
# Validate paths
# =========================================================================
if [[ ! -d "$WORKDIR" ]]; then
  echo "ERROR: WORKDIR does not exist: $WORKDIR" >&2
  exit 1
fi
WORKDIR="$(cd "$WORKDIR" && pwd)"

if [[ ! -d "$ORIGINAL" ]]; then
  echo "ERROR: ORIGINAL does not exist: $ORIGINAL" >&2
  exit 1
fi
ORIGINAL="$(cd "$ORIGINAL" && pwd)"

if [[ ! -d "$WORKDIR/.git" ]]; then
  echo "ERROR: $WORKDIR is not a git repo (was it created by prepare.sh?)" >&2
  exit 1
fi

# Safety check: verify WORKDIR looks like an up-down temp directory
if [[ "$WORKDIR" != /tmp/updown-* ]]; then
  echo "ERROR: WORKDIR must be a /tmp/updown-* path created by prepare.sh" >&2
  echo "Got: $WORKDIR" >&2
  exit 1
fi

# Validate that ORIGINAL matches the source used to create WORKDIR
EXPECTED_SOURCE="$(<"$WORKDIR/.updown_source" 2>/dev/null || echo "")"
if [[ -n "$EXPECTED_SOURCE" && "$EXPECTED_SOURCE" != "$ORIGINAL" ]]; then
  echo "WARN: This temp dir was created from: $EXPECTED_SOURCE" >&2
  echo "      But you're trying to apply to:  $ORIGINAL" >&2
  if [[ "$AUTO_YES" == true ]]; then
    echo "ERROR: Source mismatch in non-interactive mode. Aborting." >&2
    exit 1
  fi
  read -p "Continue anyway? [y/N] " -n 1 -r
  echo >&2
  if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    exit 1
  fi
fi

# =========================================================================
# Design Validation Gate filtering
# =========================================================================
cd "$WORKDIR"
GATE_FILE="$WORKDIR/_updown/design-gate.md"
FLAGGED_COMMITS=()
HAS_GATE=false

if [[ "$SKIP_GATE" == false && -f "$GATE_FILE" ]]; then
  HAS_GATE=true
  echo "Design gate found: $GATE_FILE" >&2

  # Count approved and flagged
  APPROVED_COUNT=$(grep -c '✅ APPROVED\|APPROVED' "$GATE_FILE" 2>/dev/null || echo 0)
  FLAGGED_COUNT=$(grep -c '⚠️ FLAGGED\|FLAGGED' "$GATE_FILE" 2>/dev/null || echo 0)
  echo "  Approved: $APPROVED_COUNT, Flagged: $FLAGGED_COUNT" >&2

  if [[ "$FLAGGED_COUNT" -gt 0 ]]; then
    echo "" >&2
    echo "⚠ $FLAGGED_COUNT change(s) were FLAGGED by the design validation gate." >&2
    echo "  These will NOT be included in the patch." >&2
    echo "  Review _updown/design-gate.md for conflicts and resolution options." >&2
    echo "" >&2

    # Extract flagged commit subjects from gate file to build exclusion list.
    # Gate file uses "### Change: [category] component: description" format,
    # which matches the git commit message format from the DOWN phase.
    # We collect commit hashes for flagged changes to exclude from the patch.
    while IFS= read -r line; do
      # Match lines like: ### Change: [code-bug] component: description
      if [[ "$line" =~ ^###[[:space:]]+Change:[[:space:]]+(.*) ]]; then
        change_desc="${BASH_REMATCH[1]}"
        # Check if this change is flagged (look ahead for FLAGGED status)
        is_flagged=false
      fi
      if [[ "$line" =~ FLAGGED ]]; then
        is_flagged=true
      fi
      if [[ "$line" =~ ^###[[:space:]]+Change: && "${is_flagged:-false}" == true ]]; then
        # Find the commit hash matching this description
        commit_hash=$(git log --all --oneline --grep="$change_desc" --format="%H" | head -1)
        if [[ -n "$commit_hash" ]]; then
          FLAGGED_COMMITS+=("$commit_hash")
        fi
        is_flagged=false
      fi
    done < "$GATE_FILE"
  fi
elif [[ "$SKIP_GATE" == true ]]; then
  echo "Design gate skipped (--skip-gate)." >&2
elif [[ ! -f "$GATE_FILE" ]]; then
  echo "No design gate file found — applying all changes." >&2
  echo "  (Run the design validation gate first, or use --skip-gate)" >&2
fi

# =========================================================================
# Generate patch
# =========================================================================
echo "Generating patch from baseline to HEAD..." >&2

# Generate patch excluding _updown/ directory (that's our working area, not project code)
PATCH_FILE="/tmp/updown-patch-$(date +%s).patch"

if [[ "$HAS_GATE" == true && ${#FLAGGED_COMMITS[@]} -gt 0 ]]; then
  # Generate patch excluding flagged commits by building a per-commit patch
  # and concatenating only approved commits
  echo "Filtering patch to exclude ${#FLAGGED_COMMITS[@]} flagged commit(s)..." >&2
  : > "$PATCH_FILE"  # truncate

  # Walk commits from baseline to HEAD, include only non-flagged ones
  for commit in $(git rev-list --reverse baseline..HEAD); do
    skip=false
    for flagged in "${FLAGGED_COMMITS[@]}"; do
      if [[ "$commit" == "$flagged" ]]; then
        skip=true
        subject=$(git log -1 --format="%s" "$commit")
        echo "  Excluding flagged: $subject" >&2
        break
      fi
    done
    if [[ "$skip" == false ]]; then
      git diff "${commit}^" "$commit" -- ':!_updown/' >> "$PATCH_FILE" 2>/dev/null || true
    fi
  done
else
  git diff baseline HEAD -- ':!_updown/' > "$PATCH_FILE" 2>/dev/null || true
fi

if [[ ! -s "$PATCH_FILE" ]]; then
  echo "No code changes to apply (design-only changes or all changes flagged)." >&2
  rm -f "$PATCH_FILE"
else
  echo "Patch saved to: $PATCH_FILE" >&2
  echo "Lines changed:" >&2
  diffstat "$PATCH_FILE" 2>/dev/null || wc -l < "$PATCH_FILE"

  # Validate patch applies cleanly
  echo "" >&2
  echo "Validating patch applies cleanly..." >&2
  if (cd "$ORIGINAL" && git apply --check "$PATCH_FILE" 2>/dev/null); then
    echo "✓ Patch applies cleanly" >&2
  else
    echo "⚠ WARNING: Patch does not apply cleanly to current HEAD" >&2
    echo "  The original codebase may have changed during analysis." >&2
    echo "  You may need to resolve conflicts manually." >&2
    if [[ ${#FLAGGED_COMMITS[@]} -gt 0 ]]; then
      echo "  NOTE: Excluding flagged commits may cause conflicts if approved" >&2
      echo "  changes depend on flagged ones. Review the gate results." >&2
    fi
  fi

  echo "" >&2
  echo "To apply to original codebase:" >&2
  echo "  cd $ORIGINAL && git apply $PATCH_FILE" >&2
  echo "" >&2
  echo "To review first:" >&2
  echo "  cat $PATCH_FILE" >&2
fi

# Copy the proposal, gate results, and advisories for the user
if [[ -f "$WORKDIR/_updown/proposal.md" ]]; then
  cp "$WORKDIR/_updown/proposal.md" "$ORIGINAL/UPDOWN-PROPOSAL.md"
  echo "Proposal copied to: $ORIGINAL/UPDOWN-PROPOSAL.md" >&2
fi

if [[ -f "$WORKDIR/_updown/design-gate.md" ]]; then
  cp "$WORKDIR/_updown/design-gate.md" "$ORIGINAL/UPDOWN-DESIGN-GATE.md"
  echo "Design gate results copied to: $ORIGINAL/UPDOWN-DESIGN-GATE.md" >&2
fi

# =========================================================================
# Cleanup temp directory
# =========================================================================
echo "" >&2
if [[ "$AUTO_YES" == true ]]; then
  rm -rf "$WORKDIR"
  echo "Cleaned up $WORKDIR." >&2
else
  read -p "Delete temp directory $WORKDIR? [y/N] " -n 1 -r
  echo >&2
  if [[ $REPLY =~ ^[Yy]$ ]]; then
    rm -rf "$WORKDIR"
    echo "Cleaned up." >&2
  else
    echo "Temp directory preserved at $WORKDIR" >&2
  fi
fi
