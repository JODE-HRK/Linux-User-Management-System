#!/usr/bin/env bash
# Tests for usermgr.
#   tests/run.sh                  safe: view-only checks, changes nothing on this machine
#   REAL=1 tests/run.sh           also creates, changes and deletes a throwaway user
#                                 (needs root or passwordless sudo; CI does this)
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UM_BIN="$ROOT/usermgr"
HJ="$ROOT/tests/http-json"
T="$(mktemp -d)"
SUDO=(); [ "$(id -u)" -ne 0 ] && SUDO=(sudo -n)
cleanup() {
  kill "$(jobs -p)" 2>/dev/null
  [ -n "${REAL_PORT_FILE:-}" ] && "${SUDO[@]}" pkill -f "port-file $REAL_PORT_FILE" 2>/dev/null
  "${SUDO[@]}" rm -rf "$T" 2>/dev/null || rm -rf "$T"
}
trap cleanup EXIT
export NO_COLOR=1 USERMGR_LOG="$T/log" USERMGR_STATE="$T/state.json" USERMGR_BACKUPS="$T/bak"
pass=0; fail=0

ok()   { pass=$((pass + 1)); printf '  \033[32m✓\033[0m %s\n' "$1"; }
bad()  { fail=$((fail + 1)); printf '  \033[31m✗ %s\033[0m\n' "$1"; [ -n "${2:-}" ] && printf '%s\n' "$2" | sed 's/^/      /' | head -20; }
check() { local d="$1"; shift; local out; if out="$("$@" 2>&1)"; then ok "$d"; else bad "$d" "$out"; fi; }
has()  { local d="$1" n="$2"; shift 2; local out; out="$("$@" 2>&1)"; if grep -qF -- "$n" <<<"$out"; then ok "$d"; else bad "$d (expected: $n)" "$out"; fi; }
wait_file() { for _ in $(seq 50); do [ -s "$1" ] && return 0; sleep 0.2; done; return 1; }

echo "basics"
check "parses as Python 3.8" python3 -c "import ast,sys; ast.parse(open(sys.argv[1]).read(), feature_version=(3, 8))" "$UM_BIN"
check "--help" "$UM_BIN" --help
has "--version" "usermgr 1." "$UM_BIN" --version
has "list" "LAST LOGIN" "$UM_BIN" list --all
check "check --json is valid JSON" bash -c "'$UM_BIN' check --json | python3 -c 'import json,sys; json.load(sys.stdin)'"
check "refuses plain HTTP on a network address" bash -c "! '$UM_BIN' --host 0.0.0.0 --port 0 2>/dev/null"
if command -v node >/dev/null; then
  check "page script is valid JavaScript" bash -c "python3 -c 'import runpy,sys; m=runpy.run_path(sys.argv[1]); open(sys.argv[2],\"w\").write(m[\"JS\"])' '$UM_BIN' '$T/app.js' && node --check '$T/app.js'"
fi

echo "web page (view only)"
"$UM_BIN" --read-only --port 0 --port-file "$T/port" --token-file "$T/tok" >/dev/null 2>&1 &
wait_file "$T/port"
U="http://127.0.0.1:$(cat "$T/port")"; TK="$(cat "$T/tok")"
has "serves the page" "200" "$HJ" "$U/"
has "serves the script" "200" "$HJ" "$U/app.js"
has "API refuses requests without the key" "401" "$HJ" "$U/api/state"
has "API refuses a wrong key" "401" "$HJ" "$U/api/state" "wrong-key"
has "API refuses a foreign Host header" "403" "$HJ" "$U/api/state" "$TK" "" "evil.example"
has "API lists users with the key" '"users"' "$HJ" "$U/api/state" "$TK"
has "health check" '"findings"' "$HJ" "$U/api/checks" "$TK"
has "view-only mode refuses changes" "403" "$HJ" "$U/api/op" "$TK" '{"op":"create","name":"nobody2"}'
kill %% 2>/dev/null

echo "HTTPS for other computers (--public)"
if command -v openssl >/dev/null; then
  export USERMGR_CONFIG="$T/conf"
  "$UM_BIN" --public --read-only --port 0 --port-file "$T/pport" --token-file "$T/conf/token" --address 203.0.113.7 >"$T/pout" 2>&1 &
  wait_file "$T/pport"
  U="https://127.0.0.1:$(cat "$T/pport")"; TK="$(cat "$T/conf/token")"
  check "creates a certificate and a private key" bash -c "[ -s '$T/conf/cert.pem' ] && [ \"\$(stat -c %a '$T/conf/key.pem')\" = 600 ]"
  has "certificate includes the public address" "203.0.113.7" openssl x509 -in "$T/conf/cert.pem" -noout -text
  has "prints the link with the public address" "https://203.0.113.7:" cat "$T/pout"
  has "serves the page over HTTPS" "200" "$HJ" "$U/"
  has "API works over HTTPS with the key" '"users"' "$HJ" "$U/api/state" "$TK"
  has "API still needs the key" "401" "$HJ" "$U/api/state"
  has "plain http:// is redirected to https://" "Location: https://" curl -s -i --max-time 5 "http://127.0.0.1:$(cat "$T/pport")/"
  check "a silent client doesn't block others" bash -c "exec 3<>/dev/tcp/127.0.0.1/$(cat "$T/pport"); timeout 5 '$HJ' '$U/' | grep -q 200"
  has "url prints the HTTPS link" "https://203.0.113.7:" "$UM_BIN" url --token-file "$T/conf/token"
  kill %% 2>/dev/null
  "$UM_BIN" --public --read-only --port 0 --port-file "$T/aport" --allow-ip 198.51.100.0/24 >/dev/null 2>&1 &
  wait_file "$T/aport"
  check "--allow-ip turns other addresses away" bash -c "! '$HJ' 'https://127.0.0.1:$(cat "$T/aport")/' 2>/dev/null | grep -q 200"
  kill %% 2>/dev/null
  check "refuses plain HTTP with --public" bash -c "! '$UM_BIN' --public --allow-http --port 0 2>/dev/null"
  unset USERMGR_CONFIG
else
  echo "  - skipped (openssl not installed)"
fi

echo "installer"
check "installs into a folder" bash "$ROOT/install.sh" --prefix "$T/bin"
has "installed copy runs" "usermgr 1." "$T/bin/usermgr" --version
check "uninstalls" bash -c "bash '$ROOT/install.sh' --prefix '$T/bin' --uninstall && [ ! -e '$T/bin/usermgr' ]"

if [ "${REAL:-}" = 1 ]; then
  echo "real changes (creates and deletes a test user)"
  TU="umtest$$"; R="$T/real"; mkdir -p "$R"; chmod 755 "$T" "$R"
  REAL_PORT_FILE="$R/port"
  python3 -c 'import secrets; print(secrets.token_urlsafe(24))' > "$R/tok"
  "${SUDO[@]}" env USERMGR_LOG="$R/log" USERMGR_STATE="$R/state.json" USERMGR_BACKUPS="$R/bak" \
    "$UM_BIN" --port 0 --port-file "$R/port" --token-file "$R/tok" >"$R/out" 2>&1 &
  wait_file "$R/port"
  U="http://127.0.0.1:$(cat "$R/port")"; TK="$(cat "$R/tok")"
  op() { "$HJ" "$U/api/op" "$TK" "$1"; }
  field() { "$HJ" "$U/api/state" "$TK" | tail -n 1 | python3 -c "import json,sys; u=[u for u in json.load(sys.stdin)['users'] if u['name']==sys.argv[1]]; print(u[0][sys.argv[2]] if u else 'missing')" "$TU" "$1"; }
  KEY="ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOMqqnkVzrm0SdG6UOoqKLsabgH5C9okWi0dh2l9GKJl test@ci"
  has "create a user with an SSH key" '"generated": true' op "{\"op\":\"create\",\"name\":\"$TU\",\"fullname\":\"Test User\",\"ssh_keys\":\"$KEY\"}"
  check "the account exists" id "$TU"
  check "authorized_keys belongs to the user" bash -c "[ \"\$(${SUDO[*]} stat -c %U /home/$TU/.ssh/authorized_keys)\" = $TU ]"
  has "must choose a password at first login" "True" field must_change
  has "rejects a private key" "PRIVATE key" op "{\"op\":\"keys\",\"name\":\"$TU\",\"add\":\"-----BEGIN OPENSSH PRIVATE KEY-----\"}"
  has "create a group" "Created group" op "{\"op\":\"group_create\",\"group\":\"${TU}g\"}"
  has "add to the group" "Added" op "{\"op\":\"group_member\",\"group\":\"${TU}g\",\"name\":\"$TU\",\"add\":true}"
  has "is in the group" "${TU}g" id -nG "$TU"
  has "edit details" "Saved" op "{\"op\":\"update\",\"name\":\"$TU\",\"fullname\":\"Renamed\",\"expires\":\"2031-01-31\"}"
  has "expiry date saved" "2031-01-31" field expires
  has "lock" "Locked" op "{\"op\":\"lock\",\"name\":\"$TU\"}"
  has "shows as locked" "True" field locked
  has "unlock" "Unlocked" op "{\"op\":\"unlock\",\"name\":\"$TU\"}"
  has "shows as unlocked" "False" field locked
  has "expiry date restored after unlock" "2031-01-31" field expires
  has "make admin" "now an admin" op "{\"op\":\"admin\",\"name\":\"$TU\",\"on\":true}"
  has "is an admin" "True" field admin
  has "remove admin" "no longer an admin" op "{\"op\":\"admin\",\"name\":\"$TU\",\"on\":false}"
  has "reset password" '"password": "' op "{\"op\":\"password\",\"name\":\"$TU\"}"
  has "refuses to change root" "root can't be changed" op '{"op":"lock","name":"root"}'
  has "delete needs confirmation" "to confirm" op "{\"op\":\"delete\",\"name\":\"$TU\"}"
  has "delete, saving the home folder" "saved to" op "{\"op\":\"delete\",\"name\":\"$TU\",\"confirm\":\"$TU\",\"remove_home\":true,\"archive\":true,\"kill\":true}"
  check "the account and home are gone" bash -c "! id $TU 2>/dev/null && [ ! -e /home/$TU ]"
  has "delete the group" "Deleted group" op "{\"op\":\"group_delete\",\"group\":\"${TU}g\"}"
  has "history has the changes" '"op": "delete"' "$HJ" "$U/api/history" "$TK"
  check "passwords are not in the log" bash -c "! ${SUDO[*]} grep -qE '\"[A-Za-z0-9]{4}-[A-Za-z0-9]{4}-[A-Za-z0-9]{4}\"' '$R/log'"
  "${SUDO[@]}" userdel -r "$TU" 2>/dev/null; "${SUDO[@]}" groupdel "${TU}g" 2>/dev/null
fi

echo
if [ "$fail" -eq 0 ]; then printf '\033[32mall %d checks passed\033[0m\n' "$pass"; else printf '\033[31m%d failed\033[0m, %d passed\n' "$fail" "$pass"; fi
[ "$fail" -eq 0 ]
