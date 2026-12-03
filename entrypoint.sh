#!/usr/bin/env bash
set -e

# --- ttyd web bridge auth (card 231 stage B) ---------------------------------
# No local credential exists any more. Auth chain: asuszima caddy runs
# Authentik forward_auth and copies X-Authentik-Username upstream; the gate
# (:7685) only accepts the edge IP; ttyd trusts that header's PRESENCE (-H).
# ttyd is reachable ONLY via the unix socket (part 1). Forged-header requests
# have no network path here.
:

mkdir -p /root/.config/herdr /root/.claude /root/.config/opencode

# Register agent integrations
herdr integration install claude 2>/dev/null || true
herdr integration install opencode 2>/dev/null || true
herdr integration install antigravity-cli 2>/dev/null || true

# Start server daemon and grant host socket permissions
herdr server start || true
chmod 666 /root/.config/herdr/*.sock 2>/dev/null || true

# Launch ttyd web bridge (card 231 stage A: unix socket, no TCP)
# The socket file must land INSIDE the shared bind mount (/run/ttyd-socket ->
# host /DATA/containers/caddy-herdr-socket) so the on-host gate proxy and
# Caddy can reach it. Stage B: -H trusts header presence; the credential is gone
# entirely (removed from compose too).
exec /usr/local/bin/ttyd \
  --interface /run/ttyd-socket/ttyd.sock \
  --writable \
    -H "X-Authentik-Username" \
  -t fontSize=14 \
  -t fontFamily=" JetBrains Mono, Fira Code, Menlo, monospace" \
  -t theme="{\"background\": \"#181825\", \"foreground\": \"#cdd6f4\", \"cursor\": \"#f5e0dc\"}" \
  /usr/local/bin/herdr
