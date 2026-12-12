class_name SfxPlayer
extends Node

## M4-1: 音频反馈与混音设置（主音量 / 静音持久化到 user://，Web 端即 IndexedDB）

const SFX_FILES := {
	"build": "res://assets/audio/sfx_build.ogg",
	"demolish": "res://assets/audio/sfx_demolish.ogg",
	"buy_agv": "res://assets/audio/sfx_buy_agv.ogg",
	"order_new": "res://assets/audio/sfx_order.ogg",
	"deliver": "res://assets/audio/sfx_deliver.ogg",
	"timeout": "res://assets/audio/sfx_timeout.ogg",
	"error": "res://assets/audio/sfx_error.ogg",
	"click": "res://assets/audio/sfx_click.ogg",
	"toggle": "res://assets/audio/sfx_toggle.ogg",
	"gameover": "res://assets/audio/sfx_gameover.ogg",
	"charge": "res://assets/audio/sfx_charge.ogg",
	"low_battery": "res://assets/audio/sfx_low_battery.ogg",
	"upgrade": "res://assets/audio/sfx_upgrade.ogg",
	"event_warn": "res://assets/audio/sfx_event_warn.ogg",
	"event_reward": "res://assets/audio/sfx_event_reward.ogg",
}

const POOL_SIZE := 6
const SETTINGS_PATH := "user://shelf_era_audio.json"

var muted: bool = false
var master_volume: float = 0.8
var settings_path: String = SETTINGS_PATH
var last_error: String = ""

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _cursor: int = 0


func _ready() -> void:
	for key in SFX_FILES.keys():
		var p: String = SFX_FILES[key]
		if ResourceLoader.exists(p):
			var stream := load(p)
			if stream is AudioStream:
				_streams[key] = stream

	for _i in range(POOL_SIZE):
		var player := AudioStreamPlayer.new()
		player.volume_db = -6.0
		add_child(player)
		_players.append(player)
	_apply_audio()


func load_settings() -> void:
	if FileAccess.file_exists(settings_path):
		var raw := FileAccess.get_file_as_string(settings_path)
		if raw.strip_edges() != "":
			var json := JSON.new()
			if json.parse(raw) == OK and typeof(json.data) == TYPE_DICTIONARY:
				var data: Dictionary = json.data
				master_volume = clampf(float(data.get("volume", 0.8)), 0.0, 1.0)
				muted = bool(data.get("muted", false))
			else:
				last_error = "音频设置解析失败，使用默认值"
	_apply_audio()


func save_settings() -> void:
	var f := FileAccess.open(settings_path, FileAccess.WRITE)
	if f == null:
		last_error = "无法写入音频设置 (err %d)" % FileAccess.get_open_error()
		return
	f.store_string(JSON.stringify({"volume": master_volume, "muted": muted}))
	f.close()
	last_error = ""


func set_volume(volume_linear: float) -> void:
	master_volume = clampf(volume_linear, 0.0, 1.0)
	_apply_audio()


func set_muted(value: bool) -> void:
	muted = value
	_apply_audio()


func toggle_mute() -> bool:
	set_muted(not muted)
	return muted


func volume_pct() -> int:
	return int(round(master_volume * 100.0))


func _apply_audio() -> void:
	AudioServer.set_bus_mute(0, muted)
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(0.0001, master_volume)))


func play(sfx_name: String, volume_db: float = -6.0) -> void:
	if muted or _players.is_empty():
		return
	if not _streams.has(sfx_name):
		return
	var player: AudioStreamPlayer = _players[_cursor]
	_cursor = (_cursor + 1) % _players.size()
	player.stream = _streams[sfx_name]
	player.volume_db = volume_db
	player.play()
