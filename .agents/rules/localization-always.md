---
trigger: always_on
description: Enforce localization-ready code, project-context translations (default, en, cs), and grammar-safe plurals/gender on every iteration.
---

# Localization Policy (Project Star Squad)

1. **No Hardcoded Player-Facing Strings:** Never assign raw user-facing text directly in `.gd` scripts or rely on unlocalized `.tscn` defaults. Always route UI labels, HUD counters, tooltips, badges, and logs through `Loc.t()`, `Loc.tn()`, `Loc.tg()`, `Loc.tng()`, or `Loc.data_str()`.
2. **Named Placeholders & Full Sentences:** Always use named placeholders (`{soldier}`, `{count}`, `{credits}`) inside complete sentence templates. Never concatenate translated fragments or use positional `%s` chains.
3. **Grammar-Safe Plurals & Gender:**
   - Use `msgid_plural` with `Loc.tn()` / `Loc.tng()` for every counted quantity (never `(s)`).
   - Use `Loc.tg()` / `Loc.tng()` with soldier/pilot `"gender"` (`"m"`, `"f"`, `"n"`) for character-referring messages, and provide `gender:m` / `gender:f` / `gender:n` entries in `localization/cs.po`.
   - Disambiguate short terms (`Tech`, `Charge`, badges) with explicit `msgctxt`.
4. **Sync & Validate Every Iteration:** Whenever an iteration adds or edits player-facing text or `data/*.json` entries, invoke `localization-specialist` (or run `/loc-sync`) to update `localization/glossary.md`, `default.po`, `en.po`, and `cs.po`, and verify `python tools/validate_localization.py --strict` exits `0` before marking the task complete.
