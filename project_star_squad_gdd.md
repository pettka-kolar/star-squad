---
doc_type: game_design_document
project_name: Project Star Squad (Working Title)
version: 1.1
status: locked_core_design
target_audience: Kids / Family (ages ~8-12)
recommended_engine: Godot 4 (2D)
asset_pipeline: AI-assisted rapid 2D (static portraits, token pogs, top-down tiles, synth audio)
last_updated: 2026-11-29
---

# Project Star Squad — Game Design Document (v1.1)

## 1. Executive Summary & Design Pillars

**High Concept:** A vibrant, kid-friendly tactical roguelite inspired by classic *X-COM*, combining real-time global base management with turn-based, board-game-style tile-exploration missions and a persistent roster of heroes and ace pilots.

**Aesthetic & Tone:** Saturday-morning sci-fi adventure—bright colors, bold silhouettes, expressive over-the-top alien gadgets, and playful humor backed by a clear sense of planetary stakes.

**Target Pacing:**
* **Single Mission:** 3–5 minutes (5–20 tile challenges).
* **Full Campaign Run:** 25–30 missions (~2–3 hours), supporting multi-run replayability across difficulty tiers and discoverable endings.

**Design Pillars:**
1. **Readable Tactics, Zero Friction:** Pure player-paced mission puzzles with explicit odds and minimal inventory micromanagement.
2. **Persistent Heroes:** Soldiers and pilots retain progression across runs without permanent character death.
3. **Emergent Victory Paths:** Fight the invaders directly, exhaust them into retreating, or decode their language for peace using the same core systems.

---

## 2. System Invariants & Hard Constraints (AI Implementation Guardrails)

Any implementation, content generation, or feature extension **MUST** obey these strict rules:

* **NO Enemy Turn in Missions:** Tactical missions are strictly player-paced tile selection. Do not implement enemy AI pathing, turn timers, or reaction fire.
* **NO Field Healing or Non-Challenge Skills:** Every soldier skill must directly resolve a tile challenge. Do not create healing, passive aura, or buff-only mission skills. HP recovers strictly in Base Medbays.
* **NO Base Defense Raids:** Player bases are untouchable and cannot be attacked or destroyed by extraterrestrials (ETs).
* **NO Permanent Character Death:** Dropping to `0 HP` (soldier in mission, or pilot in destroyed fighter) removes the unit for the remainder of the current run only; they return healthy in subsequent runs.
* **NO Manual Item Transfers Between Bases:** Storage, resources, credits, weapons, armor, consumables, scientists, and technicians are strictly global. Only Soldiers, Pilots, Fighters, and Transports are base-bound.
* **NO Softlocked Mission Grids:** Procedural mission maps must guarantee at least 2 distinct paths from the Start Tile to the Objective Tile.
* **Multi-Approach Challenges:** Every tile challenge must accept solutions from multiple attributes/roles so any 3-soldier squad has viable tactical options.
* **Binary Alien Tech + Auto-Liquidation:** Alien Tech items are tracked as boolean unlocks (`obtained` / `unobtained`) per run. Any duplicate recovery automatically converts into Credits at mission debrief.

---

## 3. Core Game Loops

### Loop A: Tactical Missions (Turn-Based Tile Exploration)
1. **Deploy:** A base-bound Transport delivers up to 3 base-bound Soldiers to a mission site.
2. **Initialize Map:** Generate a top-down grid of typed tiles (5x5 to 8x8). Exactly 1 Start Tile begins cleared.
3. **Visibility & Navigation:**
   * Only tiles orthogonally adjacent to at least one cleared tile are visible.
   * A HUD **Directional Radar Ping** shows the approximate compass bearing toward the Objective Tile.
4. **Select & Enter:** Player selects any active squad soldier to enter an adjacent uncleared tile, revealing its challenge.
5. **Resolve Challenge:** Player chooses 1 of the soldier's up to 4 equipped skills. Exact success probability is shown prior to confirmation.
   * **On Success:** Tile becomes cleared, reveals newly adjacent tiles, and grants any tile-level rewards or victory-meter progress.
   * **On Failure:** Selected soldier loses HP. The tile remains uncleared with the **exact same challenge** intact. Any soldier (including the same one) may retry it or route around it. All soldiers gain a `+10%` **Analyzed** bonus on subsequent attempts against that specific tile.
6. **Exit Conditions:**
   * **Victory:** Clearing the Objective Tile completes the mission, awarding full XP, crafting resources, Alien Tech unlocks (or duplicate Credits), and Geoscape progress.
   * **Retreat (Available Anytime):** Removes the mission from the globe. Soldiers keep partial XP strictly proportional to tiles already cleared. The ET completes its Geoscape objective unopposed.
   * **Squad Wipe:** All deployed soldiers reach `0 HP` (knocked out for current run); mission fails and ET completes its goal.

### Loop B: Management Phase (Real-Time Geoscape & Base Ops)
1. **Time Control:** Low-detail real Earth globe running in real time with `Pause`, `1x`, `2x`, and `4x` speed settings. Auto-pauses on UFO detection, research breakthrough, mission arrival, or Crisis Forecast alerts.
2. **Detection & Interception:** ET vehicles spawn periodically with assigned goals. Bases reveal ETs within radar radius. Base-bound Fighters (crewed by base-bound Pilots) intercept ETs via interception skill checks.
3. **Mission Dispatch:** Landed/crashed ETs and special events create globe markers. Base-bound Transports deploy squads from regional bases.
4. **Base Operations:** Construct facilities, allocate global Scientists to research, assign global Technicians to manufacturing, equip/train soldiers and pilots, and assign wounded units to Medbay recovery.

### Loop C: Persistent Runs (Roguelite Meta-Loop)
1. **Run Start:** Player selects a difficulty tier (`Cadet`, `Commander`, `Hero`, `Legend`).
2. **State Carry-Over:**
   * **Persists Across Runs:** Soldier and Pilot rosters, XP, Attributes (`1` to `24`), and Learned Skills.
   * **Resets Every Run:** Globe state, Alien Control, hidden victory meters, Bases, Facilities, Research progress, Binary Alien Tech unlocks, Credits, Crafting Resources, Weapons, Armor, Consumables, and Craft.
3. **Consumable Gating:** Veteran skills that require advanced consumables remain visible in loadouts but are locked (`unavailable`) until the required consumable is re-researched and manufactured in the current run.

---

## 4. Tactical Mission Specifications

### 4.1 Map Generation Rules
* **Dimensions:** `5x5` (Crashed Scout) up to `8x8` (Alien Outpost / Mothership Finale).
* **Topology:** Must contain at least 2 independent connected paths from Start Tile to Objective Tile.
* **Optional Risk-Reward Tiles:** Each map spawns 1–3 optional **Loot Cache** tiles off the shortest path to create HP/consumable push-your-luck decisions.

### 4.2 Tile Types & Multi-Approach Matrix

| `tile_type_id` | Display Name | Example Challenges | Valid Attributes | Victory-Path Side Effects |
| :--- | :--- | :--- | :--- | :--- |
| `terrain` | Open / Terrain | Acid Puddle, Collapsed Bridge, Ambush Drone | `reflex`, `brawn`, `aim`, `tactics` | Standard clearance |
| `alien_guard` | Alien Guard | Laser Turret, Alien Patrol, Shield Brute | `brawn`, `reflex`, `aim`, `tech`, `tactics`, `charm` | Jamming adds `war_exhaustion`; De-escalation adds `diplomatic_trust` |
| `alien_tech` | Alien Tech | Forcefield Door, Jamming Beacon, Security Drone | `tech`, `brawn` (+consumable), `reflex`, `tactics` | Hacking adds bonus data / `war_exhaustion` |
| `contact_zone` | Contact Zone | Alien Envoy, Curious Critter, Comm Relay | `charm`, `tactics`, `tech`, `reflex`, `aim` | Non-lethal resolution adds `diplomatic_trust`; Drive-off adds `war_exhaustion` |
| `loot_cache` | Loot Cache (Optional) | Trapped Supply Pod, Encrypted Vault | `tech`, `brawn`, `reflex`, `tactics` | Grants bonus Resources, Alien Tech, or Credits |
| `objective` | Objective | UFO Bridge, Outpost Core, Peace Beacon | Multi-approach finale (Combat, Sabotage, or Parley) | Wins mission and advances chosen victory path |

### 4.3 Challenge Resolution Formula (Tunable Baseline)

Display probability explicitly on every skill button, color-coded as Green ($80\%$ or higher), Yellow ($50\%$ to $79\%$), and Red (below $50\%$). Tag optimal counters with a **"Great Match!"** badge.

$$P_{\text{success}} = \text{Clamp}\Big(0.10,\ 0.98,\ 0.40 + (0.03 \times \text{Attr}) + \text{SkillBonus} + \text{GearBonus} + \text{RetryBonus} - \text{ChallengeDiff}\Big)$$

* **$\text{Attr}$:** Relevant soldier attribute value (or average of two attributes for hybrid skills), range `1` to `24`.
* **$\text{RetryBonus}$:** $0.00$ on first attempt; $+0.10$ (`Analyzed`) on subsequent attempts against the same uncleared tile.
* **$\text{ChallengeDiff}$:** Scaled by mission tier and selected run difficulty tier.

### 4.4 Special Mission Types

| `mission_type_id` | Trigger Source | Key Gameplay Effect |
| :--- | :--- | :--- |
| `crashed_ufo` | Interception Critical Success | Smaller/easier grid; damaged loot + Alien Tech unlocks |
| `landed_ufo` | ET `harvest` / `scout` landing | Standard grid; intact resources and Alien Tech |
| `city_crisis` | ET `raid` landing | High stakes; major `alien_control` reduction on win, major spike if ignored/aborted |
| `alien_outpost` | ET `construct_outpost` completion | Large grid; clearing halts regional `alien_control` drain and heavily boosts `war_exhaustion` |
| `peace_summit` | Diplomacy research + `diplomatic_trust` threshold | Non-lethal / communication-focused grid; winning triggers **Diplomatic Victory** |
| `mothership_finale` | Endgame Military research chain | Large multi-objective finale; winning triggers **Military Victory** |

---

## 5. Personnel, Roles, Attributes & Skills

### 5.1 Soldier Attributes (Range: 1–24)

| Category | `attribute_id` | Display Name | Primary Function |
| :--- | :--- | :--- | :--- |
| Physical | `brawn` | Brawn | Heavy weapons, breaching, explosives, max HP scaling |
| Physical | `aim` | Aim | Precision strikes, turret takedowns, weak-point targeting |
| Physical | `reflex` | Reflex | Close-quarters blitzes, trap evasion, high-speed traversal |
| Mental | `tech` | Tech | Hacking consoles, disabling forcefields/drones, EMP jamming |
| Mental | `tactics` | Tactics | Ambush counters, trap disarming, flanking setups, signal analysis |
| Mental | `charm` | Charm | Alien parley, patrol bluffing, de-escalation, linguistic decoding |

### 5.2 Scoped-Down Overlapping Squad Roles (Soft Archetypes)
Roles define starting attribute distributions and readable UI badges. They do **not** lock skill learning—any soldier meeting a skill's attribute prerequisites can learn it.

| `role_id` | Display Name | Primary Attributes | Cross-Role Overlap |
| :--- | :--- | :--- | :--- |
| `assault` | Assault | `brawn` + `reflex` | Shares `reflex` with Sniper |
| `sniper` | Sniper | `aim` + `reflex` | Shares `reflex` with Assault |
| `tech` | Tech | `tech` + `tactics` | Shares `tactics` with Envoy |
| `envoy` | Envoy | `charm` + `tactics` | Shares `tactics` with Tech |

### 5.3 Progression, Skills & Consumables
* **XP Sources:** Mission completion (full XP), mission retreat (partial XP for cleared tiles only), and passive Geoscape hourly XP while assigned to a Base **Training Gym**.
* **Attribute Upgrade Cost (Non-Linear):**
  $$\text{XP}_{\text{attr}} = \text{Round}\Big(20 \times \text{CurrentLevel}^{1.4}\Big)$$
* **Skill Learning:** One-time XP cost scaled by skill complexity tier (`Basic`, `Advanced`, `Master`), gated by minimum attribute thresholds.
* **Active Loadout:** Max **4 equipped skills** per soldier. All skills must be challenge-resolution actions.
* **Consumable Charges:** Skills requiring a consumable hold up to **3 charges** per mission. Charges **auto-refill** from global Storage after each mission (UI warns if global stock is insufficient).
* **Weapons & Armor:** Equip from global Storage; grant passive max HP bonuses, failed-check damage reduction, or flat bonuses to matching skill categories.
* **Recovery:** Wounded soldiers assigned to a Base **Medbay** regenerate HP per Geoscape hour.

### 5.4 Pilots & Air Interception
* **Persistence:** Pilots persist across runs identically to soldiers (XP, Attributes, Skills).
* **Pilot Attributes (Range: 1–24):**
  * `gunnery` (weapon accuracy and burst output)
  * `evasion` (dodging ET return fire)
  * `systems` (shields, radar lock, electronic jamming)
* **Interception Flow:** Triggered when a base-bound Fighter intercepts an ET on the globe. Resolved via a modal challenge using Fighter weapon/module stats modified by Pilot attributes and skills (e.g., *Barrel Roll*, *EMP Lock*, *Overcharge Laser*):
  * **Critical Success:** ET is **Crash-Landed** (spawns `crashed_ufo` mission).
  * **Standard Success:** ET is **Destroyed** (instant salvage + `war_exhaustion` gain; no ground mission).
  * **Failure:** Fighter takes HP damage (repairs at base over time). If Fighter hits `0 HP`, the Fighter is destroyed and the Pilot is **knocked out for the remainder of the current run**.

---

## 6. Geoscape, Bases, Research & Manufacturing

### 6.1 Locality Matrix

| Entity / Resource | Scope | Notes |
| :--- | :--- | :--- |
| Soldiers, Pilots | Base-bound | Operate from assigned base; require manual transfer if relocating |
| Fighters, Transports | Base-bound | Launch interceptions/missions within operational range of home base |
| Scientists, Technicians | Global | Assigned freely to shared Research and Manufacturing queues |
| Credits, Crafting Resources | Global | Shared across all bases |
| Weapons, Armor, Consumables | Global | Stored in shared global pool; auto-refills soldier charges |
| Research & Alien Tech Unlocks | Global | Shared across all bases |

### 6.2 Base Facilities
* **Starting Base:** Begins with `soldier_quarters`, `pilot_hangar` (1 Fighter + 1 Transport), `research_lab`, `workshop`, `storage`, and `radar_array`.
* **New Bases (Built on Continents):** Begin with `soldier_quarters` and `storage` only.
* **Buildable Facilities:** `pilot_hangar`, `radar_array`, `training_gym` (passive soldier/pilot XP), `medbay` (HP recovery), `research_lab` (increases Scientist capacity), `workshop` (increases Technician capacity), `soldier_quarters`, `storage`. Constructed using Credits, Terran Resources, and real-time build hours.

### 6.3 Extraterrestrial (ET) Vehicles & Goals
ET craft enter Earth airspace randomly and pursue 1 of 5 goals:
1. `scout`: Surveys region; minor `alien_control` increase if ignored.
2. `harvest`: Lands on continent; spawns `landed_ufo` mission.
3. `propaganda`: Broadcasts over continent; moderate `alien_control` increase if not intercepted.
4. `construct_outpost`: Lands to build an installation; spawns `alien_outpost` mission if unstopped.
5. `raid`: Attacks a population center; spawns `city_crisis` mission with heavy `alien_control` penalty if ignored.

### 6.4 Research System (Probabilistic Hourly Breakthrough)
* **Prerequisites:** Prior researched technologies and/or binary Alien Tech unlocks (`obtained == true`).
* **Breakthrough Roll:** Evaluated once per in-game hour per active project. Scales **non-linearly** with allocated Scientists and **linearly** with total hours spent on the project:

$$P_{\text{hourly}} = \text{Clamp}\left(0.00,\ 1.00,\ \frac{\text{Scientists}^{0.7} \times (1 + 0.05 \times \text{HoursSpent})}{\text{TechComplexity}}\right)$$

* **Player-Facing UI:** Translate $P_{\text{hourly}}$ into qualitative tiers (`Low`, `Good`, `High`, `Imminent`) to keep the interface kid-friendly.

### 6.5 Manufacturing System
* **Prerequisites:** Required technology unlocked + sufficient Credits and Crafting Resources.
* **Progress:** Advances linearly per in-game hour proportional to allocated Technicians. Finished items/craft enter global Storage (or selected base Hangar for vehicles).

---

## 7. Economy & Resource Architecture

Every crafting resource follows a **2 Structural Tiers + 1 Energy Resource** mirror across Terran and Alien factions, with distinct color and icon silhouettes:

| `resource_id` | Display Name | Side & Tier | Visual Identity | Primary Crafting Uses |
| :--- | :--- | :--- | :--- | :--- |
| `credits` | Credits | Currency | Gold Coin | Upkeep, hiring, base construction, project funding |
| `steelite` | Steelite | Terran — Structural T1 | Cool Gray Girder | Basic facilities, starter gear, standard fighters |
| `titan_alloy` | Titan-Alloy | Terran — Structural T2 | Cobalt Shield Plate | Advanced facilities, heavy armor, upgraded fighters |
| `volt_cells` | Volt-Cells | Terran — Energy | Bright Yellow Battery | Basic consumables, radar arrays, laser charges |
| `xeno_shell` | Xeno-Shell | Alien — Structural T1 | Emerald Chitin Plate | Hybrid armor, specialized tactical gadgets |
| `star_crystal` | Star-Crystal | Alien — Structural T2 | Magenta Prism | Endgame weapons, elite fighters, Mothership gear |
| `plasma_core` | Plasma-Core | Alien — Energy | Cyan Glowing Orb | High-tier consumables, plasma gear, translator cores |

**Income & Alien Tech Liquidation:**
* **Periodic Funding:** Continents pay Credits on regular funding cycles. Rising `alien_control` directly reduces continental funding payouts.
* **Binary Alien Tech Unlocks:** First recovery of a specific Alien Tech item flags `obtained = true` for the run. Every subsequent recovery of that same item auto-sells at mission debrief, converting directly into `credits` as an economic buffer.

---

## 8. Victory, Loss & Crisis Forecast Rules

### 8.1 Three Victory Conditions (Shared Systems)

| Victory Path | Visibility | Tracking Metric | Trigger Mechanism |
| :--- | :--- | :--- | :--- |
| **Military** | Visible from start | Tech tree milestones | Research alien coordinates -> build assault craft -> win `mothership_finale` |
| **Harassment / Deterrence** | Hidden (hints at 30%) | `war_exhaustion` (`0` to `100`) | Shoot down UFOs, clear Outposts, use Tech/Jamming skills in missions; reaching `100` forces alien retreat |
| **Diplomatic** | Hidden (unlocks via Linguistics) | `diplomatic_trust` (`0` to `100`) | Research Alien Linguistics -> resolve Contact Zones/Guards non-lethally via Charm/Tech -> win `peace_summit` |

### 8.2 Three Loss Conditions & Early-Warning ("Crisis Forecast")

**Defeat Triggers:**
1. `alien_control >= 100`.
2. **Bankruptcy:** `credits < 0` with negative projected net cycle income and no viable liquidation path.
3. **Zero Active Soldiers:** All roster soldiers are knocked out for the run and player cannot afford to recruit a replacement.

**Crisis Forecast Guardrails:**
* **Yellow Warning:** Triggered when `alien_control >= 70`, projected next funding cycle is net-negative, or active roster drops to 3 or fewer soldiers.
* **Red Emergency ("Critical Point"):** Triggered when a death spiral is mathematically imminent (e.g., `alien_control >= 85` with zero operational fighters, or imminent bankruptcy with zero surplus). Displays a clear, encouraging **"Start New Run with Your Veterans"** action so players never waste time in an unwinnable run.

---

## 9. Difficulty Tiers & Meta-Scaling

| `difficulty_id` | Display Name | Challenge Diff Mod | Geoscape / ET Modifiers |
| :--- | :--- | :--- | :--- |
| `cadet` | Cadet | $+0\%$ | Baseline ET spawn rate, generous starting Credits |
| `commander` | Commander | $+10\%$ | Faster ET goal timers, tougher ET interceptors |
| `hero` | Hero | $+20\%$ | Earlier Outpost/Raid spawns, tighter continental funding |
| `legend` | Legend | $+30\%$ | Aggressive `alien_control` scaling, elite challenge variants |

---

## 10. Data Architecture & UI Surfaces

### 10.1 Save State Partitioning
Separate save serialization cleanly into two root objects to enforce roguelite persistence without bugs:
* **`PersistentProfile` (survives run resets):** `soldiers[]`, `pilots[]`, `unlocked_difficulties[]`, `discovered_endings[]`.
* **`ActiveRunState` (wiped on new run):** `difficulty_id`, `geoscape_time_hours`, `alien_control`, `war_exhaustion`, `diplomatic_trust`, `credits`, `resources{}`, `alien_tech_unlocked{}`, `research_state{}`, `manufacturing_queue[]`, `global_storage{}`, `bases[]`, `active_ets[]`, `active_missions[]`, `knocked_out_unit_ids[]`.

### 10.2 Core UI Screens (4 Surfaces Total)
1. **Geoscape Globe:** Real-time Earth map, speed controls, Crisis Forecast banner, ET/mission/base pins.
2. **Base Manager:** Tabbed workspace for Facilities, Research Lab, Workshop, and Roster/Loadout (Soldiers, Pilots, Craft).
3. **Tactical Tile Grid:** Top-down grid, adjacent visibility mask, Directional Radar Ping, 3-soldier selector bar, challenge & skill probability overlay, Retreat button.
4. **Interception Modal:** Compact pop-up over Geoscape displaying Fighter vs. ET stats, Pilot skill selection, and interception outcome.

---

## 11. Next Content Milestones (TBD Data Tables)
The following modular JSON/CSV tables are intentionally left for the next iteration phase:
1. `skills.json`: Starter 16 challenge-only soldier skills (across `assault`, `sniper`, `tech`, `envoy`) + pilot interception skills.
2. `challenges.json`: Concrete challenge pool per `tile_type_id` with attribute tags, base difficulty, HP penalty, and victory-meter deltas.
3. `tech_tree.json`: Node graph linking prerequisites, binary Alien Tech unlocks, complexity values, and the 3 victory paths.
4. `gear_and_consumables.json`: Weapons, armor, fighter modules, and 3-charge skill consumables with crafting recipes.