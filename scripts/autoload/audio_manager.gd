# res://scripts/autoload/audio_manager.gd
# Headless-safe AudioManager Autoload for Project Star Squad.
# Manages pooled SFX playback, looping background music, volume/mute/screen-shake settings,
# and a bounded play_history array for deterministic QA verification.
extends Node

signal settings_changed(settings: Dictionary)
signal voice_started(cue_id: String, locale_code: String)
signal voice_finished(cue_id: String)

const SFX_POOL_SIZE: int = 8
const MAX_PLAY_HISTORY: int = 32
const MAX_VOICE_VARIANTS: int = 12
const SFX_DIR: String = "res://assets/audio/sfx/"
const MUSIC_DIR: String = "res://assets/audio/music/"
const VO_DIR: String = "res://assets/audio/vo/"
const MUSIC_DUCK_DB: float = -8.0

const SFX_CUES: Array[String] = [
	"ui_click",
	"ui_confirm",
	"ui_cancel",
	"tile_select",
	"skill_combat",
	"skill_tech",
	"skill_diplomacy",
	"challenge_success",
	"challenge_fail",
	"soldier_ko",
	"loot_pickup",
	"ufo_detected",
	"research_breakthrough",
	"mission_victory",
]

const MUSIC_TRACKS: Array[String] = [
	"menu_theme",
	"geoscape_theme",
	"mission_theme",
]

var play_history: Array[String] = []
var screen_shake_enabled: bool = true
var show_challenge_comics: bool = true
var voice_enabled: bool = true

var _muted: bool = false
var _sfx_volume: float = 0.85
var _music_volume: float = 0.45
var _voice_volume: float = 0.95
var _current_music_track: String = ""
var _web_audio_unlocked: bool = true
var _pending_music_track_id: String = ""
var _active_voice_cue_id: String = ""
var _last_played_voice_path: String = ""
var _voice_bag_by_key: Dictionary = {}
var _last_voice_variant_by_key: Dictionary = {}
var _current_duck_db: float = 0.0
var _duck_tween: Tween

var _sfx_players: Array[AudioStreamPlayer] = []
var _sfx_cursor: int = 0
var _music_player: AudioStreamPlayer
var _voice_player: AudioStreamPlayer
var _stream_cache: Dictionary = {}
var _rng := RandomNumberGenerator.new()


func _ready() -> void:
	_rng.randomize()
	_web_audio_unlocked = not OS.has_feature("web")
	_ensure_buses()
	_build_player_pool()
	_apply_bus_volumes()


func _input(event: InputEvent) -> void:
	if _web_audio_unlocked:
		return
	var is_gesture: bool = false
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		is_gesture = true
	elif event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		is_gesture = true
	elif event is InputEventScreenTouch and (event as InputEventScreenTouch).pressed:
		is_gesture = true
	if is_gesture:
		trigger_web_audio_unlock()


func simulate_web_audio_lock() -> void:
	_web_audio_unlocked = false
	_pending_music_track_id = ""


func is_web_audio_unlocked() -> bool:
	return _web_audio_unlocked


func get_pending_music_track() -> String:
	return _pending_music_track_id


func trigger_web_audio_unlock() -> void:
	if _web_audio_unlocked:
		return
	_web_audio_unlocked = true
	var pending: String = _pending_music_track_id
	_pending_music_track_id = ""
	if not pending.is_empty():
		play_music(pending)


func _exit_tree() -> void:
	_kill_duck_tween()


func is_headless() -> bool:
	var disp: String = DisplayServer.get_name().to_lower()
	var drv: String = AudioServer.get_driver_name().to_lower()
	return disp == "headless" or drv == "dummy"


func clear_play_history() -> void:
	play_history.clear()


func play_sfx(cue_id: String, pitch_jitter: float = 0.04) -> bool:
	var path: String = _resolve_audio_path(SFX_DIR, cue_id)
	if path.is_empty():
		return false

	_record_history(cue_id)

	if is_headless():
		return true

	var stream: AudioStream = _load_stream_cached(path)
	if stream == null or _sfx_players.is_empty():
		return false

	var player: AudioStreamPlayer = _sfx_players[_sfx_cursor % _sfx_players.size()]
	_sfx_cursor = (_sfx_cursor + 1) % _sfx_players.size()
	player.bus = _safe_bus_name("SFX")
	player.stream = stream
	if pitch_jitter > 0.0:
		player.pitch_scale = clampf(1.0 + _rng.randf_range(-pitch_jitter, pitch_jitter), 0.75, 1.35)
	else:
		player.pitch_scale = 1.0
	player.play()
	return true


func play_skill_sfx(skill: Dictionary) -> bool:
	var cue: String = _resolve_skill_cue(skill)
	return play_sfx(cue, 0.05)


func play_music(track_id: String) -> bool:
	var path: String = _resolve_audio_path(MUSIC_DIR, track_id)
	if path.is_empty():
		return false

	var hist_key: String = "music:" + track_id
	_record_history(hist_key)

	if not _web_audio_unlocked:
		_current_music_track = track_id
		_pending_music_track_id = track_id
		return true

	_pending_music_track_id = ""

	if _current_music_track == track_id and _music_player != null and _music_player.playing:
		return true
	_current_music_track = track_id

	if is_headless():
		return true

	var stream: AudioStream = _load_stream_cached(path)
	if stream == null or _music_player == null:
		return false

	_enable_loop_on_stream(stream)
	_music_player.bus = _safe_bus_name("Music")
	_music_player.stream = stream
	_music_player.play()
	return true


func stop_music() -> void:
	_current_music_track = ""
	_pending_music_track_id = ""
	if _music_player != null:
		_music_player.stop()


func set_muted(muted: bool) -> void:
	if _muted == muted:
		return
	_muted = muted
	_apply_bus_volumes()
	settings_changed.emit(get_settings())


func set_sfx_volume(linear: float) -> void:
	var clamped: float = clampf(linear, 0.0, 1.0)
	if absf(_sfx_volume - clamped) < 0.0001:
		return
	_sfx_volume = clamped
	_apply_bus_volumes()
	settings_changed.emit(get_settings())


func set_music_volume(linear: float) -> void:
	var clamped: float = clampf(linear, 0.0, 1.0)
	if absf(_music_volume - clamped) < 0.0001:
		return
	_music_volume = clamped
	_apply_bus_volumes()
	settings_changed.emit(get_settings())


func set_screen_shake_enabled(enabled: bool) -> void:
	if screen_shake_enabled == enabled:
		return
	screen_shake_enabled = enabled
	settings_changed.emit(get_settings())


func set_show_challenge_comics(enabled: bool) -> void:
	if show_challenge_comics == enabled:
		return
	show_challenge_comics = enabled
	settings_changed.emit(get_settings())


func set_voice_volume(linear: float) -> void:
	var clamped: float = clampf(linear, 0.0, 1.0)
	if absf(_voice_volume - clamped) < 0.0001:
		return
	_voice_volume = clamped
	_apply_bus_volumes()
	settings_changed.emit(get_settings())


func set_voice_enabled(enabled: bool) -> void:
	if voice_enabled == enabled:
		return
	voice_enabled = enabled
	if not enabled:
		stop_voice()
	settings_changed.emit(get_settings())


func resolve_voice_path(cue_id: String, locale_code: String = "") -> String:
	if cue_id.is_empty():
		return ""
	var loc_code: String = _resolve_voice_locale(locale_code)
	return _resolve_single_voice_file(VO_DIR.path_join(loc_code).path_join(cue_id))


func resolve_voice_variants(cue_id: String, locale_code: String = "") -> Array[String]:
	var variants: Array[String] = []
	if cue_id.is_empty():
		return variants
	var loc_code: String = _resolve_voice_locale(locale_code)
	var base_prefix: String = VO_DIR.path_join(loc_code).path_join(cue_id)
	var primary: String = _resolve_single_voice_file(base_prefix)
	if not primary.is_empty():
		variants.append(primary)
	for idx: int in range(2, MAX_VOICE_VARIANTS + 1):
		var cand: String = _resolve_single_voice_file("%s_v%d" % [base_prefix, idx])
		if cand.is_empty():
			break
		variants.append(cand)
	return variants


func select_voice_variant_path(
	cue_id: String,
	locale_code: String = "",
	rng: RandomNumberGenerator = null
) -> String:
	var loc_code: String = _resolve_voice_locale(locale_code)
	var variants: Array[String] = resolve_voice_variants(cue_id, loc_code)
	if variants.is_empty():
		return ""
	if variants.size() == 1:
		return variants[0]

	var bag_key: String = "%s:%s" % [loc_code, cue_id]
	var use_rng: RandomNumberGenerator = rng if rng != null else _rng
	var bag: Array[String] = []
	if _voice_bag_by_key.has(bag_key):
		for raw_item: Variant in _voice_bag_by_key[bag_key] as Array:
			var p: String = str(raw_item)
			if variants.has(p):
				bag.append(p)

	if bag.is_empty():
		for v: String in variants:
			bag.append(v)
		for i: int in range(bag.size() - 1, 0, -1):
			var j: int = use_rng.randi_range(0, i)
			var tmp: String = bag[i]
			bag[i] = bag[j]
			bag[j] = tmp
		var prev_chosen: String = str(_last_voice_variant_by_key.get(bag_key, ""))
		if bag.size() > 1 and not prev_chosen.is_empty() and bag[bag.size() - 1] == prev_chosen:
			var swap_tmp: String = bag[bag.size() - 1]
			bag[bag.size() - 1] = bag[0]
			bag[0] = swap_tmp

	var chosen: String = bag.pop_back()
	_voice_bag_by_key[bag_key] = bag
	_last_voice_variant_by_key[bag_key] = chosen
	return chosen


func clear_voice_variant_history() -> void:
	_voice_bag_by_key.clear()
	_last_voice_variant_by_key.clear()
	_last_played_voice_path = ""


func get_last_played_voice_path() -> String:
	return _last_played_voice_path


func _resolve_single_voice_file(base_without_ext: String) -> String:
	for ext: String in [".ogg", ".mp3", ".wav"]:
		var cand: String = base_without_ext + ext
		if ResourceLoader.exists(cand):
			return cand
	return ""


func play_voice(cue_id: String, locale_code: String = "") -> bool:
	if not voice_enabled or _muted:
		stop_voice()
		return false
	var loc_code: String = _resolve_voice_locale(locale_code)
	var path: String = select_voice_variant_path(cue_id, loc_code)
	if path.is_empty():
		return false

	stop_voice()
	_last_played_voice_path = path
	_record_history("vo:%s:%s" % [loc_code, cue_id])
	_active_voice_cue_id = cue_id
	voice_started.emit(cue_id, loc_code)

	if is_headless():
		return true

	var stream: AudioStream = _load_stream_cached(path)
	if stream == null or _voice_player == null:
		_active_voice_cue_id = ""
		voice_finished.emit(cue_id)
		return false

	_voice_player.bus = _safe_bus_name("Voice")
	_voice_player.stream = stream
	_voice_player.play()
	_tween_music_duck(MUSIC_DUCK_DB, 0.14)
	return true


func stop_voice() -> void:
	var prev_id: String = _active_voice_cue_id
	_active_voice_cue_id = ""
	if _voice_player != null and _voice_player.playing:
		_voice_player.stop()
	_tween_music_duck(0.0, 0.22)
	if not prev_id.is_empty():
		voice_finished.emit(prev_id)


func is_voice_playing() -> bool:
	if _active_voice_cue_id.is_empty():
		return false
	if is_headless():
		return true
	return _voice_player != null and _voice_player.playing


func _resolve_voice_locale(locale_code: String) -> String:
	var lc: String = locale_code.strip_edges().to_lower()
	if lc.is_empty():
		var ml: MainLoop = Engine.get_main_loop()
		if ml is SceneTree:
			var loc: Node = (ml as SceneTree).root.get_node_or_null("Loc")
			if loc != null and loc.has_method("get_locale"):
				lc = str(loc.call("get_locale")).strip_edges().to_lower()
	if lc == "cs":
		return "cs"
	return "en"


func _on_voice_player_finished() -> void:
	var prev_id: String = _active_voice_cue_id
	_active_voice_cue_id = ""
	_tween_music_duck(0.0, 0.25)
	if not prev_id.is_empty():
		voice_finished.emit(prev_id)


func _tween_music_duck(target_db: float, duration: float) -> void:
	_kill_duck_tween()
	if is_headless() or not is_inside_tree() or OS.has_feature("web"):
		_current_duck_db = target_db
		_apply_bus_volumes()
		return
	_duck_tween = create_tween()
	_duck_tween.tween_method(func(db: float) -> void:
		_current_duck_db = db
		_apply_bus_volumes()
	, _current_duck_db, target_db, duration)


func _kill_duck_tween() -> void:
	if _duck_tween != null and _duck_tween.is_valid():
		_duck_tween.kill()
	_duck_tween = null


func get_settings() -> Dictionary:
	return {
		"muted": _muted,
		"sfx_volume": _sfx_volume,
		"music_volume": _music_volume,
		"voice_volume": _voice_volume,
		"voice_enabled": voice_enabled,
		"screen_shake_enabled": screen_shake_enabled,
		"show_challenge_comics": show_challenge_comics,
	}


func apply_settings(settings: Dictionary) -> void:
	_muted = bool(settings.get("muted", _muted))
	_sfx_volume = clampf(float(settings.get("sfx_volume", _sfx_volume)), 0.0, 1.0)
	_music_volume = clampf(float(settings.get("music_volume", _music_volume)), 0.0, 1.0)
	_voice_volume = clampf(float(settings.get("voice_volume", _voice_volume)), 0.0, 1.0)
	voice_enabled = bool(settings.get("voice_enabled", voice_enabled))
	screen_shake_enabled = bool(settings.get("screen_shake_enabled", screen_shake_enabled))
	show_challenge_comics = bool(settings.get("show_challenge_comics", show_challenge_comics))
	if not voice_enabled or _muted:
		stop_voice()
	_apply_bus_volumes()
	settings_changed.emit(get_settings())


# ------------------------------------------------------------------------------
# Internal Helpers
# ------------------------------------------------------------------------------

func _resolve_skill_cue(skill: Dictionary) -> String:
	var primary: String = str(skill.get("primary_attribute", "")).to_lower()
	var secondary: String = str(skill.get("secondary_attribute", "")).to_lower()
	var tags: Array = []
	for raw_t: Variant in skill.get("action_tags", []):
		tags.append(str(raw_t).to_lower())

	if primary == "charm" or tags.has("diplomacy") or tags.has("parley") or tags.has("bluff") or tags.has("talk"):
		return "skill_diplomacy"
	if primary == "tech" or (primary == "tactics" and secondary == "tech") or tags.has("hack") or tags.has("emp") or tags.has("scan"):
		return "skill_tech"
	return "skill_combat"


func _resolve_audio_path(base_dir: String, cue_id: String) -> String:
	if cue_id.is_empty():
		return ""
	# Prefer custom .ogg override if dropped in alongside starter .wav
	var ogg_path: String = base_dir + cue_id + ".ogg"
	if ResourceLoader.exists(ogg_path):
		return ogg_path
	var wav_path: String = base_dir + cue_id + ".wav"
	if ResourceLoader.exists(wav_path):
		return wav_path
	return ""


func _load_stream_cached(path: String) -> AudioStream:
	if _stream_cache.has(path):
		return _stream_cache[path] as AudioStream
	if not ResourceLoader.exists(path):
		return null
	var res: Resource = ResourceLoader.load(path)
	if res is AudioStream:
		_stream_cache[path] = res
		return res as AudioStream
	return null


func _enable_loop_on_stream(stream: AudioStream) -> void:
	if stream is AudioStreamWAV:
		var wav: AudioStreamWAV = stream as AudioStreamWAV
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_begin = 0
		var bytes_per_sample: int = 2 if wav.format == AudioStreamWAV.FORMAT_16_BITS else 1
		if wav.stereo:
			bytes_per_sample *= 2
		if bytes_per_sample > 0:
			wav.loop_end = int(float(wav.data.size()) / float(bytes_per_sample))
	elif stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true


func _ensure_buses() -> void:
	for bus_name: String in ["SFX", "Music", "Voice"]:
		if AudioServer.get_bus_index(bus_name) == -1:
			var idx: int = AudioServer.get_bus_count()
			AudioServer.add_bus(idx)
			AudioServer.set_bus_name(idx, bus_name)
			AudioServer.set_bus_send(idx, "Master")


func _safe_bus_name(bus_name: String) -> String:
	if AudioServer.get_bus_index(bus_name) != -1:
		return bus_name
	return "Master"


func _build_player_pool() -> void:
	if _sfx_players.is_empty():
		var sfx_bus: String = _safe_bus_name("SFX")
		for i: int in range(SFX_POOL_SIZE):
			var p := AudioStreamPlayer.new()
			p.name = "SfxPlayer_%d" % i
			p.bus = sfx_bus
			add_child(p)
			_sfx_players.append(p)
	if _music_player == null:
		_music_player = AudioStreamPlayer.new()
		_music_player.name = "MusicPlayer"
		_music_player.bus = _safe_bus_name("Music")
		if OS.has_feature("web"):
			_music_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		add_child(_music_player)
	if _voice_player == null:
		_voice_player = AudioStreamPlayer.new()
		_voice_player.name = "VoicePlayer"
		_voice_player.bus = _safe_bus_name("Voice")
		if OS.has_feature("web"):
			_voice_player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
		_voice_player.finished.connect(_on_voice_player_finished)
		add_child(_voice_player)


func _apply_bus_volumes() -> void:
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx != -1:
		AudioServer.set_bus_mute(master_idx, _muted)

	var sfx_idx: int = AudioServer.get_bus_index("SFX")
	if sfx_idx != -1:
		AudioServer.set_bus_mute(sfx_idx, _muted or _sfx_volume <= 0.001)
		AudioServer.set_bus_volume_db(sfx_idx, linear_to_db(maxf(_sfx_volume, 0.0001)))

	var music_idx: int = AudioServer.get_bus_index("Music")
	if music_idx != -1:
		AudioServer.set_bus_mute(music_idx, _muted or _music_volume <= 0.001)
		AudioServer.set_bus_volume_db(music_idx, linear_to_db(maxf(_music_volume, 0.0001)) + _current_duck_db)

	var voice_idx: int = AudioServer.get_bus_index("Voice")
	if voice_idx != -1:
		AudioServer.set_bus_mute(voice_idx, _muted or not voice_enabled or _voice_volume <= 0.001)
		AudioServer.set_bus_volume_db(voice_idx, linear_to_db(maxf(_voice_volume, 0.0001)))


func _record_history(entry: String) -> void:
	play_history.append(entry)
	if play_history.size() > MAX_PLAY_HISTORY:
		play_history.remove_at(0)
