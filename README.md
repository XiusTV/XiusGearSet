# Xius Gear Set (`XiusGearSet`)

**Xius Gear Set** is a lightweight, combat-safe equipment manager for the **Xius Core** suite featuring a docked character-sheet bar, slot hover flyouts, event-triggered gear automation, an optional floating quick bar, and an automatic trinket cooldown queue.

---

## ✨ Key Features

- **Docked Character-Sheet Gear Set Bar:** Attaches cleanly beneath the Character frame's Equipment tab with an active set dropdown (showing a trailing `*` when modified), one-click **Save**, **New**, **Delete**, and **Auto** controls, plus per-slot include/ignore checkboxes on all 19 equipment slots.
- **Custom Set Builder & Icon Picker:** Create or edit sets with a 24-character name, per-slot toggles (Head through Tabard), quick presets (**All**, **None**, and **Mount** for Feet + both trinkets), and a searchable 280-icon picker prioritizing your equipped item icons.
- **Slot Hover Flyouts:** Hover over any equipment slot (with optional **Alt** modifier) to view matching bag items sorted by name with quality borders, cooldown sweeps, full tooltips, and an **Unequip** button in the flyout when the slot is filled.
- **Event-Triggered Gear Automation:** Automatically swaps sets based on priority (**Mounted** -> **Swimming** -> **Zone / Spec**):
  - **Mounted & Swimming Sets:** Equips your speed/swim set automatically and restores your exact pre-mount or pre-swim gear upon dismounting or leaving water.
  - **Context & Combat Triggers:** Configure sets for **Dungeon / Raid**, **Battleground / PvP**, **Open World / City**, **Active Spec**, **Enter Combat**, **Leave Combat**, and **Stance / Form Change**.
  - **Manual Override Protection:** Manually swapping a piece of gear pauses automation until the next real state transition so your manual choices are never overwritten mid-fight.
- **Trinket Auto-Queue:** Automatically swaps in the next ready queued trinket from your bags out of combat whenever your currently equipped trinket goes on cooldown.
- **Optional Floating Quick Bar:** Compact draggable HUD bar (off by default) with a **Set Selector** flyout and quick-swap buttons for **Trinket 1**, **Trinket 2**, **Main Hand**, and **Off Hand**, complete with cooldown sweeps and adjustable scale/opacity.
- **Item Tooltip Integration:** Displays which gear sets each item belongs to (`Gear Sets: Set A, Set B`) directly on item tooltips.
- **Combat-Safe Queuing:** Weapons swap immediately in combat while armor, jewelry, and trinkets queue safely and apply the instant combat ends.

---

## 📦 Installation

### Requirements
- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** *(Required dependency for the settings workspace and shared services)*

### CurseForge App (Recommended)
1. Install **Xius Core** and **Xius Gear Set** from the CurseForge app.
2. Launch World of Warcraft and ensure both addons are enabled at the character select screen.

### Manual Installation
1. Download the latest release from [GitHub Releases](https://github.com/XiusTV/XiusGearSet/releases) or CurseForge.
2. Extract the `XiusGearSet` folder into your `Interface\AddOns\` directory alongside `XiusCore`.
3. Restart WoW or type `/reload` in-game.

---

## 💬 Slash Commands

Primary command: **`/xgear`** *(silent aliases: `/xgs`, `/xiusgearset`)*

| Command | Action |
| :--- | :--- |
| `/xgear` | Open the **Gear Set** settings page |
| `/xgear equip <SetName>` | Equip a specific gear set by name (case- and space-sensitive, ideal for macros) |
| `/xgear lock` | Lock the floating quick bar |
| `/xgear unlock` | Unlock the floating quick bar for dragging |
| `/xgear reset` | Reset character settings (preserves saved frame positions) |

---

## ⚙️ Settings & Defaults

All settings are saved **per character** (`XiusGearSetDB`) under **Xius Core -> Gear Set**:

| Tab | Setting | Default | Description |
| :--- | :--- | :---: | :--- |
| **General** | **Enable Xius Gear Set** | **On** | Enables set management, flyouts, and automation |
| **General** | **Show set bar under character panel** | **On** | Docks the Gear Set bar beneath the Equipment tab |
| **General** | **Enable slot flyouts** | **On** | Shows matching bag items when hovering over equipment slots |
| **General** | **Require Alt key on hover** | **Off** | Only opens slot flyouts while holding `Alt` |
| **General** | **Allow unequip option** | **On** | Includes an **Unequip** button in slot flyouts |
| **General** | **Show gear sets on item tooltips** | **On** | Lists matching set names on item tooltips |
| **General** | **Show floating quick bar** | **Off** | Displays the standalone quick-swap HUD bar |
| **General** | **Lock quick bar** | **Off** | Locks quick bar dragging |
| **General** | **Quick bar scale / opacity** | `1.0` / `1.0` | Adjusts quick bar size (`0.6–1.6`) and transparency (`0.3–1.0`) |
| **Sets & Slots** | **QuickBar Buttons** | **All On** | Toggle Trinket 1, Trinket 2, Main Hand, and Off Hand buttons |
| **Automation** | **Enable Automation** | **On** | Enables Mounted, Swimming, Zone, Spec, Combat, and Stance triggers |
| **Automation** | **Enable trinket queue** | **On** | Automatically swaps ready queued trinkets into Slot 1 / Slot 2 out of combat |

---

## 🧩 More From Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core)** — Central dark-mode settings hub, Quality of Life automation, Flight Map upgrade, and Account Gold tracker
- **[Xius Debug](https://www.curseforge.com/wow/addons/xius-debug)** (`/xbug`) — Unified Lua error and taint capture viewer
- **[Xius Gear Set](https://www.curseforge.com/wow/addons/xius-gear-set)** (`/xgear`) — Equipment manager, slot flyouts, gear automation, and trinket queue
- **[Xius Instances](https://www.curseforge.com/wow/addons/xius-instances)** (`/xinst`) — Interactive dungeon maps, boss pins, loot viewer, and recommended routes
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead)** (`/xdead`) — DoT kill prediction overlays on unit frames and nameplates
- **[Xius Kill Streak](https://www.curseforge.com/wow/addons/xius-kill-streak)** (`/xkill`) — Ten-tier escalating PvE/PvP kill streak announcer
- **[Xius Layer Swap](https://www.curseforge.com/wow/addons/xius-layer-swap)** (`/xlayer`) — Open-world layer detection, swap requests, and automated hosting
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar)** (`/xmark`) — Compact raid marking bar, radial mark wheels, and pull timers
- **[Xius Max Graphics](https://www.curseforge.com/wow/addons/xius-max-graphics)** (`/xgfx`) — Tiered graphics presets, color tints, and gathering/quest sparkles
- **[Xius Spell Upgrade](https://www.curseforge.com/wow/addons/xius-spell-upgrade)** (`/xspell`) — Action-bar spell upgrade scanner and one-click upgrade workspace
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter)** (`/xthreat`) — Real-time group threat meter and out-of-combat Ability Threat Estimator
- **[Xius XP/Rep Tracker](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker)** (`/xxp`) — Movable XP, reputation, battleground record, and session telemetry HUD card

---

## 🔗 Community & Support

- **Author:** Xius ([Twitch](https://www.twitch.tv/xiustv) | [GitHub](https://github.com/XiusTV))
- **Community & PUG Hub (StaX):** [StaX Discord](https://discord.gg/staxforever)
- **Source Code & Bug Reports:** [GitHub Issues](https://github.com/XiusTV/XiusGearSet/issues)

---

## 🤖 Development & AI Disclosure

Developed and maintained by **Xius** using AI-assisted development tools (Cursor / Grok Build and Google Antigravity) for Lua structuring and UI iteration, with all equipment swap rules and combat-lockdown handling verified by the author.
