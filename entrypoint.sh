#!/usr/bin/env bash
set -e

# --- ttyd web bridge credential (card 149, fail closed) ---------------------
# The web terminal must never be served without authentication. Format is
# user:pass. The value is never printed or logged — only the variable name.
# file-secret takes precedence (card 224 follow-up)
if [ -z "${HERDR_TTYD_CREDENTIAL:-}" ] && [ -f /run/secrets/ttyd_credential ]; then
  HERDR_TTYD_CREDENTIAL="$(cat /run/secrets/ttyd_credential)"
fi
if [ -z "${HERDR_TTYD_CREDENTIAL:-}" ]; then
  echo "ERROR: HERDR_TTYD_CREDENTIAL is unset or empty; refusing to start ttyd" >&2
  exit 1
fi
if [ "${HERDR_TTYD_CREDENTIAL#*:}" = "$HERDR_TTYD_CREDENTIAL" ]; then
  echo "ERROR: HERDR_TTYD_CREDENTIAL must be user:pass (no ':' found); refusing to start ttyd" >&2
  exit 1
fi

mkdir -p /root/.config/herdr /root/.claude /root/.config/opencode

# Register agent integrations
herdr integration install claude 2>/dev/null || true
herdr integration install opencode 2>/dev/null || true
herdr integration install antigravity-cli 2>/dev/null || true

# Start server daemon and grant host socket permissions
herdr server start || true
chmod 666 /root/.config/herdr/*.sock 2>/dev/null || true

# Launch ttyd web bridge (authenticated: -c user:pass)
exec /usr/local/bin/ttyd \
  --port 7681 \
  --writable \
  -c "${HERDR_TTYD_CREDENTIAL}" \
  -t fontSize=14 \
  -t fontFamily=" JetBrains Mono, Fira Code, Menlo, monospace" \
  -t theme="{\"background\": \"#181825\", \"foreground\": \"#cdd6f4\", \"cursor\": \"#f5e0dc\"}" \
  /usr/local/bin/herdr
