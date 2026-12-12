#!/usr/bin/env bash
# The gates that must be green before a commit. Project-owned: devkit-sync
# never overwrites this file, so adjust the commands to fit the repository.
#
# Usage:  bash .devkit/gates.sh [<gate>...|all]
#         gates: build test format notices vulnerabilities
#         (no argument means all; several gates run in the order given)
set -uo pipefail

cd "$(git rev-parse --show-toplevel)"

SLN="{{SOLUTION}}"

# The projects whose `dotnet publish` output is shipped, one per line, e.g.
#   NOTICES_PROJECTS=(
#     "src/Acme.Shell/Acme.Shell.csproj"
#     "src/Billing/Acme.Billing.Api/Acme.Billing.Api.csproj"
#   )
# Set it when the repository ships a distributable build: the third-party
# licences it carries must travel with it (dotnet-core.notices). One
# THIRD-PARTY-NOTICES.md covers every project listed. Empty skips the notices
# gate - a library or an internal service has nothing to give notice for.
NOTICES_PROJECTS=()

# -warnaserror so the gate itself enforces "0 warnings", rather than relying on
# TreatWarningsAsErrors in a Directory.Build.props the project owns and may
# change. It also promotes the NuGet audit warnings (NU1901-NU1904), so a newly
# published advisory can turn this red without a code change. That is the
# intent: a known-vulnerable package is a reason not to commit.
gate_build()  { dotnet build  "${SLN}" --nologo -warnaserror; }
gate_test()   { dotnet test   "${SLN}" --nologo; }
gate_format() { dotnet format "${SLN}" --verify-no-changes; }

# Regenerates the notices into a temporary file and compares it with the
# committed one, the way the format gate verifies without writing. To update
# the committed file after a package change, run the generator without --output,
# with one --project per entry of NOTICES_PROJECTS:
#   dotnet run --file .devkit/generate-third-party-notices.cs -- \
#     $(sed -n '/^NOTICES_PROJECTS=(/,/^)/s/^  "\(.*\)"$/--project \1/p' .devkit/gates.sh)
gate_notices() {
  if [ "${#NOTICES_PROJECTS[@]}" -eq 0 ]; then
    echo "NOTICES_PROJECTS is empty - this repository ships no distributable build"
    return 77
  fi
  local generated rc=0 project args=()
  for project in "${NOTICES_PROJECTS[@]}"; do
    args+=(--project "${project}")
  done
  generated="$(mktemp)"
  dotnet run --file .devkit/generate-third-party-notices.cs -- \
      "${args[@]}" --output "${generated}" \
    && diff -u THIRD-PARTY-NOTICES.md "${generated}" \
    || rc=1
  rm -f "${generated}"
  return "${rc}"
}

# Trivy over the lock files and every image listed in the script; High or
# Critical fails (core.dependencies). Needs Docker. The lock files exist because
# Directory.Build.props sets RestorePackagesWithLockFile.
gate_vulnerabilities() { bash .devkit/scan-vulnerabilities.sh; }

# Expectation per gate, printed when a gate fails.
gate_expectation() {
  case "$1" in
    build)   echo "0 warnings, 0 errors" ;;
    test)    echo "all tests green" ;;
    format)  echo "no formatting changes needed" ;;
    notices) echo "THIRD-PARTY-NOTICES.md matches what the shipped projects publish" ;;
    vulnerabilities) echo "no High or Critical vulnerability in the lock files or the listed images" ;;
  esac
}

# --- runner, do not edit below unless you know why ---------------------------

GATES="build test format notices vulnerabilities"

# A gate returns 77 when it does not apply to this repository; its last line of
# output says why. A failing gate prints its whole log, a passing one only
# PASS.
run_one() {
  local name="$1" log rc
  log="$(mktemp)"
  printf '=== %s ===\n' "${name}"
  "gate_${name}" > "${log}" 2>&1
  rc=$?
  if [ "${rc}" -eq 0 ]; then
    printf '  PASS\n'
    rm -f "${log}"
    return 0
  fi
  if [ "${rc}" -eq 77 ]; then
    printf '  SKIP - %s\n' "$(tail -n 1 "${log}")"
    rm -f "${log}"
    return 0
  fi
  printf '  FAIL - expected: %s\n' "$(gate_expectation "${name}")"
  sed 's/^/    /' "${log}"
  rm -f "${log}"
  return 1
}

# No name, or `all` on its own, runs every gate; otherwise each named gate runs
# in the order given. Every name is checked first, so a typo fails before any
# gate has run rather than after the ones before it.
main() {
  local fail=0 g want
  if [ "$#" -eq 0 ] || { [ "$#" -eq 1 ] && [ "$1" = "all" ]; }; then
    want="${GATES}"
  else
    want="$*"
  fi
  for g in ${want}; do
    case " ${GATES} " in
      *" ${g} "*) ;;
      *)
        echo "unknown gate: ${g}"
        echo "gates: ${GATES} - or all on its own"
        exit 2
        ;;
    esac
  done
  for g in ${want}; do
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
