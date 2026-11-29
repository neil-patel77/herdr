#!/usr/bin/env bash
# Tests for the herdr container wrapper (entrypoint.sh, Dockerfile, docker-compose.yml).
# No dependencies beyond bash/coreutils/sed/grep. Run: ./tests/test.sh
set -u

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ok   - $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL - $1"; [ -n "${2:-}" ] && echo "         $2"; }
check() { # check "name" command...
  local name="$1"; shift
  if "$@" >/dev/null 2>&1; then ok "$name"; else fail "$name"; fi
}

SANDBOX="$(mktemp -d)"
trap 'rm -rf "$SANDBOX"' EXIT

# ---------------------------------------------------------------------------
echo "static: entrypoint.sh"
check "has bash shebang"            grep -qx '#!/usr/bin/env bash' "$ROOT/entrypoint.sh"
check "is valid bash syntax"        bash -n "$ROOT/entrypoint.sh"
check "is executable"               test -x "$ROOT/entrypoint.sh"
check "uses set -e"                 grep -qx 'set -e' "$ROOT/entrypoint.sh"
check "ends by exec'ing ttyd"       grep -q '^exec /usr/local/bin/ttyd' "$ROOT/entrypoint.sh"
# card 149: the web terminal must never run unauthenticated.
check "requires HERDR_TTYD_CREDENTIAL" grep -q 'HERDR_TTYD_CREDENTIAL' "$ROOT/entrypoint.sh"
check "passes -c credential to ttyd" grep -q -- '-c "\${HERDR_TTYD_CREDENTIAL}"' "$ROOT/entrypoint.sh"

# ---------------------------------------------------------------------------
echo "static: Dockerfile / compose consistency"
DF="$ROOT/Dockerfile"
DC="$ROOT/docker-compose.yml"
check "Dockerfile copies entrypoint.sh"        grep -q '^COPY entrypoint.sh /entrypoint.sh' "$DF"
check "Dockerfile makes entrypoint executable" grep -q 'chmod +x /entrypoint.sh' "$DF"
check "Dockerfile ENTRYPOINT is /entrypoint.sh" grep -q '^ENTRYPOINT \["/entrypoint.sh"\]' "$DF"
check "Dockerfile installs ttyd to path used by entrypoint" \
  grep -q -- '-o /usr/local/bin/ttyd' "$DF"
check "Dockerfile installs herdr to path used by entrypoint" \
  grep -q -- '-o /usr/local/bin/herdr' "$DF"

# Port in entrypoint, EXPOSE, and compose container-side port must all agree.
EP_PORT="$(grep -oE -- '--port [0-9]+' "$ROOT/entrypoint.sh" | awk '{print $2}')"
EXPOSE_PORT="$(grep -E '^EXPOSE' "$DF" | awk '{print $2}')"
COMPOSE_PORT="$(grep -oE '"[0-9]+:[0-9]+"' "$DC" | head -1 | tr -d '"' | cut -d: -f2)"
if [ -n "$EP_PORT" ] && [ "$EP_PORT" = "$EXPOSE_PORT" ] && [ "$EP_PORT" = "$COMPOSE_PORT" ]; then
  ok "ttyd port agrees across entrypoint/EXPOSE/compose ($EP_PORT)"
else
  fail "ttyd port agrees across entrypoint/EXPOSE/compose" \
       "entrypoint=$EP_PORT EXPOSE=$EXPOSE_PORT compose=$COMPOSE_PORT"
fi

check "compose mounts ./data at /root (persists agent config)" grep -q './data:/root' "$DC"
check "compose sets HERDR_WORKSPACE_DIR matching WORKDIR" \
  bash -c "grep -q 'HERDR_WORKSPACE_DIR=/workspace' '$DC' && grep -q '^WORKDIR /workspace' '$DF'"
check "compose has a restart policy" grep -q 'restart:' "$DC"

# ---------------------------------------------------------------------------
echo "behavior: entrypoint.sh with stubbed binaries"
# Rewrite hardcoded /root and /usr/local/bin paths into the sandbox so the real
# system is never touched, then stub herdr and ttyd to record their invocations.
FAKE_ROOT="$SANDBOX/root"
FAKE_BIN="$SANDBOX/bin"
LOG="$SANDBOX/calls.log"
mkdir -p "$FAKE_ROOT" "$FAKE_BIN"

sed -e "s#/root#$FAKE_ROOT#g" -e "s#/usr/local/bin#$FAKE_BIN#g" \
  "$ROOT/entrypoint.sh" > "$SANDBOX/entrypoint.sh"
chmod +x "$SANDBOX/entrypoint.sh"

make_stubs() { # make_stubs <herdr-exit-code>
  : > "$LOG"
  cat > "$FAKE_BIN/herdr" <<EOF
#!/usr/bin/env bash
echo "herdr \$*" >> "$LOG"
exit $1
EOF
  cat > "$FAKE_BIN/ttyd" <<EOF
#!/usr/bin/env bash
echo "ttyd \$*" >> "$LOG"
exit 0
EOF
  chmod +x "$FAKE_BIN/herdr" "$FAKE_BIN/ttyd"
}

# Card 149: ttyd must refuse to start without a user:pass credential.
# Case 0a: unset -> non-zero exit, no ttyd, error names the variable (not a value).
make_stubs 0
OUT="$(env -u HERDR_TTYD_CREDENTIAL bash "$SANDBOX/entrypoint.sh" 2>&1)"; RC=$?
[ "$RC" -ne 0 ] && ok "fails closed when credential is unset" \
                || fail "fails closed when credential is unset" "rc=$RC"
check "does not launch ttyd when credential is unset" \
  bash -c "! grep -q '^ttyd ' '$LOG'"
case "$OUT" in
  *HERDR_TTYD_CREDENTIAL*) ok "error names the missing variable (no value)" ;;
  *) fail "error names the missing variable (no value)" "$OUT" ;;
esac

# Case 0b: empty -> same fail-closed behaviour.
make_stubs 0
OUT="$(HERDR_TTYD_CREDENTIAL="" bash "$SANDBOX/entrypoint.sh" 2>&1)"; RC=$?
[ "$RC" -ne 0 ] && ok "fails closed when credential is empty" \
                || fail "fails closed when credential is empty" "rc=$RC"
check "does not launch ttyd when credential is empty" \
  bash -c "! grep -q '^ttyd ' '$LOG'"

# Case 0c: no ':' -> refuse, and never echo the value.
make_stubs 0
OUT="$(HERDR_TTYD_CREDENTIAL="topsecretnocolon" bash "$SANDBOX/entrypoint.sh" 2>&1)"; RC=$?
[ "$RC" -ne 0 ] && ok "fails closed when credential lacks ':'" \
                || fail "fails closed when credential lacks ':'" "rc=$RC"
check "does not launch ttyd when credential lacks ':'" \
  bash -c "! grep -q '^ttyd ' '$LOG'"
case "$OUT" in
  *topsecretnocolon*) fail "never echoes the credential value" "$OUT" ;;
  *) ok "never echoes the credential value" ;;
esac

# Case 1: everything succeeds
CRED="poc-user:poc-pass"
export HERDR_TTYD_CREDENTIAL="$CRED"
make_stubs 0
OUT="$(PATH="$FAKE_BIN:$PATH" bash "$SANDBOX/entrypoint.sh" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "exits 0 when all steps succeed" || fail "exits 0 when all steps succeed" "rc=$RC"

for d in .config/herdr .claude .config/opencode .gemini/config; do
  check "creates \$HOME/$d" test -d "$FAKE_ROOT/$d"
done

for agent in claude opencode antigravity-cli; do
  check "installs integration: $agent" grep -qx "herdr integration install $agent" "$LOG"
done
check "starts herdr server daemon" grep -qx 'herdr server start' "$LOG"
check "launches ttyd on port 7681 with --writable" grep -qE '^ttyd .*--port 7681 .*--writable' "$LOG"
check "ttyd wraps the herdr binary" grep -qE "^ttyd .* $FAKE_BIN/herdr\$" "$LOG"
check "ttyd is launched last (after integrations and server start)" \
  bash -c "[ \"\$(tail -n1 '$LOG' | cut -d' ' -f1)\" = ttyd ]"
check "passes the credential to ttyd with -c" grep -q -- "-c $CRED" "$LOG"

# Case 2: integration/server failures must not abort startup (|| true).
make_stubs 1
OUT="$(PATH="$FAKE_BIN:$PATH" bash "$SANDBOX/entrypoint.sh" 2>&1)"; RC=$?
[ "$RC" -eq 0 ] && ok "tolerates failing herdr integration/server commands" \
                 || fail "tolerates failing herdr integration/server commands" "rc=$RC"
check "still reaches ttyd when herdr commands fail" grep -q '^ttyd ' "$LOG"

# Case 3: missing ttyd must fail loudly (set -e + exec), not silently succeed.
make_stubs 0
rm -f "$FAKE_BIN/ttyd"
PATH="$FAKE_BIN:$PATH" bash "$SANDBOX/entrypoint.sh" >/dev/null 2>&1; RC=$?
[ "$RC" -ne 0 ] && ok "fails non-zero when ttyd is missing" || fail "fails non-zero when ttyd is missing"

# Case 4: idempotent re-run with pre-existing directories.
make_stubs 0
PATH="$FAKE_BIN:$PATH" bash "$SANDBOX/entrypoint.sh" >/dev/null 2>&1
PATH="$FAKE_BIN:$PATH" bash "$SANDBOX/entrypoint.sh" >/dev/null 2>&1 && ok "is re-runnable when dirs already exist" \
                                              || fail "is re-runnable when dirs already exist"

# ---------------------------------------------------------------------------
echo
echo "passed: $PASS  failed: $FAIL"
[ "$FAIL" -eq 0 ]
