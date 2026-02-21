# Inconsistency Categories

Use these categories in git commit messages and findings docs.
Format: `[category-slug] component: description`

## High Priority (fix in the DOWN loop)

### 1. code-bug
The code doesn't do what it structurally should. A function claims to do X but
actually does Y, or has a logic error that breaks its contract.

**Fix:** Correct the code.

### 2. conflicting-impls
Multiple code paths accomplish the same thing differently. Neither is wrong in
isolation, but they're inconsistent with each other — duplication with drift.

**Examples:**
- Two functions that compute the same metric differently
- Duplicated constants that have drifted apart (e.g., `SOURCE_ALIASES` defined in 3 modules)
- Parallel code paths that handle the same error case with different strategies

**Fix:** Reconcile to one implementation, or extract shared logic.

### 3. hidden-coupling
The inferred design sees clean component boundaries, but the code has
undocumented cross-dependencies (shared globals, implicit ordering, side-effect
chains).

**Fix:** Either document the coupling in the design, or refactor to make
boundaries real.

### 4. incomplete-impl
The design implies a complete feature, but the code has stubs, TODOs, or
half-wired paths.

**Fix:** Finish the implementation or remove the partial code. If intentionally
deferred, add an explicit TODO with context and update the design.

### 5. design-misread
The inferred design misunderstood what the code does. The code is correct;
the design document is wrong.

**Fix:** Revise the design document.

### 5b. incomplete-design
The inferred design omits a component, interaction, or invariant that exists
in the code. Not wrong, just incomplete. Distinct from design-misread (wrong)
and incomplete-impl (code missing).

**Fix:** Update `_updown/design.md` to document the missing element.

## Low Priority (flag as advisory, don't iterate)

### 6. dead-code
Code exists but serves no current purpose. The design correctly omits it.
Not blocking, but adds maintenance burden.

**Advisory:** Flag for cleanup.

### 7. accidental-behavior
The code does something unintended that happens to work. Not designed, but
potentially load-bearing. Risky to change without understanding consumers.

**Advisory:** Flag for human decision — formalize or refactor.

### 8. both-wrong
The inferred design and the code are internally consistent with each other,
but both reflect a flawed approach. Requires domain knowledge to catch.

**Examples:**
- Reinventing a stdlib function badly (custom `path_join()` vs `os.path.join()`)
- Using a deprecated or insecure pattern (e.g., MD5 for security hashing)
- N+1 query pattern that works but doesn't scale
- Manually parsing structured data instead of using a well-tested library

**Detection:** Look for code smells that a fresh reviewer would flag: reinvented
wheels, deprecated APIs, patterns known to cause problems at scale.

**Advisory:** Flag as suspicious pattern. Note what looks off and why.

### 9. ambiguous-intent
The code is structured in a way that supports multiple valid interpretations.
The design picked one reading, but another is equally plausible.

**Advisory:** Flag for human clarification. List the competing interpretations.
