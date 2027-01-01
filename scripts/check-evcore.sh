#!/usr/bin/env bash
# Checks the evcore that its service started: the user admin signs in with the
# first password and gets every permission, a command reaches the database, and
# the gateway answers.
set -euo pipefail

prefix="$(brew --prefix)"
site=http://localhost:8081
password="${prefix}/etc/evcore/first-password"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

fail() { echo "FAILED: $*" >&2; exit 1; }

# The first start creates the tables of Zitadel.
for _ in $(seq 180); do
  [[ -s "${password}" ]] && curl --silent --fail --output /dev/null "${site}/" && break
  sleep 1
done
[[ -s "${password}" ]] || fail "no first password"

browser() {
  curl --silent --location --cookie "${work}/jar" --cookie-jar "${work}/jar" \
    --output "${work}/page" "$@"
}

# submit sends the form of the page in "${work}/page", with more fields.
submit() {
  local action name value fields=()
  action="$(sed -n 's/.*<form[^>]* action="\([^"]*\)".*/\1/p' "${work}/page" | head -n 1)"
  [[ -n "${action}" ]] || return 1
  while IFS=$'\t' read -r name value; do
    fields+=(--data-urlencode "${name}=${value}")
  done < <(tr '\n' ' ' <"${work}/page" | grep -o '<input[^>]*type="hidden"[^>]*>' \
    | sed -n "s/.*name=\"\([^\"]*\)\".*value=\"\([^\"]*\)\".*/\1$(printf '\t')\2/p")
  for value in "$@"; do fields+=(--data-urlencode "${value}"); done
  browser "${fields[@]}" "${site}${action#"${site}"}"
}

first="$(cat "${password}")"
second="$(openssl rand -hex 12)"
browser "${site}/auth/csms/sign-in"
submit "loginName=admin" || fail "no page for the name"
submit "password=${first}" || fail "no page for the password"
submit "change-old-password=${first}" "change-new-password=${second}" \
  "change-password-confirmation=${second}" || fail "no page for a new password"
submit || true # the page that says that the password changed
browser "${site}/api/me"
jq -e '.name == "admin" and any(.grants[].permissions[]; . == "stations.write")' \
  "${work}/page" >/dev/null || fail "the admin has no permissions: $(cat "${work}/page")"

"${prefix}/bin/evcore-csms" token list >/dev/null || fail "evcore-csms"

status="$(curl --silent --output /dev/null --write-out '%{http_code}' --max-time 3 \
  --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
  -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
  -H 'Sec-WebSocket-Protocol: ocpp1.6' localhost:9000/NOPE || true)"
[[ "${status}" == 404 ]] || fail "an unknown station: got ${status}, want 404"
echo "passed"
