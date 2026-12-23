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

## 2. Combat Screen & Over-the-Shoulder Gaze Preview Layout (`480x270`)

Locked visual architecture (**Option A — Fear & Hunger Over-the-Shoulder × Octopath Lantern Lighting**):
* **Left Stage (`280x236`):** Flooded stone canal corridor seen from behind the party's shoulders, with a hanging brass Exposure lantern at top-center, volumetric lantern Gaze cones, looming front-facing enemies, and foreground party backs that physically turn their heads toward their Gaze target or glance back toward `PROTAGONIST`.
* **Bottom-Left Bar (`280x34`):** Compact iron control strip (`PROTAG` action, `SILENCE`, `RESET`), deterministic hover/round readout, and diegetic Companion Tells.
* **Right Physical Codebook (`200x270`):** Zero-scroll aged bone-parchment Probate Index Card pinned by a brass tack, featuring sepia rulings, red ink underlines, crimson wax Ear/Eye seals, smudged graphite pencil fog, purple Bluff Key wax seal, and perforated tear-off Passphrase stubs along the bottom edge.

```text
+-----------------------------------+--------------------------+
| [TURN 01]   (LAMP)   [LAMP:QUIET] |       (BRASS PIN)        |
|                                   |  6-SLOT CODEBOOK  [CMD]  |
|  [SLIP_1]   [BELL_1]   [SLIP_2]   |  I.   HOLD  [SHOUT][SIGN]|
|  (Reticle)  ((Sound))  (DEFOCUS!) |       S:RED_ | [TIGHT]   |
|     \                    . '      |  II.  BREAK [SHOUT][SIGN]|
|      \ (Lantern Cone) . ' (Blur)  |       S:BLK  | [TIGHT]   |
|       \            . '            |  III. SHIFT [SHOUT][SIGN]|
|  [COMP_A] ==> [PROTAG]   [COMP_B] |  IV.  TOOL  [SHOUT][SIGN]|
|  (Head Turn + Glance Arrow)       |  ----------------------- |
|            [LOOK REAR]            |  (WAX) V. BLUFF KEY      |
+-----------------------------------+  --- --- --- --- --- --- |
| [PROTAG] [SILENCE] [RST] [TELLS]  |  [PASS I][PASS II][ III ]|
| GLANCE ARROW | DEFOCUS: STALKER_02|  (Perforated Tear Stubs) |
+-----------------------------------+--------------------------+
```

### Key Diegetic Combat Indicators
* **Watched Slip (`focus_amount = 1.0`) — IN FOCUS:** Crisp nearest-neighbor pixel art bathed in a warm volumetric lantern cone with a brass **Reticle crosshair** locked on torso.
* **Unwatched Slip (`focus_amount = 0.0`) — DEFOCUSED:** Lantern beam swings away; `optical_defocus.gdshader` blurs the Slip into a dark chromatic double-exposure shadow smear with pulsing crimson corner brackets (remains clickable so Gaze can snap back sharply).
* **Hover Preview — Glance Arrow (`PENCIL_FOG` Shout):** Foreground ally's back-sprite turns head toward `PROTAGONIST` (`glance_protag`), dotted yellow arrow snaps between shoulders, and any newly exposed Slip live-blurs (`preview_blur = 1.0`).
* **Hover Preview — Delay Tick (`PENCIL_FOG` Sign):** Amber hourglass icon next to ally while their head and lantern cone stay locked solidly on their target.
* **Bell-Ear Acoustic Ripples:** Concentric bronze sound waves pulsing around the blind diving-bell (crimson on Interrupt warning; violet on armed Bluff Bait).
* **Physical Ink & Wax Stamps on Parchment Card:**
  * `BLACK`: Crisp dark fountain ink.
  * `RED_UNDERLINE`: Hand-drawn crimson underline beneath the clocked slang callout.
  * `BURNED_EAR` / `BURNED_EYE`: Crimson strike-through + embossed red wax Ear or Eye seal.
  * `PENCIL_FOG`: Smudged grey graphite streak + companion monogram pins (`FOG:[A]`).
  * **Passphrase Stubs:** Perforated paper coupons along bottom edge that physically tear away when consumed.

---

## 3. Blackout Camp Screen (`480x270`)

Zero-scroll **Pixel-Art Camp Diorama + 3-Panel OpSec Deck** representing the 3-Shift procedure:
* **Top Camp Diorama (`460x92`):** Live pixel-art view of the party gathered around a shuttered tin lantern inside their current stone canal booth (`camp_party_sheet.{png,json}`). Shifts dynamically between cold blue-black `COLD_CAMP` (shutters closed, zero light leak) and warm flickering amber `SHUTTERED_LIGHT` (volumetric cone + doorway exposure rim). Party sprites visibly pose by role and trust (`watch` at archway, `pair_watch` shoulder-to-shoulder, `sleep_rested` in bedroll, or wide-eyed nervous `light_doze` back against brick).
* **Bottom 3-Panel OpSec Deck (`134px`):** Watch Roster (`Drag portraits` onto Codebook slots), Physical Parchment Codebook Card (`CYC`/`PEN`/`COIN`/`TEAR CARD`/`DRILL`), and auto-queued Friction Debrief Log.

```text
+--------------------------------------------------------------+
|  BLACKOUT CAMP  |  SHIFTS: [1] [2] [3]  |  POSTURE: [COLD]   |
+--------------------------------------------------------------+
|  [  PIXEL-ART CAMP DIORAMA — LOCK-KEEPER'S BOOTH          ]  |
|  [  [SLEEP]  [LIGHT DOZE]  (SHUTTERED LAMP)  [WATCH] |===| ] |
+---------------------+--------------------+-------------------+
|   WATCH ROSTER      |   CODEBOOK CARD    |   DEBRIEF LOG     |
|  [PROTAG] -> WATCH  |  [1] HOLD  (EAR!)  |  > Mimic shout    |
|  [COMP_A] -> SLEEP  |  [2] BREAK (OK)    |    Subject: COMP  |
|  [COMP_B] -> SLEEP  |  [3] SHIFT (OK)    |  [OWN THE CALL]   |
|  [RUN WATCH SHIFT]  |  [4] TOOL  (FOG)   |  [CROSS-EXAMINE]  |
|  [BREAK CAMP]       |  [TEAR CARD][DRILL]|  [CUT IT SHORT]   |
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