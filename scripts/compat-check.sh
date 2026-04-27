#!/usr/bin/env bash
# compat-check.sh — Check pi-subagents compatibility against multiple pi versions
# Usage: bash scripts/compat-check.sh [--versions 0.68.0,0.69.0] [--count N]
set -euo pipefail

PACKAGE="@mariozechner/pi-coding-agent"
COUNT=3
VERSIONS_CSV=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --versions)
      VERSIONS_CSV="$2"; shift 2 ;;
    --count)
      COUNT="$2"; shift 2 ;;
    *)
      echo "Unknown argument: $1" >&2; exit 1 ;;
  esac
done

# Resolve the list of versions to test
if [[ -n "$VERSIONS_CSV" ]]; then
  IFS=',' read -ra VERSIONS <<< "$VERSIONS_CSV"
else
  echo "Fetching published versions of $PACKAGE..."
  ALL_VERSIONS=$(node -e "
    const { execSync } = require('child_process');
    const raw = execSync('npm show $PACKAGE versions --json 2>/dev/null').toString();
    const all = JSON.parse(raw);
    const byMinor = {};
    all.forEach(v => {
      const parts = v.split('.');
      const key = parts[0] + '.' + parts[1];
      byMinor[key] = v;
    });
    const series = Object.values(byMinor);
    console.log(series.slice(-$COUNT).join(' '));
  ")
  read -ra VERSIONS <<< "$ALL_VERSIONS"
fi

echo "Versions to test: ${VERSIONS[*]}"
echo ""

# Save originals
ORIG_PKG=$(cat package.json)
ORIG_LOCK=$(cat package-lock.json)

cleanup() {
  echo ""
  echo "Restoring original package state..."
  echo "$ORIG_PKG" > package.json
  echo "$ORIG_LOCK" > package-lock.json
  npm ci --silent 2>/dev/null || true
  echo "Restored."
}
trap cleanup EXIT

declare -A RESULTS
declare -A PASS_COUNTS
declare -A FAIL_COUNTS

for VERSION in "${VERSIONS[@]}"; do
  echo "========================================"
  echo "Testing $PACKAGE@$VERSION"
  echo "========================================"

  # Restore clean state before each version
  echo "$ORIG_PKG" > package.json
  echo "$ORIG_LOCK" > package-lock.json
  npm ci --silent 2>/dev/null || true

  # Install target version
  INSTALL_OUT=$(npm install --save-dev "$PACKAGE@$VERSION" --legacy-peer-deps 2>&1)
  INSTALL_EXIT=$?
  echo "$INSTALL_OUT"

  if [[ $INSTALL_EXIT -ne 0 ]]; then
    echo "INSTALL FAILED for $VERSION"
    RESULTS[$VERSION]="INSTALL_FAIL"
    PASS_COUNTS[$VERSION]=0
    FAIL_COUNTS[$VERSION]=0
    continue
  fi

  # Run tests
  TEST_OUT=$(npm test 2>&1)
  TEST_EXIT=$?
  echo "$TEST_OUT"

  # Parse pass/fail counts from node test runner output
  PASS=$(echo "$TEST_OUT" | grep -oP '(?<=pass )\d+' | tail -1 || echo "0")
  FAIL=$(echo "$TEST_OUT" | grep -oP '(?<=fail )\d+' | tail -1 || echo "0")
  [[ -z "$PASS" ]] && PASS=0
  [[ -z "$FAIL" ]] && FAIL=0

  PASS_COUNTS[$VERSION]=$PASS
  FAIL_COUNTS[$VERSION]=$FAIL

  if [[ $TEST_EXIT -eq 0 ]]; then
    RESULTS[$VERSION]="PASS"
  else
    RESULTS[$VERSION]="FAIL"
  fi

  echo ""
done

# Print compatibility matrix
echo ""
echo "========================================"
echo "  COMPATIBILITY MATRIX"
echo "========================================"
printf "%-20s %-8s %-8s %-8s %s\n" "Version" "Status" "Pass" "Fail" "Result"
printf "%-20s %-8s %-8s %-8s %s\n" "-------" "------" "----" "----" "------"

ANY_FAIL=0
for VERSION in "${VERSIONS[@]}"; do
  STATUS=${RESULTS[$VERSION]:-UNKNOWN}
  PASS=${PASS_COUNTS[$VERSION]:-0}
  FAIL=${FAIL_COUNTS[$VERSION]:-0}
  if [[ "$STATUS" == "PASS" ]]; then
    ICON="✅"
  else
    ICON="❌"
    ANY_FAIL=1
  fi
  printf "%-20s %-8s %-8s %-8s %s\n" "$VERSION" "$STATUS" "$PASS" "$FAIL" "$ICON"
done

echo ""
if [[ $ANY_FAIL -eq 0 ]]; then
  echo "All versions passed ✅"
  exit 0
else
  echo "One or more versions failed ❌"
  exit 1
fi
