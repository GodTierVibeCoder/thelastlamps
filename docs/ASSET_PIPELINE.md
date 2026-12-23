# Asset Pipeline — Aseprite & LDtk Integration

This project keeps all pixel art and level data external and CLI-reproducible so the Godot 4.7 project (`480x270`, `16x16` tiles, nearest-neighbor filtering) stays headlessly testable via GUT.

---

## 1. Aseprite Spritesheet Pipeline

### Folder Convention
- **Source files:** `assets/aseprite/*.aseprite` (or `.ase`)
- **Exported runtime assets:** `assets/sprites/<name>.png` + `assets/sprites/<name>.json`

### Canvas & Tag Conventions
- **Environment tiles:** `16x16`
- **Character / Enemy sprites:** `16x24` or `16x32`
- **Palette:** 24–32 color district palette (Godot 2D lighting & `LightOccluder2D` handle darkness)
- **Recommended Frame Tags:** `idle`, `walk`, `alert`, `gaze_lock`, `unwatched`, `interrupt`, `stagger`
- **Optional Slices:** Add a slice named `eye_origin` on characters/enemies to anchor Gaze sightline arrows precisely on their eyes.

### Exporting Locally (One Command)
After saving `.aseprite` files into `assets/aseprite/` on your machine:

- **Windows:**
  ```bat
  tools\export_aseprite.bat
  ```
- **macOS / Linux:**
  ```bash
  ./tools/export_aseprite.sh
  ```

Both scripts auto-detect standalone and Steam Aseprite installs (or accept `ASEPRITE_BIN=/path/to/aseprite`) and export horizontal PNG sheets + JSON metadata with tags, layers, and slices into `assets/sprites/`. Commit and push both `assets/aseprite/` and `assets/sprites/` to GitHub.

### Loading in Godot (`src/core/assets/`)
- **`AsepriteSheet`** (`src/core/assets/aseprite_sheet.gd`): Pure headless `RefCounted` parser reading `json-array` or `json-hash` metadata (`frames`, `tags`, `layers`, `slices`, `get_slice_anchor("eye_origin")`).
- **`AsepriteSpriteFrames`** (`src/core/assets/aseprite_sprite_frames.gd`): Builds a Godot `SpriteFrames` Resource directly from an `AsepriteSheet` + `Texture2D` for `AnimatedSprite2D` nodes in Phase 2+ scenes.

---

## 2. LDtk Level Pipeline

### Folder Convention
- **LDtk project files:** `assets/maps/*.ldtk`
- **Starter floor:** `assets/maps/zone0_dry_sluices_greybox.ldtk` (LDtk `1.5.3`, `16x16` grid)

### Required Layer Schema
1. **`SensoryGrid` (`IntGrid`, `gridSize: 16`):**
   | Int Value | Identifier | Gameplay Role |
   |---|---|---|
   | `1` | `TILE_WALL` | Solid wall; blocks LOS; exports merged rects for `LightOccluder2D` |
   | `2` | `TILE_FLOOR` | Standard walkable tile |
   | `3` | `TILE_FOG` | Caps Gaze / LOS range |
   | `4` | `TILE_WATER` | Makes `CREEP` footsteps noisy |
   | `5` | `TILE_TUBE_LINK` | Mirrors Shouts into adjacent rooms |
   | `6` | `TILE_DAMP_WALL` | Solid wall that smears Chalk breadcrumbs over time |
   | `7` | `TILE_BEAM_SWEEP` | Forces Hand Signs to `BROAD` |
   | `8` | `TILE_MIRROR` | Bounces Gaze 90 degrees and reveals Mimic reflection lag |
   | `9` | `TILE_DOOR` | Doorway Scouting threshold |

2. **`Entities` (`Entities`, `gridSize: 16`):**
   - `PlayerSpawn` (`spawn_id`, e.g., `SPAWN_NORTH_GATE`, `SPAWN_EAST_WEIR`)
   - `Doorway` (`door_id`, `target_room_id`, `audio_cue_id`, `visual_cue_id`)
   - `ScavengeNode` (`node_id`, `trap_dc`)
   - `CampSpot` (`camp_id`)
   - `SpeculatorAlcove` (`vendor_id`)
   - `EnemyPatrol` (`archetype`, `enemy_id`)

3. **Level Fields:** `room_id` (String) and `district_id` (String).

### Loading in Godot (`src/core/exploration/ldtk_map.gd`)
- **`LdtkMap`**: Pure headless `RefCounted` parser that loads `.ldtk` JSON directly without third-party editor plugins. Supports IntGrid flag queries, entity lookups, deterministic Bresenham LOS with `TILE_FOG` range caps, 90-degree `TILE_MIRROR` Gaze bounce checks, and merged horizontal wall rect extraction (`extract_wall_rects`) for `LightOccluder2D` generation.

### Editing Locally
Open `assets/maps/zone0_dry_sluices_greybox.ldtk` in the LDtk desktop app, paint rooms/entities using the pre-configured `SensoryGrid` and `Entities` definitions, save, and push to GitHub. Run GUT (`godot --headless -s addons/gut/gut_cmdln.gd -gconfig=.gutconfig.json`) to verify map integrity.
