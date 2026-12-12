#!/usr/bin/env bash
# Scans the repository's lock files and the images it lists for known
# vulnerabilities, and fails on High or Critical (core.dependencies).
# Project-owned: devkit-sync never overwrites this file, so list the images
# below and adjust what needs adjusting.
#
# Usage:  bash .devkit/scan-vulnerabilities.sh [scan|check-ignore]
#         (no argument means scan)
#
#   scan          check .trivyignore, then scan the lock files and every image
#   check-ignore  check .trivyignore only; needs no Docker
#
# Trivy runs as a container, so the one thing a machine needs is Docker. The
# same command runs locally, in the gates and in CI, on either forge.
#
# Written to .devkit/reports/, which is git-ignored and emptied on every scan:
#   <target>.json       the Trivy report
#   <target>.junit.xml  the findings as a test report, which both forges show
#                       on a request
#   <image>.cdx.json    a CycloneDX SBOM per listed image
set -uo pipefail

cd "$(git rev-parse --show-toplevel)"

# Pinned by digest, not by tag: a tag can be moved to a different image, a
# digest cannot. The tag stays for the reader and for the update bot, which
# proposes the next version and its digest together.
TRIVY_IMAGE="aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36"

# Every image the project builds or runs, one per line - its own and
# third-party ones alike, e.g.
#   IMAGES=(
#     "ghcr.io/acme/billing-api:local"
#     "postgres:17.2@sha256:…"
#   )
# An image the project builds is built before the scan; Trivy reads it from
# the local Docker daemon first and only then from the registry.
IMAGES=()

SEVERITY="HIGH,CRITICAL"
REPORTS=".devkit/reports"
IGNORE_FILE=".trivyignore"

# Where the repository is, as Docker on this machine understands a path. Git
# Bash on Windows hands out /d/... paths, which Docker Desktop does not mount.
host_path() {
  pwd -W 2>/dev/null || pwd
}

# Trivy in its container, with the repository at /src and the vulnerability
# database in a named volume, so it is downloaded once and not on every run.
# MSYS_NO_PATHCONV keeps Git Bash from rewriting the container paths.
#
# .git is hidden behind an empty tmpfs. Seeing a Git repository, `trivy fs`
# reads the status of every file in the worktree for a cache key - across the
# Docker Desktop mount on Windows, node_modules and bin/obj included, for over
# a minute - and a working tree with changes gets a random key anyway. In a
# worktree .git is a file pointing at a host path the container cannot reach,
# so there is nothing to hide.
#
# The version check and the telemetry are off, so no gate run reports to the
# vendor.
trivy() {
  local -a socket=() hide_git=()
  [ "${#IMAGES[@]}" -gt 0 ] && socket=(-v /var/run/docker.sock:/var/run/docker.sock)
  [ -d .git ] && hide_git=(--tmpfs /src/.git)
  MSYS_NO_PATHCONV=1 docker run --rm \
    -v "$(host_path):/src" -w /src \
    "${hide_git[@]}" \
    -v devkit-trivy-cache:/root/.cache/trivy \
    -e TRIVY_SKIP_VERSION_CHECK=true \
    -e TRIVY_DISABLE_TELEMETRY=true \
    "${socket[@]}" \
    "${TRIVY_IMAGE}" "$@"
}

# Every exception carries an expiry date and a reason, so none outlives the
# reason it was granted for without somebody noticing:
#
#   # CVE-2026-1234: only reachable through the XML importer, which we do not
#   # ship. Revisit when the package has a fixed release.
#   CVE-2026-1234 exp:2027-03-31
#
# A block is a run of lines between blank lines, and it opens with a comment
# that gives the reason. Every entry in it ends in exp:YYYY-MM-DD, and that
# date has not passed. Trivy itself would only stop honouring an expired
# entry; this turns it into a failure.
check_ignore() {
  [ -f "${IGNORE_FILE}" ] || return 0
  awk -v today="$(date +%Y-%m-%d)" -v file="${IGNORE_FILE}" '
    { sub(/\r$/, "") }
    /^[[:space:]]*$/ { reason = 0; entries = 0; next }
    /^[[:space:]]*#/ { if (entries == 0) reason = 1; next }
    {
      where = file ":" FNR ": " $1
      if (!reason) {
        print where " - no comment giving the reason opens its block"
        bad = 1
      }
      entries++
      expiry = ""
      for (i = 2; i <= NF; i++) if ($i ~ /^exp:/) expiry = substr($i, 5)
      if (expiry !~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) {
        print where " - no expiry date (exp:YYYY-MM-DD)"
        bad = 1
      } else if (expiry < today) {
        print where " - expired on " expiry
        bad = 1
      }
    }
    END { exit bad ? 1 : 0 }
  ' "${IGNORE_FILE}"
}

# One scan, three outputs. The JSON is written once and converted, so the log,
# the test report and the SBOM describe the same scan.
scan_target() {   # <name> <trivy subcommand> <target> [extra args...]
  local name="$1" kind="$2" target="$3" rc=0
  shift 3
  local -a ignore=()
  [ -f "${IGNORE_FILE}" ] && ignore=(--ignorefile "${IGNORE_FILE}")

  echo "--- ${kind} ${target}"
  trivy "${kind}" --quiet --scanners vuln --severity "${SEVERITY}" \
    --exit-code 1 "${ignore[@]}" "$@" \
    --format json --output "${REPORTS}/${name}.json" "${target}" || rc=1

  if [ -f "${REPORTS}/${name}.json" ]; then
    trivy convert --quiet --format table "${REPORTS}/${name}.json"
    trivy convert --quiet --format template --template "@/contrib/junit.tpl" \
      --output "${REPORTS}/${name}.junit.xml" "${REPORTS}/${name}.json"
  fi
  return "${rc}"
}

# A file name for an image reference: registry/name:tag@digest becomes
# registry_name_tag_digest.
image_name() {
  printf '%s' "$1" | sed 's#[/:@]#_#g'
}

scan() {
  local fail=0 image name
  command -v docker > /dev/null 2>&1 \
    || { echo "docker not found - the scan runs Trivy as a container" >&2; return 1; }

  check_ignore || return 1

  rm -rf "${REPORTS}"
  mkdir -p "${REPORTS}"

  scan_target lockfiles fs . || fail=1

  for image in "${IMAGES[@]}"; do
    name="$(image_name "${image}")"
    scan_target "${name}" image "${image}" --list-all-pkgs || fail=1
    [ -f "${REPORTS}/${name}.json" ] \
      && trivy convert --quiet --format cyclonedx \
           --output "${REPORTS}/${name}.cdx.json" "${REPORTS}/${name}.json"
  done

  return "${fail}"
}

case "${1:-scan}" in
  scan)         scan ;;
  check-ignore) check_ignore ;;
  *) echo "usage: scan-vulnerabilities.sh [scan|check-ignore]" >&2; exit 2 ;;
esac
