extends Node
## 音频系统：SFX / Music 两条总线、24 路播放池、同名音效防叠音、随机音高、音乐交叉淡入淡出。
## 所有声音都由 tools/gen_audio.py 程序合成。F6 静音。

## 每个音效的基础音量（dB），用来平衡合成时的响度差异
const VOL := {
	"swing": -5.0, "enemy_swing": -9.0, "thrust": -3.0, "hit": -8.0, "hit_heavy": -5.0,
	"enemy_die": -5.0, "boss_die": -1.0, "hurt": -5.0, "dash": -5.0, "bolt": -8.0,
	"enemy_bolt": -13.0, "reflect": -3.0, "nova": -4.0, "heal": -3.0, "guard": -4.0,
	"portal": -2.0, "teleport": -3.0, "pick": -3.0, "lock": -5.0, "tick": -6.0,
	"click": -5.0, "start": -2.0, "warn": -7.0, "roar": -2.0, "fizzle": -10.0,
	"victory": -2.0, "death": -2.0,
}
const MIN_GAP_MS := 45
const POOL_SIZE := 24
const MUSIC_DB := -6.0

var muted := false
var _streams := {}
var _pool: Array[AudioStreamPlayer] = []
var _next := 0
## 有位置的声音（敌人、飞弹、Boss）：按离镜头中心的距离衰减，并按左右声像定位
var _pool2d: Array[AudioStreamPlayer2D] = []
var _next2d := 0
const HEAR_DISTANCE := 1100.0   # 超过这个距离（世界像素）就听不到了
var _last := {}
var _music: Array[AudioStreamPlayer] = []
var _music_idx := 0
var _music_name := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false   # 关窗口时先停声音再退出（见 quit_clean）
	_ensure_bus("SFX", 0.0)
	_ensure_bus("Music", MUSIC_DB)
	_silence_tests()
	for n in VOL:
		var p := "res://assets/audio/sfx/%s.wav" % n
		if ResourceLoader.exists(p):
			_streams[n] = load(p)
	for i in POOL_SIZE:
		var a := AudioStreamPlayer.new()
		a.bus = "SFX"
		add_child(a)
		_pool.append(a)
	for i in POOL_SIZE:
		var p2 := AudioStreamPlayer2D.new()
		p2.bus = "SFX"
		p2.max_distance = HEAR_DISTANCE
		p2.attenuation = 1.6          # 越大衰减越快：近处清楚、远处只剩一点
		p2.panning_strength = 1.3     # 左右声像更明显，能听出偷袭方向
		add_child(p2)
		_pool2d.append(p2)
	for i in 2:
		var m := AudioStreamPlayer.new()
		m.bus = "Music"
		m.volume_db = -80.0
		add_child(m)
		_music.append(m)

func _ensure_bus(bus_name: String, db: float) -> void:
	if AudioServer.get_bus_index(bus_name) >= 0:
		return
	AudioServer.add_bus()
	var i := AudioServer.bus_count - 1
	AudioServer.set_bus_name(i, bus_name)
	AudioServer.set_bus_send(i, "Master")
	AudioServer.set_bus_volume_db(i, db)

## 同名音效 45ms 内只响一次（同一帧里十个敌人同时被打，只响一声）
func _allow(sfx_name: String) -> bool:
	if not _streams.has(sfx_name):
		return false
	var now := Time.get_ticks_msec()
	if now - int(_last.get(sfx_name, -1000)) < MIN_GAP_MS:
		return false
	_last[sfx_name] = now
	return true

## 播放无方位音效（玩家自己的动作、UI）。pitch_var：随机音高幅度；vol：在基础音量上再加减（dB）
func play(sfx_name: String, pitch_var := 0.08, vol := 0.0, pitch := 1.0) -> void:
	if not _allow(sfx_name):
		return
	# 找一个空闲的播放器；全在忙就复用最早的那个
	var a: AudioStreamPlayer = null
	for i in POOL_SIZE:
		var c := _pool[(_next + i) % POOL_SIZE]
		if not c.playing:
			a = c
			_next = (_next + i + 1) % POOL_SIZE
			break
	if a == null:
		a = _pool[_next]
		_next = (_next + 1) % POOL_SIZE
	_start(a, sfx_name, pitch_var, vol, pitch)

## 在世界坐标 pos 播放有方位的音效
func play_at(sfx_name: String, pos: Vector2, pitch_var := 0.08, vol := 0.0, pitch := 1.0) -> void:
	if not _allow(sfx_name):
		return
	var a: AudioStreamPlayer2D = null
	for i in POOL_SIZE:
		var c := _pool2d[(_next2d + i) % POOL_SIZE]
		if not c.playing:
			a = c
			_next2d = (_next2d + i + 1) % POOL_SIZE
			break
	if a == null:
		a = _pool2d[_next2d]
		_next2d = (_next2d + 1) % POOL_SIZE
	a.global_position = pos
	_start(a, sfx_name, pitch_var, vol, pitch)

func _start(a: Node, sfx_name: String, pitch_var: float, vol: float, pitch: float) -> void:
	a.stream = _streams[sfx_name]
	a.volume_db = float(VOL.get(sfx_name, -6.0)) + vol
	a.pitch_scale = pitch * (1.0 + randf_range(-pitch_var, pitch_var))
	a.play()

## 测试用：给定世界坐标，估算在当前镜头下的衰减（0~1）和左右声像（-1 左 ~ 1 右）
func hearing(pos: Vector2) -> Vector2:
	var vp := get_viewport()
	var center := vp.get_canvas_transform().affine_inverse() * (vp.get_visible_rect().size * 0.5)
	var d := pos.distance_to(center)
	var gain := pow(maxf(1.0 - d / HEAR_DISTANCE, 0.0), 1.6)
	var pan := clampf((pos.x - center.x) / (vp.get_visible_rect().size.x * 0.5), -1.0, 1.0)
	return Vector2(gain, pan)

func play_music(track: String, fade := 1.2) -> void:
	if track == _music_name:
		return
	var p := "res://assets/audio/music/%s.wav" % track
	if not ResourceLoader.exists(p):
		return
	_music_name = track
	var stream: AudioStream = load(p)
	if stream is AudioStreamWAV:
		var w := stream as AudioStreamWAV
		w.loop_mode = AudioStreamWAV.LOOP_FORWARD
		w.loop_begin = 0
		w.loop_end = int(w.get_length() * w.mix_rate)
	var old := _music[_music_idx]
	_music_idx = 1 - _music_idx
	var cur := _music[_music_idx]
	cur.stream = stream
	cur.volume_db = -40.0
	cur.play()
	var tw := create_tween().set_parallel(true)
	tw.tween_property(cur, "volume_db", 0.0, fade)
	if old.playing:
		tw.tween_property(old, "volume_db", -60.0, fade)
		tw.chain().tween_callback(old.stop)

func stop_music(fade := 1.0) -> void:
	_music_name = ""
	for m in _music:
		if m.playing:
			var tw := create_tween()
			tw.tween_property(m, "volume_db", -60.0, fade)
			tw.tween_callback(m.stop)

## 自动测试（--xxxtest / --autotest / --shot 截图）一律不出声：在总线末尾加一个 -80dB 衰减。
## 不改音量设置和 F6 静音状态，所以检查这些的测试照常工作；正常游玩不受影响。
func _silence_tests() -> void:
	for a in OS.get_cmdline_user_args():
		if a.ends_with("test") or a.begins_with("--shot"):
			var amp := AudioEffectAmplify.new()
			amp.volume_db = -80.0
			AudioServer.add_bus_effect(0, amp)
			return

func toggle_mute() -> bool:
	muted = not muted
	Settings.apply()
	return muted

## 退出前先停掉所有声音，等音频线程释放播放实例后再退出，避免关游戏时报资源泄漏
func quit_clean(code := 0) -> void:
	for a in _pool + _music + _pool2d:
		a.stop()
		a.stream = null
	_streams.clear()
	await get_tree().create_timer(0.15, true, false, true).timeout
	get_tree().quit(code)

func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		quit_clean()

## 测试用：列出已加载的音效数量
func loaded_count() -> int:
	return _streams.size()
