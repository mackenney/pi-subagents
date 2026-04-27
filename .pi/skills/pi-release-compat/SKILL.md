---
name: pi-release-compat
description: Check compatibility of pi-subagents against new @mariozechner/pi-coding-agent releases. Investigates what versions are new, runs the compat matrix, diagnoses any failures, and presents findings. This is a fork — never implement fixes directly. Trigger phrases: check pi release, new pi version, compat check, test against new pi, pi compatibility, update pi dependency.
---

# pi-release-compat

Workflow for validating pi-subagents against new `@mariozechner/pi-coding-agent` releases.

> **Important**: pi-subagents is a fork of nicobailon/pi-subagents. Do not implement code fixes.
> If failures are found, present findings to the user and open an issue upstream.

**Phases:**
1. [Investigate](#phase-1-investigate) — what versions exist, what is new, what changed
2. [Verify](#phase-2-verify) — run the compat matrix
3. [Act (green path)](#phase-3-act-green) — bump devDependency, commit
4. [Act (red path)](#phase-4-act-red) — present findings to human, STOP

Do not skip phases. Investigation always comes before action.

---

## Known Pre-Existing Failures (Baseline)

As of v0.19.3, these 3 tests fail regardless of pi version — they are **not** caused by pi changes:

| Test | Location | Cause |
|------|----------|-------|
| schemas.test.ts:102 | test/unit/schemas.test.ts | Documentation mismatch: test expects 'diagnostics', schema says 'doctor' |
| schemas.test.ts:219 | test/unit/schemas.test.ts | TypeBox 1.x compiler regression: `Type.Unsafe()` union bug — `value.skill.every is not a function` |
| agent-management.test.ts:48 | test/unit/agent-management.test.ts | Missing delegate.md fixture file |

When assessing compatibility, **ignore these 3 failures**. Only count failures beyond this baseline as regressions introduced by a pi version bump.

---

## Phase 1: Investigate

### 1.1 Resolve current pinned version

```bash
node -e "console.log(require('./node_modules/@mariozechner/pi-coding-agent/package.json').version)"
```

### 1.2 Fetch published versions from npm

```bash
node -e "
const { execSync } = require('child_process');
const raw = execSync('npm show @mariozechner/pi-coding-agent versions --json').toString();
const all = JSON.parse(raw);
const byMinor = {};
all.forEach(v => {
  const [maj, min] = v.split('.');
  const key = maj + '.' + min;
  byMinor[key] = v;
});
const series = Object.entries(byMinor);
console.log('All minor series (latest patch per minor):');
series.forEach(([k, v]) => console.log(' ', k, '->', v));
console.log('\nLast 5:', series.slice(-5).map(([,v]) => v).join(', '));
"
```

### 1.3 Identify what is new

Compare to the currently pinned version. Note:
- Any minor series with a newer latest-patch than what is pinned
- Any entirely new minor series

### 1.4 Check the pi changelog for breaking changes

For each new minor version, look for changes to:
- `ExtensionAPI` event names or payload shapes (`tool_result`, `agent_end`, `session_start`)
- `createAgentSession` options (past example: `tools` changed in 0.68.0)
- Any removed exports used by pi-subagents
- TypeBox 1.x validator behavior (known active failure: `Type.Unsafe` union bug in `schemas.ts`)

Check npm/GitHub for changelog:

```bash
npm show @mariozechner/pi-coding-agent@<VERSION> changelog 2>/dev/null || true
```

Read `src/index.ts` and `schemas.ts` to understand the extension's coupling surface before
hypothesising about breakages.

### 1.5 Document findings before proceeding

Write a brief inline summary:
- Currently pinned version
- New version(s) detected
- API changes found in changelogs
- Known TypeBox 1.x validator regression status (unchanged unless typebox bumped)
- Hypothesis: likely green / possible new breakage (and where)

---

## Phase 2: Verify

### 2.1 Run the compat matrix

By default, tests the last 3 minor versions:

```bash
bash scripts/compat-check.sh --count 3
```

If more than one new minor series was detected in Phase 1, increase the count:

```bash
bash scripts/compat-check.sh --count <N>
```

Or test specific versions:

```bash
bash scripts/compat-check.sh --versions 0.68.0,0.69.0,0.70.2
```

The script:
- Queries npm for the N most recent distinct minor versions (latest patch per minor)
- Installs each with `npm install --save-dev --legacy-peer-deps`
- Runs `npm test` (unit + integration via `test:all` or default `test` script)
- Parses pass/fail counts from node test runner output
- Restores original package.json + package-lock.json via `npm ci` after each iteration
- Prints a compatibility matrix table with ✅/❌
- Exits 0 if all pass, 1 if any fail

### 2.2 Assess results against baseline

When reading the matrix output:
- **Ignore** the 3 known pre-existing failures (schemas.test.ts:102, schemas.test.ts:219, agent-management.test.ts:48)
- A version is **compatible** if the only failures are the 3 known pre-existing ones
- A version is **incompatible** if there are additional failures beyond the baseline

To verify which failures are new vs pre-existing, run tests directly:

```bash
npm install @mariozechner/pi-coding-agent@<VERSION> --save-dev --legacy-peer-deps
npm test 2>&1 | grep -E 'not ok|FAIL|Error'
# Restore:
npm ci
```

### 2.3 Capture full output

Keep the complete terminal output — required for diagnosis if any version introduces new failures.

---

## Phase 3: Act (green path)

All versions are compatible (only pre-existing failures remain). Proceed.

### 3.1 Bump devDependency to the new version

Edit `package.json` to update the `@mariozechner/pi-coding-agent` version range, then install:

```bash
npm install --save-dev @mariozechner/pi-coding-agent@<NEW_VERSION> --legacy-peer-deps
```

Verify the installed version:

```bash
node -e "console.log(require('./node_modules/@mariozechner/pi-coding-agent/package.json').version)"
```

### 3.2 Run the full test suite one final time

```bash
npm run test:all
```

Confirm that failures are only the 3 known pre-existing ones — no new failures introduced.

### 3.3 Prepare the commit

```bash
git add package.json package-lock.json
git commit -m "chore: bump @mariozechner/pi-coding-agent to <NEW_VERSION>"
```

Report the commit hash and the versions covered. Do not push — the user decides.

---

## Phase 4: Act (red path)

One or more versions introduced **new** failures beyond the 3 known pre-existing ones.

### 4.1 Diagnose the failure

From the captured compat output, identify:
- Which pi version(s) introduced new failures
- Which test file(s) failed (beyond baseline)
- The exact error messages

Cross-reference the known pre-existing failures:

```
Known pre-existing (IGNORE):
  - schemas.test.ts:102  — 'diagnostics' vs 'doctor' doc mismatch
  - schemas.test.ts:219  — TypeBox 1.x Type.Unsafe union validator bug
  - agent-management.test.ts:48 — missing delegate.md fixture

NEW failures (these are the ones that matter):
  - <list any failures not in the above>
```

Common failure patterns:

| Symptom | Likely cause |
|---|---|
| Missing export / `Cannot find module` | A pi package export was removed or renamed |
| Type error in `src/index.ts` | `ExtensionAPI` event payload shape changed |
| Test assertion on tool result content | `tool_result` event fields renamed |
| Follow-up message never arrives | `sendUserMessage` signature changed |

### 4.2 STOP — present findings to the human

**This is a fork. Do not implement any code fixes.**

Present:

```
## Compat failure: pi@<VERSION>

**New failures (beyond 3 known pre-existing):**
- <file>:<line> — <error message>

**Pre-existing failures (expected, not caused by pi version change):**
- schemas.test.ts:102 — doc mismatch
- schemas.test.ts:219 — TypeBox 1.x validator bug
- agent-management.test.ts:48 — missing fixture

**Root cause:** <precise statement of what changed in pi@VERSION>

**Evidence:**
- <exact error line from test output>
- <relevant pi changelog / source reference>

**Recommendation:**
- Open an issue on nicobailon/pi-subagents referencing pi@<VERSION> and this failure
- Do not implement fixes in this fork

**Suggested upstream issue title:**
  "Compatibility failure with pi@<VERSION>: <short description>"
```

Do not proceed further. Wait for human instructions.

---

## Quick reference

```bash
# Current installed version
node -e "console.log(require('./node_modules/@mariozechner/pi-coding-agent/package.json').version)"

# Latest patch per minor series (last 5)
npm show @mariozechner/pi-coding-agent versions --json | \
  node -e "const a=JSON.parse(require('fs').readFileSync('/dev/stdin','utf8')); \
  const m={}; a.forEach(v=>{const[x,y]=v.split('.');m[x+'.'+y]=v;}); \
  console.log(Object.values(m).slice(-5).join(', '))"

# Run compat matrix (last 3 minors)
bash scripts/compat-check.sh --count 3

# Run compat matrix (specific versions)
bash scripts/compat-check.sh --versions 0.68.0,0.69.0,0.70.2

# Full test suite
npm run test:all

# Test a specific version manually and restore
npm install @mariozechner/pi-coding-agent@<VERSION> --save-dev --legacy-peer-deps
npm test 2>&1 | grep -E 'not ok|FAIL|Error|pass|fail'
npm ci
```

---

## Known Issue: TypeBox 1.x Type.Unsafe Union Bug

The TypeBox 1.x compiler regression in `schemas.ts` (commit 08b1a59, Apr 25) causes
`schemas.test.ts:219` to fail with `value.skill.every is not a function`.

**Root cause**: `Type.Unsafe({ type: ["string", "array", "boolean"], items: {...} })`
generates validator code that assumes `items` implies array, but the union type allows
string values. When a string is passed, `.every()` is called on a string — runtime error.

**This is a pre-existing issue in the nicobailon/pi-subagents codebase unrelated to pi
version changes.** It was introduced to support local LLM schema introspection and has
not been fixed upstream as of v0.19.3.

Do NOT attempt to fix this in the fork. It belongs in an upstream issue.
