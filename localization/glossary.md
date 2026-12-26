# Project Star Squad — Localization Glossary & Tone Bible

## 1. Voice, Audience & Linguistic Tone
- **Target Audience:** Kids & families (ages ~8–12).
- **Aesthetic & Tone:** Vibrant Saturday-morning sci-fi adventure — upbeat, playful, crisp, and heroically encouraging.
- **English (`en`):** Punchy cartoon sci-fi vocabulary, clean short labels for UI pills, expressive humor in challenge flavor text.
- **Czech (`cs`):** Natural, idiomatic, joyful Czech with proper declension (pády), authentic word order, full 3-form plurals (`1` / `2–4` / `0, 5+`), and grammatical gender agreement (`gender:m`, `gender:f`, `gender:n`). Never write stiff literal calques or broken `(s)` fake plurals.
- **Project Default (`default`):** Live developer/WIP source strings synchronized from code and `data/*.json`.

## 2. Starter Squad Character Genders
| Soldier ID | Name | Role | Grammatical Gender (`gender`) | Czech Past-Tense Agreement Example |
| :--- | :--- | :--- | :--- | :--- |
| `rex` | Rex | Assault | `m` (masculine animate) | *Rex použil…*, *Rex je vyřazen!* |
| `nova` | Nova | Sniper | `f` (feminine) | *Nova použila…*, *Nova je vyřazena!* |
| `pip` | Pip | Tech / Envoy | `m` (masculine animate) | *Pip použil…*, *Pip je vyřazen!* |

## 3. Soldier Attributes (`msgctxt "attribute"`)
| ID | Default / EN | Czech (`cs`) | Short UI Abbr (EN / CS) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `brawn` | Brawn | Síla | BRW / SÍL | Heavy breach, explosives, max HP |
| `aim` | Aim | Muška | AIM / MUŠ | Precision shots, turret weak points |
| `reflex` | Reflex | Reflexy | RFL / RFL | Blitzes, vaults, trap evasion |
| `tech` | Tech | Technika | TCH / TCH | Disambiguated from role *Technik* & tile *Mimozemská technika* |
| `tactics` | Tactics | Taktika | TAC / TAK | Scans, ambush counters, flanking |
| `charm` | Charm | Šarm | CHM / ŠRM | Parley, bluffing, diplomacy |

## 4. Overlapping Squad Roles (`msgctxt "role"`)
| ID | Default / EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- |
| `assault` | Assault | Útočník | Frontline breacher (`brawn` + `reflex`) |
| `sniper` | Sniper | Odstřelovač | Precision recon (`aim` + `reflex`) |
| `tech` | Tech | Technik | Hacker & disruptor (`tech` + `tactics`) — uses `msgctxt "role"` |
| `envoy` | Envoy | Vyslanec | Diplomat & decoder (`charm` + `tactics`) |

## 5. Economy & Crafting Resources (`msgctxt "resource"`)
| ID | Default / EN | Czech (`cs`) | Czech Plurals / Notes |
| :--- | :--- | :--- | :--- |
| `credits` | Credits | Kredity | `1 kredit` / `2–4 kredity` / `0, 5+ kreditů` |
| `steelite` | Steelite | Ocelit | Terran Structural T1 (cool gray girder) |
| `titan_alloy` | Titan-Alloy | Titanslitina | Terran Structural T2 (cobalt shield plate) |
| `volt_cells` | Volt-Cells | Voltčlánky | Terran Energy (bright yellow battery) |
| `xeno_shell` | Xeno-Shell | Xenokrunýř | Alien Structural T1 (emerald chitin plate) |
| `star_crystal` | Star-Crystal | Hvězdný krystal | Alien Structural T2 (magenta prism) |
| `plasma_core` | Plasma-Core | Plazmové jádro | Alien Energy (cyan glowing orb) |

## 6. Tile Types (`msgctxt "tile_type"` & `msgctxt "tile_badge"`)
| Tile Type | EN Title / Badge | Czech Title / Badge (`cs`) |
| :--- | :--- | :--- |
| `start` | Drop Zone / `START` | Výsadek / `START` |
| `open_terrain` | Open Terrain / `TERRAIN` | Otevřený terén / `TERÉN` |
| `alien_guard` | Alien Guard / `GUARD` | Mimozemská stráž / `STRÁŽ` |
| `alien_tech` | Alien Tech / `TECH` | Mimozemská technika / `TECH.` |
| `contact_zone` | Contact Zone / `CONTACT` | Kontaktní zóna / `KONTAKT` |
| `loot_cache` | Loot Cache / `LOOT` | Skrýš s kořistí / `KOŘIST` |
| `objective` | Objective / `OBJ` | Cíl mise / `CÍL` |

## 7. Core Mechanics, Badges & Disambiguated Terms
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Alien Control | `mechanic` | Alien Control | Mimozemská nadvláda | Defeat meter (0–100) |
| Alien War Exhaustion | `mechanic` | Alien War Exhaustion | Vyčerpání emzáků | Deterrence victory meter |
| Diplomatic Trust | `mechanic` | Diplomatic Trust | Diplomatická důvěra | Peace victory meter |
| Analyzed Retry Bonus | `badge` | Analyzed +{bonus}% | Analýza +{bonus} % | Compact tile/card retry badge |
| Great Match Badge | `badge` | Great Match! | Skvělá volba! | Optimal skill counter tag |
| Poor Match Badge | `badge` | Poor Match | Nevhodné | Off-approach penalty warning |
| Consumable Charge | `consumable_charge` | `{count} charge` / `{count} charges` | `1 náboj` / `2–4 náboje` / `0, 5+ nábojů` | Disambiguated from `Charge` action verb |
| Charge (Action) | `action_verb` | Charge! | Útok! | Disambiguated from consumable charge |
| Tech (Role / Attr / Tile) | `role` / `attribute` / `tile_type` | Tech / Tech / Alien Tech | Technik / Technika / Mimozemská technika | Always disambiguate with `msgctxt` |

## 8. Post-Mission Debrief & Soldier Status Terms
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) (`m` / `f` / `n`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Mission MVP | `badge` | ★ MISSION MVP | ★ HRDINA MISE / ★ HRDINKA MISE / ★ HVĚZDA MISE | Awarded for highest clears (ties: XP, lowest damage) |
| Ready Status | `soldier_status` | Ready for Action | Připraven k akci / Připravena k akci / Připraveno k akci | Full HP (`hp == max_hp`) |
| Wounded Status | `soldier_status` | Wounded — Needs Medbay | Zraněný — potřebuje ošetřovnu / Zraněná — potřebuje ošetřovnu / Zraněné — potřebuje ošetřovnu | Partial HP (`0 < hp < max_hp`) |
| Knocked Out Status | `soldier_status` | Knocked Out — Returns Healthy Next Run | Vyřazený — v příští kampani se vrátí zdravý / Vyřazená — v příští kampani se vrátí zdravá / Vyřazené — v příští kampani se vrátí zdravé | `0 HP` (no permanent death) |
| New Tech Unlock | — | ✓ NEW TECH UNLOCKED | ✓ NOVÁ TECHNOLOGIE ODEMČENA | Binary Alien Tech first recovery |
| Duplicate Sold | — | ⇄ DUPLICATE SOLD | ⇄ DUPLIKÁT PRODÁN | Automatic Credit conversion |

## 9. Geoscape, Pilots, Continents, Facilities & Interception
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Pilot Vega | — | Vega | Vega | Starter ace pilot, gender: `f` (`Vega byla vyřazena…`, `Připravena`) |
| Pilot Buzz | — | Buzz | Buzz | Starter ace pilot, gender: `m` (`Buzz byl vyřazen…`, `Připraven`) |
| Gunnery | `pilot_attr` | Gunnery | Střelba | Pilot laser accuracy & burst output |
| Evasion | `pilot_attr` | Evasion | Úhyby | Dodging ET return fire |
| Systems | `pilot_attr` | Systems | Systémy | Radar lock, shields, EMP jamming |
| North America / South America | `continent` | North America / South America | Severní Amerika / Jižní Amerika | Globe continents |
| Europe / Africa | `continent` | Europe / Africa | Evropa / Afrika | `base_hq` starts in Europe |
| Asia / Australia | `continent` | Asia / Australia | Asie / Austrálie | Globe continents |
| Soldier Quarters | `facility` | Soldier Quarters | Ubikace čety | Core starter facility |
| Pilot Hangar | `facility` | Pilot Hangar | Hangár stíhaček | Houses Fighters & Transports |
| Research Lab | `facility` | Research Lab | Výzkumná laboratoř | Allocates Scientists |
| Workshop | `facility` | Workshop | Dílna | Allocates Technicians |
| Storage | `facility` | Storage | Sklad | Global item pool interface |
| Radar Array | `facility` | Radar Array | Radarová stanice | Enables UFO radar ring around base |
| Medbay | `facility` | Medbay | Ošetřovna | Faster wounded soldier HP recovery |
| ET Goal: Scout | `ufo_goal` | Scout | Průzkum | +3 Alien Control if unstopped |
| ET Goal: Harvest | `ufo_goal` | Harvest | Sběr zdrojů | Spawns `landed_ufo` mission site |
| ET Goal: Propaganda | `ufo_goal` | Propaganda | Propaganda | +6 Alien Control if unstopped |
| ET Goal: Build Outpost | `ufo_goal` | Build Outpost | Stavba základny | Spawns `alien_outpost` mission site |
| ET Goal: City Raid | `ufo_goal` | City Raid | Útok na město | Spawns `city_crisis` mission site |
| Crisis Forecast (Yellow) | — | ⚠ YELLOW ALERT | ⚠ ŽLUTÉ VAROVÁNÍ | Early-warning alert |
| Crisis Forecast (Red) | — | 🚨 RED EMERGENCY | 🚨 ČERVENÝ POPLACH | Offers Veteran New Run |
| Overcharge Laser | — | Overcharge Laser | Přetížený laser | High crash-land chance (`gunnery`) |
| Barrel Roll Strike | — | Barrel Roll Strike | Vývrtkový úder | -1 fail damage (`evasion`) |
| EMP Lock | — | EMP Lock | EMP zaměření | High Exhaustion gain (`systems`) |

## 10. Base Manager, Lab, Workshop, Facilities & Roster Progression
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Base Manager | — | BASE MANAGER | SPRÁVA ZÁKLADNY | 4-tab base screen |
| Scientists | — | Scientist / Scientists | vědec / vědci / vědců | Global staff pool (`1` / `2–4` / `0, 5+`) |
| Technicians | — | Technician / Technicians | technik / technici / techniků | Global workshop pool (`1` / `2–4` / `0, 5+`) |
| Training Gym | `facility` | Training Gym | Výcviková hala | Passive soldier/pilot XP per hour |
| Advanced Medbay | `facility` | Advanced Medbay | Pokročilá ošetřovna | Accelerated recovery (2.0 HP/hr assigned) |
| Hyper Radar | `facility` | Hyper Radar | Hyperradar | Extended radar range |
| Breakthrough: Low / Good / High / Imminent | — | Low / Good / High / Imminent Breakthrough | Nízká / Dobrá / Vysoká / Na dosah! | Hourly research chance tier |
| Duty Assignment | `unit_assignment` | On Duty | Ve službě | Default base assignment |
| Medbay Assignment | `unit_assignment` | In Medbay | Na ošetřovně | Accelerated HP healing |
| Training Assignment | `unit_assignment` | In Training | Na výcviku | Passive hourly XP gain |
| Veteran Locked Skill | — | Needs Research | Vyžaduje výzkum | Carried-over consumable skill not yet re-researched |
| Out of Stock Skill | — | Out of Stock | Není na skladě | Researched consumable skill with 0 global stock |

## 11. Persistent Profile, Difficulty Tiers, Endings & Finale Screen
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Save & Menu | — | Save & Menu | Uložit a menu | Geoscape top-bar exit button |
| Continue Campaign | — | Continue Campaign | Pokračovat v kampani | Resumes `active_run.json` |
| Start New Run | — | Start New Run | Spustit novou kampaň | Starts fresh run keeping persistent veterans |
| Reset Profile | — | Reset Profile | Smazat profil | Deletes `profile.json` and `active_run.json` |
| Cadet (Difficulty) | `difficulty` | Cadet | Kadet | Easy (+0% challenge modifier) |
| Commander (Difficulty) | `difficulty` | Commander | Velitel | Standard (+10% modifier) |
| Hero (Difficulty) | `difficulty` | Hero | Hrdina | Tough (+20% modifier) |
| Legend (Difficulty) | `difficulty` | Legend | Legenda | Ultimate (+30% modifier) |
| Military Victory | — | Military Victory | Vojenské vítězství | Mothership finale cleared |
| Harassment Victory | — | Invaders Driven Off | Útočníci zahnáni | Alien War Exhaustion reaches 100 |
| Diplomacy Victory | — | Galactic Peace | Galaktický mír | Peace Summit cleared |
| Hidden Ending Slot | — | ??? Unknown Ending | ??? Tajný konec | Shown until discovered (GDD Sec. 2 & 7) |
| Veteran Saved (m/f/n) | `gender:m` / `f` / `n` | {name}'s XP & skills saved! | {name} si uchoval / uchovala / uchovalo ZK i dovednosti! | Gendered carry-over status on FinaleScreen |
| KO Returns Healthy (m/f/n) | `gender:m` / `f` / `n` | {name} is resting & returns healthy next run! | {name} odpočívá a do příští kampaně nastoupí zdravý / zdravá / zdravé! | Reassurance for KO'd heroes |

## 12. Audio Controls, Screen Shake & Floating Popups
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Audio (Toggle Button) | — | Audio | Zvuk | Geoscape top-bar popover toggle |
| Sound On / Muted | — | Sound On / Muted | Zvuk zap. / Ztlumeno | Mute toggle button state |
| SFX | — | SFX | Efekty | Sound effects volume slider label |
| Music | — | Music | Hudba | Background music volume slider label |
| Screen Shake | — | Screen Shake | Otřesy | Tactical trauma screen-shake toggle |
| Popup: Cleared | — | CLEARED! | HOTOVO! | Crisp tile clear callout |
| Popup: New Tech | — | NEW TECH! | NOVÁ TECH.! | Alien Tech unlocked popup |
| Popup: Analyzed | — | ANALYZED +{bonus}% | ANALÝZA +{bonus} % | First fail retry bonus callout |
| Popup: KO | — | KO! | KO! | Soldier knocked out callout |

## 13. Kid-Friendly Tutorial Overlay & Narrators
| Concept | Context (`msgctxt`) | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Pilot Vega (f) | — | Pilot Vega | Pilotka Vega | Geoscape narrator (feminine) |
| Assault Rex (m) | — | Assault Rex | Útočník Rex | Mission skills narrator (masculine) |
| Sniper Nova (f) | — | Sniper Nova | Odstřelovačka Nova | Mission hex/retry narrator (feminine) |
| Tech Pip (m) | — | Tech Pip | Technik Pip | Base Manager narrator (masculine) |
| Tutorial Tips | — | Tutorial Tips | Tipy z výcviku | Main menu toggle label |
| Reset Tutorial | — | Reset Tutorial | Znovu zobrazit tipy | Resets `seen_steps` & enables tips |
| Skip All Tips | — | Skip All Tips | Přeskočit všechny tipy | Marks all 9 seen & disables auto-tips |
| Got It! | — | Got It! | Rozumím! | Final step dismiss button |
| Step Counter | — | Step {current} / {total} | Krok {current} / {total} | Progress indicator |

## 14. Voice Casting & Challenge Result Radio Barks
- **Roster-Agnostic Barks:** Challenge Result comic VO cues (`comic_<panel_id>`) are short 1-sentence radio callouts (~1.5–3s) spoken by a fixed cast speaker with gender-accurate Czech phrasing for that speaker—no hardcoded acting soldier names.
- **Locked ElevenLabs Casting (`localization/vo_casting.json`):** Stores `voice_id` and `eleven_multilingual_v2` settings for drop-in studio upgrades; `edge-tts` (`EDGE_CAST`) provides neural EN/CS voices out of the box.

| Character Key | Speaker ID | Gender | Challenge Result Archetypes | Tutorial Steps |
| :--- | :--- | :--- | :--- | :--- |
| `assault_rex` | `rex` | `m` | `combat_success`, `combat_fail` | `mission_skills_odds` |
| `sniper_nova` | `nova` | `f` | `sniper_success`, `sniper_fail`, `agile_success`, `agile_fail` | `mission_hex_explore`, `mission_retry_retreat` |
| `tech_pip` | `pip` | `m` | `tech_success`, `tech_fail`, `loot_success`, `loot_fail` | `base_research_lab`, `base_workshop_storage`, `base_roster_medbay` |
| `pilot_vega` | `vega` | `f` | `diplomacy_success`, `diplomacy_fail`, `objective_success`, `objective_fail`, `soldier_ko` | `geo_radar_clock`, `geo_interception`, `geo_deploy_squad` |

## 15. Tech Tree Expansion, Arsenal & Earth-Material Synthesis
- **Strict Terran-Only Synthesis:** Workshop `material` recipes (`synth_steelite`, `synth_volt_cells`, `synth_titan_alloy`) cost **Credits only** and deliver directly into global `Resources` (never `Storage`). Alien materials (`xeno_shell`, `star_crystal`, `plasma_core`) are never manufacturable.
- **Combined Gear Synergy:** Weapons and armor both contribute matching `action_tags` bonuses (`gear_bonus`) inside `ChallengeResolver`.

| Concept | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- |
| Earth Materials | Earth Materials | Pozemské suroviny | Workshop top section & filter chip |
| Delivers to Resources | → Delivers to Resources | → Přičte se do surovin | Distinguishes material synthesis from Storage |
| Workshop Speed +15% | ★ +15% Workshop Speed | ★ +15 % rychlost dílny | From `advanced_terran_metallurgy` |
| Interception Odds +10% | ★ +10% Interception Odds | ★ +10 % šance v soubojích | From `optic_stealth_weave` |
| Medbay Recovery +25% | ★ +25% Medbay Recovery | ★ +25 % léčení na ošetřovně | From `harmonic_shield_projection` |
| Fighter Repair +30% | ★ +30% Fighter Repair | ★ +30 % opravy stíhaček | From `advanced_interception_avionics` |




## 16. v1.3 Interceptor Hull Classes & UFO Classes
| ID | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- |
| `sky_dart_mk1` | Sky-Dart Mk.I | Nebeská šipka Mk.I | Starter hull (`10 HP`, `1` pod slot) |
| `swift_falcon` | Swift-Falcon Interceptor | Hbitý sokol | Fast light hunter (`8 HP`, `1.45×` speed, `1` pod slot) |
| `titan_gunship` | Titan-Aegis Gunship | Dělový člun Titan-Aegis | Heavy armored striker (`16 HP`, `-1` hull dmg, `2` pod slots) |
| `phantom_jammer` | Phantom-Wave Disruptor | Rušička Přízračná vlna | Stealth EMP crash-land specialist (`12 HP`, `2` pod slots) |
| `star_phoenix` | Star-Phoenix Vindicator | Hvězdný fénix | Endgame hybrid ace craft (`18 HP`, `-1` hull dmg, `3` pod slots) |
| `ufo_scout` | Scout Saucer | Průzkumný talíř | Day 0 (`5×5` grid) |
| `ufo_harvester` | Harvester Barge | Sběrný člun | Day 6 / 4 wins (`6×6` grid) |
| `ufo_raider` | Raider Corvette | Nájezdní korveta | Day 14 / 10 wins (`6×6` grid) |
| `ufo_battleship` | Battleship Dreadnought | Bitevní křižník | Day 22 / 16 wins (`7×7` grid) |
| Pod slot plural | `slot / slots` | `slot / sloty / slotů` | Czech 3-form plural (`1` / `2–4` / `0, 5+`) |

## 17. v1.4 Tactical Skill Tiers, Cooldowns, Passives & Counters
| Concept | EN | Czech (`cs`) | Notes |
| :--- | :--- | :--- | :--- |
| Basic skill | Basic | Základní | Always available (`cd 0`) |
| Advanced skill | Advanced | Pokročilá | Stronger maneuver (`cd 2–3`) |
| Consumable skill | Consumable | Spotřební | Strongest spike (`cd 0`, max `3` charges) |
| Passive skill | Passive | Pasivní | Squad/pilot aura or trigger (`cd 0`) |
| Prominent Counter | COUNTER! | PROTIÚDER! | Gold `+15%` counter-tag match badge |
| Cooldown badge | `CD: {count}` | `Obnova: {count}` | Remaining cleared tiles / passes |
| Disengage | Disengage to Base | Odpoutat se na základnu | Dogfight retreat after failed pass |
| Class Match | ★ Class | ★ Třída | Matches soldier's role color affinity |
| Cross-Class | Cross | Cizí | Cross-class learnable skill |

## 18. Unified Canonical Vocabulary, Pilot Tags & Scaling Modes
| Concept | EN Canonical | Czech (`cs`) Canonical | Avoid / Legacy |
| :--- | :--- | :--- | :--- |
| Compact Currency | `Cr` | `kr.` | `cr`, `kr`, `KR`, `Cr` (in CS) |
| Experience | `XP` | `ZK` | `XP` (in CS) |
| Hit Points | `HP` | `HP` | `ŽB` (in CS) |
| Skill (noun) | `Skill` | `Dovednost` (`Dov.`) | `Schopnost` (`Schop.`) |
| Evasion (pilot attr) | `Evasion` | `Úhyby` | `Úhyb` (singular noun) |
| Crash-Land (crit UFO) | `Crash-Land` | `Nouzové přistání` (`Dopad`) | `Sestřel` (reserved for destroy!) |
| Destroy (UFO win) | `Destroy` | `Zničení` (`Sestřel`) | `Nouzové přistání` |
| Campaign / Run | `Run` / `Campaign` | `Kampaň` | `Výprava` |
| Tactical Mission | `Mission` | `Mise` | `Kampaň` |
| Out of Stock | `Out of Stock` | `Není na skladě` | `Vyprodáno` |
| Needs Research | `Needs Research` | `Vyžaduje výzkum` | `Nutný výzkum` |
| Pilot Hangar | `Pilot Hangar` | `Hangár stíhaček` | `hangár pro piloty` |
| Training Gym | `Training Gym` | `Výcviková hala` | `tělocvična` (outside VO text) |
| Tags label (tooltip) | `Tags:` | `Štítky:` | `Tagy:` |

### Pilot Counter Tags (`msgctxt "pilot_tag"`)
| ID | EN | Czech (`cs`) |
| :--- | :--- | :--- |
| `rapid_fire` | Rapid Fire | Rychlopalba |
| `evasive_lock` | Evasive Lock | Úhybný zámek |
| `precision_strike` | Precision Strike | Přesný úder |
| `heavy_burst` | Heavy Burst | Těžká salva |
| `counter_jam` | Counter-Jam | Rušení senzorů |
| `emp_disable` | EMP Disable | EMP vyřazení |

### Skill Scaling Modes
| ID | EN | Czech (`cs`) |
| :--- | :--- | :--- |
| `skill.scaling.primary_only` | Primary Attribute | Hlavní vlastnost |
| `skill.scaling.average_pair` | Average of Pair | Průměr dvojice |
| `skill.scaling.highest_of_pair` | Highest of Pair | Vyšší z dvojice |
