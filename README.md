# Xius Gear Set

> Gear sets, slot flyouts, event-triggered swaps, and an automatic trinket queue.

## Overview

**Xius Gear Set** is a combat-safe equipment manager for Forever. Save named sets, hover equipment slots for bag flyouts, auto-swap on mount/zone/spec/combat events, and keep trinkets rotating from a ready queue.

Settings live inside **Xius Core**. Open them with `/xgear` or from the `/xius` workspace.

## Features

- **Character-sheet set bar** — Docked under the Equipment tab with Save, New, Delete, Auto, and a set dropdown
- **Custom set builder** — Name sets, pick icons, and include/ignore individual slots (Head through Tabard)
- **Slot hover flyouts** — Matching bag items with quality borders, cooldowns, tooltips, and optional Unequip (Alt-hold option available)
- **Event automation** — Priority swaps for Mounted → Swimming → Zone/Spec, plus dungeon/raid, battleground, open world/city, combat enter/leave, and stance/form triggers
- **Manual override protection** — Manual gear changes pause automation until the next real state change
- **Trinket auto-queue** — Out of combat, swaps in the next ready queued trinket when the equipped one goes on cooldown
- **Floating quick bar** — Optional movable HUD with set selector plus Trinket/Weapon quick-swap buttons
- **Tooltip labels** — Shows which saved sets an item belongs to, directly under the item name
- **Combat-safe queuing** — Weapons can swap in combat; armor and jewelry apply when combat ends

## Slash Commands

Primary command: `/xgear` (aliases: `/xgs`, `/xiusgearset`)

| Command | Action |
| :--- | :--- |
| `/xgear` | Open Gear Set settings |
| `/xgear equip <SetName>` | Equip a set by name (macro-friendly) |
| `/xgear unequip` | Unequip gear (shirt and tabard stay on) |
| `/xgear lock` / `/xgear unlock` | Lock or unlock the floating quick bar |
| `/xgear reset` | Reset character settings (keeps saved frame positions) |

## Dependencies

Requires **[Xius Core](https://github.com/XiusTV/XiusCore)** (`/xius`).

## Compatibility

Built for **WoW Forever**.

## More from Xius

- **[Xius Core](https://www.curseforge.com/wow/addons/xius-core):** Central configuration hub and QoL suite.
- **[Xius Tooltip](https://www.curseforge.com/wow/addons/xius-tooltip):** Classic unit and item tooltips with Gear Rating, class borders, and docked bars.
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter):** Lightweight aggro tracking.
- **[Xius XP & Rep Tracker](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker):** Session progress monitoring.
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar):** Compact raid marking.
- **[Xius Max Graphics](https://www.curseforge.com/wow/addons/xius-max-graphics):** Engine optimization tool.
- **[Xius Kill Streak](https://www.curseforge.com/wow/addons/xius-kill-streak):** Combat performance announcements.
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead):** DoT lethality and TTK tracker.
- **[Xius Spell Upgrade](https://www.curseforge.com/wow/addons/xius-spell-upgrade):** Action bar spell rank upgrade alerts.
- **[Xius Debug](https://www.curseforge.com/wow/addons/xius-debug):** Developer diagnostic utility.

## Author

**Xius** ([Twitch](https://www.twitch.tv/xiustv) | [GitHub](https://github.com/XiusTV))
