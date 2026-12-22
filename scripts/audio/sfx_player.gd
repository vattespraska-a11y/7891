class_name SfxPlayer
extends RefCounted
## 武侠音频中枢：
## - 优先加载 assets/audio/ 真实古风 BGM 与 CC0 刀剑/振刀/处决音效
## - 缺失时自动无缝回退到纯 GDScript 合成 PCM AudioStreamWAV
## - 无头模式自动静默，支持一键静音与战斗/探索动态音量切换。

const SAMPLE_RATE := 22050
const BGM_PATH := "res://assets/audio/bgm.ogg"
const FILE_MAP := {
	"slash": "res://assets/audio/swing.wav",
	"skill": "res://assets/audio/swing_heavy.wav",
	"hit": "res://assets/audio/hit.wav",
	"heavy": "res://assets/audio/swing_heavy.wav",
	"hurt": "res://assets/audio/hurt.wav",
	"guard": "res://assets/audio/parry.wav",
	"parry": "res://assets/audio/parry.wav",
	"execute": "res://assets/audio/execute.wav",
	"charge": "res://assets/audio/charge.wav",
	"levelup": "res://assets/audio/levelup.wav",
	"dash": "res://assets/audio/hook.wav",
	"ui_click": "res://assets/audio/select.wav",
	"ui_open": "res://assets/audio/select.wav",
	"defeat": "res://assets/audio/die.wav",
}

static var _cache: Dictionary = {}
static var _disabled := false
static var muted := false
static var _bgm_player: AudioStreamPlayer = null

static func _can_play() -> bool:
	if _disabled or muted:
		return false
	if DisplayServer.get_name() == "headless":
		_disabled = true
		return false
	return true

static func start_bgm(host: Node) -> void:
	if not _can_play() or host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return
	if _bgm_player != null and is_instance_valid(_bgm_player):
		if not _bgm_player.playing:
			_bgm_player.play()
		return
	if not ResourceLoader.exists(BGM_PATH):
		return
	var stream := load(BGM_PATH) as AudioStream
	if stream == null:
		return
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = true
	_bgm_player = AudioStreamPlayer.new()
	_bgm_player.name = "ShanheBGM"
	_bgm_player.stream = stream
	_bgm_player.volume_db = -14.0
	host.get_tree().root.add_child(_bgm_player)
	_bgm_player.play()

static func set_bgm_combat(in_combat: bool) -> void:
	if _bgm_player == null or not is_instance_valid(_bgm_player):
		return
	_bgm_player.volume_db = -10.5 if in_combat else -14.0
	_bgm_player.pitch_scale = 1.04 if in_combat else 1.0

static func toggle_mute(host: Node = null) -> bool:
	muted = not muted
	if _bgm_player != null and is_instance_valid(_bgm_player):
		_bgm_player.stream_paused = muted
	elif not muted and host != null:
		start_bgm(host)
	return muted

static func play(host: Node, kind: String, volume_db: float = -6.0, pitch: float = 1.0) -> void:
	if not _can_play() or host == null or not is_instance_valid(host) or not host.is_inside_tree():
		return
	var stream := _stream_for(kind)
	if stream == null:
		return
	var player := AudioStreamPlayer.new()
	player.stream = stream
	player.volume_db = volume_db
	player.pitch_scale = clampf(pitch, 0.5, 2.0)
	host.get_tree().root.add_child(player)
	player.finished.connect(player.queue_free)
	player.play()

static func _stream_for(kind: String) -> AudioStream:
	if _cache.has(kind):
		return _cache[kind] as AudioStream
	# 优先加载真实录音/高保真 WAV 资产
	if FILE_MAP.has(kind):
		var path := str(FILE_MAP[kind])
		if ResourceLoader.exists(path):
			var loaded := load(path) as AudioStream
			if loaded != null:
				_cache[kind] = loaded
				return loaded
	var stream: AudioStreamWAV = null
	match kind:
		"slash":
			stream = _synth_slash(0.20, 620.0, 170.0, 0.55)
		"skill", "execute":
			stream = _synth_skill()
		"hit", "hurt":
			stream = _synth_hit(0.18, 150.0, 0.85)
		"heavy":
			stream = _synth_hit(0.32, 95.0, 1.0)
		"guard", "parry":
			stream = _synth_clang()
		"charge":
			stream = _synth_charge()
		"heal":
			stream = _synth_chime([523.25, 659.25, 783.99, 1046.5], 0.08, 0.45)
		"encounter", "chest":
			stream = _synth_chime([392.0, 440.0, 587.33, 783.99], 0.075, 0.42)
		"levelup":
			stream = _synth_chime([293.66, 392.0, 440.0, 587.33, 880.0], 0.09, 0.60)
		"dash":
			stream = _synth_slash(0.16, 480.0, 960.0, 0.42)
		"pulse":
			stream = _synth_chime([440.0, 659.25], 0.09, 0.50)
		"ui_click":
			stream = _synth_tick(560.0, 0.045)
		"ui_open":
			stream = _synth_chime([392.0, 523.25], 0.045, 0.16)
		"victory":
			stream = _synth_chime([293.66, 329.63, 440.0, 587.33], 0.11, 0.72)
		"defeat":
			stream = _synth_chime([329.63, 293.66, 220.0], 0.14, 0.65)
	if stream != null:
		_cache[kind] = stream
	return stream

static func _make_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		var v := clampi(int(round(clampf(samples[i], -1.0, 1.0) * 32767.0)), -32768, 32767)
		data[i * 2] = v & 0xFF
		data[i * 2 + 1] = (v >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav

static func _synth_slash(dur: float, f0: float, f1: float, noise_mix: float) -> AudioStreamWAV:
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4099
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		var env := sin(t * PI) * pow(1.0 - t, 0.7)
		var freq := lerpf(f0, f1, t)
		phase += TAU * freq / float(SAMPLE_RATE)
		var n := rng.randf_range(-1.0, 1.0)
		var tone := sin(phase) * (1.0 - noise_mix) + n * noise_mix
		buf[i] = tone * env * 0.65
	return _make_wav(buf)

static func _synth_skill() -> AudioStreamWAV:
	var dur := 0.36
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 8821
	var p1 := 0.0
	var p2 := 0.0
	for i in count:
		var t := float(i) / float(count)
		var env := sin(minf(1.0, t * 4.5) * PI * 0.5) * exp(-t * 4.2)
		var f1 := lerpf(920.0, 440.0, t)
		var f2 := lerpf(1380.0, 660.0, t)
		p1 += TAU * f1 / float(SAMPLE_RATE)
		p2 += TAU * f2 / float(SAMPLE_RATE)
		var metallic := (sin(p1) + 0.55 * sin(p2)) * 0.5
		var whoosh := rng.randf_range(-1.0, 1.0) * maxf(0.0, 1.0 - t * 2.2) * 0.38
		buf[i] = (metallic + whoosh) * env * 0.75
	return _make_wav(buf)

static func _synth_hit(dur: float, base_freq: float, punch: float) -> AudioStreamWAV:
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		var env := exp(-t * 11.0)
		var freq := lerpf(base_freq * 1.9, base_freq * 0.45, minf(1.0, t * 2.5))
		phase += TAU * freq / float(SAMPLE_RATE)
		var body := sin(phase) * 0.78
		var crack := rng.randf_range(-1.0, 1.0) * exp(-t * 28.0) * 0.55
		buf[i] = (body + crack) * env * punch * 0.85
	return _make_wav(buf)

static func _synth_clang() -> AudioStreamWAV:
	var dur := 0.28
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	var freqs := [740.0, 1185.0, 1890.0, 2610.0]
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var u := float(i) / float(count)
		var env := exp(-u * 6.5)
		var sum := 0.0
		for k in freqs.size():
			sum += sin(TAU * freqs[k] * t) * (1.0 / float(k + 1))
		buf[i] = sum * env * 0.45
	return _make_wav(buf)

static func _synth_charge() -> AudioStreamWAV:
	var dur := 0.34
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	var phase := 0.0
	for i in count:
		var t := float(i) / float(count)
		var env := sin(t * PI) * 0.65
		var freq := lerpf(110.0, 260.0, t * t)
		phase += TAU * freq / float(SAMPLE_RATE)
		buf[i] = (sin(phase) * 0.7 + sin(phase * 2.0) * 0.3) * env
	return _make_wav(buf)

static func _synth_chime(notes: Array, step_s: float, tail_s: float) -> AudioStreamWAV:
	var total := step_s * float(maxi(0, notes.size() - 1)) + tail_s
	var count := int(total * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	for n_idx in notes.size():
		var freq := float(notes[n_idx])
		var start_i := int(float(n_idx) * step_s * SAMPLE_RATE)
		var len_i := int(tail_s * SAMPLE_RATE)
		for j in len_i:
			var idx := start_i + j
			if idx >= count:
				break
			var t := float(j) / float(SAMPLE_RATE)
			var u := float(j) / float(len_i)
			var env := minf(1.0, u * 25.0) * exp(-u * 5.2)
			var tone := sin(TAU * freq * t) * 0.7 + sin(TAU * freq * 2.0 * t) * 0.22
			buf[idx] += tone * env * 0.35
	return _make_wav(buf)

static func _synth_tick(freq: float, dur: float) -> AudioStreamWAV:
	var count := int(dur * SAMPLE_RATE)
	var buf := PackedFloat32Array()
	buf.resize(count)
	for i in count:
		var t := float(i) / float(SAMPLE_RATE)
		var u := float(i) / float(count)
		var env := exp(-u * 14.0)
		buf[i] = sin(TAU * freq * t) * env * 0.42
	return _make_wav(buf)

static func clear_cache() -> void:
	_cache.clear()
	if _bgm_player != null and is_instance_valid(_bgm_player):
		_bgm_player.queue_free()
	_bgm_player = null
