#!/usr/bin/env bash
# Checks an engine that ocpp-server started: the API creates a station, and the
# gateway lets this station in and no other.
set -euo pipefail

for _ in $(seq 60); do
  curl --silent --output /dev/null localhost:8080/ \
    && curl --silent --output /dev/null localhost:9000/ && break
  sleep 1
done
token="$(cat "$(brew --prefix)/etc/ocpp/token")"

equal() { [[ "$2" == "$3" ]] || { echo "FAILED: $1: got '$2', want '$3'" >&2; exit 1; }; }

# curl keeps the open socket until --max-time, so its exit code says nothing.
station() {
  curl --silent --output /dev/null --write-out '%{http_code}' --max-time 3 \
    --http1.1 -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
    -H 'Sec-WebSocket-Version: 13' \
    -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
    -H 'Sec-WebSocket-Protocol: ocpp1.6' "localhost:9000/$1" || true
}

equal "create a station" "$(curl --silent --output /dev/null \
  --write-out '%{http_code}' -H "Authorization: Bearer ${token}" \
  -X POST localhost:8080/v1/stations -d '{"stationId":"CP001"}')" 200
equal "a known station" "$(station CP001)" 101
equal "an unknown station" "$(station NOPE)" 404
echo "passed"
