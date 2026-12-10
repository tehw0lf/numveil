#!/usr/bin/env bash
# Smoke test of the frontend image (Dockerfile.app) and docker-entrypoint.sh.
#
# Run from the workspace root after the production build of numveil
# (`npx nx e2e numveil-app-image` does both). Needs a Docker daemon, curl,
# grep and sed.
#
# Builds the image, starts it with the default, a custom and an empty API_PORT
# configuration and checks the connect-src directive of the
# Content-Security-Policy header (on / and on a hashed .js asset, whose nginx
# location includes the headers file separately) and /config.json. Then checks
# that invalid API_URL and API_PORT values make the container exit with 1 and a
# docker-entrypoint: message on stderr.
set -euo pipefail

IMAGE="numveil-app-smoke-test:$(date +%s)-$$"
CONTAINERS=()
CURRENT=""

cleanup() {
  local cid
  for cid in "${CONTAINERS[@]}"; do
    docker rm -f "${cid}" >/dev/null 2>&1 || true
  done
  docker rmi -f "${IMAGE}" >/dev/null 2>&1 || true
}
trap cleanup EXIT

fail() {
  echo "smoke-test: FAIL: $1" >&2
  if [ -n "${CURRENT}" ]; then
    echo "smoke-test: logs of container ${CURRENT}:" >&2
    docker logs "${CURRENT}" >&2 || true
  fi
  exit 1
}

if [ ! -f dist/numveil/browser/index.html ]; then
  fail "dist/numveil/browser/index.html is missing; build numveil first (npx nx build numveil)"
fi

docker build -f Dockerfile.app -t "${IMAGE}" .

# The connect-src directive of the Content-Security-Policy header of a URL,
# after asserting HTTP 200 and that no placeholder is left.
connect_src() {
  local url="$1" headers status csp
  headers="$(curl -sS -D - -o /dev/null "${url}")" || fail "request to ${url} failed"
  status="$(printf '%s\n' "${headers}" | sed -n '1s/^HTTP\/[0-9.]* \([0-9]*\).*$/\1/p')"
  [ "${status}" = "200" ] || fail "${url} answered ${status:-nothing}, expected 200"
  csp="$(printf '%s\n' "${headers}" | grep -i '^content-security-policy:' || true)"
  [ -n "${csp}" ] || fail "${url} sent no Content-Security-Policy header"
  case "${csp}" in
    *@API_ORIGIN@*) fail "${url}: the @API_ORIGIN@ placeholder was not replaced" ;;
  esac
  printf '%s\n' "${csp}" | sed -nE "s/^.*(connect-src [^;]*;).*$/\1/p"
}

# check_valid <name> <expected connect-src> <expected api_url> <expected api_port> [docker run args...]
check_valid() {
  local name="$1" expected_csp="$2" expected_url="$3" expected_port="$4"
  shift 4
  echo "smoke-test: case ${name}"
  CURRENT="$(docker run -d -p 127.0.0.1::80 "$@" "${IMAGE}")"
  CONTAINERS+=("${CURRENT}")

  local port base i ready=""
  for i in $(seq 1 30); do
    port="$(docker port "${CURRENT}" 80/tcp 2>/dev/null | sed -n '1s/^.*:\([0-9]*\)$/\1/p' || true)"
    if [ -n "${port}" ] && [ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:${port}/" || true)" = "200" ]; then
      ready=1
      break
    fi
    sleep 1
  done
  [ -n "${ready}" ] || fail "${name}: / did not answer 200 within 30 seconds"
  base="http://127.0.0.1:${port}"

  local index asset actual
  actual="$(connect_src "${base}/")"
  [ "${actual}" = "${expected_csp}" ] || fail "${name}: / has '${actual}', expected '${expected_csp}'"

  index="$(curl -sS "${base}/")" || fail "${name}: could not read /"
  asset="$(printf '%s\n' "${index}" | grep -oE 'src="main-[A-Za-z0-9_-]+\.js"' | head -n 1 | sed -E 's/^src="(.*)"$/\1/' || true)"
  [ -n "${asset}" ] || fail "${name}: no hashed main-*.js asset found in /"
  actual="$(connect_src "${base}/${asset}")"
  [ "${actual}" = "${expected_csp}" ] || fail "${name}: /${asset} has '${actual}', expected '${expected_csp}'"

  local config status url cport
  status="$(curl -s -o /dev/null -w '%{http_code}' "${base}/config.json" || true)"
  [ "${status}" = "200" ] || fail "${name}: /config.json answered ${status}, expected 200"
  config="$(curl -sS "${base}/config.json")" || fail "${name}: could not read /config.json"
  url="$(printf '%s\n' "${config}" | sed -nE 's/^[[:space:]]*"api_url":[[:space:]]*"([^"]*)",?[[:space:]]*$/\1/p')"
  cport="$(printf '%s\n' "${config}" | sed -nE 's/^[[:space:]]*"api_port":[[:space:]]*([0-9]+),?[[:space:]]*$/\1/p')"
  [ "${url}" = "${expected_url}" ] || fail "${name}: config.json api_url is '${url}', expected '${expected_url}'"
  [ "${cport}" = "${expected_port}" ] || fail "${name}: config.json api_port is '${cport}', expected '${expected_port}'"

  docker rm -f "${CURRENT}" >/dev/null
  CURRENT=""
}

# check_invalid <name> [docker run args...]
# Detached rather than in the foreground, so that a value the entrypoint wrongly
# accepts makes the test fail after a bounded wait instead of hanging on nginx.
check_invalid() {
  local name="$1"
  shift
  echo "smoke-test: case ${name}"
  CURRENT="$(docker run -d "$@" "${IMAGE}")"
  CONTAINERS+=("${CURRENT}")

  local i state=""
  for i in $(seq 1 30); do
    state="$(docker inspect -f '{{.State.Status}}' "${CURRENT}")"
    [ "${state}" = "exited" ] && break
    sleep 1
  done
  [ "${state}" = "exited" ] || fail "${name}: the container is still ${state} after 30 seconds, expected exit code 1"

  local code stderr
  code="$(docker inspect -f '{{.State.ExitCode}}' "${CURRENT}")"
  [ "${code}" = "1" ] || fail "${name}: exit code ${code}, expected 1"
  stderr="$(docker logs "${CURRENT}" 2>&1 >/dev/null)"
  printf '%s\n' "${stderr}" | grep -q '^docker-entrypoint: ' \
    || fail "${name}: no docker-entrypoint: message on stderr"

  docker rm -f "${CURRENT}" >/dev/null
  CURRENT=""
}

check_valid "defaults" "connect-src 'self' ws://localhost:4444;" "ws://localhost" "4444"
check_valid "custom API_URL and API_PORT" "connect-src 'self' wss://api.example.com:8443;" \
  "wss://api.example.com/numveil" "8443" \
  -e API_URL=wss://api.example.com/numveil -e API_PORT=8443
check_valid "empty API_PORT" "connect-src 'self' ws://localhost;" "ws://localhost" "0" \
  -e API_PORT=

check_invalid "API_URL=http://x" -e API_URL=http://x
# The two websocket URLs below are inputs the entrypoint must refuse; no
# connection is ever made to them.
check_invalid "API_URL=ws://[::1]" -e "API_URL=ws://[::1]" # nosemgrep: javascript.lang.security.detect-insecure-websocket.detect-insecure-websocket
check_invalid "API_URL=ws://host/" -e API_URL=ws://host/ # nosemgrep: javascript.lang.security.detect-insecure-websocket.detect-insecure-websocket
check_invalid "API_PORT=0" -e API_PORT=0
check_invalid "API_PORT=65536" -e API_PORT=65536
check_invalid "API_PORT=abc" -e API_PORT=abc

echo "smoke-test: all cases passed"
