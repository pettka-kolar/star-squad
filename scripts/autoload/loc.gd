# res://scripts/autoload/loc.gd
# Autoload singleton "Loc" for Project Star Squad localization (default, en, cs).
# Parses GNU Gettext .po catalogs cleanly into isolated per-locale maps without
# colliding in Godot's TranslationServer, supporting named placeholders, 2/3-form
# plurals, msgctxt disambiguation, and grammatical gender fallback.
extends Node

const LOCALES: Array[String] = ["default", "en", "cs"]

const LOCALE_DISPLAY_NAMES: Dictionary = {
	"default": "WIP (Default)",
	"en": "English",
	"cs": "Čeština",
}

const CONTEXT_SEP: String = "\u0004"

signal locale_changed(locale_code: String)

@export var localization_dir: String = "res://localization"
@export var initial_locale: String = "en"

var is_loaded: bool = false
var _current_locale: String = "en"
# locale_code -> { (context + "\u0004" + msgid) -> { "msgstr": String, "plurals": Dictionary } }
var _catalogs: Dictionary = {}


func _ready() -> void:
	_current_locale = initial_locale if LOCALES.has(initial_locale) else "default"
	load_all_catalogs()


func load_all_catalogs() -> bool:
	_catalogs.clear()
	var all_ok: bool = true
	for code: String in LOCALES:
		var path: String = localization_dir.path_join(code + ".po")
		var parsed: Dictionary = _parse_po_file(path)
		if parsed.is_empty():
			push_warning("Loc: Failed to load or empty catalog at '%s'." % path)
			all_ok = false
		_catalogs[code] = parsed
	is_loaded = all_ok
	return all_ok


func get_locale() -> String:
	return _current_locale


func get_locale_display_name(locale_code: String) -> String:
	return str(LOCALE_DISPLAY_NAMES.get(locale_code, locale_code))


func set_locale(locale_code: String) -> bool:
	if not LOCALES.has(locale_code):
		push_warning("Loc: Unsupported locale '%s'. Allowed: %s" % [locale_code, str(LOCALES)])
		return false
	if _current_locale == locale_code:
		return true
	_current_locale = locale_code
	locale_changed.emit(_current_locale)
	return true


## Translate a simple string key with optional named placeholders and msgctxt.
func t(key: String, params: Dictionary = {}, context: String = "") -> String:
	var template: String = _lookup_singular(key, context, "", key)
	return _format_named(template, params)


## Translate a count-dependent plural string using msgid_plural and locale plural rules.
func tn(
	singular_key: String,
	plural_key: String,
	count: int,
	params: Dictionary = {},
	context: String = ""
) -> String:
	var template: String = _lookup_plural(singular_key, plural_key, count, context, "")
	var merged: Dictionary = params.duplicate()
	if not merged.has("count"):
		merged["count"] = count
	return _format_named(template, merged)


## Translate a character-referring string with grammatical gender ("m", "f", "n").
## Falls back cleanly to base context when a locale omits gendered variants (e.g. en).
func tg(key: String, gender: String, params: Dictionary = {}, context: String = "") -> String:
	var template: String = _lookup_singular(key, context, gender, key)
	return _format_named(template, params)


## Translate a count-dependent AND character-gendered string.
func tng(
	singular_key: String,
	plural_key: String,
	count: int,
	gender: String,
	params: Dictionary = {},
	context: String = ""
) -> String:
	var template: String = _lookup_plural(singular_key, plural_key, count, context, gender)
	var merged: Dictionary = params.duplicate()
	if not merged.has("count"):
		merged["count"] = count
	return _format_named(template, merged)


## Translate a JSON data record field using canonical key "data.<domain>.<record_id>.<field>".
func data_str(
	domain: String,
	record_id: String,
	field: String,
	fallback_wip: String = "",
	context: String = ""
) -> String:
	var key: String = "data.%s.%s.%s" % [domain, record_id, field]
	var fallback: String = fallback_wip if not fallback_wip.is_empty() else key
	return _lookup_singular(key, context, "", fallback)


# ------------------------------------------------------------------------------
# Lookup & Fallback Chain
# ------------------------------------------------------------------------------

func _lookup_singular(key: String, base_context: String, gender: String, fallback: String) -> String:
	var gender_ctx: String = _combine_gender_context(base_context, gender)
	var candidate_locales: Array[String] = [_current_locale]
	if _current_locale != "default":
		candidate_locales.append("default")

	var candidate_contexts: Array[String] = []
	if gender_ctx != base_context:
		candidate_contexts.append(gender_ctx)
	candidate_contexts.append(base_context)

	for loc_code: String in candidate_locales:
		var cat: Dictionary = _catalogs.get(loc_code, {}) as Dictionary
		for ctx: String in candidate_contexts:
			var lookup_key: String = _make_lookup_key(ctx, key)
			if cat.has(lookup_key):
				var entry: Dictionary = cat[lookup_key] as Dictionary
				var text: String = str(entry.get("msgstr", ""))
				if not text.is_empty():
					return text

	push_warning("Loc: Missing translation key='%s' context='%s' gender='%s' locale='%s'" % [
		key, base_context, gender, _current_locale
	])
	return fallback


func _lookup_plural(
	singular_key: String,
	plural_key: String,
	count: int,
	base_context: String,
	gender: String
) -> String:
	var gender_ctx: String = _combine_gender_context(base_context, gender)
	var candidate_locales: Array[String] = [_current_locale]
	if _current_locale != "default":
		candidate_locales.append("default")

	var candidate_contexts: Array[String] = []
	if gender_ctx != base_context:
		candidate_contexts.append(gender_ctx)
	candidate_contexts.append(base_context)

	for loc_code: String in candidate_locales:
		var cat: Dictionary = _catalogs.get(loc_code, {}) as Dictionary
		var form_idx: int = _get_plural_index(loc_code, count)
		for ctx: String in candidate_contexts:
			var lookup_key: String = _make_lookup_key(ctx, singular_key)
			if cat.has(lookup_key):
				var entry: Dictionary = cat[lookup_key] as Dictionary
				var plurals: Dictionary = entry.get("plurals", {}) as Dictionary
				if plurals.has(form_idx):
					var form_text: String = str(plurals[form_idx])
					if not form_text.is_empty():
						return form_text
				# Fall back to form 0 or singular msgstr if present
				if plurals.has(0) and not str(plurals[0]).is_empty():
					return str(plurals[0])
				var singular_text: String = str(entry.get("msgstr", ""))
				if not singular_text.is_empty():
					return singular_text

	push_warning("Loc: Missing plural translation key='%s' context='%s' gender='%s' locale='%s'" % [
		singular_key, base_context, gender, _current_locale
	])
	return singular_key if count == 1 else plural_key


func _get_plural_index(locale_code: String, count: int) -> int:
	var n: int = absi(count)
	if locale_code == "cs":
		# Czech GNU Gettext rule: nplurals=3; plural=(n==1) ? 0 : (n>=2 && n<=4) ? 1 : 2;
		if n == 1:
			return 0
		if n >= 2 and n <= 4:
			return 1
		return 2
	# English / Default rule: nplurals=2; plural=(n != 1);
	return 0 if n == 1 else 1


func _combine_gender_context(base_context: String, gender: String) -> String:
	var g: String = gender.strip_edges().to_lower()
	if g != "m" and g != "f" and g != "n":
		return base_context
	if base_context.is_empty():
		return "gender:" + g
	return "%s|gender:%s" % [base_context, g]


func _make_lookup_key(context: String, msgid: String) -> String:
	return context + CONTEXT_SEP + msgid


func _format_named(template: String, params: Dictionary) -> String:
	if params.is_empty():
		return template
	var out: String = template
	for key: Variant in params:
		out = out.replace("{%s}" % str(key), str(params[key]))
	return out


# ------------------------------------------------------------------------------
# Pure-GDScript GNU Gettext .po Parser
# ------------------------------------------------------------------------------

func _parse_po_file(file_path: String) -> Dictionary:
	var entries: Dictionary = {}
	if not FileAccess.file_exists(file_path):
		return entries

	var fh: FileAccess = FileAccess.open(file_path, FileAccess.READ)
	if fh == null:
		return entries

	var content: String = fh.get_as_text()
	var lines: PackedStringArray = content.split("\n", true)

	var cur_ctx: String = ""
	var cur_id: String = ""
	var cur_str: String = ""
	var cur_plurals: Dictionary = {}
	var has_entry: bool = false
	var active_field: String = ""
	var active_plural_idx: int = -1

	for raw_line: String in lines:
		var line: String = raw_line.strip_edges()

		if line.is_empty():
			if has_entry:
				_commit_po_entry(entries, cur_ctx, cur_id, cur_str, cur_plurals)
				cur_ctx = ""
				cur_id = ""
				cur_str = ""
				cur_plurals = {}
				has_entry = false
				active_field = ""
				active_plural_idx = -1
			continue

		if line.begins_with("#"):
			continue

		if line.begins_with("msgctxt "):
			if has_entry and not cur_id.is_empty():
				_commit_po_entry(entries, cur_ctx, cur_id, cur_str, cur_plurals)
				cur_id = ""
				cur_str = ""
				cur_plurals = {}
			cur_ctx = _unquote_po_string(line.substr(8).strip_edges())
			has_entry = true
			active_field = "msgctxt"
			active_plural_idx = -1
		elif line.begins_with("msgid_plural "):
			has_entry = true
			active_field = "msgid_plural"
			active_plural_idx = -1
		elif line.begins_with("msgid "):
			cur_id = _unquote_po_string(line.substr(6).strip_edges())
			has_entry = true
			active_field = "msgid"
			active_plural_idx = -1
		elif line.begins_with("msgstr["):
			var close_bracket: int = line.find("]")
			if close_bracket > 7:
				var idx_str: String = line.substr(7, close_bracket - 7)
				var pidx: int = int(idx_str)
				var val: String = _unquote_po_string(line.substr(close_bracket + 1).strip_edges())
				cur_plurals[pidx] = val
				active_field = "msgstr_plural"
				active_plural_idx = pidx
				has_entry = true
		elif line.begins_with("msgstr "):
			cur_str = _unquote_po_string(line.substr(7).strip_edges())
			has_entry = true
			active_field = "msgstr"
			active_plural_idx = -1
		elif line.begins_with("\""):
			var cont: String = _unquote_po_string(line)
			match active_field:
				"msgctxt":
					cur_ctx += cont
				"msgid":
					cur_id += cont
				"msgid_plural":
					pass
				"msgstr":
					cur_str += cont
				"msgstr_plural":
					if active_plural_idx >= 0:
						cur_plurals[active_plural_idx] = str(cur_plurals.get(active_plural_idx, "")) + cont

	if has_entry:
		_commit_po_entry(entries, cur_ctx, cur_id, cur_str, cur_plurals)

	return entries


func _commit_po_entry(
	entries: Dictionary,
	ctx: String,
	msgid: String,
	msgstr: String,
	plurals: Dictionary
) -> void:
	# Skip Gettext header block (empty msgid)
	if msgid.is_empty():
		return
	var lookup_key: String = _make_lookup_key(ctx, msgid)
	entries[lookup_key] = {
		"msgstr": msgstr,
		"plurals": plurals.duplicate(),
	}


func _unquote_po_string(quoted: String) -> String:
	var s: String = quoted.strip_edges()
	if s.length() >= 2 and s.begins_with("\"") and s.ends_with("\""):
		s = s.substr(1, s.length() - 2)
	var out: String = ""
	var i: int = 0
	var n: int = s.length()
	while i < n:
		var ch: String = s[i]
		if ch == "\\" and i + 1 < n:
			var nxt: String = s[i + 1]
			match nxt:
				"n":
					out += "\n"
				"t":
					out += "\t"
				"r":
					out += "\r"
				"\"":
					out += "\""
				"\\":
					out += "\\"
				_:
					out += nxt
			i += 2
		else:
			out += ch
			i += 1
	return out
