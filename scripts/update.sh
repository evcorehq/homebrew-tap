#!/usr/bin/env bash
# Moves the formulae to the latest release of ocpp, when there is a newer one.
# It needs gh and cosign.
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/../Formula"
repository=evcorehq/ocpp

# A release in progress has no signed checksums yet, so it waits.
latest="$(gh api "repos/${repository}/releases/latest" --jq \
  'select(any(.assets[]; .name == "checksums.txt.sigstore.json")) | .tag_name')"
current="$(sed -n 's|.*/releases/download/\(v[^/]*\)/checksums.txt".*|\1|p' ocpp-server.rb)"
[[ -n "${latest}" && "${latest}" != "${current}" ]] || { echo "${current} is the latest"; exit 0; }

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
gh release download "${latest}" --repo "${repository}" --dir "${work}" \
  --pattern 'checksums.txt*'
cosign verify-blob "${work}/checksums.txt" \
  --bundle "${work}/checksums.txt.sigstore.json" \
  --certificate-identity "https://github.com/${repository}/.github/workflows/release.yml@refs/tags/${latest}" \
  --certificate-oidc-issuer https://token.actions.githubusercontent.com

# The list has no line for itself, and ocpp-server downloads it.
checksum="$(openssl dgst -sha256 -r "${work}/checksums.txt" | cut -d' ' -f1)"
echo "${checksum}  checksums.txt" >>"${work}/checksums.txt"

# Each url line gets the new version, and the sha256 line after it the checksum
# of that file.
for formula in ocpp.rb ocpp-server.rb; do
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
  ' "${work}/checksums.txt" "${formula}" >"${work}/${formula}"
  cat "${work}/${formula}" >"${formula}"
done
echo "${current} -> ${latest}"
