#!/bin/bash
# Remove InDesign MCP from this Mac (counterpart of install.sh).
# Stops the bridge, removes the InDesign plugin and the "indesign" entry from the Claude Desktop
# config (backup first). This folder itself stays; delete it yourself if you no longer need it.
set -uo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
CFG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
UPIA="/Library/Application Support/Adobe/Adobe Desktop Common/RemoteComponents/UPI/UnifiedPluginInstallerAgent/UnifiedPluginInstallerAgent.app/Contents/MacOS/UnifiedPluginInstallerAgent"
PLUGIN_ID="com.ads.indesign-bridge"
HTTP_PORT="${BRIDGE_HTTP_PORT:-3002}"
LOG="${TMPDIR:-/tmp}/indesign-mcp-plugin-install.log"

ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }

echo; echo "InDesign MCP – uninstall"; echo

# 1. Stop the bridge (WebSocket 3001, HTTP $HTTP_PORT)
PIDS="$(lsof -ti:3001,"$HTTP_PORT" 2>/dev/null || true)"
if [ -n "$PIDS" ]; then kill $PIDS 2>/dev/null && ok "Bridge stopped"; else ok "No bridge running"; fi

# 2. Remove the plugin (only works if it was installed from the .ccx)
if [ -x "$UPIA" ] && "$UPIA" --remove "$PLUGIN_ID" >"$LOG" 2>&1; then
  ok "Plugin removed"
else
  warn "Plugin not removed by Adobe's installer (maybe it was never installed from the .ccx). If you loaded it with the UXP Developer Tool, unload it there."
fi

# 3. Remove the entry from the Claude Desktop config
NODE="$(command -v node 2>/dev/null || true)"
if [ -z "$NODE" ]; then
  for c in "$HOME"/.nvm/versions/node/*/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do [ -x "$c" ] && NODE="$c"; done
fi
if [ ! -f "$CFG" ]; then
  ok "No Claude Desktop config found"
elif [ -n "$NODE" ]; then
  cp "$CFG" "$CFG.bak-$(date +%Y%m%d-%H%M%S)"
  "$NODE" - "$CFG" <<'JS' && ok "Claude Desktop config: \"indesign\" removed" || warn "Could not edit the config – remove the \"indesign\" entry by hand: $CFG"
const fs = require('fs'); const p = process.argv[2];
const cfg = JSON.parse(fs.readFileSync(p, 'utf8'));
if (cfg.mcpServers) delete cfg.mcpServers.indesign;
fs.writeFileSync(p, JSON.stringify(cfg, null, 2) + '\n');
JS
else
  warn "Node not found – remove the \"indesign\" entry by hand: $CFG"
fi

echo
echo "Done. Quit Claude Desktop completely (⌘Q) and start it again so the tools disappear."
echo "This folder was kept: $REPO"
echo
