#!/usr/bin/env bash
# Asserts what the node-tooling pack's gates.sh reports for pins and lockfile,
# each both red and green.
#
# Usage:  bash test/check-node-gates.sh [--out <dir>]
#
# It bootstraps a throwaway repository with --stack node-tooling rather than
# copying the template into place, so the manifest entry and the installed
# file are exercised too. It needs node and npm, as the pack's own gates do,
# and no network: no case installs a package or resolves one from the
# registry.
#
# The repository is committed once after the bootstrap, which makes `git reset
# --hard && git clean -fd` a reliable way back to the green starting point
# between cases.
#
# WHAT THIS CANNOT CHECK: the test and vulnerabilities gates. The first runs
# the project's own tests, the second needs Docker and a network; the
# vulnerability script is asserted on its own in check-sample-repo.sh.
set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVKIT_ROOT="$(cd "${TEST_DIR}/.." && pwd)"

OUT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) OUT="$2"; shift 2 ;;
    -h|--help) sed -n '2,19p' "${BASH_SOURCE[0]}"; exit 0 ;;
    *) echo "unknown argument: $1" >&2; exit 2 ;;
  esac
done
[ -n "${OUT}" ] || OUT="$(mktemp -d)"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"

REPO="${OUT}/work"
REPORT="${OUT}/gate.txt"

FAILED=0
pass()  { printf '  ok    %s\n' "$1"; }
fail()  { printf '  FAIL  %s\n' "$1"; FAILED=1; }
head2() { printf '\n=== %s ===\n' "$1"; }

export GIT_AUTHOR_NAME="devkit fixture" GIT_AUTHOR_EMAIL="fixture@example.invalid"
export GIT_COMMITTER_NAME="${GIT_AUTHOR_NAME}" GIT_COMMITTER_EMAIL="${GIT_AUTHOR_EMAIL}"

# --- the world ---------------------------------------------------------------

rm -rf "${REPO}"
mkdir -p "${REPO}"
git -C "${REPO}" init -q -b main || { echo "cannot init the sample repo" >&2; exit 1; }

bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${REPO}" \
  --forge github --stack node-tooling --workflow light > /dev/null \
  || { echo "bootstrap failed" >&2; exit 1; }

# A package.json with no dependency, so its lock file is written without
# touching the registry.
cat > "${REPO}/package.json" <<'EOF'
{
  "name": "sample",
  "version": "1.0.0",
  "private": true,
  "type": "module",
  "engines": { "node": "24" },
  "scripts": { "test": "node --test" }
}
EOF
( cd "${REPO}" && npm install --package-lock-only --no-audit --no-fund ) > /dev/null 2>&1 \
  || { echo "cannot write package-lock.json" >&2; exit 1; }

git -C "${REPO}" add -A
git -C "${REPO}" commit -q -m "the green starting point"

# --- running a gate ----------------------------------------------------------

run_gate() {   # <gate name> - true when it passed
  ( cd "${REPO}" && bash .devkit/gates.sh "$1" ) > "${REPORT}" 2>&1
}

assert_green() {   # <gate> <what>
  if run_gate "$1"; then pass "$2"; else
    fail "$2"
    sed 's/^/        /' "${REPORT}"
  fi
}

assert_red() {   # <gate> <expected substring> <what>
  if run_gate "$1"; then
    fail "$3 — the gate passed"
  elif grep -qF -- "$2" "${REPORT}"; then
    pass "$3"
  else
    fail "$3 — it failed, but not with '$2'"
    sed 's/^/        /' "${REPORT}"
  fi
}

reset_repo() { git -C "${REPO}" reset -q --hard && git -C "${REPO}" clean -qfd; }

# with_deps <section> <json object> - writes package.json with that section
with_deps() {
  ( cd "${REPO}" && node --input-type=module -e '
      import { readFileSync, writeFileSync } from "node:fs";
      const pkg = JSON.parse(readFileSync("package.json", "utf8"));
      pkg[process.argv[1]] = JSON.parse(process.argv[2]);
      writeFileSync("package.json", JSON.stringify(pkg, null, 2) + "\n");
    ' "$1" "$2" )
}

# ============================================================================

head2 "the bootstrapped repository is green"
assert_green pins     "a package.json without dependencies has nothing to pin"
assert_green lockfile "and its lock file agrees with it"

head2 "pins"
with_deps dependencies '{"left-pad": "1.3.0"}'
assert_green pins "an exact version passes"
reset_repo

with_deps dependencies '{"left-pad": "1.3.0-beta.1"}'
assert_green pins "an exact prerelease version passes"
reset_repo

with_deps dependencies '{"left-pad": "^1.3.0"}'
assert_red pins 'dependencies.left-pad: "^1.3.0"' "a caret range is rejected"
reset_repo

with_deps devDependencies '{"left-pad": "~1.3.0"}'
assert_red pins 'devDependencies.left-pad: "~1.3.0"' \
  "a tilde range in devDependencies is rejected"
reset_repo

with_deps optionalDependencies '{"left-pad": "latest"}'
assert_red pins 'optionalDependencies.left-pad: "latest"' \
  "a tag in optionalDependencies is rejected"
reset_repo

with_deps dependencies '{"left-pad": "github:stevemao/left-pad"}'
assert_red pins 'is not an exact version' "a Git reference is rejected"
reset_repo

with_deps peerDependencies '{"left-pad": "^1.3.0"}'
assert_green pins "a range in peerDependencies is left alone"
reset_repo

head2 "lockfile"
with_deps dependencies '{"left-pad": "1.3.0"}'
assert_red lockfile 'Missing: left-pad@1.3.0 from lock file' \
  "a dependency missing from package-lock.json is rejected"
reset_repo

rm -f "${REPO}/package-lock.json"
assert_red lockfile 'with an existing package-lock.json' \
  "a missing package-lock.json is rejected"
reset_repo

# ============================================================================

printf '\n'
if [ "${FAILED}" -eq 0 ]; then
  echo "NODE GATES: every assertion held"
else
  echo "NODE GATES: failed"
fi
exit "${FAILED}"
