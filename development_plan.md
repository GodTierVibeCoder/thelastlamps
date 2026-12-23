# PROJECT: [CODENAME TBD] — AI Development Plan & Mechanical Specification

## 0. Agent Directives & Hard Constraints
Read this section before scaffolding code or proposing features.

* **Core Design Mandate:** This is a tactical, turn-based dark JRPG built on **information warfare, operational security (OpSec), and sensory discipline**. Every system—combat, exploration, camp, psychology, risk checks, and bartering—must reinforce one core tension: **Sight locks down threats; Sound exposes your party.**
* **Decouple Lore From Engine:** The setting, faction names, character names, and writing are **TBD** in engine code (see `/docs/WORLD_BIBLE.md` for narrative canon). Never hardcode narrative strings, dialect slang, enemy names, or flavor text into engine logic. Load all text, Dialect Decks, enemy profiles, shop stock, and item strings from external data files (`/data/*.json`). Use neutral greybox placeholders (e.g., `PROTAGONIST`, `COMPANION_A`, `STALKER_01`, `DIALECT_DECK_01`, `SPECULATOR_NPC`).
* **Confirmed Tech Stack & Visual Specs:**
  * **Engine & Language:** Godot 4.x (`GDScript`). Keep all core simulation rules in pure, headless GDScript classes (`RefCounted`) decoupled from `Node` trees so they can be tested via CLI.
  * **Automated Testing:** GUT (Godot Unit Test) run headlessly (`godot --headless`).
  * **Maps & Levels:** LDtk (`.ldtk` JSON) imported into Godot.
  * **Art & Animation:** Top-down 2D pixel art via Aseprite (`.aseprite` exported to PNG spritesheets + JSON metadata via CLI).
  * **Resolution & Grid:** Base viewport `480x270` (16:9 integer scaling), `16x16` environment tiles, `16x24` or `16x32` character/enemy sprites, 24–32 color palette with Godot 2D lighting/shaders (`LightOccluder2D`) handling darkness and sightlines.
  * **Dialogue / Debriefs:** Plain-text branching dialogue (Dialogue Manager or Ink).
* **Explicit Non-Goals (DO NOT IMPLEMENT):**
  * **No visible 0–100 Sanity bar** and **no consumable sanity potions**.
  * **No random RNG misses, stuns, or "ally forgot command" dice rolls on baseline actions.** Core Gaze locks, clean Codebook commands, Listener interrupts, and Code Fog must remain 100% deterministic and previewed in UI. Reserve **d20 Risk Checks** strictly for high-stakes gambles, exploration hazards, combat improvisation, OpSec social checks, and shop haggling.
  * **No telepathic full-party control.** Player directly controls only `PROTAGONIST`; companions act via Command Channels or Autonomous Silent AI.
  * **No omniscient GPS automap, no respawning gold-grinding economy, and no stat-grinding XP/level loops.** (Shop transactions use finite scavenged salvage, leaked OpSec intel, and district wagers.)
  * **No limb-dismemberment, bonfire resets, corpse runs, or poise meters.**

---

## 1. System Architecture & Repository Layout

Maintain a strict **headless simulation core** separated from Godot rendering/UI so every combat rule, AI state machine, d20 check, shop transaction, and camp transition is unit-testable without launching the visual editor.

```text
/
├── DEVELOPMENT_PLAN.md        # Master technical & mechanical spec
├── /docs
│   ├── WORLD_BIBLE.md         # Setting, lore, & creature ontology
│   └── UI_WIREFRAMES.md       # 480x270 HUD, Gaze, Codebook, Camp, & Roll Tray layouts
├── /data                      # Setting-dependent strings & tuning tables
│   ├── dialect_decks.json     # Swappable callout slang packs
│   ├── enemies.json           # Archetype stats & adaptation thresholds
│   ├── companions.json        # Silent AI weights & stress profiles
│   ├── items_sensory.json     # Flares, bells, mirrors, chalk, contraband, etc.
│   └── shop_stock.json        # Tiered Speculator stock, salvage costs, & district wagers
├── /assets
│   ├── /aseprite              # Source .aseprite files
│   ├── /sprites               # Auto-exported PNG sheets + JSON metadata
│   └── /maps                  # LDtk floor files (.ldtk)
├── /src
│   ├── /core                  # Pure headless GDScript (no Node/UI imports)
│   │   ├── combat/            # Turn resolver, Gaze graph, Command channels
│   │   ├── codebook/          # 6-slot ledger, Ink states, Code Fog, Passphrases
│   │   ├── psychology/        # Hidden Nerve/Doubt, deterministic state triggers
│   │   ├── checks/            # d20 Risk Check resolver, modifier stack, Push Your Luck
│   │   ├── ai/                # Stalker, Listener, Mimic, & Companion Silent AI
│   │   ├── exploration/       # Watch formation, Doorway scout, Breadcrumbs, Scavenging
│   │   ├── shop/              # Tiered Speculator shop, intel trade, haggle, & wagers
│   │   └── camp/              # 3-shift Blackout Camp, Watch roster, Debriefs
│   ├── /scenes                # Godot .tscn scenes (Exploration, Combat, Camp, Shop, UI)
│   └── /tests                 # GUT headless unit & scenario integration tests
```

---

## 2. Core Data Schemas (Reference)

Implement strongly typed GDScript classes/resources matching these state structures first.

```json
{
  "CombatState": {
    "turn": 1,
    "room_exposure": 0,
    "floor_knowledge": {
      "burned_shouts": ["HOLD"],
      "clocked_shouts": ["SHIFT"],
      "burned_signs": [],
      "mimic_voice_samples": { "PROTAGONIST": 1, "COMPANION_A": 0 },
      "leaked_names": []
    },
    "gaze_locks": {
      "PROTAGONIST": "STALKER_01",
      "COMPANION_A": "STALKER_02",
      "COMPANION_B": "PROTAGONIST"
    },
    "active_bluff_flags": {
      "COMPANION_B": { "invert_next_shout": true }
    }
  }
}
```

```json
{
  "CodebookLedger": {
    "active_dialect_deck_id": "DIALECT_DECK_01",
    "slots": [
      {
        "slot_id": "HOLD",
        "shout_text_id": "DECK01_HOLD_SHOUT",
        "shout_ink": "BLACK | RED_UNDERLINE | BURNED_EAR | PENCIL_FOG",
        "sign_ink": "BLACK | RED_UNDERLINE | BURNED_EYE | PENCIL_FOG",
        "sign_width": "TIGHT | BROAD",
        "author_id": "PROTAGONIST",
        "fog_unit_ids": ["COMPANION_A"]
      }
    ],
    "bluff_key": {
      "sign_ink": "BLACK | RED_UNDERLINE | BURNED_EYE | PENCIL_FOG",
      "sign_width": "TIGHT | BROAD",
      "fog_unit_ids": []
    },
    "passphrase_strip": [
      { "id": "PASS_1", "source_event_id": "ROOM_02_CISTERN", "used": false },
      { "id": "PASS_2", "source_event_id": "START_DEFAULT", "used": false },
      { "id": "PASS_3", "source_event_id": "START_DEFAULT", "used": true }
    ]
  }
}
```

```json
{
  "CompanionPsychology": {
    "unit_id": "COMPANION_A",
    "nerve_hidden": 42,
    "doubt_hidden": 65,
    "active_nerve_states": ["TUNNEL_VISION"],
    "active_doubt_states": ["MANDATORY_VERIFICATION"],
    "binding_promises": [
      { "rule": "NO_BLIND_SHOUT_WITHOUT_SIGN", "rooms_remaining": 2 }
    ],
    "silent_ai_profile": {
      "priority": "INTERCEPT_FLANK | HOLD_LANE | FOCUS_WOUNDED | SELF_PRESERVE"
    }
  }
}
```

```json
{
  "RiskCheckRequest": {
    "check_id": "BLIND_TOUCH_CRATE_01",
    "actor_id": "PROTAGONIST",
    "target_dc": 14,
    "modifiers": [
      { "source": "DARKNESS", "value": -3, "type": "DEBUFF" },
      { "source": "TUNNEL_VISION_FOCUS", "value": 4, "type": "BUFF" },
      { "source": "RESTED_SLEEP", "value": 2, "type": "BUFF" }
    ],
    "push_options": [
      { "id": "STRIKE_MATCH", "bonus": 3, "cost_type": "ROOM_EXPOSURE", "cost_value": 1, "selected": false },
      { "id": "ALLY_SPOT", "bonus": 2, "cost_type": "DROP_REAR_GAZE", "cost_value": 1, "selected": false }
    ]
  }
}
```

```json
{
  "SpeculatorShopState": {
    "current_tier": 1,
    "avatars_defeated": 0,
    "haggle_used_this_visit": false,
    "locked_item_ids": [],
    "fallout_stock_ids": [],
    "sold_intel_flags": ["NEXT_WARD_CANALS"],
    "active_wager": {
      "wager_id": "WAGER_NO_ROTATION_ZONE1",
      "district_id": "ZONE_1",
      "condition": "CLEAR_WITHOUT_CODEBOOK_ROTATION",
      "status": "ACTIVE | WON | LOST",
      "reward_item_id": "LEAD_DAMPENER_BELL",
      "forfeit_type": "SURRENDER_TOOL | SPIKE_DOUBT"
    }
  }
}
```

---

## 3. Detailed Mechanical Specifications

### 3.1 Combat Pillar: Gaze vs. Voice
Every combat round runs two intertwined action economies:

1. **Gaze Assignment:**
   * Each party member maintains **1 active Gaze lock** per round (valid targets: an enemy, a flank/entry lane, or an ally).
   * At end-of-round resolution, any enemy with **0 Gaze locks** enters the `UNWATCHED` state and executes an off-rule disruption (silent flank reposition, item theft, light extinction, or unblockable ambush prep).
   * An intelligent enemy with unobstructed Gaze on `PROTAGONIST` tracks and decodes Hand Signals (can be blocked by positioning a vanguard in front of `PROTAGONIST`).
2. **Command Channels:**
   * `PROTAGONIST` is directly player-controlled. Companions default to **Autonomous Silent AI** unless issued a command via one of five channels:

| Channel | Enemies Hear? | Breaks Ally Gaze? | Enemy Counterplay | Notes |
|---|---|---|---|---|
| **Shout** | Yes | No | Listeners log & adapt; Mimics sample voice | Exact control; keeps Stalkers pinned |
| **Hand Signal** | No | Yes (ally looks at Protagonist) | Intelligent enemies watching Protagonist decode it | Toggleable `TIGHT` vs `BROAD` width |
| **Coded Callout** | Heard, initially opaque | No | Tracked via Ink State (`BLACK` -> `RED_UNDERLINE` -> `BURNED_EAR`) | Buys 1–2 safe shouted turns per slot |
| **Tactical Bluff** | Yes (intentional) | Setup turn only (via Bluff Key) | Baits Listener/smart enemy onto fake target/lane | Ally with active `invert_next_shout` executes opposite/alt action |
| **Total Silence** | No | No | Zero intel leaked | Companions run tunable Autonomous Silent AI |

3. **Voice Verification:**
   * When a Mimic mimics `PROTAGONIST`, any companion not currently locking Gaze on `PROTAGONIST` must either **burn Gaze to visually verify** or match an unused **Passphrase**.

### 3.2 Enemy Archetype State Machines
* **Stalker (`SIGHT_SENSITIVE`):** Predictable, standard moveset while `gaze_count >= 1`. Whenever `gaze_count == 0` at round end, triggers `UNWATCHED` ambush/reposition/sabotage behavior.
* **Listener (`SOUND_SENSITIVE`):** Blind (ignores Gaze count). Logs every shouted `slot_id`.
  * First exposure: upgrades slot ink from `BLACK` to `RED_UNDERLINE`.
  * Second exposure (or if Listener already knows the slot from floor memory): upgrades slot to `BURNED_EAR` and queues an **interrupt counter** that fires *before* the commanded ally resolves their turn.
* **Mimic (`TRUST_PREDATOR`):** Tracks `mimic_voice_samples`. After accumulating threshold samples (via combat shouts, loud camp debriefs, or leaked NPC dialogue), unlocks `ISSUE_FAKE_SHOUT` targeting allies whose Gaze is not on `PROTAGONIST`.
* **Baseline Vertical-Slice Encounter:** `2 Stalkers + 1 Listener` vs `3 Party Members` (forces Gaze deficit when signaling or bluffing).

### 3.3 The 6-Slot Codebook & Deterministic Code Fog
* **UI Layout:** Single zero-scroll physical index card showing:
  * **4 Tactical Slots:** `HOLD`, `BREAK`, `SHIFT`, `TOOL` (each pairs 1 Shout + 1 Hand Sign).
  * **1 Bluff Key:** Silent `INVERT` sign.
  * **1 Passphrase Strip:** 3 single-use verification pairs.
* **Broad vs. Tight Sign Toggle:**
  * `TIGHT`: Standard enemy decode speed; missed by allies with `TUNNEL_VISION`.
  * `BROAD`: Spotted even by `TUNNEL_VISION` allies; doubles enemy visual decode rate.
* **Deterministic Code Fog (`PENCIL_FOG`):**
  * **Foggy Shout:** Ally obeys exact order, *but* UI previews a **Glance Arrow**—ally briefly drops Gaze on their target to glance at `PROTAGONIST` (triggering `UNWATCHED` unless another ally covers that target).
  * **Foggy Hand Sign:** Ally obeys without dropping Gaze, *but* UI previews a **Delay Tick**—action resolves at the **end of the round**.
  * **Live Clearing:** Successfully executing a foggy slot **once** in combat permanently converts that companion's fog to `BLACK` ink.
* **Passphrase Replenishment (`Coin Memory`):** When strip is empty, pick 1 of 2 auto-logged recent run events to mint a new pair. Fails only if a Mimic was secretly trailing the party in that specific room.

### 3.4 Psychological Pressure: Hidden Nerve & Doubt
Never expose raw numeric bars in the main HUD. Communicate state through diegetic tells, UI friction, and deterministic behavioral states—each with an intentional **tactical upside**.

| Axis | State | Trigger | Tactical Liability | Tactical Upside |
|---|---|---|---|---|
| **Nerve** | `TUNNEL_VISION` | Acute threat / low rest | Locks Gaze onto last threat; ignores `TIGHT` hand signs | Immune to distraction mechanics; unbreakable Stalker pin |
| **Nerve** | `JUMPY_EYES` | Ambient noise / ambush | Snaps Gaze toward off-flank sounds, risking Stalker drop | Auto-detects stealth flankers/traps early |
| **Nerve** | `BROKEN_NOISE` | Severe exhaustion / low HP | Audible muttering or unprompted HP shouts (feeds Listeners/Mimics) | Warns player of hidden damage thresholds or off-screen tells |
| **Doubt** | `MANDATORY_VERIFICATION` | Fooled by Mimic / hurt by bluff | Burns Gaze to check `PROTAGONIST` face before obeying a Shout | Cannot be trivially tricked by unverified Mimic shouts |
| **Doubt** | `BLUFF_REFUSAL` | Broken Binding Promise / high Doubt | Ignores `INVERT` bluff setups; defaults to self-preservation | Auto-rejects Mimic fake orders without breaking Gaze |

### 3.5 Non-Combat Exploration Loop (Top-Down 2D Grid)
Every exploration action directly modifies **Turn 1** of the next encounter:

1. **Marching Watch Formation:** Assign roles during corridor traversal:
   * `POINT`: Front sightline (spots Stalkers, tripwires).
   * `REARGUARD`: Rear sightline (prevents back-flank ambushes).
   * `LISTENER`: Passive audio detection through walls/doors.
2. **Pace vs. Noise:** `SPRINT` (fast, emits noise ripples that pre-alert Listeners in adjacent rooms) vs `CREEP` (silent, advances roaming Stalker movement ticks).
3. **Doorway Scouting:** Pause at closed doors to listen/peek for raw sensory cues (no numeric enemy counts). Successful scouting grants **Turn 1 Pre-Locked Gaze** + **1 free pre-combat Hand Sign**.
4. **Sabotaged Breadcrumbs (Anti-Automap):**
   * Hand-drawn floor map updates only when a designated mapper pauses to sketch (unreliable notes if mapper has low Nerve).
   * Players place physical markers (`CHALK`, `TWINE`, `NAILS`, `SCENT`). Roaming Stalkers/Mimics can erase or **forge** markers off-screen with subtle visual anomalies. Entering a forged trail triggers a **0-Gaze Ambush**.
5. **Sensory Scavenging:** Inspecting rooms/containers requires choosing 1 of 3 modes:
   * `LAMP_SWEEP`: Reveals hidden loot/traps/Stalkers; emits light radius that attracts Sight enemies.
   * `PROBE_AND_TAP`: Safe trap/hollow detection in darkness; emits metallic noise alerting Listeners.
   * `BLIND_TOUCH`: Zero light/noise signature; slow, misses visual tells, risks direct hand trap/hazard damage (can trigger a **d20 Risk Check**).
6. **Loose Lips & Intel Bartering:** NPCs trade sensory gear and verified intel rather than gold. Any party names, tactics, or camp plans spoken to NPCs are written to the floor's rumor/knowledge graph.

### 3.6 Blackout Camp (3-Shift OpSec Loop)
Camp runs on a strict **3-Shift budget** tracked alongside **Camp Noise** and **Room Exposure**.

1. **Posture Selection:**
   * `COLD_CAMP`: Zero light/heat exposure; clears only surface Nerve.
   * `SHUTTERED_LIGHT`: Faster acute Nerve recovery & clear face visibility; ticks up `room_exposure` each shift.
2. **Watch Roster:**
   * `SLEEP`: Clears `TUNNEL_VISION`/`JUMPY_EYES` **only if** sleeper's Doubt toward the active Watchman is below threshold; otherwise degrades to `LIGHT_DOZE` (stamina only, symptoms remain).
   * `PAIRED_WATCH` (Anchor Method): Assigning a steady ally alongside a `JUMPY_EYES` ally prevents full sleep for both, *but* actively removes `JUMPY_EYES` and prevents false-alarm wakes.
   * `SOLO_WATCH`: Frees 2 allies to sleep cleanly; drains watchman's Nerve.
3. **After-Action Debrief (Auto-Queued Friction Logs):**
   * `OWN_THE_CALL` (Accountability): Accept a tracked **Binding Rule** for the next N rooms -> large Doubt reduction (violating it in combat triggers severe `BLUFF_REFUSAL`).
   * `CROSS_EXAMINE` (Reality Testing): Compare conflicting ally accounts against logged physical room evidence -> accurate call clears party Doubt; wrongful dismissal spikes Doubt.
   * `CUT_IT_SHORT` (Noise Discipline): Generates zero `Camp Noise`, leaves Doubt unresolved.
4. **Codebook Rotation (3 Fast UI Actions):**
   * **Cycle Slot (1-click):** Swap 1 burned callout to next entry in an unlocked Dialect Deck (`PENCIL_FOG` until drilled or used live).
   * **Hand Over the Pencil (Authorship):** Drag companion portrait onto a burned slot -> companion coins personal slang, **immediately reduces their Doubt**, **zero Code Fog for author**, heavier fog for other allies.
   * **Tear the Card (Full Wipe):** Resets all 6 slots at once; inflicts widespread `PENCIL_FOG` unless loud vocal drill shifts are spent.

### 3.7 d20 Risk Check System (High-Stakes Gambles)
To preserve tactical fairness, **never roll a d20 on baseline actions** (locking Gaze, issuing clean Codebook commands, or standard enemy counters). Trigger the d20 Check only when the player attempts a **high-stakes gamble** or improvisation:

* **Valid Triggers:**
  * **Exploration Gambles:** `BLIND_TOUCH` scavenging around hidden traps, forcing a rusted latch silently, or spotting a subtly forged chalk mark.
  * **Combat Improvisation:** Executing an **Unscripted Bluff** (without a prior Turn 1 Bluff Key), lunging to recover a dropped lantern from an enemy lane, or interrupting an Unwatched Stalker mid-ambush.
  * **OpSec & Social Checks:** Deceiving a dungeon scavenger without leaking party names, calling out a Mimic's voice under pressure without breaking Gaze, or **Haggling** at the Speculator Shop.
* **Live Modifier Stack (Visible Before Roll):**
  * **Sight & Sound:** `+3` Doorway Scouted, `+2` Ally Spotter vs. `-3` Pitch Darkness, `-2` High Room Noise.
  * **Nerve & Doubt:** `+4` `TUNNEL_VISION` (focus checks), `+3` `JUMPY_EYES` (ambush detection) vs. `-3` `JUMPY_EYES` (steady-hand checks), `-3` High Doubt (co-op checks).
  * **Camp & Codebook:** `+2` Clean Black Ink / Full `SLEEP` vs. `-2` `LIGHT_DOZE` exhaustion / `PENCIL_FOG` slot.
  * **Sensory Gear:** `+2` Proper tool (mirror shard, oil rag, brass probe) vs. `-2` Bare-handed improvisation.
* **Push Your Luck ("Buying the Odds"):** Before rolling, players may toggle optional cost-bearing bonuses:
  * **Loud/Bright Assist (`+3`):** Strike a match or use a heavy tool -> adds `+1 Room Exposure` (alerts Listeners/Stalkers).
  * **Companion Spot (`+2`):** Pull an ally's attention onto the check -> temporarily drops their Gaze lock on their current flank/target.
* **Four-Tier Resolution (Forward Momentum on Failure):**
  * `CRITICAL_SUCCESS` (`Nat 20` or `Total >= DC + 5`): Clean success + bonus intel/resource.
  * `CLEAN_SUCCESS` (`Total >= DC`): Succeeds quietly with zero resource penalty.
  * `COSTLY_SUCCESS` (`DC - 3 <= Total < DC`): Succeeds, *but* pays in core OpSec currency (loud snap alerts Listener, dropped lantern, or Doubt spike).
  * `HARD_FAIL` (`Nat 1` or `Total <= DC - 4`): Gamble backfires cleanly (trap springs, Mimic captures voice sample, or enemy gains free reposition).

### 3.8 Tiered Speculator Shop ("The Factor"), d20 Haggling & District Wagers
A neutral, recurring merchant (`SPECULATOR_NPC`) appears in hidden alcoves across the city. Browsing pauses enemy patrol ticks, *but* alcoves are **not safe rooms** (no sleep, debriefs, or Codebook rotation).

1. **Three-Channel Payment (No Gold Grind):**
   * **Finite Salvage:** Non-respawning curios (`SALVAGE_SEALS`, `RESIDUE_CURIOS`) found via risky `BLIND_TOUCH` scavenging and Avatar lieutenants.
   * **OpSec Intel Discounts:** Players may discount high-tier items by selling verified intel (`LEAK_NEXT_WARD`, `LEAK_CAMP_SPOT`, `COPY_DIALECT_DECK`). Sold intel is written directly into the city's rumor graph and can be exploited by rival protagonists or district scavengers.
   * **District Wagers:** Before closing the shop, players may accept **1 active side-bet per district** (e.g., clear a ward without rotating the Codebook, or defeat an Avatar without burning a Passphrase). Winning unlocks contraband stock or steep discounts; losing triggers a mild forfeit (surrendering a spare tool or spiking companion Doubt via an invasive question).
2. **Story-Driven Stock Escalation & Fallout Stock:**
   * **Tier 1 (0 Avatars Down):** Basic OpSec tools (chalk, earplugs, tin mirrors, starter Dialect pamphlets, 1-use `+2` bone die).
   * **Tier 2 (1 Avatar Down / 1 Anchor Touched):** Counter-tech (Lead Dampener Bells, Silvered Corner-Prisms, Iron Forgery Pins, stolen rival Dialect Decks, spare Passphrase Slips).
   * **Tier 3 (2+ Anchors / Endgame):** Contraband rule-breakers (Bottled Blind-Spot, Counterfeit Probate Wax, Loaded Brass Die, Redacted Mortal Name Dossiers).
   * **Dynamic Fallout Stock:** If an unrecruited starting character dies off-screen in an ignored ward, their signature tool is automatically injected into `fallout_stock_ids` on the next visit.
3. **Once-Per-Visit d20 Haggle:**
   * Players may trigger a single **d20 Risk Check** per alcove visit to reduce an item's salvage cost (`+2` with broker/censor companions; `-2` if party has low Nerve).
   * `CLEAN_SUCCESS` / `CRITICAL_SUCCESS`: Clean price reduction.
   * `COSTLY_SUCCESS`: Price drops, *but* the Speculator extracts a detail about the party's next Blackout Camp as interest (written to `sold_intel_flags`).
   * `HARD_FAIL`: Item is added to `locked_item_ids` until the shop escalates to the next Story Tier.

---

## 4. Phased Implementation Roadmap (Agent Execution Plan)

Execute phases strictly in order. Do not advance until the current phase's **Acceptance Tests** pass in GUT (`godot --headless`).

### Phase 0: Godot 4 Project & Core Scaffolding
* Initialize Godot 4.x project configured for `480x270` integer pixel scaling (`canvas_items` / `integer` stretch mode, nearest-neighbor texture filtering).
* Install GUT addon for headless CLI testing.
* Create `/data/*.json` placeholder tables (`DIALECT_DECK_01`, `STALKER_01`, `LISTENER_01`, `MIMIC_01`, `PROTAGONIST`, `COMPANION_A`, `COMPANION_B`, `shop_stock.json`).
* Build deterministic event logger (records room sightings, shouts, bluffs, evidence, and sold intel for Debriefs, `Coin Memory`, and Wager verification).

### Phase 1: Headless Combat Simulation (Vertical Slice Core)
* Implement turn loop in `/src/core/combat/`: `Pre-Turn Gaze Setup` -> `Command Channel Selection` -> `Enemy Interrupt Check` -> `Action Resolution` -> `End-of-Round Unwatched Check`.
* Implement `Stalker`, `Listener`, and `Mimic` AI state machines plus `Autonomous Silent AI` for companions.
* **Acceptance Test (GUT):** Automated headless test of `2 Stalkers + 1 Listener vs 3 Party` verifying:
  1. Dropping Gaze on a Stalker triggers `UNWATCHED` disruption.
  2. Shouting `HOLD` twice triggers Listener adaptation and pre-turn interrupt.
  3. Executing `Bluff Key` Turn 1 + fake Shout Turn 2 successfully baits the Listener while ally executes inverted action.

### Phase 2: 6-Slot Codebook & Combat Preview HUD
* Implement `CodebookLedger` state transitions (`BLACK` -> `RED_UNDERLINE` -> `BURNED_EAR/EYE` and `PENCIL_FOG` live clearing).
* Build `480x270` greybox Combat Scene displaying Gaze sightline arrows, 6-slot Pocket Ledger, `TIGHT`/`BROAD` toggles, and deterministic hover previews (**Glance Arrow** for foggy Shout, **Delay Tick** for foggy Sign).

### Phase 3: Nerve, Doubt & d20 Risk Check Engine
* Wire hidden `nerve_hidden` and `doubt_hidden` accumulators into combat and exploration triggers.
* Implement all 5 deterministic states (`TUNNEL_VISION`, `JUMPY_EYES`, `BROKEN_NOISE`, `MANDATORY_VERIFICATION`, `BLUFF_REFUSAL`) including both liabilities and upsides, plus the `Binding Promise` tracker.
* Implement `/src/core/checks/d20_resolver.gd` with live modifier aggregation, Push Your Luck toggles, deterministic seeded RNG for tests, and Four-Tier Outcome resolution, plus the `480x270` Roll Tray overlay.
* **Acceptance Test (GUT):** Verify `TUNNEL_VISION` ignores `TIGHT` sign, accepts `BROAD` sign, and adds `+4` to focus Risk Checks; verify `COSTLY_SUCCESS` triggers on `DC - 1` to `DC - 3` and applies Room Exposure/Doubt cost.

### Phase 4: Greybox Top-Down Dungeon Exploration (LDtk) & Speculator Shop Alcove
* Import a 6–8 room `.ldtk` test floor (`16x16` tiles, `LightOccluder2D` walls).
* Implement Marching Watch roles (`POINT`, `REARGUARD`, `LISTENER`) and `SPRINT`/`CREEP` noise ripples.
* Implement Doorway Scouting modal granting Turn 1 pre-locked Gaze + 1 free Hand Sign.
* Implement Sensory Scavenging (`LAMP_SWEEP`, `PROBE_AND_TAP`, `BLIND_TOUCH` wired to d20 Risk Checks + finite Salvage drops) and Physical Breadcrumbs + off-screen Enemy Forgery mutation.
* Implement `/src/core/shop/speculator_shop.gd` and the `480x270` Shop Alcove UI:
  * Patrol-pause alcove trigger (blocking camp/rest actions).
  * Finite Salvage purchasing + OpSec Intel discount toggles (writing to `sold_intel_flags`).
  * Once-per-visit **d20 Haggle** wired to `d20_resolver.gd` (`CLEAN_SUCCESS` discount, `COSTLY_SUCCESS` camp-leak interest, `HARD_FAIL` item lock).
* **Acceptance Test (GUT):** Verify purchasing with OpSec Intel writes to the floor rumor graph; verify a `HARD_FAIL` haggle locks the target item until `current_tier` increments.

### Phase 5: Blackout Camp Loop, District Wagers & Story Escalation
* Implement 3-Shift Camp UI: Posture toggle, Watch Roster (`SLEEP`/`LIGHT_DOZE`/`PAIRED_WATCH`/`SOLO_WATCH`), Friction Log Debrief resolver, and 1-click Codebook swaps (Cycle, Authorship drag-and-drop, Full Wipe, `Coin Memory`).
* Wire `Camp Noise`, `Room Exposure`, and any `sold_intel_flags` leaked at the Speculator Shop into post-camp doorway/ambush state on the next exploration turn.
* Implement **District Wager** tracking and **Shop Tier Escalation**:
  * Evaluate active wager conditions against the deterministic event logger on district completion/Avatar defeat (granting contraband rewards on win or applying tool/Doubt forfeits on loss).
  * Escalate `SpeculatorShopState.current_tier` (`1 -> 2 -> 3`) on Avatar/Anchor milestones and inject `fallout_stock_ids` if an unrecruited lead dies off-screen.
* **Acceptance Test (GUT):** Verify winning a no-rotation wager unlocks reward stock; verify losing a wager applies forfeit; verify defeating an Avatar increments shop tier and unlocks Tier 2 items + clears prior haggle locks.

### Phase 6: World, Setting & Content Injection
* Populate `/docs/WORLD_BIBLE.md` and replace placeholder `/data/*.json` files with final Tampion lore, named Dialect Decks, Aseprite spritesheets, sensory gear, The Factor's full tiered contraband catalog, NPC OpSec encounters, and multi-phase Avatar bosses.