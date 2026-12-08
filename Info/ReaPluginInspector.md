## ReaPluginInspector v1.0.0

**REAPER script for analyzing project plugins and detecting ReaPack repositories**

### ✨ Features

- **Full plugin scan** — Detects all plugins across Master track, Monitoring FX, Track FX, Input FX, and Take FX
- **Smart categorization** — Separates standard plugins (VST, VST3, AU, CLAP) from JSFX scripts
- **ReaPack repository detection** — Automatically finds repository URLs from:
  - `reapack.ini` remote definitions
  - XML index files in `ReaPack/` and `ReaPack/cache/`
  - GitHub/GitHub Enterprise URL normalization
  - Embedded URLs in JSFX files
- **Action marker support** — Detects `!` markers in timeline, resolves script actions to ReaPack repos
- **Export to file** — Saves UTF-8 BOM report to project folder (`_All_Plugins_Report.txt` / `_JS_Plugins_and_Repos_Report.txt`)
- **Global repo reference** — Lists all installed ReaPack repositories in your REAPER installation

### 🖥 GUI Workflow

1. **Select mode** — "All plugins" or "Only JS plugins (JSFX)"
2. **Run** — Shows "Scanning project..." (min 200ms)
3. **Success** — Green "✓ Export document success" (2 seconds)
4. **Report window** — 900×600 scrollable window with:
   - Full formatted tables
   - Mouse wheel / arrow keys / PgUp/PgDn scrolling
   - **Close** button to exit
   - Enter/Space copies file path to clipboard

### 📦 Report Output

| Section | Description |
|---------|-------------|
| 1. Main Plugins | VST/VST3/AU/CLAP with location & count |
| 2. JS Plugins | JSFX with ReaPack repo/URL |
| 3. Action Markers | Timeline `!` markers with script repos |
| 4. Project ReaPack Links | Ready-to-import repo URLs |
| 5. Global Repos | All system ReaPack repositories |

### 📋 Requirements

- REAPER 6.0+
- ReaPack extension installed

### 📄 License

MIT

## ☕ Support the project | 💖 Поддержка проекта

If you like this work, you can support the developer:

**Crypto:**
* **BTC:** `bc1q7vavzfhsqxs4xpefnp8423hzss9520d8lv5nus`
* **ETH (ERC-20):** `0xd773f4eefd7FcBF25F535649a59224D7a224b7D7`
* **USDT (TRC-20):** `TDBK3sUnFhv3erLCofLzfus8TGETj3DUk2`
* **USDC (ERC-20):** `0xd773f4eefd7FcBF25F535649a59224D7a224b7D7`
* **SOL:** `95NaxDxWU6VQhChjq7sAxZsUECuejmkxpCsm6bZkuJ2x`

Если проект оказался полезным, вы можете отправить донат по СБП или картой любого банка:

👉 **[Отправить донат через CloudTips](https://pay.cloudtips.ru/p/29259db6)**



