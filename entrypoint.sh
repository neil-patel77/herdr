#!/usr/bin/env bash
set -e

echo "[herdr-init] Initializing Herdr environment..."
mkdir -p /root/.config/herdr /root/.claude /root/.config/opencode /root/.gemini/config

# Ensure agent integrations are active
herdr integration install claude 2>/dev/null || true
herdr integration install opencode 2>/dev/null || true
herdr integration install antigravity-cli 2>/dev/null || true

# Start background Herdr server daemon if not already running
echo "[herdr-init] Starting background Herdr server daemon..."
herdr server start || true

echo "[herdr-init] Launching ttyd web bridge on port 7681 (wrapping herdr)..."
exec /usr/local/bin/ttyd \
  --port 7681 \
  --writable \
  -t fontSize=14 \
  -t fontFamily=" JetBrains Mono, Fira Code, Menlo, monospace" \
  -t theme="{\"background\": \"#181825\", \"foreground\": \"#cdd6f4\", \"cursor\": \"#f5e0dc\"}" \
  /usr/local/bin/herdr
