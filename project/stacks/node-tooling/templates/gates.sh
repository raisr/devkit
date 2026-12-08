#!/usr/bin/env bash
# The gates that must be green before a commit. Project-owned: devkit-sync
# never overwrites this file, so adjust the commands to fit the repository.
#
# Usage:  bash .devkit/gates.sh [pins|lockfile|test|vulnerabilities|all]
#         (no argument means all)
set -uo pipefail

cd "$(git rev-parse --show-toplevel)"

# Every version in package.json is exact (node.versions). Node reads the file,
# because it is the one tool every repository on this stack has; peer
# dependencies are left alone, since they state a range by nature.
gate_pins() {
  node --input-type=module -e '
    import { readFileSync } from "node:fs";
    const pkg = JSON.parse(readFileSync("package.json", "utf8"));
    const exact = /^\d+\.\d+\.\d+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$/;
    let bad = 0;
    for (const section of ["dependencies", "devDependencies", "optionalDependencies"]) {
      for (const [name, version] of Object.entries(pkg[section] ?? {})) {
        if (!exact.test(version)) {
          console.log(`${section}.${name}: "${version}" is not an exact version`);
          bad = 1;
        }
      }
    }
    process.exit(bad);
  '
}

# package.json and package-lock.json agree. --dry-run resolves against the
# lock file without installing anything, and fails where npm ci would.
gate_lockfile() { npm ci --dry-run --ignore-scripts --no-audit --no-fund; }

gate_test() { npm test; }

# Trivy over package-lock.json and every image listed in the script; High or
# Critical fails (core.dependencies). Needs Docker.
gate_vulnerabilities() { bash .devkit/scan-vulnerabilities.sh; }

# Expectation per gate, printed when a gate fails.
gate_expectation() {
  case "$1" in
    pins)            echo "every version in package.json is exact" ;;
    lockfile)        echo "package.json and package-lock.json agree" ;;
    test)            echo "all tests green" ;;
    vulnerabilities) echo "no High or Critical vulnerability in package-lock.json or the listed images" ;;
  esac
}

# --- runner, do not edit below unless you know why ---------------------------

GATES="pins lockfile test vulnerabilities"

# A failing gate prints its whole log, a passing one only PASS.
run_one() {
  local name="$1" log
  log="$(mktemp)"
  printf '=== %s ===\n' "${name}"
  if "gate_${name}" > "${log}" 2>&1; then
    printf '  PASS\n'
    rm -f "${log}"
    return 0
  fi
  printf '  FAIL - expected: %s\n' "$(gate_expectation "${name}")"
  sed 's/^/    /' "${log}"
  rm -f "${log}"
  return 1
}

main() {
  local want="${1:-all}" fail=0 g
  if [ "${want}" != "all" ]; then
    run_one "${want}"
    exit $?
  fi
  for g in ${GATES}; do
    run_one "${g}" || fail=1
    echo
  done
  if [ "${fail}" -eq 0 ]; then
    echo "GATES: all green"
  else
    echo "GATES: not ready"
  fi
  exit "${fail}"
}

main "$@"
