# WORLD BIBLE — TAMPION & THE UNCLAIMED ASSIZE

> **Status:** Canonical Setting & Narrative Reference (Phase 6 Content Injection).  
> **Engine Rule:** Core simulation logic in `/src/core/` must remain decoupled from this document and load all strings, Dialect Decks, enemy profiles, and shop stock from `/data/*.json`.

---

## 1. Cosmology: Dead Gods & The Unclaimed Assize

The old gods of this world were never personalities on golden thrones—they were **load-bearing civic axioms**, four cosmic instruments that kept mortal perception, language, identity, and bodily boundaries calibrated. Centuries ago, they starved, fractured, and died. Their minds are gone, *but* their machinery still runs on blind mechanical inertia, leaking eldritch residue into anyone desperate enough to graft it.

### The Sealed City: **Tampion** *(The Plugged Borough)*
Tampion is a terraced, fog-choked canal-and-customs city built around twelve flood-locks, bronze belfries, and municipal probate vaults. To force a dead axiom back into living flesh, an Avatar cannot ascend in private—divinity is built out of **collective mortal perception (Sight) and binding liturgy (Sound)**.

To pull it off, **Pelagia Quoin (The Parhelion)** slammed Tampion's canal locks shut—literally plugging the borough from the outside—and ignited **The Unclaimed Assize**, turning the entire city into a pressurized crucible of witnesses. Because the gods are dead, the machinery checks only **Weight, Liturgy, and Witnesses**, not bloodlines. Anyone trapped inside the walls can kill the host, steal their anchors, and hijack the ascension.

### The Four Dead Gods *(The Uncalibrated Instruments)*

| Dead God | Street Epithet | What Broke When It Died | Dominant Monster Type |
|---|---|---|---|
| **The Reticle** | *The Dead Datum* | Reality lost its fixed crosshair; unwitnessed matter slips sideways out of solid physics. | **Slips** *(Stalkers)* — solid and killable only while mortal Gaze pins them. |
| **The Diapason** | *The Broken Pitch* | Spoken words lost their dampener; repeated commands ring like struck bronze liturgy. | **Bell-Ears** *(Listeners)* — blind constructs that log and interrupt repeated Shouts. |
| **The Counterfoil** | *The Blank Stub* | Souls lost their unforgeable probate stubs; empty divine shells hunt living biographies. | **Stub-Walkers** *(Mimics)* — harvest voices, camp arguments, and names to replace you. |
| **The Selvage** | *The Unhemmed Seam* | Flesh stopped staying hemmed off from metal, glass, stone, and rival creatures. | **Grafts** — stitched abominations and Avatars carrying dead-god organs. |

### The Fifth Throne: **The Tare** *(The Uncounted Weight)*
In municipal trade, the *tare* is the weight of the empty crate subtracted from the scale before goods are measured. If the failed test-vessel **Joram Dredge** jams his residue-rejecting body into the Assize, he does not claim an existing throne—he forces the machinery to stamp a **Fifth Throne** representing the right to exist **unobserved, unnamed, unaudited, and un-stitched**.

### Why Survivors Use Codebooks
Inside Tampion, plain speech is ritual fuel. Rotating throwaway slang, flashing silent Hand Signs, and burning single-use Passphrases at Blackout Camps is **ritual hygiene**—preventing the city from indexing your voice or turning your tactics into predictable liturgy.

---

## 2. The Four Rival Avatars

Every Avatar carries a **three-layer identity** tied directly to gameplay:
* **Street-Name:** Safe to use in scavenger dialogue and camp debriefs without spiking Exposure.
* **Liturgy Title:** Carved into shrines and Ritual Anchors; identifies their Vacant Throne.
* **Mortal Name:** Buried in redacted probate files; speaking it aloud during their boss fight unlocks a **d20 Naming Disruption** that forces them to flinch or drop an active phase.

### 1. The Parhelion *(The Reticle — Glass Belfry)*
* **Mortal Name:** Pelagia Quoin *(Former Chief Lens-Grinder)* | **Street-Name:** *Dry-Lid*
* **Silhouette:** Tall, rigid frame encased in hinged brass lantern-shutters and cracked silvered glass; a blinding sodium furnace burns inside her open ribcage.
* **Agenda:** She locked Tampion's gates to force every surviving pair of eyes onto the Belfry spire simultaneously.
* **Combat Twist:** Sweeping spotlight beams force party Hand Signs to `BROAD`. Staring directly at her spikes `TUNNEL_VISION` and blinds the watcher—forcing players to bounce Gaze locks off `TILE_MIRROR` walls.
* **Ritual Anchor:** **The Unblinking Shutter** *(controls Obol/Tampion's master light cones)*.

### 2. The Cast-Tongue *(The Diapason — Chiming Canals)*
* **Mortal Name:** Nikodem Gudgeon *(Former Bell-Founder & Choir-Warden)* | **Street-Name:** *Copper-Gullet*
* **Silhouette:** Bloated, eyeless bronze diving-bell bolted straight onto his collarbones, dragging iron bell-ropes across flooded flagstones.
* **Agenda:** Flooding Tampion with relentless chimes to flip the Assize from a *seen* god to a *heard* god.
* **Combat Twist:** Blind and immune to Gaze pinning. Every 3rd turn he tolls his own torso, drowning out all Shouts while his constructs replay your party's **Burned Shouts** from earlier on the floor.
* **Ritual Anchor:** **The Lead Clapper** *(tunes or silences the city's acoustic resonance)*.

### 3. The Red Indenture *(The Counterfoil — Tally-Vaults)*
* **Mortal Name:** Ottilie Raddle *(Former Bailiff of Probate)* | **Street-Name:** *Wax-Teeth*
* **Silhouette:** Gaunt figure riding behind a rolling brass teller's grate, stitched with crimson wax seals, iron receipt spikes, and clicking brass voice-boxes.
* **Agenda:** Auditing trapped citizens' true names and debts to legally foreclose on the Vacant Throne.
* **Combat Twist:** Weaponizes your run's OpSec leaks. Can spend a turn to **Subpoena a Passphrase** (forcing a d20 Risk Check or tearing a slip off your strip) and issues fake shouts in *any* party member's voice.
* **Ritual Anchor:** **The Wax Charter** *(the binding municipal roll of true names)*.

### 4. The Overgraft *(The Selvage — Sunken Cisterns)*
* **Mortal Name:** Pankraz Caul *(Former Lazaretto Embalmer)* | **Street-Name:** *Four-Elbows*
* **Silhouette:** Four-armed figure in wet black oilcloth gliding silently on iron stilts; rows of stitched Slip eyes and severed Bell-Ear lobes line his forearms.
* **Agenda:** Harvesting organs from rival Avatars and monsters to stitch together a composite god.
* **Combat Twist:** Fights in pitch blackout and swaps sensory sets between turns—flipping between Stalker behavior (must be Watched) and Listener behavior (punishes Shouts).
* **Ritual Anchor:** **The Wet Suture** *(lets a mortal hold divine residue without dissolving)*.

---

## 3. Interconnected Districts (Top-Down `480x270` Pixel Zones)

All five districts loop into one another via sluice gates, cable-lifts, dumbwaiters, and drainage shafts, driven by six shared LDtk tile flags (`TILE_FOG`, `TILE_WATER`, `TILE_TUBE_LINK`, `TILE_DAMP_WALL`, `TILE_BEAM_SWEEP`, `TILE_MIRROR`).

| District | Dominant Avatar | Environmental Sight/Sound Hazard | Blackout Camp Spots |
|---|---|---|---|
| **0. The Dry Sluices** *(Entry Hub)* | Contested *(Scouts & NPCs)* | `TILE_FOG` shrinks Gaze range; hollow canal arches carry `SPRINT` ripples 2 rooms farther. | **Lock-Keeper's Booth** *(soundproof, leaks stove light)*; **Dry Culvert** *(light-tight, open at both ends)*. |
| **1. The Chiming Canals** *(East Ward)* | **The Cast-Tongue** | **Toll Cycle** every 6 steps / 3 combat turns drowns out Shouts; `TILE_WATER` makes `CREEP` noisy. | **Sand-Casting Pit** *(halves Camp Noise, ceiling Stalker grates)*; **Residual Furnace Flue** *(warm without stove, dry ash coughing)*. |
| **2. The Tally-Vaults** *(North Ward)* | **The Red Indenture** | `TILE_TUBE_LINK` mirrors Shouts into adjacent rooms; 1-tile bookcase mazes break sightlines; dry paper floors. | **Censor's Strongroom** *(zero Mimic eavesdropping, shrieking vault door on exit)*; **Sorting Loft** *(free scouting intel, strict Cold Camp)*. |
| **3. The Sunken Cisterns** *(Deep Ward)* | **The Overgraft** | Pitch blackout (1-tile sight without `LAMP_SWEEP`); `TILE_DAMP_WALL` smears Chalk marks over time. | **Dry Linen Closet** *(`+2` triage, cramped walls build `TUNNEL_VISION`)*; **Cistern Catwalk Cage** *(safe `SOLO_WATCH`, freezing drafts)*. |
| **4. The Glass Belfry** *(Central Crucible)* | **The Parhelion** | `TILE_BEAM_SWEEP` forces Hand Signs to `BROAD`; `TILE_MIRROR` bounces Gaze 90 degrees and reveals Mimic lag. | **The Shutter-Room** *(clockwork roar masks 100% Camp Noise, degrades `SLEEP`)*; **Blind Confessional** *(only dark room, single choke point)*. |

---

## 4. The Five Playable Protagonists

Pick one to control directly as `PROTAGONIST`. The other four remain live actors moving through Tampion—recruitable into your 3-person squad, available for intel trades, or rival claimants at the Belfry.

| Character | Aligned Throne | Dialect Deck | Stress Profile & Upside | Autonomous Silent AI |
|---|---|---|---|---|
| **Tessa Vernier** *(Triangulator / Scout)* | **The Reticle** *(Sight)* | *Bench-Mark Cant* | `TUNNEL_VISION` *(ignores `TIGHT` signs / unbreakable Slip pin + `+4` focus d20)* | **Overwatch:** Refuses to drop Gaze on Slips; suppresses flanks. |
| **Milos Ferrule** *(Bell-Tuner)* | **The Diapason** *(Sound)* | *Foundry Taps* *(slower Listener burn)* | `JUMPY_EYES` *(snaps to noise / auto-detects hidden Listeners + `+3` ambush d20)* | **Counter-Beat:** Holds turn to interrupt audio attacks & Toll Cycles. |
| **Clara Wicket** *(Probate Censor)* | **The Counterfoil** *(Proof)* | *Chancery Sign* *(harder-to-read `TIGHT` signs)* | `MANDATORY_VERIFICATION` & `BLUFF_REFUSAL` *(burns Gaze to check shouts / auto-rejects Mimics + `+3` lies)* | **Audit & Screen:** Body-blocks enemy sightlines to hide Hand Signs. |
| **Bettina Welt** *(Lazaretto Courier)* | **The Selvage** *(Flesh)* | *Ward-Triage Cant* *(`+2` `BLIND_TOUCH`)* | `BROKEN_NOISE` *(leaks whispers / passively reveals enemy phase thresholds)* | **Devoted Vanguard:** Intercepts flank ambushes targeting `PROTAGONIST`. |
| **Joram Dredge** *(Failed Test-Vessel)* | **The Tare** *(5th Throne)* | *Dredger's Argot* *(dirty `INVERT` bluffs)* | **Static Dropouts** *(shouts occasionally act as `PENCIL_FOG` / `+2` on all d20 gambles, starts with 1 Anchor Weight)* | **Opportunist:** Prioritizes survival, scavenging, and grabbing Anchors. |

### The Five Dry Sluices Openings (Shared Zone 0 LDtk Map)
All five openings occur in the first hour after the locks slam shut, pair the protagonist with one tutorial partner, and converge at **The Lock-Keeper's Crossroads** for the first forced 1-Shift Blackout Camp:
1. **Tessa (*"The Broken Transit"* — North Watch-Gate):** Teaches Doorway Scouting, `LAMP_SWEEP`, Brass Plumb-Mirror Gaze bouncing, and Forged Chalk. Partner: **Milos**.
2. **Milos (*"Dead Resonance"* — East Flood-Weir):** Teaches `TILE_WATER` footing, d20 Push Your Luck, Listener burn thresholds, and Toll Turns. Partner: **Clara**.
3. **Clara (*"The Torn Stub"* — Customhouse Culvert):** Teaches Stub-Walker voice traps, Passphrase Slips, `TIGHT` Hand Signs, and `MANDATORY_VERIFICATION`. Partner: **Joram**.
4. **Bettina (*"Wet Thread"* — Lazaretto Drain):** Teaches pitch darkness, `BLIND_TOUCH` scavenging, Silent AI intercepts, and `BROKEN_NOISE` tells. Partner: **Tessa**.
5. **Joram (*"The Uncounted Body"* — Ash-Silt Sump):** Teaches d20 gambles, `INVERT` Bluff Keys against a `2+1` ambush, and `PENCIL_FOG` glance previews. Partner: **Bettina**.

---

## 5. Recruitable Side Companions (Rule-Breakers)

Side companions do not compete for the throne. Each has a grounded or bizarre personal goal and breaks one core system rule at a distinct cost:

1. **Ferdy Plinth** *(Chiming Canals — Petty Pensioner):* Wants to pry a stamped brass audit-fork off Nikodem's belt to file a pension grievance. Uses **bird-whistle Shouts** (3 safe uses before Listeners adapt), *but* rants loudly at camp (`+1 Camp Noise`).
2. **Veda Kip** *(Tally-Vaults — Real-Estate Shark):* Wants Pelagia Quoin's thumbprint on a forged salvage deed. **"Cooks the Docket"** once per room/fight to reroll a failed d20 or downgrade a Natural 1, *but* tracks **Favor Tallies** and sells you out if unpaid at camp.
3. **"Hector" (Stub #409)** *(Sluices/Vaults — Polite Mimic):* Defective Stub-Walker collecting four mundane human anchors so it can get a mail-sorting job. **Mimics Protagonist's voice** from another tile to decoy Listeners, *but* generates passive human Doubt at camp and mirrors enemies if panicked.
4. **Grist** *(Dry Sluices — Deaf Canal-Mastiff):* Adopts whoever shares dry rations. **100% immune** to Listeners, Toll Cycles, and Mimics, and **pins 2 adjacent Slips with Gaze at once**—*but* ignores all Shouts (Hand Signs and Silent AI only).
5. **Kes Brimm** *(Belfry Perimeter — Blinded Prism-Grinder):* Obsessed with grinding a blackened-glass baffle. Has **0 Gaze locks**, *but* is immune to Witness Beams and carries a **Smoked-Glass Buckler** casting a mobile 2-tile shadow cone for hidden `TIGHT` signs.
6. **Oma Gresk** *(Sunken Cisterns — Lazaretto Cook):* Gathering 3 un-rotted ingredients to cook supper for dead orderlies. Enables **full `SHUTTERED_LIGHT` Nerve recovery during pitch-black `COLD_CAMP`** via flameless quicklime stew tins, *but* food scent draws Slips faster.

---

## 6. The Factor *(The Mysterious Speculator Shop)*

An unnamed man in a bone-dry waxed oilskin coat sitting on a brass-bound sample trunk in hidden alcoves across Tampion. He has zero interest in ascending and treats the Assize as spectator sport and liquidation sale. Slips, Bell-Ears, and Stub-Walkers inexplicably ignore his lantern pool.

* **No Gold Grind — Three Payment Channels:**
  1. **Finite Salvage:** Non-respawning customs seals, lenses, and dead-god scrap found via risky scavenging.
  2. **OpSec Intel Discounts:** Discount rare gear by selling verified intel (next ward, camp spot, Dialect Deck copy)—which he resells to rivals.
  3. **District Wagers:** One optional side-bet per ward (e.g., clear a ward without rotating the Codebook) for contraband rewards or eerie forfeits.
* **Story-Driven Stock Escalation:**
  * *Tier 1 (0 Avatars Down):* Waxed chalk, earplugs, tin mirrors, starter Dialect pamphlets, Chipped Bone Die (`+2` d20).
  * *Tier 2 (1 Avatar Down):* Lead Dampener Bells, Silvered Corner-Prisms, Iron Forgery Pins, stolen Dialect Decks, spare Passphrase Slips.
  * *Tier 3 (2+ Anchors):* Bottled Blind-Spot, Counterfeit Probate Wax, Loaded Brass Die, Redacted Mortal Name Dossiers.
  * *Fallout Stock:* If an unrecruited lead dies off-screen, their signature tool appears in his trunk a floor later.
* **Once-Per-Visit d20 Haggle:** Clean success discounts the item; Costly success leaks a camp detail as interest; Hard Fail locks the item until the next Story Tier.

---

## 7. Hijacking the Apotheosis Ritual (Endgame Rules)

To hijack the Assize inside the Glass Belfry, three pillars must hold:
1. **Weight:** Carry at least **2 Claimed Ritual Anchors** *(Joram starts with 1)*. Surviving outer Avatars actively interfere during the climb.
2. **Liturgy:** Overwrite the 4 Altar Pillars inside the Witness Beam by executing all 4 Codebook slots (`HOLD`, `BREAK`, `SHIFT`, `TOOL`) cleanly. Burned slots are auto-countered until bypassed via d20 check.
3. **The Naming Turn (Final d20 Risk Check — Base `DC 18` + `2` per surviving Avatar):**
   * **Standard Leads (Tessa, Milos, Clara, Bettina):** Must break OpSec on purpose—standing in the Witness Beam with living companions locked in Gaze on them and shouting their **True Name** aloud.
   * **Joram Dredge (The Tare — Fifth Throne):** Inverts the rule—must burn all remaining Passphrases, clear Mimic voice samples, and order his squad to **turn their backs and drop Gaze** for one brutal silent round so he ascends completely unwitnessed and unnamed.
   * **The Quiet Abort (Alternative Path):** Shattering at least 2 outer Anchors unlocks destroying the Unblinking Shutter instead of ascending—collapsing the Belfry and blowing Tampion's canal gates open as battered mortals.