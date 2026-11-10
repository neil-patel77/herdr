#!/usr/bin/env bash
set -e

mkdir -p /root/.config/herdr /root/.claude /root/.config/opencode

# Register agent integrations
herdr integration install claude 2>/dev/null || true
herdr integration install opencode 2>/dev/null || true
herdr integration install antigravity-cli 2>/dev/null || true

# Start server daemon and grant host socket permissions
herdr server start || true
chmod 666 /root/.config/herdr/*.sock 2>/dev/null || true

# Launch ttyd web bridge
exec /usr/local/bin/ttyd \
  --port 7681 \
  --writable \
  -t fontSize=14 \
  -t fontFamily=" JetBrains Mono, Fira Code, Menlo, monospace" \
  -t theme="{\"background\": \"#181825\", \"foreground\": \"#cdd6f4\", \"cursor\": \"#f5e0dc\"}" \
  /usr/local/bin/herdr
