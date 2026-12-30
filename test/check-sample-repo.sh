#!/usr/bin/env bash
# Asserts what a bootstrap run must have produced in the sample repository.
# Everything here is grep or diff, never "read the output and judge it" - the
# point is that two runs on two days reach the same verdict.
#
# Usage:  bash test/check-sample-repo.sh <repo>
#
# Expects <repo> to have been built by build-sample-repo.sh and bootstrapped:
#
#   r="$(bash test/build-sample-repo.sh)"
#   bash project/bootstrap.sh --repo "$r" --forge github --stack dotnet-core \
#        --workflow full
#   bash test/check-sample-repo.sh "$r"
#
# Exit code 0 means every assertion held. WARN lines are not failures: they are
# the steps a bootstrap cannot do for a repository that already owns its rules
# file, and a human still has to.
#
# WHAT THIS CANNOT CHECK: whether the rules actually reach a session. The
# assertions below prove the `@`-import lines are on disk and spelled as
# imports. Whether Claude Code pulls them into context is only answerable by
# opening a real session in the bootstrapped repository and asking for
# something that is only written in AGENTS.core.md. Do that by hand after this
# script is green.
set -uo pipefail

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEVKIT_ROOT="$(cd "${TEST_DIR}/.." && pwd)"

REPO="${1-}"
[ -n "${REPO}" ] || { echo "usage: check-sample-repo.sh <repo>" >&2; exit 2; }
REPO="$(cd "${REPO}" && pwd)"

FAILED=0
pass() { printf '  ok    %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; FAILED=1; }
warn() { printf '  warn  %s\n' "$1"; }
head2() { printf '\n=== %s ===\n' "$1"; }

# assert_grep <pattern> <file> <what>
assert_grep() {
  if grep -qF -- "$1" "${REPO}/$2" 2>/dev/null; then pass "$3"; else fail "$3"; fi
}
assert_no_grep() {
  if grep -qF -- "$1" "${REPO}/$2" 2>/dev/null; then fail "$3"; else pass "$3"; fi
}

# --- the bootstrap ran at all ------------------------------------------------

head2 "bootstrap output"
[ -f "${REPO}/devkit.lock.json" ] && pass "devkit.lock.json written" \
  || { fail "devkit.lock.json written"; echo; echo "nothing else can be checked"; exit 1; }

# shellcheck source=/dev/null
DEVKIT_FORGE=""; DEVKIT_STACKS=""; DEVKIT_WORKFLOW=""; DEVKIT_MAIN_BRANCH=""
DEVKIT_COMMIT_APPROVAL=""; DEVKIT_ASSIGN_ISSUES=""; DEVKIT_DECISIONS=""
. "${REPO}/.devkit/config.sh"

# --- the default branch (the bug this fixture exists for) --------------------

head2 "default branch"
branch="$(git -C "${REPO}" symbolic-ref --quiet --short HEAD)"
[ "${branch}" = "feature/42-adopt-devkit" ] \
  && pass "fixture is on a feature branch (${branch})" \
  || fail "fixture should be on feature/42-adopt-devkit, is on ${branch}"
[ "${DEVKIT_MAIN_BRANCH}" = "main" ] \
  && pass "DEVKIT_MAIN_BRANCH resolved to the remote default (main)" \
  || fail "DEVKIT_MAIN_BRANCH is '${DEVKIT_MAIN_BRANCH}', expected main"

# --- config keys -------------------------------------------------------------

head2 "config"
[ -n "${DEVKIT_COMMIT_APPROVAL}" ] \
  && pass "DEVKIT_COMMIT_APPROVAL present (${DEVKIT_COMMIT_APPROVAL})" \
  || fail "DEVKIT_COMMIT_APPROVAL missing from .devkit/config.sh"
[ "${DEVKIT_ASSIGN_ISSUES}" = "no" ] \
  && pass "DEVKIT_ASSIGN_ISSUES starts on no" \
  || fail "DEVKIT_ASSIGN_ISSUES is '${DEVKIT_ASSIGN_ISSUES}', expected no"
[ "${DEVKIT_DECISIONS}" = "discussions" ] \
  && pass "DEVKIT_DECISIONS defaults to the forge's first kind (discussions)" \
  || fail "DEVKIT_DECISIONS is '${DEVKIT_DECISIONS}', expected discussions"
# Not just "a solution": the right one. The fixture plants a decoy under .vs/,
# which is what a Windows machine really looks like and sorts first.
assert_grep 'SLN="Sample.slnx"' .devkit/gates.sh \
  "gates.sh points at the root Sample.slnx, not the .vs/ copy"

# The architecture tests arrive with dotnet-core, at the fixed path
# dotnet.layout names - bootstrap cannot know the solution's name.
for f in Architecture.Tests.csproj DomainExceptions.cs LayoutTests.cs \
         ProjectFile.cs ProjectLocation.cs ReferenceTests.cs SolutionFile.cs SolutionTree.cs; do
  [ -f "${REPO}/src/Tests/Architecture.Tests/${f}" ] \
    && pass "src/Tests/Architecture.Tests/${f} installed" \
    || fail "src/Tests/Architecture.Tests/${f} missing"
done

# NuGet marks the package `xunit` as legacy. Its successor needs the variant
# without Microsoft Testing Platform and an executable project: without either,
# `dotnet test` fails on the first run in a consumer repository.
ARCH_CSPROJ=src/Tests/Architecture.Tests/Architecture.Tests.csproj
assert_no_grep 'Include="xunit"' "${ARCH_CSPROJ}" \
  "the architecture tests do not reference the legacy xunit package"
assert_grep 'Include="xunit.v3.mtp-off"' "${ARCH_CSPROJ}" \
  "the architecture tests reference xunit.v3 without Microsoft Testing Platform"
assert_grep '<OutputType>Exe</OutputType>' "${ARCH_CSPROJ}" \
  "the architecture tests are an executable, as xunit.v3 requires"

# The notices mechanism arrives with dotnet-core, switched off: a repository
# that ships nothing distributable must not be held to it.
for f in .devkit/generate-third-party-notices.cs \
         .devkit/third-party-notices.overrides.json \
         .devkit/licenses/MIT.txt .devkit/licenses/Apache-2.0.txt \
         .devkit/licenses/BSD-3-Clause.txt .devkit/licenses/PostgreSQL.txt; do
  [ -f "${REPO}/${f}" ] && pass "${f} installed" || fail "${f} missing"
done
assert_grep 'NOTICES_PROJECTS=()' .devkit/gates.sh \
  "NOTICES_PROJECTS starts empty"
notices_out="$(cd "${REPO}" && bash .devkit/gates.sh notices 2>&1)"
notices_rc=$?
[ "${notices_rc}" -eq 0 ] && printf '%s' "${notices_out}" | grep -q 'SKIP' \
  && pass "the notices gate skips, and passes, while NOTICES_PROJECTS is empty" \
  || fail "the notices gate did not skip cleanly (rc ${notices_rc}): ${notices_out}"

# --- blocks ------------------------------------------------------------------

check_blocks() {   # <file>
  local f="$1" opens closes id
  opens="$(grep -c '^# >>> devkit:' "${REPO}/${f}" 2>/dev/null || echo 0)"
  closes="$(grep -c '^# <<< devkit:' "${REPO}/${f}" 2>/dev/null || echo 0)"
  if [ "${opens}" -gt 0 ] && [ "${opens}" -eq "${closes}" ]; then
    pass "${f}: ${opens} block(s), every marker closed"
  else
    fail "${f}: ${opens} opening and ${closes} closing markers"
  fi
  # No marker id twice - that is what a duplicated block looks like.
  if [ "$(grep '^# >>> devkit:' "${REPO}/${f}" | sort | uniq -d | wc -l)" -eq 0 ]; then
    pass "${f}: no duplicated block"
  else
    fail "${f}: a block id appears more than once"
  fi
}

head2 "blocks"
check_blocks .editorconfig
check_blocks .gitignore
check_blocks .gitattributes
assert_grep '# >>> devkit:core >>>'          .gitignore     "core block installed"
assert_grep '# >>> devkit:shared/dotnet >>>' .gitignore     "shared/dotnet block installed"
assert_grep '# >>> devkit:shared/dotnet >>>' .editorconfig  "shared/dotnet editorconfig block installed"

# dotnet.docs: SA1600 is the one StyleCop rule on, and the analyzer reads its
# settings from src/stylecop.json, which Directory.Build.props points at.
assert_grep 'dotnet_diagnostic.SA1600.severity = warning' .editorconfig "SA1600 switched on"
assert_grep '"documentPrivateElements": true' src/stylecop.json "stylecop.json documents private elements"
assert_grep 'Include="StyleCop.Analyzers"' src/Directory.Build.props "Directory.Build.props references StyleCop.Analyzers"
assert_grep '# >>> devkit:core >>>'          .gitattributes "core gitattributes block installed"

# --- what the project owns must survive --------------------------------------

head2 "project-owned content"
assert_grep '/sample-data/'      .gitignore    ".gitignore keeps /sample-data/"
assert_grep '*.local.env'        .gitignore    ".gitignore keeps *.local.env"
assert_grep '!keep-me.local.env' .gitignore    ".gitignore keeps the negation"
assert_grep '[*.fixture]'        .editorconfig ".editorconfig keeps [*.fixture]"
assert_grep 'indent_size = 7'    .editorconfig ".editorconfig keeps indent_size = 7"
assert_grep '*.drawio binary'    .gitattributes ".gitattributes keeps *.drawio binary"

# A project line that ended up inside a devkit block would be rewritten by the
# next sync, so being present is not enough - it has to be outside.
outside_blocks() {   # <file> <literal line>
  awk -v want="$2" '
    /^# >>> devkit:/ { inside = 1; next }
    /^# <<< devkit:/ { inside = 0; next }
    index($0, want) && !inside { found = 1 }
    END { exit(found ? 0 : 1) }
  ' "${REPO}/$1"
}
outside_blocks .gitignore '/sample-data/' \
  && pass "project .gitignore lines are outside the devkit blocks" \
  || fail "project .gitignore lines ended up inside a devkit block"
outside_blocks .editorconfig '[*.fixture]' \
  && pass "project .editorconfig lines are outside the devkit blocks" \
  || fail "project .editorconfig lines ended up inside a devkit block"

outside_blocks .gitattributes '*.drawio binary' \
  && pass "project .gitattributes lines are outside the devkit block" \
  || fail "project .gitattributes lines ended up inside the devkit block"

# ...and below them. All three formats let the later line win - an
# .editorconfig section overrides an earlier one, a .gitignore negation
# re-includes what an earlier line excluded, a .gitattributes line overrides an
# earlier one for the same path - so a block sitting underneath the project's
# own lines would quietly override them.
blocks_come_first() {   # <file> <literal project line>
  local blk prj
  blk="$(grep -n '^# >>> devkit:' "${REPO}/$1" | head -1 | cut -d: -f1)"
  prj="$(grep -nF -- "$2" "${REPO}/$1" | head -1 | cut -d: -f1)"
  [ -n "${blk}" ] && [ -n "${prj}" ] && [ "${blk}" -lt "${prj}" ]
}
blocks_come_first .gitignore '/sample-data/' \
  && pass "devkit blocks come before the project's .gitignore lines" \
  || fail "devkit blocks sit below the project's .gitignore lines"
blocks_come_first .editorconfig '[*.fixture]' \
  && pass "devkit blocks come before the project's .editorconfig lines" \
  || fail "devkit blocks sit below the project's .editorconfig lines"
blocks_come_first .gitattributes '*.drawio binary' \
  && pass "the devkit block comes before the project's .gitattributes lines" \
  || fail "the devkit block sits below the project's .gitattributes lines"

# root = true only means anything in the preamble, before the first section.
if [ -f "${REPO}/.editorconfig" ]; then
  first_section="$(grep -n '^\[' "${REPO}/.editorconfig" | head -1 | cut -d: -f1)"
  first_root="$(grep -n '^root[[:space:]]*=' "${REPO}/.editorconfig" | head -1 | cut -d: -f1)"
  if [ -n "${first_root}" ] && { [ -z "${first_section}" ] || [ "${first_root}" -lt "${first_section}" ]; }; then
    pass ".editorconfig declares root before the first section"
  else
    fail ".editorconfig has no root declaration in its preamble"
  fi
fi

# --- templates the project already had must not be rewritten -----------------

head2 "templates left alone"
assert_grep 'A project that already had its own rules' Agents.md \
  "the project's own Agents.md is untouched"

# The layout document arrives as a template, with the project name filled in,
# and the docs index already points at it.
[ -f "${REPO}/docs/architecture.md" ] && pass "docs/architecture.md installed" \
  || fail "docs/architecture.md missing"
assert_no_grep '{{PROJECT_NAME}}' docs/architecture.md \
  "docs/architecture.md has its placeholder substituted"
assert_grep '(architecture.md)' docs/README.md \
  "docs/README.md lists architecture.md"

# Edited here so the idempotency run below also proves the project's own copy
# survives a re-run: the snapshot is taken after this line.
printf '\n- Kept by the project.\n' >> "${REPO}/docs/architecture.md"

# --- the import chain --------------------------------------------------------
#
# This is the regression guard for the defect where the rule files were linked
# as Markdown instead of imported, and therefore never loaded.

head2 "import chain"
entry=""
for c in CLAUDE.md Claude.md claude.md; do
  [ -f "${REPO}/${c}" ] && { entry="${c}"; break; }
done
if [ -z "${entry}" ]; then
  fail "no CLAUDE.md - nothing imports anything"
else
  pass "entry file present (${entry})"
  grep -q '^@' "${REPO}/${entry}" \
    && pass "${entry} starts an import chain" \
    || fail "${entry} contains no @ import"
fi

# Every managed rule file that landed in the repository has to be imported from
# the project's rules file, spelled as an import and not as a link.
rules_file=""
for c in AGENTS.md Agents.md agents.md; do
  [ -f "${REPO}/${c}" ] && { rules_file="${c}"; break; }
done
missing=""
for f in "${REPO}"/AGENTS.*.md; do
  [ -f "${f}" ] || continue
  n="$(basename "${f}")"
  [ "${n}" = "AGENTS.local.md" ] && continue
  # Read for release work only; asserted on its own below.
  [ "${n}" = "AGENTS.release.md" ] && continue
  if [ -n "${rules_file}" ] && grep -qF "@${n}" "${REPO}/${rules_file}"; then
    pass "${n} is imported from ${rules_file}"
  else
    missing="${missing}@${n}
"
  fi
  # The exact shape of the original defect.
  if [ -n "${rules_file}" ] && grep -qF "](${n})" "${REPO}/${rules_file}"; then
    fail "${n} is linked as Markdown in ${rules_file} - a link is never followed"
  fi
done

if [ -n "${missing}" ]; then
  if grep -q '{{' "${REPO}/${rules_file}" 2>/dev/null; then
    fail "${rules_file} still holds unsubstituted placeholders"
  else
    warn "${rules_file} belongs to the project, so bootstrap left it alone."
    warn "These imports are not in it and a human has to add them:"
    printf '%s' "${missing}" | sed 's/^/          /'
  fi
fi

# The release rules are installed but not imported, so the pointer in
# AGENTS.core.md is the only way to them.
[ -f "${REPO}/AGENTS.release.md" ] && pass "AGENTS.release.md is installed" \
  || fail "AGENTS.release.md missing"
assert_grep '"path": "AGENTS.release.md", "from": "core/AGENTS.release.md", "mode": "managed"' devkit.lock.json \
  "AGENTS.release.md is managed, says the lock file"
assert_grep 'AGENTS.release.md' AGENTS.core.md "AGENTS.core.md points at AGENTS.release.md"

# --- skills ------------------------------------------------------------------

head2 "skills"
for s in commit-message create-issue devkit-sync implement-feature review-feature; do
  [ -f "${REPO}/.claude/skills/${s}/SKILL.md" ] \
    && pass "skill ${s} installed" || fail "skill ${s} missing"
done

# The review reads every file in its checks/ directory, so the core checks have
# to arrive there through the skills dir entry, not only the SKILL.md.
[ -f "${REPO}/.claude/skills/review-feature/checks/core.md" ] \
  && pass "the core review checks are installed" \
  || fail "review-feature/checks/core.md missing"
# Skills call forge_* only (AGENTS.md, Forge adapters).
if grep -rqE '\b(gh|glab)\b' "${REPO}/.claude/skills/review-feature"; then
  fail "review-feature names a forge command directly"
else
  pass "review-feature names no forge command directly"
fi

# Personal overrides, a forge token among them, live in .devkit/local.sh. A
# block or script that reads config.sh without it ignores them silently, and one
# that reads it after forge.sh reads it too late. Both spellings of the command,
# a leading ./ and a guard in front of it count as reading a file.
unlayered="$(find "${REPO}/.claude/skills" -type f \( -name '*.md' -o -name '*.sh' \) -exec awk '
  function report() { print where; pending = 0 }
  function reads(name) {
    return $0 ~ ("(^|[;&|[:space:]])([.]|source)[[:space:]]+\"?([.]/)?[.]devkit/" name "[.]sh")
  }
  FNR == 1 && pending { report() }
  reads("config")     { if (pending) report()
                        pending = 1; where = FILENAME ":" FNR }
  pending && reads("local") { pending = 0 }
  pending && (reads("forge") || /^[[:space:]]*```/) { report() }
  END                 { if (pending) report() }
' {} +)"
if [ -z "${unlayered}" ]; then
  pass "every skill that reads config.sh reads local.sh after it"
else
  fail "config.sh read without local.sh: ${unlayered}"
fi

# A dir target is copied into, never emptied. Bootstrap reports what the devkit
# no longer ships, but deleting is the project's decision - so both of these
# have to survive, whatever the report says about them.
[ -f "${REPO}/.claude/skills/implement-feature/preflight.sh" ] \
  && pass "a dropped devkit file is left in place, not deleted" \
  || fail "bootstrap deleted a file the devkit no longer ships"
[ -f "${REPO}/.claude/skills/house-style/SKILL.md" ] \
  && pass "the project's own skill survives" \
  || fail "bootstrap deleted a skill the project wrote itself"

# --- review checks per stack -------------------------------------------------
#
# A stack contributes its review checks as a managed file inside the
# review-feature directory the core pack ships whole. Each stack gets its own
# repository here, because the sample repository above carries only one stack
# and a check that is missing from the others would go unnoticed.

head2 "review checks per stack"

REVIEW_OUT="$(mktemp -d)"
DOTNET_CHECKS=".claude/skills/review-feature/checks/dotnet.md"
# A phrase that is only in the .NET checks, not in the core ones.
DOTNET_MARK="DesignTimeBuild"

# review_repo <stack> -> a fresh sample repo bootstrapped with that stack
review_repo() {
  local r
  r="$(bash "${TEST_DIR}/build-sample-repo.sh" --out "${REVIEW_OUT}/$1" 2>/dev/null)" || return 1
  bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${r}" --forge "${DEVKIT_FORGE}" \
    --stack "$1" --workflow light > /dev/null 2>&1 || return 1
  printf '%s\n' "${r}"
}

for stack in dotnet-core dotnet-legacy; do
  r="$(review_repo "${stack}")"
  if [ -n "${r}" ] && grep -qF "${DOTNET_MARK}" "${r}/${DOTNET_CHECKS}" 2>/dev/null; then
    pass "--stack ${stack}: the review reads the .NET checks"
  else
    fail "--stack ${stack}: ${DOTNET_CHECKS} missing or without the .NET checks"
  fi
done

r="$(review_repo markdown)"
if [ -z "${r}" ]; then
  fail "--stack markdown: bootstrap failed"
elif [ ! -f "${r}/.claude/skills/review-feature/SKILL.md" ]; then
  fail "--stack markdown: review-feature missing"
elif grep -rqF "${DOTNET_MARK}" "${r}/.claude/skills/review-feature"; then
  fail "--stack markdown: the review carries .NET checks"
else
  pass "--stack markdown: the same skill, without the .NET checks"
fi
rm -rf "${REVIEW_OUT}"

# --- a second run changes nothing -------------------------------------------

head2 "idempotency"
snapshot() {
  ( cd "${REPO}" && find . -type f -not -path './.git/*' -not -name 'devkit.lock.json' \
      | sort | while IFS= read -r f; do printf '%s %s\n' "$(git hash-object "${f}")" "${f}"; done )
}
before="$(snapshot)"
if bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${REPO}" \
     --forge "${DEVKIT_FORGE}" ${DEVKIT_STACKS:+$(printf -- '--stack %s ' ${DEVKIT_STACKS})} \
     --workflow "${DEVKIT_WORKFLOW}" > /dev/null 2>&1; then
  after="$(snapshot)"
  if [ "${before}" = "${after}" ]; then
    pass "a second bootstrap run changes no file"
    assert_grep 'Kept by the project.' docs/architecture.md \
      "an edited docs/architecture.md survives the re-run"
  else
    fail "a second bootstrap run changed files:"
    diff <(printf '%s\n' "${before}") <(printf '%s\n' "${after}") | sed 's/^/          /'
  fi
else
  fail "a second bootstrap run failed outright"
fi

# --- a rules file without imports --------------------------------------------
#
# In a repository of its own: the fixture's Agents.md is the same file as
# AGENTS.md only where the file system ignores case, so only there does a run on
# the fixture report a missing import. The core line proves that the report was
# printed at all.

head2 "a rules file without imports"
OWN_REPO="$(mktemp -d)"
git -C "${OWN_REPO}" init -q -b main 2>/dev/null
printf '# Rules of the project\n' > "${OWN_REPO}/AGENTS.md"
report="$(bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${OWN_REPO}" \
            --forge github --workflow light 2>&1)" \
  || fail "a bootstrap with an own AGENTS.md failed outright"
if ! printf '%s\n' "${report}" | grep -qF '@AGENTS.core.md'; then
  fail "bootstrap does not report the missing import of AGENTS.core.md"
elif printf '%s\n' "${report}" | grep -qF '@AGENTS.release.md'; then
  fail "bootstrap reports AGENTS.release.md as a missing import"
else
  pass "bootstrap reports the missing imports, without AGENTS.release.md"
fi
rm -rf "${OWN_REPO}"

# --- a template the project moved --------------------------------------------
#
# A template belongs to the project, which may move it and record the new place
# in the `path` of its lock entry. A re-run has to find it there: re-creating it
# at the manifest target, or writing the manifest target back into the lock,
# would undo the move every time.

head2 "a template the project moved"
MOVED="docs/architecture/architecture.md"
mkdir -p "${REPO}/docs/architecture"
mv "${REPO}/docs/architecture.md" "${REPO}/${MOVED}"
sed "s|\"path\": \"docs/architecture.md\",|\"path\": \"${MOVED}\",|" "${REPO}/devkit.lock.json" \
  > "${REPO}/devkit.lock.json.tmp" && mv "${REPO}/devkit.lock.json.tmp" "${REPO}/devkit.lock.json"
if bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${REPO}" \
     --forge "${DEVKIT_FORGE}" ${DEVKIT_STACKS:+$(printf -- '--stack %s ' ${DEVKIT_STACKS})} \
     --workflow "${DEVKIT_WORKFLOW}" > /dev/null 2>&1; then
  [ ! -e "${REPO}/docs/architecture.md" ] \
    && pass "the moved template is not re-created at the manifest target" \
    || fail "bootstrap re-created docs/architecture.md next to the moved copy"
  assert_grep 'Kept by the project.' "${MOVED}" "the moved template keeps its content"
  assert_grep "\"path\": \"${MOVED}\", \"from\": \"core/templates/docs/architecture.md\"" \
    devkit.lock.json "the lock keeps the moved path"
else
  fail "a re-run after moving a template failed outright"
fi

# --- adding a stack later ----------------------------------------------------
#
# .devkit/config.sh is a template and is never overwritten, but DEVKIT_STACKS is
# not a project decision: collect.sh reads it to work out which files
# /devkit-sync compares, so a stale value does not merely misinform - it makes
# the new stack invisible to the sync. The re-run below therefore also passes
# --workflow light, to prove the carve-out stops at the two pack keys and leaves
# the fixture's `full` alone.
#
# This is last because it leaves the sample repository on two stacks.

head2 "adding a stack later"
if bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${REPO}" \
     --forge "${DEVKIT_FORGE}" --stack dotnet-core --stack dotnet-legacy \
     --workflow light --decisions files:docs/decisions > /dev/null 2>&1; then
  stacks="$(sed -n 's/^DEVKIT_STACKS=//p' "${REPO}/.devkit/config.sh" | tr -d '"')"
  both=1
  case " ${stacks} " in *" dotnet-core "*) ;; *) both=0 ;; esac
  case " ${stacks} " in *" dotnet-legacy "*) ;; *) both=0 ;; esac
  [ "${both}" -eq 1 ] \
    && pass "DEVKIT_STACKS lists both stacks (${stacks})" \
    || fail "DEVKIT_STACKS is '${stacks}', expected both stacks"
  [ -f "${REPO}/AGENTS.dotnet-legacy.md" ] \
    && pass "the added stack's rule file is installed" \
    || fail "AGENTS.dotnet-legacy.md missing after adding the stack"
  assert_grep 'DEVKIT_WORKFLOW=full' .devkit/config.sh \
    "a project decision (workflow) survives the re-run"
  assert_grep 'DEVKIT_DECISIONS=discussions' .devkit/config.sh \
    "a project decision (decision record) survives the re-run"
  assert_grep 'DEVKIT_COMMIT_APPROVAL' .devkit/config.sh \
    "the rest of config.sh survives the key update"
else
  fail "a re-run with a second stack failed outright"
fi

# --- two stacks that disagree ------------------------------------------------
#
# The case the block mechanism exists for, and the one nothing had ever seen:
# two devkit blocks setting the SAME key for the same file type. The packs that
# ship cannot produce it - shared/dotnet and dotnet-core write into [*.cs] but
# share no key, and dotnet-legacy has no .editorconfig block at all - so the
# collision is staged in a copy of project/, never in a shipped pack.
#
# What must hold: blocks land in manifest_packs order (core, shared, stacks in
# the order of the --stack flags, forge), block.awk appends each new one after
# the last devkit block, and .editorconfig resolves a conflict by taking the
# later section. So the stack beats the shared pack it builds on, and with two
# stacks the one named last on the command line wins. That chain is the design;
# this asserts it end to end rather than in prose.

head2 "two stacks that disagree about the same key"

# The key has to be one dotnet-core itself sets, or the collision is only ever
# between the synthetic pack and shared/dotnet - and the order of those two does
# not change when the --stack flags are swapped, so the assertion would pass
# without ever testing what it claims.
KEY="csharp_style_namespace_declarations"
CORE_VALUE="file_scoped:warning"
COLLIDE_VALUE="block_scoped:error"

COLLIDE="$(mktemp -d)"
cp -r "${DEVKIT_ROOT}/project" "${COLLIDE}/project"
mkdir -p "${COLLIDE}/project/stacks/zz-collide"
printf '[*.cs]\n%s = %s\n' "${KEY}" "${COLLIDE_VALUE}" \
  > "${COLLIDE}/project/stacks/zz-collide/editorconfig.block"
printf '# A stack pack that exists only inside this test.\n\n+shared/dotnet\n\neditorconfig.block|.editorconfig|block:devkit:stack/zz-collide\n' \
  > "${COLLIDE}/project/stacks/zz-collide/manifest.list"

# bootstrap_collide <name> <stack> <stack> -> repo path, or nothing on failure
bootstrap_collide() {
  local name="$1" first="$2" second="$3" r
  r="$(bash "${TEST_DIR}/build-sample-repo.sh" --out "${COLLIDE}/${name}" 2>/dev/null)" || return 1
  bash "${COLLIDE}/project/bootstrap.sh" --repo "${r}" --forge "${DEVKIT_FORGE}" \
    --stack "${first}" --stack "${second}" --workflow light > /dev/null 2>&1 || return 1
  printf '%s\n' "${r}"
}
# The effective setting: .editorconfig resolves a conflict by taking the later
# section, so the last occurrence is the one that counts.
effective() { grep "^${KEY} = " "$1/.editorconfig" | tail -1; }

A="$(bootstrap_collide a dotnet-core zz-collide)"
B="$(bootstrap_collide b zz-collide dotnet-core)"

if [ -n "${A}" ] && [ -n "${B}" ]; then
  hits="$(grep -c "^${KEY} = " "${A}/.editorconfig")"
  [ "${hits}" = 2 ] \
    && pass "the key really is set twice, by two different stacks" \
    || fail "expected the key set exactly twice, found ${hits}"

  # The whole point: the same two packs, the same key, opposite flag order.
  [ "$(effective "${A}")" = "${KEY} = ${COLLIDE_VALUE}" ] \
    && pass "--stack dotnet-core --stack zz-collide: the second one wins" \
    || fail "wanted '${KEY} = ${COLLIDE_VALUE}', got '$(effective "${A}")'"
  [ "$(effective "${B}")" = "${KEY} = ${CORE_VALUE}" ] \
    && pass "--stack zz-collide --stack dotnet-core: the winner flips" \
    || fail "wanted '${KEY} = ${CORE_VALUE}', got '$(effective "${B}")'"

  # And it wins because of where its block sits, not by luck.
  shared_at="$(grep -n '^# >>> devkit:shared/dotnet >>>$'     "${A}/.editorconfig" | cut -d: -f1)"
  core_at="$(grep -n   '^# >>> devkit:stack/dotnet-core >>>$' "${A}/.editorconfig" | cut -d: -f1)"
  last_at="$(grep -n   '^# >>> devkit:stack/zz-collide >>>$'  "${A}/.editorconfig" | cut -d: -f1)"
  if [ -n "${shared_at}" ] && [ -n "${core_at}" ] && [ -n "${last_at}" ] \
     && [ "${shared_at}" -lt "${core_at}" ] && [ "${core_at}" -lt "${last_at}" ]; then
    pass "blocks sit in manifest_packs order: shared, then each stack as flagged"
  else
    fail "block order is shared=${shared_at} core=${core_at} last=${last_at}"
  fi

  o="$(grep -c '^# >>> devkit:' "${A}/.editorconfig")"
  c="$(grep -c '^# <<< devkit:' "${A}/.editorconfig")"
  [ "${o}" = "${c}" ] \
    && pass "markers stay balanced with three blocks (${o} pairs)" \
    || fail "markers unbalanced: ${o} opening, ${c} closing"

  if bash "${COLLIDE}/project/bootstrap.sh" --repo "${A}" \
       --forge "${DEVKIT_FORGE}" --stack dotnet-core --stack zz-collide \
       --workflow light > /dev/null 2>&1; then
    again="$(grep -c "^${KEY} = " "${A}/.editorconfig")"
    [ "${again}" = "${hits}" ] && [ "$(effective "${A}")" = "${KEY} = ${COLLIDE_VALUE}" ] \
      && pass "a second run changes neither the count nor the winner" \
      || fail "after a re-run: ${again} occurrences, winner '$(effective "${A}")'"
  else
    fail "a second bootstrap run with the colliding stack failed outright"
  fi
else
  fail "could not bootstrap the colliding fixture"
fi
rm -rf "${COLLIDE}"

# --- a managed file that became a block --------------------------------------
#
# .gitattributes was managed until it became a block, so in every repository
# bootstrapped before that change it sits there with devkit content and no
# markers. Putting the block above it would leave those lines behind as if the
# project had written them - and this format takes the later line, so the stale
# copy would override the block from then on. Silently, which is exactly what
# the block mode is supposed to end.
#
# All bootstrap has to go on is the lock from the previous run: it records that
# the file was managed and the hash of the devkit source it was copied from. A
# managed file is a verbatim copy, so the hash still matching means the file is
# the devkit's own and the block may replace it whole.
#
# Both outcomes are asserted. The safe half alone would pass without the
# detection ever running.

head2 "a managed file that became a block"

OLD_SRC="${DEVKIT_ROOT}/project/core/gitattributes.block"

# A repository as it looked before the mode changed: the devkit copy on disk,
# no markers, and a lock that calls it managed.
pre_block_repo() {   # <extra project line, empty for the untouched copy> -> path
  local extra="$1" out r
  out="$(mktemp -d)"
  r="$(bash "${TEST_DIR}/build-sample-repo.sh" --out "${out}" 2>/dev/null)" || return 1
  cp "${OLD_SRC}" "${r}/.gitattributes"
  [ -z "${extra}" ] || printf '%s\n' "${extra}" >> "${r}/.gitattributes"
  printf '{\n  "files": [\n    { "path": ".gitattributes", "from": "core/.gitattributes", "mode": "managed", "hash": "%s" }\n  ]\n}\n' \
    "$(git hash-object "${OLD_SRC}")" > "${r}/devkit.lock.json"
  printf '%s\n' "${r}"
}

count() { grep -cF -- "$2" "$1/.gitattributes" 2>/dev/null || echo 0; }

MIGRATE_OUT=""
migrate_run() {   # <repo> - bootstrap over it, output into MIGRATE_OUT
  MIGRATE_OUT="$(bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "$1" \
    --forge "${DEVKIT_FORGE}" --stack dotnet-core --workflow light 2>&1)"
}

# The untouched devkit copy: the block replaces the file, and no devkit line is
# left outside it.
M1="$(pre_block_repo "")"
if [ -n "${M1}" ] && migrate_run "${M1}"; then
  [ "$(grep -c '^# >>> devkit:core >>>' "${M1}/.gitattributes")" = 1 ] \
    && pass "an untouched managed copy gains exactly one devkit block" \
    || fail "expected one core block, found $(grep -c '^# >>> devkit:core >>>' "${M1}/.gitattributes")"
  [ "$(count "${M1}" '* text=auto eol=lf')" = 1 ] \
    && pass "the old devkit lines are gone, not left below the block" \
    || fail "the devkit line appears $(count "${M1}" '* text=auto eol=lf') times"
  printf '%s' "${MIGRATE_OUT}" | grep -qF "MIGRATION" \
    && fail "an untouched copy was reported as needing hand work" \
    || pass "nothing is reported for an untouched copy - there is nothing to do"
else
  fail "could not bootstrap the pre-block fixture"
fi
[ -z "${M1}" ] || rm -rf "$(dirname "${M1}")"

# The same file with a line the project added. Its lines and the devkit's are
# indistinguishable from here, so nothing may be dropped - and the run has to
# say so rather than leave the repository looking migrated.
M2="$(pre_block_repo '*.drawio binary')"
if [ -n "${M2}" ] && migrate_run "${M2}"; then
  [ "$(grep -c '^# >>> devkit:core >>>' "${M2}/.gitattributes")" = 1 ] \
    && pass "an edited managed copy gains exactly one devkit block" \
    || fail "expected one core block in the edited copy"
  [ "$(count "${M2}" '*.drawio binary')" = 1 ] \
    && pass "the project's own line survives the migration" \
    || fail "the project's line was dropped"
  [ "$(count "${M2}" '* text=auto eol=lf')" = 2 ] \
    && pass "nothing was removed from a file the project had edited" \
    || fail "the edited copy lost lines: the devkit line appears $(count "${M2}" '* text=auto eol=lf') times"
  if printf '%s' "${MIGRATE_OUT}" | grep -qF "MIGRATION" \
     && printf '%s' "${MIGRATE_OUT}" | grep -qF ".gitattributes"; then
    pass "the run reports the file as one only the project can finish"
  else
    fail "no MIGRATION note naming .gitattributes"
  fi
else
  fail "could not bootstrap the edited pre-block fixture"
fi
[ -z "${M2}" ] || rm -rf "$(dirname "${M2}")"

# --- the closing note about the solution path --------------------------------
#
# The note tells the reader to go and set SLN by hand. It is right only when a
# template that asks for a solution path was actually installed with the
# placeholder still in it - so it is driven by the files, not by the --stack
# flags. A stack with no solution to name, or no stack at all, must be sent
# nowhere.
#
# The fixture itself cannot show this: it owns a solution, so the placeholder
# never appears in it. Two throwaway repositories without one are built here
# instead, and the assertion runs in both directions - a note that is never
# printed would pass the silent half on its own.

head2 "the note about the solution path"

note_run() {   # <stack> - the bootstrap output for a repo with no solution
  local stack="$1" r
  r="$(mktemp -d)"
  git -C "${r}" init -q -b main 2>/dev/null
  bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${r}" \
    --forge "${DEVKIT_FORGE}" --stack "${stack}" --workflow light 2>&1
  rm -rf "${r}"
}

out="$(note_run dotnet-core)"
if printf '%s' "${out}" | grep -qF -- "no .sln/.slnx found"; then
  pass "a stack that needs a solution gets the note"
  printf '%s' "${out}" | grep -qF -- ".devkit/gates.sh" \
    && pass "and the note names the file carrying the placeholder" \
    || fail "the note does not name .devkit/gates.sh"
else
  fail "a stack that needs a solution did not get the note"
fi

out="$(note_run markdown)"
if printf '%s' "${out}" | grep -qF -- "no .sln/.slnx found"; then
  fail "a stack with no solution to name was sent to set SLN anyway"
else
  pass "a stack with no solution to name stays silent"
fi

# --- the decision record ----------------------------------------------------
#
# Which kinds a forge supports comes from its forge.sh, not from bootstrap.sh.
# Each case bootstraps a throwaway repository and reads the key back, or
# expects the run to refuse.

head2 "the decision record"

decisions_run() {   # <forge> [--decisions <value>] - prints DEVKIT_DECISIONS
  local forge="$1" r rc=0
  shift
  r="$(mktemp -d)"
  git -C "${r}" init -q -b main 2>/dev/null
  bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${r}" --forge "${forge}" \
    --workflow light "$@" > /dev/null 2>&1 || rc=$?
  [ "${rc}" -ne 0 ] || sed -n 's/^DEVKIT_DECISIONS=//p' "${r}/.devkit/config.sh"
  rm -rf "${r}"
  return "${rc}"
}

out="$(decisions_run gitlab)" || out="refused"
[ "${out}" = "files:docs/decisions" ] \
  && pass "gitlab defaults to files:docs/decisions" \
  || fail "gitlab default is '${out}', expected files:docs/decisions"
out="$(decisions_run github --decisions files:docs/adr)" || out="refused"
[ "${out}" = "files:docs/adr" ] \
  && pass "--decisions files:<dir> is written as given" \
  || fail "--decisions files:docs/adr wrote '${out}'"
decisions_run gitlab --decisions discussions > /dev/null \
  && fail "gitlab accepted discussions, which its forge.sh does not offer" \
  || pass "gitlab refuses discussions"
decisions_run github --decisions files > /dev/null \
  && fail "files without a directory was accepted" \
  || pass "files without a directory is refused"

# The files kind is the one part of forge_decision_create that runs offline,
# and it is the same in both adapters, so both are run against it. The
# discussions kind needs the network and is not exercised here.

decision_file_run() {   # <forge.sh> - checks one adapter's files kind
  local adapter="$1" name r body path again
  name="$(basename "$(dirname "${adapter}")")"
  r="$(mktemp -d)"
  body="${r}/body.md"
  printf 'What is known.\n' > "${body}"
  path="$(cd "${r}" && . "${adapter}" \
    && DEVKIT_DECISIONS=files:docs/decisions forge_decision_create "Which database, and why?" "${body}" 2>/dev/null)"
  [ "${path}" = "docs/decisions/which-database-and-why.md" ] \
    && pass "${name}: files:<dir> names the file after the question" \
    || fail "${name}: files:<dir> wrote '${path}', expected docs/decisions/which-database-and-why.md"
  [ "$(head -1 "${r}/${path}" 2>/dev/null)" = "# Which database, and why?" ] \
    && grep -qxF 'What is known.' "${r}/${path}" 2>/dev/null \
    && pass "${name}: the file is headed by the question and carries the body" \
    || fail "${name}: the decision file does not hold the question and the body"
  again="$(cd "${r}" && . "${adapter}" \
    && DEVKIT_DECISIONS=files:docs/decisions forge_decision_create "Which database, and why?" "${body}" 2>/dev/null)" \
    && fail "${name}: an open decision of the same name was overwritten" \
    || pass "${name}: an open decision of the same name is not overwritten"
  (cd "${r}" && . "${adapter}" && DEVKIT_DECISIONS="" forge_decision_create "Q?" "${body}" > /dev/null 2>&1) \
    && fail "${name}: an unset DEVKIT_DECISIONS was accepted" \
    || pass "${name}: an unset DEVKIT_DECISIONS is refused"
  rm -rf "${r}"
}

decision_file_run "${DEVKIT_ROOT}/project/forges/github/forge.sh"
decision_file_run "${DEVKIT_ROOT}/project/forges/gitlab/forge.sh"
(DEVKIT_DECISIONS=discussions; . "${DEVKIT_ROOT}/project/forges/gitlab/forge.sh" \
  && forge_decision_create "Q?" /dev/null > /dev/null 2>&1) \
  && fail "gitlab: forge_decision_create accepted discussions" \
  || pass "gitlab: forge_decision_create refuses discussions"

# --- dependency updates ------------------------------------------------------
#
# Each forge pack installs its own update bot as a template (forge.dependencies).
# The fixture is bootstrapped with github; gitlab gets a throwaway repository.

head2 "dependency updates"

[ -f "${REPO}/.github/dependabot.yml" ] \
  && pass "github: .github/dependabot.yml installed" \
  || fail "github: .github/dependabot.yml missing"
assert_grep 'default-days: 7' .github/dependabot.yml \
  "github: dependabot.yml waits 7 days before proposing a version"
assert_grep 'prefix: "chore"' .github/dependabot.yml \
  "github: dependabot.yml commits as chore"
assert_grep 'update-types: ["version-update:semver-major"]' .github/dependabot.yml \
  "github: dependabot.yml shows how to ignore majors"
[ ! -f "${REPO}/renovate.json" ] \
  && pass "github: no renovate.json" \
  || fail "github: renovate.json installed by the github forge"

r="$(mktemp -d)"
git -C "${r}" init -q -b main 2>/dev/null
bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${r}" --forge gitlab \
  --workflow light > /dev/null 2>&1
[ -f "${r}/renovate.json" ] \
  && pass "gitlab: renovate.json installed" \
  || fail "gitlab: renovate.json missing"
grep -qF '"minimumReleaseAge": "7 days"' "${r}/renovate.json" 2>/dev/null \
  && pass "gitlab: renovate.json waits 7 days before proposing a version" \
  || fail "gitlab: renovate.json has no 7-day minimumReleaseAge"
grep -qF '"matchUpdateTypes": ["major"]' "${r}/renovate.json" 2>/dev/null \
  && grep -qF '"enabled": false' "${r}/renovate.json" 2>/dev/null \
  && pass "gitlab: renovate.json has a rule that disables majors" \
  || fail "gitlab: renovate.json has no rule that disables majors"
grep -qE '^  image: renovate/renovate:[0-9.]+@sha256:[0-9a-f]{64}$' \
    "${r}/.gitlab/renovate.gitlab-ci.yml" 2>/dev/null \
  && pass "gitlab: the Renovate job pins its image by digest" \
  || fail "gitlab: .gitlab/renovate.gitlab-ci.yml missing or its image not pinned by digest"
[ ! -f "${r}/.github/dependabot.yml" ] \
  && pass "gitlab: no .github/dependabot.yml" \
  || fail "gitlab: .github/dependabot.yml installed by the gitlab forge"
rm -rf "${r}"

# forge_dependencies_check, offline: the CLI is replaced by a shell function,
# which bash prefers over the binary on PATH. ok answers as an enabled
# repository would, off as one where nothing is switched on.

deps_check_run() {   # <forge.sh> <ok|off> <setup: none|complete> -> output; rc
  local adapter="$1" answer="$2" setup="$3" r rc=0
  r="$(mktemp -d)"
  if [ "${setup}" = complete ]; then
    mkdir -p "${r}/.github/workflows"
    printf 'version: 2\n' > "${r}/.github/dependabot.yml"
    printf '{}\n' > "${r}/renovate.json"
    printf 'on:\n  schedule:\n    - cron: "0 4 * * 1"\njobs:\n  gates:\n    steps:\n      - run: bash .devkit/gates.sh\n' \
      > "${r}/.github/workflows/gates.yml"
  fi
  (
    cd "${r}" && . "${adapter}"
    gh() {
      [ "${answer}" = ok ] || return 1
      case "$*" in *automated-security-fixes*) echo true ;; esac
    }
    glab() {
      [ "${answer}" = ok ] && echo '[{"id":1,"active":true}]' || echo '[]'
    }
    forge_dependencies_check
  ) || rc=$?
  rm -rf "${r}"
  return "${rc}"
}

for forge in github gitlab; do
  adapter="${DEVKIT_ROOT}/project/forges/${forge}/forge.sh"
  out="$(deps_check_run "${adapter}" ok complete)" \
    && [ -z "${out}" ] \
    && pass "${forge}: forge_dependencies_check passes silently when all is in place" \
    || fail "${forge}: forge_dependencies_check failed on a complete setup: ${out}"
  out="$(deps_check_run "${adapter}" off none)" \
    && fail "${forge}: forge_dependencies_check passed with nothing set up" \
    || pass "${forge}: forge_dependencies_check fails with nothing set up"
done

out="$(deps_check_run "${DEVKIT_ROOT}/project/forges/github/forge.sh" off none)"
for line in "Dependabot alerts are switched off" \
            "Dependabot security updates are switched off" \
            ".github/dependabot.yml is missing" \
            "no workflow runs .devkit/gates.sh on a schedule"; do
  printf '%s\n' "${out}" | grep -qxF "${line}" \
    && pass "github: reports '${line}'" \
    || fail "github: does not report '${line}'"
done
out="$(deps_check_run "${DEVKIT_ROOT}/project/forges/gitlab/forge.sh" off none)"
for line in "renovate.json is missing" "no active pipeline schedule"; do
  printf '%s\n' "${out}" | grep -qxF "${line}" \
    && pass "gitlab: reports '${line}'" \
    || fail "gitlab: does not report '${line}'"
done

# --- the vulnerability scan --------------------------------------------------

# The scan itself needs Docker and a network, so it is not run here. What is
# asserted is everything around it: that it is installed and wired into the
# gates, and that check-ignore - pure awk - rejects every exception that lacks
# a reason or an expiry date, or has outlived it.
head2 "vulnerability scan"
[ -f "${REPO}/.devkit/scan-vulnerabilities.sh" ] \
  && pass ".devkit/scan-vulnerabilities.sh installed" \
  || fail ".devkit/scan-vulnerabilities.sh missing"
assert_grep 'TRIVY_IMAGE="aquasec/trivy:' .devkit/scan-vulnerabilities.sh \
  "the scan runs the aquasec/trivy image"
grep -qE '^TRIVY_IMAGE="[^"]+@sha256:[0-9a-f]{64}"$' \
    "${REPO}/.devkit/scan-vulnerabilities.sh" 2>/dev/null \
  && pass "the Trivy image is pinned by digest" \
  || fail "the Trivy image is not pinned by digest"
assert_grep '[ -d .git ] && hide_git=(--tmpfs /src/.git)' .devkit/scan-vulnerabilities.sh \
  "the Trivy container does not see .git"
assert_grep '-e TRIVY_SKIP_VERSION_CHECK=true' .devkit/scan-vulnerabilities.sh \
  "Trivy skips its version check"
assert_grep '-e TRIVY_DISABLE_TELEMETRY=true' .devkit/scan-vulnerabilities.sh \
  "Trivy sends no telemetry"
assert_grep '.devkit/reports/' .gitignore ".devkit/reports/ is git-ignored"
assert_grep '<RestorePackagesWithLockFile>true</RestorePackagesWithLockFile>' \
  src/Directory.Build.props "Directory.Build.props switches on NuGet lock files"

for pack in dotnet-core dotnet-legacy node-tooling; do
  gates="${DEVKIT_ROOT}/project/stacks/${pack}/templates/gates.sh"
  grep -q '^GATES=".* vulnerabilities"$' "${gates}" \
    && grep -qF 'gate_vulnerabilities() { bash .devkit/scan-vulnerabilities.sh; }' "${gates}" \
    && pass "${pack}: gates.sh runs the vulnerabilities gate" \
    || fail "${pack}: gates.sh has no vulnerabilities gate"
done
grep -q 'vulnerabilities' "${DEVKIT_ROOT}/project/stacks/markdown/templates/gates.sh" \
  && fail "markdown: gates.sh has a vulnerabilities gate" \
  || pass "markdown: gates.sh has no vulnerabilities gate"

# check-markdown-gates.sh drives the runner's main() through the markdown pack.
# It stands for every copy only while the copies are the same.
runner_main() { sed -n '/^main() {$/,/^}$/p' "$1"; }
ref_main="$(runner_main "${DEVKIT_ROOT}/project/stacks/markdown/templates/gates.sh")"
for gates in "${DEVKIT_ROOT}"/project/stacks/*/templates/gates.sh "${DEVKIT_ROOT}/.devkit/gates.sh"; do
  name="${gates#"${DEVKIT_ROOT}/"}"
  [ -n "${ref_main}" ] && [ "$(runner_main "${gates}")" = "${ref_main}" ] \
    && pass "${name}: main() is the shared runner" \
    || fail "${name}: main() differs from the markdown pack's runner"
done

# ignore_case <expected rc> <what> <.trivyignore content, printf format>
ignore_case() {
  local want="$1" what="$2" out rc
  # shellcheck disable=SC2059
  printf "$3" > "${REPO}/.trivyignore"
  # The script works on the repository it is run from, so run it from there.
  out="$(cd "${REPO}" && bash .devkit/scan-vulnerabilities.sh check-ignore 2>&1)"
  rc=$?
  rm -f "${REPO}/.trivyignore"
  if { [ "${want}" -eq 0 ] && [ "${rc}" -eq 0 ]; } \
     || { [ "${want}" -ne 0 ] && [ "${rc}" -ne 0 ]; }; then
    pass "${what}"
  else
    fail "${what} (rc ${rc}): ${out}"
  fi
}
ignore_case 1 ".trivyignore: an entry without exp: is rejected" \
  '# Not reachable.\nCVE-2026-0001\n'
ignore_case 1 ".trivyignore: an entry without a reason comment is rejected" \
  'CVE-2026-0001 exp:2999-12-31\n'
ignore_case 1 ".trivyignore: an entry whose date has passed is rejected" \
  '# Not reachable.\nCVE-2026-0001 exp:2000-01-01\n'
ignore_case 1 ".trivyignore: a reason does not carry past a blank line" \
  '# Not reachable.\nCVE-2026-0001 exp:2999-12-31\n\nCVE-2026-0002 exp:2999-12-31\n'
ignore_case 0 ".trivyignore: a dated entry with a reason is accepted" \
  '# Not reachable.\nCVE-2026-0001 exp:2999-12-31\n'

# --- a node-tooling repository ----------------------------------------------
#
# The fixture is a .NET repository, so the node packs are bootstrapped into a
# throwaway repository of their own. What their gates report is asserted in
# check-node-gates.sh; this checks what the bootstrap writes.

head2 "a node-tooling repository"
NODE_REPO="$(mktemp -d)"
git -C "${NODE_REPO}" init -q -b main 2>/dev/null
if bash "${DEVKIT_ROOT}/project/bootstrap.sh" --repo "${NODE_REPO}" \
     --forge github --stack node-tooling --workflow light > /dev/null 2>&1; then
  for f in AGENTS.node.md AGENTS.node-tooling.md .devkit/gates.sh \
           .devkit/scan-vulnerabilities.sh; do
    [ -f "${NODE_REPO}/${f}" ] && pass "node-tooling: ${f} installed" \
      || fail "node-tooling: ${f} missing"
  done
  for line in '@AGENTS.node.md' '@AGENTS.node-tooling.md'; do
    grep -qF -- "${line}" "${NODE_REPO}/AGENTS.md" \
      && pass "node-tooling: AGENTS.md imports ${line#@}" \
      || fail "node-tooling: AGENTS.md does not import ${line#@}"
  done
  if grep -qF -- '@AGENTS.release.md' "${NODE_REPO}/AGENTS.md"; then
    fail "a new AGENTS.md imports AGENTS.release.md"
  else
    pass "a new AGENTS.md does not import AGENTS.release.md"
  fi
  for line in '# >>> devkit:shared/node >>>' 'save-exact=true' 'ignore-scripts=true'; do
    grep -qxF -- "${line}" "${NODE_REPO}/.npmrc" \
      && pass "node-tooling: .npmrc carries ${line}" \
      || fail "node-tooling: .npmrc lacks ${line}"
  done
  sed -n '/^# >>> devkit:shared\/node >>>$/,/^# <<< devkit:shared\/node <<<$/p' \
      "${NODE_REPO}/.gitignore" | grep -qxF 'node_modules/' \
    && pass "node-tooling: .gitignore ignores node_modules/ inside the block" \
    || fail "node-tooling: .gitignore has no node_modules/ in the shared/node block"
  grep -qxF 'GATES="pins lockfile test vulnerabilities"' "${NODE_REPO}/.devkit/gates.sh" \
    && pass "node-tooling: gates.sh runs pins, lockfile, test and vulnerabilities" \
    || fail "node-tooling: gates.sh does not run the four gates"
  grep -qxF 'DEVKIT_STACKS="node-tooling"' "${NODE_REPO}/.devkit/config.sh" \
    && pass "node-tooling: DEVKIT_STACKS names the stack" \
    || fail "node-tooling: DEVKIT_STACKS does not name node-tooling"
else
  fail "a bootstrap with --stack node-tooling failed outright"
fi
rm -rf "${NODE_REPO}"

# --- a failing gate shows its whole log --------------------------------------

# Each runner gets one gate that writes 20 lines and fails. The first line
# must reach the output - a runner that cuts the log loses it.
head2 "a failing gate shows its whole log"
for runner in project/stacks/dotnet-core/templates/gates.sh \
              project/stacks/dotnet-legacy/templates/gates.sh \
              project/stacks/markdown/templates/gates.sh               project/stacks/node-tooling/templates/gates.sh \
              .devkit/gates.sh; do
  probe="$(mktemp)"
  {
    cat <<'EOF'
gate_probe() {
  local i=1
  while [ "${i}" -le 20 ]; do echo "probe line ${i}"; i=$((i + 1)); done
  return 1
}
gate_expectation() { echo "the probe passes"; }
EOF
    # The runner refuses a name that is not in GATES, so the probe joins it.
    sed -n '/^# --- runner/,$p' "${DEVKIT_ROOT}/${runner}" \
      | sed 's/^GATES=.*/GATES="probe"/'
  } > "${probe}"
  probe_out="$(bash "${probe}" probe 2>&1)"
  probe_rc=$?
  rm -f "${probe}"
  if [ "${probe_rc}" -ne 0 ] \
     && printf '%s\n' "${probe_out}" | grep -qx '    probe line 1'; then
    pass "${runner}: a failing gate prints the first of its 20 lines"
  else
    fail "${runner}: the first log line is missing (rc ${probe_rc}): ${probe_out}"
  fi
done

# --- verdict -----------------------------------------------------------------

echo
if [ "${FAILED}" -eq 0 ]; then
  echo "SAMPLE REPO: all assertions held"
  echo "Still unproven by this script: whether a session actually loads the"
  echo "imported rules. Open Claude Code in ${REPO} and ask for something that"
  echo "only AGENTS.core.md says."
else
  echo "SAMPLE REPO: assertions failed"
fi
exit "${FAILED}"
