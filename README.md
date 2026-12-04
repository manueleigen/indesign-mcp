# InDesign MCP

A Model Context Protocol (MCP) server that gives AI assistants direct, native control over Adobe InDesign via a UXP plugin bridge. ~130 tools covering the full InDesign feature set — documents, pages, text, graphics, styles, master spreads, books, and export — plus `execute_indesign_code` for everything else.

> Fork of [theloniuser/indesign-uxp-server](https://github.com/theloniuser/indesign-uxp-server), which itself is a UXP rewrite of the AppleScript-based [zachshallbetter/indesign-mcp-server](https://github.com/zachshallbetter/indesign-mcp-server).

## What this fork adds

- **One-command install and update on macOS** — `install.sh` installs the dependencies and the InDesign plugin and registers the server in Claude Desktop; `uninstall.sh` reverses it. See [Setup](#setup).
- **Packaged plugin** — `indesign-bridge/plugin-package/` holds a ready-to-install `.ccx`, so no UXP Developer Tool is needed.
- **Bridge HTTP port 3002 instead of 3000** — 3000 stays free for local web dev servers. Set `BRIDGE_HTTP_PORT` to use another port.
- **Bridge starts with the same Node binary as the MCP server** (`process.execPath`), so the automatic bridge start also works when the MCP client has no `node` on its `PATH` (Claude Desktop with nvm or Homebrew).
- **Everything bridge-related in one folder** — `indesign-bridge/` with `server/`, `plugin-source/` and `plugin-package/`.

---

## Why UXP vs AppleScript

This server is a ground-up rewrite of the AppleScript-based [indesign-mcp-server](https://github.com/zachshallbetter/indesign-mcp-server). The execution model is fundamentally different.

| | AppleScript | UXP (this server) |
|---|---|---|
| **Platform** | macOS only | macOS + Windows |
| **Execution path** | Node → temp JSX file → AppleScript → InDesign | Node → HTTP → WebSocket → InDesign plugin |
| **Speed** | Slow — 3 hops, disk write per call | Fast — direct in-process call |
| **Reliability** | Flaky — breaks if InDesign loses focus or system dialogs appear | Stable — not affected by focus or system state |
| **Return values** | Strings only (last evaluated expression) | Full structured JSON objects |
| **JS version** | ExtendScript (ES3 — no `const`, arrow functions, or `async/await`) | Modern JS (ES2015+ — `async/await`, destructuring, arrow functions) |
| **Error messages** | Cryptic AppleScript/OSA errors | Structured JSON with clear error strings |
| **String handling** | Manual `escapeJsxString()` for every value | `JSON.stringify()` throughout — safe and simple |
| **Enums** | Magic strings like `'PDF_TYPE'` | Typed enums via `require('indesign').ExportFormat.pdfType` |
| **Async support** | Not supported — synchronous only | Native `await` (e.g. `await doc.filePath`) |
| **Permissions** | macOS Automation + Accessibility in System Settings | None beyond InDesign plugin install |
| **Future-proofing** | ❌ Adobe is deprecating ExtendScript/CEP | ✅ UXP is Adobe's official modern platform |

**The short version**: The AppleScript version puppets InDesign from the outside via macOS automation, writing temp files and hoping nothing interrupts the chain. This version runs _inside_ InDesign as a first-class plugin — faster, more reliable, cross-platform, and built on the platform Adobe is investing in going forward.

---

## How It Works

```
Claude / MCP Client
       │
       ▼
  MCP Server (Node.js)
       │  POST /execute
       ▼
  Bridge HTTP Server (port 3002)
       │  WebSocket
       ▼
  UXP Plugin (inside InDesign)
       │  runs as async IIFE with `app` in scope
       ▼
  InDesign DOM
```

The UXP plugin maintains a persistent WebSocket connection to the bridge. When a tool is called, the handler sends a JS code string to the bridge, which forwards it to the plugin. The plugin runs it as `new Function('app', 'return (async () => { CODE })()')` and returns the result as JSON.

---

## Prerequisites

- Adobe InDesign 2024+ (UXP plugin support required)
- Node.js 18+
- macOS or Windows

---

## Setup

### Quick install (macOS, Claude Desktop)

Requirements: InDesign 2024 or newer, Node.js 18+, Claude Desktop, git.

```bash
git clone https://github.com/manueleigen/indesign-mcp.git ~/DEV/indesign-mcp
bash ~/DEV/indesign-mcp/install.sh
```

The script installs the npm dependencies, installs the InDesign plugin from the `.ccx` and adds an `indesign` entry to the Claude Desktop config (with a backup of the old config). Then quit Claude Desktop completely (⌘Q) and start it again. Test it by asking Claude: "Which InDesign document is open?"

**Update:**

```bash
cd ~/DEV/indesign-mcp && git pull && bash install.sh
```

**Uninstall:** `bash ~/DEV/indesign-mcp/uninstall.sh` stops the bridge, removes the plugin and the config entry. The folder stays; delete it yourself afterwards.

### Manual setup

**1. Dependencies**

```bash
cd /path/to/indesign-mcp
npm install
(cd indesign-bridge/server && npm install)
which node   # absolute path for step 3
```

**2. Plugin.** Double-click `indesign-bridge/plugin-package/com.ads.indesign-bridge_ID.ccx` and confirm both warnings. Check: InDesign → Window → Plugins → InDesign Bridge.

If Creative Cloud says "Compatible app required", install it from the terminal instead:

```bash
"/Library/Application Support/Adobe/Adobe Desktop Common/RemoteComponents/UPI/UnifiedPluginInstallerAgent/UnifiedPluginInstallerAgent.app/Contents/MacOS/UnifiedPluginInstallerAgent" --install "/path/to/indesign-mcp/indesign-bridge/plugin-package/com.ads.indesign-bridge_ID.ccx"
```

To work on the plugin itself, load `indesign-bridge/plugin-source/manifest.json` in the UXP Developer Tool instead:

```
indesign-bridge/plugin-source/
├── index.html      # Panel UI
├── index.js        # Plugin entry point + WebSocket client
└── manifest.json   # Plugin manifest
```

**3. MCP client.** Claude Desktop: Settings → Developer → Edit Config, add to `mcpServers`. Use the absolute Node path from step 1 — Claude Desktop does not see nvm or Homebrew on its `PATH`:

```json
"indesign": {
  "command": "/Users/<you>/.nvm/versions/node/v22.0.0/bin/node",
  "args": ["/path/to/indesign-mcp/src/index.js"]
}
```

Claude Code:

```bash
claude mcp add indesign -s user -- "$(which node)" /path/to/indesign-mcp/src/index.js
```

Restart the client afterwards.

### Running

Nothing to start by hand. The MCP client starts the MCP server, the MCP server starts the bridge if it is not running yet, and the plugin connects by itself — in any order. The panel in InDesign then shows `Connected to bridge ✓`.

To run the bridge on its own (for the tests, or to watch its log):

```bash
cd indesign-bridge/server && node server.js
```

The HTTP port defaults to 3002. Set `BRIDGE_HTTP_PORT` to use another one; the MCP server reads the same variable and passes it on when it starts the bridge, so one `env` entry in the MCP config is enough:

```json
"indesign": {
  "command": "/absolute/path/to/node",
  "args": ["/path/to/indesign-mcp/src/index.js"],
  "env": { "BRIDGE_HTTP_PORT": "3005" }
}
```

The WebSocket port stays 3001, because the plugin connects to that address.

### Troubleshooting

- **No `indesign` tools in Claude** → Is the Node path absolute? Is the config valid JSON? Was Claude Desktop really quit (⌘Q)?
- **"Plugin not connected"** → Open the panel in InDesign: Window → Plugins → InDesign Bridge.
- **"Compatible app required"** when opening the `.ccx` → use the terminal command from step 2.
- **Bridge hangs** → `lsof -ti:3001,3002 | xargs kill`. The MCP server starts it again on the next call.
- **Timeout after 30 s** → split large actions into smaller calls.

---

## Testing

```bash
# Quick sanity check (4 core tools)
node tests/test-uxp-handlers.js

# Full suite (27 tests across all handler categories)
node tests/test-all-handlers.js
```

Current status: **27/27 passing** across all handler categories.

---

## Tools

### Documents
`create_document` `open_document` `save_document` `close_document` `get_document_info` `get_document_preferences` `set_document_preferences` `get_document_elements` `get_document_styles` `get_document_colors` `get_document_layers` `get_document_stories` `get_document_hyperlinks` `create_document_hyperlink` `get_document_sections` `create_document_section` `get_document_grid_settings` `set_document_grid_settings` `get_document_layout_preferences` `set_document_layout_preferences` `get_document_xml_structure` `export_document_xml` `preflight_document` `validate_document` `cleanup_document` `data_merge` `save_document_to_cloud` `open_cloud_document` `view_document`

### Pages & Spreads
`add_page` `delete_page` `duplicate_page` `move_page` `get_page_info` `set_page_properties` `adjust_page_layout` `resize_page` `reframe_page` `navigate_to_page` `select_page` `zoom_to_page` `set_page_background` `create_page_guides` `place_file_on_page` `place_xml_on_page` `get_page_content_summary` `snapshot_page_layout` `delete_page_layout_snapshot` `delete_all_page_layout_snapshots` `list_spreads` `get_spread_info` `duplicate_spread` `move_spread` `delete_spread` `set_spread_properties` `create_spread_guides` `place_file_on_spread` `place_xml_on_spread` `select_spread` `get_spread_content_summary`

### Text & Tables
`create_text_frame` `edit_text_frame` `create_table` `populate_table` `find_replace_text` `find_text_in_document`

### Styles & Colors
`create_paragraph_style` `apply_paragraph_style` `create_character_style` `list_styles` `create_color_swatch` `list_color_swatches` `apply_color` `create_object_style` `list_object_styles` `apply_object_style`

### Graphics & Shapes
`place_image` `get_image_info` `create_rectangle` `create_ellipse` `create_polygon`

### Layers
`create_layer` `set_active_layer` `list_layers` `organize_document_layers`

### Page Items
`get_page_item_info` `select_page_item` `move_page_item` `resize_page_item` `set_page_item_properties` `duplicate_page_item` `delete_page_item` `list_page_items`

### Groups
`create_group` `create_group_from_items` `ungroup` `get_group_info` `add_item_to_group` `remove_item_from_group` `list_groups` `set_group_properties`

### Master Spreads
`create_master_spread` `list_master_spreads` `delete_master_spread` `duplicate_master_spread` `apply_master_spread` `get_master_spread_info` `create_master_text_frame` `create_master_rectangle` `create_master_guides` `detach_master_items` `remove_master_override`

### Export & Output
`export_pdf` `export_images` `export_epub` `package_document`

### Books
`create_book` `open_book` `list_books` `add_document_to_book` `synchronize_book` `repaginate_book` `export_book` `package_book` `preflight_book` `print_book` `get_book_info` `set_book_properties` `update_all_cross_references` `update_all_numbers` `update_chapter_and_paragraph_numbers`

### Utility
`execute_indesign_code` `get_session_info` `clear_session` `help`

---

## Architecture

```
src/
├── core/
│   ├── InDesignMCPServer.js    # MCP server, tool registration
│   ├── scriptExecutor.js       # executeViaUXP() — POSTs to bridge
│   └── sessionManager.js       # Page dimension tracking, smart positioning
├── handlers/
│   ├── documentHandlers.js
│   ├── pageHandlers.js
│   ├── textHandlers.js
│   ├── styleHandlers.js
│   ├── graphicsHandlers.js
│   ├── masterSpreadHandlers.js
│   ├── pageItemHandlers.js
│   ├── groupHandlers.js
│   ├── bookHandlers.js
│   ├── exportHandlers.js
│   └── utilityHandlers.js
├── types/                      # MCP tool schema definitions
└── utils/stringUtils.js

indesign-bridge/
├── server/server.js            # HTTP (port 3002) + WebSocket (port 3001) bridge
├── plugin-source/              # UXP plugin source — runs code inside InDesign
│   ├── index.html
│   ├── index.js
│   └── manifest.json
└── plugin-package/             # Packaged plugin (.ccx) for installation

tests/
├── test-uxp-handlers.js        # 4 core handler tests
└── test-all-handlers.js        # 27-test comprehensive suite
```

### Key UXP API Notes

- InDesign collections require `.item(n)` — bracket access `[n]` returns undefined
- `doc.filePath` is async — always `await` it in UXP code
- `exportFile(format, path)` — format arg is **first** (same as ExtendScript)
- Enums via `require('indesign')`: `ExportFormat.pdfType`, `ColorModel.process`, etc.
- Path strings work directly for `place()` and `exportFile()` — no UXP storage API needed
- Code runs as `async IIFE` — use `return` to return values, `await` works natively

---

## License

MIT
