#!/usr/bin/env bash
# Moves each formula to the latest version of its project, when there is a newer
# one. It needs gh, cosign and git. It prints what changed.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../Formula"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

# set_field <formula> <field> <value> changes a line such as: version "1.2.3"
set_field() {
  sed "s|^\( *$2:* *\)\"[^\"]*\"|\1\"$3\"|" "$1.rb" >"${work}/formula"
  cat "${work}/formula" >"$1.rb"
}

field() { sed -n "s|^ *$2:* *\"\([^\"]*\)\".*|\1|p" "$1.rb" | head -n 1; }

# from_files <repository> <formula...> is for formulae that download files of a
# release, which its workflow signed.
from_files() {
  local repository="$1" latest current checksum formula
  shift

  # A release in progress has no signed checksums yet, so it waits.
  latest="$(gh api "repos/${repository}/releases/latest" --jq \
    'select(any(.assets[]; .name == "checksums.txt.sigstore.json")) | .tag_name')"
  current="$(sed -n 's|.*/releases/download/\(v[^/]*\)/.*|\1|p' "$1.rb" | head -n 1)"
  [[ -n "${latest}" && "${latest}" != "${current}" ]] || return 0

  rm -f "${work}"/checksums.txt*
  gh release download "${latest}" --repo "${repository}" --dir "${work}" \
    --pattern 'checksums.txt*'
  cosign verify-blob "${work}/checksums.txt" \
    --bundle "${work}/checksums.txt.sigstore.json" \
    --certificate-identity "https://github.com/${repository}/.github/workflows/release.yml@refs/tags/${latest}" \
    --certificate-oidc-issuer https://token.actions.githubusercontent.com

  # The list has no line for itself, and ocpp-server downloads it.
  checksum="$(openssl dgst -sha256 -r "${work}/checksums.txt" | cut -d' ' -f1)"
  echo "${checksum}  checksums.txt" >>"${work}/checksums.txt"

  # Each url line gets the new version, and the sha256 line after it the
  # checksum of that file.
  for formula in "$@"; do
    awk -v old="${current#v}" -v new="${latest#v}" '
      NR == FNR { sums[$2] = $1; next }
      /^ *url / {
        # The new version can contain the old one: 0.11.10 and 0.11.1.
        line = ""; rest = $0
        while (i = index(rest, old)) {
          line = line substr(rest, 1, i - 1) new
          rest = substr(rest, i + length(old))
        }
        $0 = line rest
        file = $0; sub(/.*\//, "", file); sub(/".*/, "", file)
        if (!(file in sums)) { print "no checksum for " file >"/dev/stderr"; exit 1 }
      }
      /^ *sha256 / { sub(/"[0-9a-f]*"/, "\"" sums[file] "\"") }
      { print }
    ' "${work}/checksums.txt" "${formula}.rb" >"${work}/formula"
    cat "${work}/formula" >"${formula}.rb"
  done
  echo "$1: ${current} -> ${latest}"
}

# from_tag <repository> <formula> is for a formula that builds a release.
from_tag() {
  local latest commit
  latest="$(gh api "repos/$1/releases/latest" --jq .tag_name)"
  [[ "${latest}" != "$(field "$2" tag)" ]] || return 0
  commit="$(gh api "repos/$1/commits/${latest}" --jq .sha)"
  set_field "$2" tag "${latest}"
  set_field "$2" revision "${commit}"
  echo "$2: ${latest}"
}

from_files evcorehq/ocpp ocpp-server ocpp
from_files evcorehq/octane octane
from_tag evcorehq/virtual-evse virtual-evse
