class_name AudioManager
extends Node
## Pooled SFX player + dedicated looping stage ambient channel.

const POOL_SIZE := 12

var _players: Array[AudioStreamPlayer] = []
var _ambient_player: AudioStreamPlayer
var _cursor: int = 0
var _global_streams: Dictionary = {}
var _stage_streams: Dictionary = {}
var _fighter_streams: Dictionary = {} # fighter_id -> { key: AudioStream }


func _ready() -> void:
	_ambient_player = AudioStreamPlayer.new()
	_ambient_player.bus = "Master"
	_ambient_player.volume_db = -16.0
	add_child(_ambient_player)

	for _i in range(POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = "Master"
		add_child(p)
		_players.append(p)


func setup_global(fx_profile: Dictionary) -> void:
	_global_streams.clear()
	var audio_map: Dictionary = fx_profile.get("audio", {})
	for k in audio_map.keys():
		var path := str(audio_map[k])
		if ResourceLoader.exists(path):
			_global_streams[k] = load(path)


func setup_match(p1_data: Dictionary, p2_data: Dictionary, stage_data: Dictionary) -> void:
	_fighter_streams.clear()
	for d in [p1_data, p2_data]:
		var fid := str(d["id"])
		var bank: Dictionary = {}
		var a_map: Dictionary = d.get("audio", {})
		for k in a_map.keys():
			var path := str(a_map[k])
			if ResourceLoader.exists(path):
				bank[k] = load(path)
		_fighter_streams[fid] = bank

	_stage_streams.clear()
	var sa_map: Dictionary = stage_data.get("audio", {})
	for k in sa_map.keys():
		var path := str(sa_map[k])
		if ResourceLoader.exists(path):
			_stage_streams[k] = load(path)

	# Play looping stage ambient_hum on dedicated player
	stop_ambient()
	if _stage_streams.has("ambient_hum"):
		var amb: AudioStream = _stage_streams["ambient_hum"]
		if amb is AudioStreamWAV:
			var wav := (amb as AudioStreamWAV).duplicate() as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			wav.loop_begin = 0
			wav.loop_end = int(wav.get_length() * float(wav.mix_rate))
			amb = wav
		_ambient_player.stream = amb
		_ambient_player.play()


func _exit_tree() -> void:
	stop_ambient()
	if _ambient_player != null:
		_ambient_player.stream = null
	for p in _players:
		p.stop()
		p.stream = null


func stop_ambient() -> void:
	if _ambient_player != null and _ambient_player.playing:
		_ambient_player.stop()


func process_events(events: Array[Dictionary]) -> void:
	for ev in events:
		if str(ev.get("type", "")) != "sfx":
			continue
		var scope := str(ev.get("scope", "global"))
		var key := str(ev.get("key", ""))
		if scope == "fighter":
			play_fighter(str(ev.get("fighter_id", "")), key)
		elif scope == "stage":
			play_stage(key)
		else:
			play_global(key)


func play_global(key: String, volume_db: float = -4.0) -> void:
	if _global_streams.has(key):
		_play_stream(_global_streams[key], volume_db)


func play_stage(key: String, volume_db: float = -3.0) -> void:
	if _stage_streams.has(key):
		_play_stream(_stage_streams[key], volume_db)


func play_fighter(fighter_id: String, key: String, volume_db: float = -3.0) -> void:
	if _fighter_streams.has(fighter_id):
		var bank: Dictionary = _fighter_streams[fighter_id]
		if bank.has(key):
			_play_stream(bank[key], volume_db)


func _play_stream(stream: AudioStream, volume_db: float) -> void:
	if stream == null or _players.is_empty():
		return
	# Prefer a free channel so long SFX (ko.wav / super.wav) are never cut off
	var chosen: AudioStreamPlayer = null
	for i in range(_players.size()):
		var idx := (_cursor + i) % _players.size()
		if not _players[idx].playing:
			chosen = _players[idx]
			_cursor = (idx + 1) % _players.size()
			break
	if chosen == null:
		chosen = _players[_cursor]
		_cursor = (_cursor + 1) % _players.size()
	chosen.stream = stream
	chosen.volume_db = volume_db
	chosen.play()
