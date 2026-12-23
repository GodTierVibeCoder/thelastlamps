# UI WIREFRAMES & PIXEL LAYOUT SPEC (`480x270`)

All screens target a native **`480x270`** canvas (16:9, integer-scaled `4x` to 1080p, `8x` to 4K) using nearest-neighbor pixel filtering, `16x16` environment tiles, `16x24` / `16x32` character sprites, and a tight 24–32 color palette per district.

> **Hard UI Rule:** Never render a numeric Sanity, Nerve, or Doubt bar (`42/100`). Communicate psychological state strictly through diegetic tells, portrait posture, ink wear, and deterministic combat hover previews.

---

## 1. Top-Down Exploration HUD & Doorway Scouting (`480x270`)

* **Viewport:** Full-screen `16x16` LDtk tile grid with Godot `LightOccluder2D` shadows, dynamic lamp falloff, and directional Gaze cones for `POINT` and `REARGUARD`.
* **Top-Left (Compact 22px Strip):** Pace toggle (`CREEP` / `SPRINT`) + Marching Watch role badges (`POINT` | `REAR` | `LISTEN`).
* **Bottom-Left (Contextual 24px Bar):** Active Scavenge / Trail actions (`LAMP` | `PROBE` | `TOUCH` | `MARK`).
* **World-Space Cues:** Expanding pixel ripple rings for `SPRINT` footsteps, `TILE_WATER` splashes, and `PROBE_AND_TAP` clinks; subtle directional ear-twitch icon at doorway edges.

### Doorway Scouting Overlay (Centered Modal)
Triggered when pausing at a closed door to listen or slide a mirror shard underneath. Shows **raw sensory cues only** (never exact enemy counts) and lets players pre-lock Turn 1 Gaze.

```text
          +------------------------------------------+
          |  DOORWAY SCOUT: EAST LOCK-WALK           |
          +------------------------------------------+
          |  [LISTEN]: Slow bronze scraping.         |
          |            Rhythmic water drips.         |
          |  [PEEK]:   Wet flagstones, 1 dead lamp.  |
          |            Chalk arrow drawn BACKWARDS.  |
          +------------------------------------------+
          |  PRE-BREACH SETUP (1 FREE SIGN):         |
          |  [LOCK GAZE: FRONT] [FLASH SIGN] [BREACH]|
          +------------------------------------------+
```

---

## 2. Combat Screen & Gaze Preview Layout (`480x270`)

```text
+--------------------------------------------------------------+
|  [TURN 02]   [EXPOSURE: QUIET / ALERT]          [PASS: III]  | <- 18px Top Strip
+-----------------------------------+--------------------------+
|                                   |  6-SLOT CODEBOOK LEDGER  |
|        COMBAT ARENA               |  (Physical Index Card)   |
|     (Top-Down / Grid View)        |                          |
|                                   |  1. HOLD   [SHOUT][SIGN] |
|   [SLIP_01]       [BELL_EAR_01]   |     Ink: BLK | W: TIGHT  |
|       ^                           |  2. BREAK  [SHOUT][SIGN] |
|       | (Solid Gaze Line)         |     Ink: RED | W: BROAD  |
|   [PROTAG] -----> [COMP_B]        |  3. SHIFT  [SHOUT][SIGN] |
|                    (Glance Arrow  |  4. TOOL   [SHOUT][SIGN] |
|                     Hover Preview)|  ----------------------- |
|                                   |  5. BLUFF KEY  [INVERT]  |
|   [COMP_A] -----> [SLIP_02]       |  6. PASS STRIP [x][o][o] |
|                                   |                          |
+-----------------------------------+--------------------------+
|  [PROTAG ACTIONS] [SILENCE] [VERIFY]   |  [COMPANION TELLS]  | <- 36px Bottom Bar
+--------------------------------------------------------------+
```

### Key Diegetic Combat Indicators
* **Solid Sightline Arrow:** Active Gaze lock (keeps Slips pinned; bends 90 degrees on `TILE_MIRROR`).
* **Pulsing Red Outline on Enemy:** `0` Gaze locks assigned—enemy will trigger `UNWATCHED` at end of round.
* **Hover Preview — Glance Arrow (`PENCIL_FOG` Shout):** Dotted yellow arrow snapping from ally to `PROTAGONIST`, warning that ally will briefly drop Gaze on their target.
* **Hover Preview — Delay Tick (`PENCIL_FOG` Sign):** Small hourglass / end-of-round icon next to ally portrait.
* **Ink Stamps on Ledger:**
  * `BLACK`: Crisp dark ink (clean).
  * `RED_UNDERLINE`: Clocked once (1 safe use left).
  * `BURNED_EAR` / `BURNED_EYE`: Red strike-through + tiny Ear or Eye stamp.
  * `PENCIL_FOG`: Faint grey text + tiny portrait pins of allies who haven't cleared it.

---

## 3. Blackout Camp Screen (`480x270`)

Zero-scroll 3-panel layout representing the 3-Shift OpSec procedure:

```text
+--------------------------------------------------------------+
|  BLACKOUT CAMP  |  SHIFTS: [1] [2] [3]  |  POSTURE: [COLD]   |
+---------------------+--------------------+-------------------+
|   WATCH ROSTER      |   CODEBOOK CARD    |   DEBRIEF LOG     |
|                     |                    |                   |
|  [PROTAG] -> WATCH  |  [1] HOLD  (EAR!)  |  > Turn 2 Bluff   |
|  [COMP_A] -> SLEEP  |  [2] BREAK (OK)    |    left COMP_A    |
|  [COMP_B] -> PAIR   |  [3] SHIFT (OK)    |    exposed.       |
|                     |  [4] TOOL  (FOG)   |                   |
|  *Drag portraits    |  [5] BLUFF (OK)    |  [OWN THE CALL]   |
|   onto Watch slots  |  [6] PASS  [o][o]  |  [CROSS-EXAMINE]  |
|   or Codebook slots |                    |  [CUT IT SHORT]   |
|   for Authorship*   |  [TEAR CARD]       |                   |
+---------------------+--------------------+-------------------+
```

---

## 4. d20 Risk Check Roll Tray Overlay (`480x270`)

Centered modal overlay triggered **only** during high-stakes gambles (Exploration `BLIND_TOUCH`, Combat Improvisation, OpSec Social Checks, or Shop Haggling). Dims the background while keeping the target DC and every active modifier transparent before commitment.

```text
          +------------------------------------------+
          |  RISK CHECK: BLIND-TOUCH LOCKED CRATE    |
          |  TARGET DC: 14          NET MOD: +3      |
          +--------------------+---------------------+
          |  MODIFIER STACK    |    [  PIXEL d20  ]  |
          |  [+] +4 TUNNEL VIS |    [   DIE TRAY  ]  |
          |  [+] +2 RESTED     |    [    ( 20 )   ]  |
          |  [-] -3 DARKNESS   |                     |
          |                    |  OUTCOME BANDS:     |
          |  PUSH YOUR LUCK:   |  19+  CRIT | 14+ OK |
          |  [ ] +3 MATCH      |  11-13 COSTLY       |
          |      (+1 EXPOSURE) |  <=10 HARD FAIL     |
          |  [ ] +2 ALLY SPOT  +---------------------+
          |      (DROP REAR)   |  [ ROLL d20 ] [ESC] |
          +--------------------+---------------------+
```

### Key Roll Tray Behaviors
* **Color-Coded Modifier Chips:** Green `[+]` chips for buffs, Red `[-]` chips for debuffs; net total and outcome bands update live when toggling **Push Your Luck** checkboxes.
* **Tactile Resolution:** Pixel-art d20 tumbles inside the tray, flashes the raw roll, sequentially stamps each modifier chip onto the total, and highlights the final outcome tier (`CRITICAL_SUCCESS`, `CLEAN_SUCCESS`, `COSTLY_SUCCESS`, or `HARD_FAIL`).

---

## 5. The Factor's Shop Alcove (`480x270`)

Triggered when interacting with **The Factor** (`SPECULATOR_NPC`). Pauses enemy patrol ticks while open, *but* explicitly blocks camp rest, debriefs, and Codebook rotation.

```text
+--------------------------------------------------------------+
|  THE FACTOR'S TRUNK  |  TIER 1  |  SALVAGE: [03]  | [PAUSED] |
+-----------------------------------+--------------------------+
|  SAMPLE TRUNK STOCK               |  INSPECT & PAYMENT       |
|                                   |                          |
|  > Waxed Chalk Bundle      [1 SLV]|  [ITEM ICON]             |
|    Tallow Earplugs         [1 SLV]|  Chipped Bone Die        |
|    Chipped Bone Die        [2 SLV]|  1-use: +2 to any d20    |
|    Lock-Keeper Cant Deck   [2 SLV]|  check before rolling.   |
|    [LOCKED - HAGGLE FAIL]  [---]  |                          |
|                                   |  INTEL DISCOUNT (-1 SLV):|
|  -------------------------------  |  [ ] Leak Next Ward      |
|  DISTRICT WAGER (OPTIONAL):       |  [ ] Copy Dialect Deck   |
|  "Clear Chiming Canals with 0     |                          |
|   Codebook rotations."            |  [BUY] [d20 HAGGLE]      |
|  [ACCEPT WAGER] -> Lead Bell      |  [LEAVE ALCOVE]          |
+-----------------------------------+--------------------------+
```

### Key Shop Alcove Behaviors
* **Intel Discount Toggles:** Checking an OpSec leak checkbox immediately drops the item's Salvage cost in green while displaying a red rumor-warning icon indicating rival/faction fallout.
* **Once-Per-Visit `d20 HAGGLE`:** Opens the **d20 Roll Tray Overlay** (Section 4). On `HARD_FAIL`, the selected row stamps `[LOCKED - HAGGLE FAIL]` until the shop escalates to the next Story Tier.
* **District Wager Card:** Sits at the bottom-left; once accepted, stamps `[WAGER ACTIVE]` and tracks live via the deterministic event logger.