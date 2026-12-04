#!/bin/bash
# Set up InDesign MCP for Claude Desktop (macOS). Safe to run again: it is also the update step.
#   git pull && bash install.sh
# Installs the npm dependencies in this folder, installs the InDesign plugin (.ccx)
# and adds the "indesign" server to the Claude Desktop config (backup first).
set -euo pipefail

REPO="$(cd "$(dirname "$0")" && pwd)"
CCX="$REPO/indesign-bridge/plugin-package/com.ads.indesign-bridge_ID.ccx"
CFG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
UPIA="/Library/Application Support/Adobe/Adobe Desktop Common/RemoteComponents/UPI/UnifiedPluginInstallerAgent/UnifiedPluginInstallerAgent.app/Contents/MacOS/UnifiedPluginInstallerAgent"
LOG="${TMPDIR:-/tmp}/indesign-mcp-plugin-install.log"

ok()   { printf '  ✓ %s\n' "$*"; }
warn() { printf '  ! %s\n' "$*"; }
die()  { printf '\n  ✗ %s\n\n' "$*" >&2; exit 1; }

echo; echo "InDesign MCP – install"; echo

# --- 1. Requirements ----------------------------------------------------------
[ "$(uname)" = "Darwin" ] || die "This script is for macOS. See README.md for manual setup."
if ls -d /Applications/Adobe\ InDesign\ 20*/ >/dev/null 2>&1; then ok "InDesign found"; else warn "No InDesign in /Applications – the plugin install may fail"; fi
[ -d /Applications/Claude.app ] && ok "Claude Desktop found" || warn "Claude.app not in /Applications – writing the config anyway"

NODE="$(command -v node 2>/dev/null || true)"
if [ -z "$NODE" ]; then
  for c in "$HOME"/.nvm/versions/node/*/bin/node /opt/homebrew/bin/node /usr/local/bin/node; do
    [ -x "$c" ] && NODE="$c"
  done
fi
[ -n "$NODE" ] || die "Node.js not found. Install it (https://nodejs.org, LTS) and run this again."
# Absolute path: Claude Desktop does not see nvm or Homebrew on its PATH.
NODE="$(cd "$(dirname "$NODE")" && pwd -P)/$(basename "$NODE")"
MAJOR="$("$NODE" -p 'process.versions.node.split(".")[0]')"
[ "$MAJOR" -ge 18 ] || die "Node $("$NODE" -v) is too old, 18 or newer is needed."
NPM="$(dirname "$NODE")/npm"; [ -x "$NPM" ] || NPM="$(command -v npm)" || die "npm not found"
ok "Node $("$NODE" -v) – $NODE"

# --- 2. Dependencies ----------------------------------------------------------
( cd "$REPO" && "$NPM" install --silent --no-audit --no-fund )
( cd "$REPO/indesign-bridge/server" && "$NPM" install --silent --no-audit --no-fund )
ok "Dependencies installed: $REPO"

# --- 3. Plugin ----------------------------------------------------------------
if [ ! -f "$CCX" ]; then
  warn "No .ccx found – load the plugin with the UXP Developer Tool: $REPO/indesign-bridge/plugin-source/manifest.json"
elif [ -x "$UPIA" ] && "$UPIA" --install "$CCX" >"$LOG" 2>&1; then
  ok "Plugin installed"
else
  warn "Adobe's installer agent is missing or failed (log: $LOG) – opening the .ccx in Creative Cloud, confirm the warnings there"
  open "$CCX"
fi

# --- 4. Claude Desktop config -------------------------------------------------
mkdir -p "$(dirname "$CFG")"
[ -f "$CFG" ] && cp "$CFG" "$CFG.bak-$(date +%Y%m%d-%H%M%S)"
"$NODE" - "$CFG" "$NODE" "$REPO/src/index.js" <<'JS'
const fs = require('fs');
const [cfgPath, node, entry] = process.argv.slice(2);
let cfg = {};
if (fs.existsSync(cfgPath)) {
  const raw = fs.readFileSync(cfgPath, 'utf8').trim();
  if (raw) {
    try { cfg = JSON.parse(raw); }
    catch { console.error('  ✗ ' + cfgPath + ' is not valid JSON – add the "indesign" entry by hand (see README.md).'); process.exit(1); }
  }
}
cfg.mcpServers = cfg.mcpServers || {};
const previous = cfg.mcpServers.indesign?.args?.[0];
if (previous && previous !== entry) {
  console.log('  ! The "indesign" entry pointed to ' + previous + ' before. That copy is no longer used and can be removed.');
}
cfg.mcpServers.indesign = { ...cfg.mcpServers.indesign, command: node, args: [entry] };
fs.writeFileSync(cfgPath, JSON.stringify(cfg, null, 2) + '\n');
JS
ok "Claude Desktop config: \"indesign\" points to $REPO"

echo
echo "Done. Quit Claude Desktop completely (⌘Q) and start it again."
echo "Then in InDesign: Window → Plugins → InDesign Bridge (the panel shows \"Connected to bridge ✓\")."
echo
