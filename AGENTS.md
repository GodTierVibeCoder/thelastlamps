# AGENTS.md — Engineering Directives & Architecture Rules

Read `DEVELOPMENT_PLAN.md`, `docs/WORLD_BIBLE.md`, `docs/UI_WIREFRAMES.md`, and `/data/*.json` before making changes.

## Hard Constraints
1. **Core Mandate:** Sight locks down threats; Sound exposes your party. Every system reinforces information warfare, OpSec, and sensory discipline.
2. **Decouple Lore From Engine:** Never hardcode narrative strings, dialect slang, enemy display names, or flavor text in `/src/core/`. Load all setting-dependent data from `/data/*.json` via `GameData` / `DataLoader`.
3. **Pure Headless Simulation Core:** All files in `/src/core/` must be pure `RefCounted` GDScript classes with zero `Node` or UI scene imports so every combat rule, AI state machine, d20 check, codebook transition, shop transaction, and camp shift is testable headlessly.
4. **Explicit Non-Goals (DO NOT IMPLEMENT):**
   - No visible 0–100 Sanity/Nerve/Doubt bars and no sanity potions.
   - No random RNG misses or random failure rolls on baseline actions (Gaze locks, clean Codebook commands, Listener interrupts, and Code Fog are 100% deterministic).
   - Reserve `d20_resolver.gd` strictly for high-stakes gambles, exploration hazards, combat improvisation (e.g. Unscripted Bluff), OpSec social checks, Naming Disruption, and Speculator haggling.
   - No telepathic full-party control, no omniscient GPS automap, no gold/XP grinding loops.
5. **Display & Pixel Rules:** Target `480x270` native viewport (16:9 integer scaling), `16x16` environment tiles, nearest-neighbor filtering (`default_texture_filter=0`).

## Repository Layout
- `DEVELOPMENT_PLAN.md`: Master technical & mechanical specification.
- `docs/WORLD_BIBLE.md`: Setting, lore, and creature ontology.
- `docs/UI_WIREFRAMES.md`: `480x270` HUD, Combat, Camp, Roll Tray, and Shop layouts.
- `data/*.json`: External data tables (`companions.json`, `dialect_decks.json`, `enemies.json`, `items_sensory.json`, `shop_stock.json`).
- `src/autoload/`: Thin Godot `Node` autoload wrappers (`DataLoader`, `EventLog`).
- `src/core/`: Pure headless `RefCounted` simulation modules (`data/`, `combat/`, `codebook/`, `psychology/`, `checks/`, `ai/`, `exploration/`, `shop/`, `camp/`).
- `src/scenes/`: Godot `.tscn` visual/UI scenes (Phase 2+).
- `src/tests/`: GUT headless unit & scenario integration tests.

## Running Headless Tests (GUT)
```bash
godot --headless -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json
```
Do not advance phases until all current phase acceptance tests pass 100% in GUT.
