class_name SfxPlayer
extends Node

const SFX_FILES := {
	"build": "res://assets/audio/sfx_build.ogg",
	"demolish": "res://assets/audio/sfx_demolish.ogg",
	"buy_agv": "res://assets/audio/sfx_buy_agv.ogg",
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

var muted: bool = false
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
