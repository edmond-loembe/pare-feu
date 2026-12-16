extends Node2D
## PARE-FEU : défense en couloirs, thème IA et sécurité.
## Tout est dessiné en code (néons sur fond de nuit). Effekseer pour les explosions.

const COLS := 5
const ROWS := 7
const W := 720.0

enum State { MENU, PLAY, WIN, LOSE }

const DEF := {
	"gen":    {"cost": 50,  "hp": 60.0,  "col": Color(0.35, 0.95, 1.0)},
	"turret": {"cost": 100, "hp": 70.0,  "col": Color(0.3, 0.6, 1.0)},
	"wall":   {"cost": 50,  "hp": 320.0, "col": Color(0.5, 0.75, 1.0)},
	"lure":   {"cost": 75,  "hp": 120.0, "col": Color(1.0, 0.8, 0.25)},
	"probe":  {"cost": 125, "hp": 60.0,  "col": Color(0.35, 1.0, 0.6)},
}
const CARD_ORDER := ["gen", "turret", "wall", "lure", "probe"]

const EN := {
	"crawler":  {"hp": 30.0,  "speed": 70.0, "dps": 12.0, "r": 13.0, "col": Color(1.0, 0.22, 0.3),  "pts": 1},
	"injector": {"hp": 55.0,  "speed": 46.0, "dps": 0.0,  "r": 16.0, "col": Color(1.0, 0.2, 0.85),  "pts": 3},
	"autonome": {"hp": 75.0,  "speed": 58.0, "dps": 14.0, "r": 15.0, "col": Color(1.0, 0.55, 0.15), "pts": 2},
	"gouffre":  {"hp": 120.0, "speed": 30.0, "dps": 10.0, "r": 20.0, "col": Color(0.65, 0.3, 1.0),  "pts": 4},
	"poison":   {"hp": 85.0,  "speed": 40.0, "dps": 10.0, "r": 17.0, "col": Color(0.6, 1.0, 0.25),  "pts": 3},
}

const RED := Color(1.0, 0.15, 0.25)
const BLUE := Color(0.25, 0.7, 1.0)
const BG := Color(0.02, 0.03, 0.07)

class Defense:
	var kind: String
	var c: int
	var r: int
	var hp: float
	var maxhp: float
	var cd := 0.0
	var hijacked := false
	var flash := 0.0
	var born := 0.0

class Enemy:
	var kind: String
	var lane: int
	var x: float
	var y: float
	var hp: float
	var maxhp: float
	var speed: float
	var dps: float
	var rad: float
	var lured := false
	var lane_cd := 0.0
	var blocked_t := 0.0
	var group := -1
	var is_node := false
	var flash := 0.0
	var boss := false

class Bolt:
	var x: float
	var y: float
	var c: int
	var down := false
	var dmg := 20.0

class Packet:
	var pos: Vector2
	var target_y: float
	var life := 9.0
	var value := 25

var state: int = State.MENU
var t := 0.0
var H := 1280.0
var grid_top := 230.0
var cell_w := 128.0
var cell_h := 120.0
var grid_x := 40.0
var core_y := 1100.0
var card_y := 1130.0

var energy := 150
var energy_acc := 0.0
var shields := 3
var defs := {}            # Vector2i -> Defense
var enemies: Array[Enemy] = []
var bolts: Array[Bolt] = []
var packets: Array[Packet] = []
var wave := 0
var wave_queue: Array = []   # [delay, kind, lane, group, is_node]
var spawn_t := 0.0
var phase := "idle"         # idle / scan / spawn / clear / boss
var phase_t := 0.0
var scan_cols: Array[int] = []
var sky_t := 6.0
var shake := 0.0
var drag_kind := ""
var drag_from := Vector2i(-1, -1)
var drag_pos := Vector2.ZERO
var pressing := false
var placed_any := false
var group_seq := 0
var boss_hijack_t := 0.0
var boss_beam_col := -1
var boss_beam_t := 0.0
var boss_spawn_t := 0.0
var wow_done := false
var score := 0
var best := 0
var end_t := 0.0
var play_time := 0.0
var stats := {"kills": 0, "hijacks": 0, "purges": 0}
var eye_look := Vector2.ZERO
var flash_screen := 0.0
var msg := ""
var msg_t := 0.0

var fx_burst: EffekseerEffect = preload("res://fx/Simple_Turbulence_Fireworks.efkefc")
var fx_ring: EffekseerEffect = preload("res://fx/Simple_Ring_Shape2.efkefc")
var sfx := {}
var players: Array[AudioStreamPlayer] = []
var font: Font
var debug_rich := false
var debug_boss := false
var use3d := true
var debug_demo := false
var view3d = null
var base_ts := 1.0
var slowmo := 0.0

func _ready() -> void:
	var orb: FontFile = load("res://assets/font/Orbitron.ttf")
	orb.fallbacks = [ThemeDB.fallback_font]
	font = orb
	for n in ["place", "shot", "hit", "collect", "hijack", "purge", "alarm", "scan", "core", "win", "lose", "wave"]:
		sfx[n] = load("res://sfx/%s.wav" % n)
	for i in 10:
		var p := AudioStreamPlayer.new()
		add_child(p)
		players.append(p)
	_load_best()
	AudioServer.set_bus_volume_db(0, -16.0)
	if OS.has_feature("web"):
		var h := str(JavaScriptBridge.eval("window.location.hash", true))
		if h.contains("fast"):
			base_ts = 4.0
			Engine.time_scale = 4.0
		use3d = not h.contains("2d")
		debug_rich = h.contains("rich")
		debug_boss = h.contains("boss")
		debug_demo = h.contains("demo")
	get_viewport().size_changed.connect(_layout)
	_layout()
	if use3d:
		view3d = load("res://game/view3d.gd").new()
		add_child(view3d)
		view3d.setup(self)

var vscale := 1.0
var vox := 0.0

func _layout() -> void:
	var s := get_viewport_rect().size
	if s.x <= 0 or s.y <= 0:
		return
	if s.x / s.y > 0.6:
		# écran large (PC) : on garde le portrait au centre
		H = 1280.0
		vscale = s.y / H
		vox = (s.x - W * vscale) / 2.0
	else:
		vscale = s.x / W
		H = s.y / vscale
		vox = 0.0
	grid_top = 250.0
	card_y = H - 150.0
	core_y = card_y - 40.0
	cell_h = (core_y - 20.0 - grid_top) / ROWS
	cell_w = (W - 2 * grid_x) / COLS

# ---------------------------------------------------------------- helpers
func play(n: String, vol := 0.0) -> void:
	for p in players:
		if not p.playing:
			p.stream = sfx[n]
			p.volume_db = vol
			p.play()
			return

func col_x(c: int) -> float:
	return grid_x + (c + 0.5) * cell_w

func row_y(r: int) -> float:
	return grid_top + (r + 0.5) * cell_h

func cell_at(p: Vector2) -> Vector2i:
	if p.x < grid_x or p.x >= W - grid_x or p.y < grid_top or p.y >= grid_top + ROWS * cell_h:
		return Vector2i(-1, -1)
	return Vector2i(int((p.x - grid_x) / cell_w), int((p.y - grid_top) / cell_h))

func grid_cell(p: Vector2) -> Vector2i:
	if use3d:
		return cell_at(view3d.screen_to_logic(p))
	return cell_at(p)

## position écran (coordonnées de dessin) d'un point logique du jeu
func scr(p: Vector2, h := 0.0) -> Vector2:
	return view3d.to_screen(p, h) if use3d else p

func burst(p: Vector2, big := false, ring := false) -> void:
	if use3d:
		view3d.burst(p, big, ring)
		return
	var em := EffekseerEmitter2D.new()
	em.effect = fx_ring if ring else fx_burst
	em.position = Vector2(vox, 0) + p * vscale
	em.scale = Vector2.ONE * (55.0 if big else 22.0) * vscale
	em.z_index = 5
	add_child(em)
	em.play()
	get_tree().create_timer(3.0).timeout.connect(em.queue_free)

func say(s: String) -> void:
	msg = s
	msg_t = 2.2

# ---------------------------------------------------------------- game flow
func start_game() -> void:
	state = State.PLAY
	t = 0.0
	play_time = 0.0
	energy = 5000 if debug_rich else 150
	shields = 3
	defs.clear()
	enemies.clear()
	bolts.clear()
	packets.clear()
	wave = 4 if debug_boss else 0
	phase = "idle"
	phase_t = 12.0 if debug_boss else 3.0
	placed_any = false
	wow_done = false
	stats = {"kills": 0, "hijacks": 0, "purges": 0}
	boss_beam_col = -1
	play("wave")
	if debug_demo:
		# disposition de démonstration (tests visuels et plans de la vidéo)
		var lay := {Vector2i(0, 6): "gen", Vector2i(1, 6): "gen", Vector2i(3, 6): "gen", Vector2i(4, 6): "gen",
			Vector2i(0, 5): "turret", Vector2i(1, 5): "turret", Vector2i(2, 5): "turret", Vector2i(3, 5): "turret", Vector2i(4, 5): "turret",
			Vector2i(2, 6): "probe", Vector2i(1, 3): "wall", Vector2i(2, 3): "wall", Vector2i(3, 3): "wall", Vector2i(0, 4): "lure", Vector2i(4, 4): "turret"}
		for c in lay:
			var df := Defense.new()
			df.kind = lay[c]
			df.c = c.x
			df.r = c.y
			df.maxhp = DEF[df.kind]["hp"]
			df.hp = df.maxhp
			df.born = t
			df.cd = 1.0
			defs[c] = df
		placed_any = true

func next_wave() -> void:
	wave += 1
	phase = "scan"
	phase_t = 2.0
	play("scan", -4.0)
	_plan_wave()

func _counts() -> Dictionary:
	var d := {"gen": 0, "turret": 0, "wall": 0, "lure": 0, "probe": 0}
	var per_col: Array = []
	for c in COLS:
		per_col.append({"gen": 0, "turret": 0, "wall": 0, "lure": 0, "probe": 0, "all": 0})
	for k in defs:
		var df: Defense = defs[k]
		if df.hijacked:
			continue
		d[df.kind] += 1
		per_col[df.c][df.kind] += 1
		per_col[df.c]["all"] += 1
	d["cols"] = per_col
	return d

func _pick_lane(per_col: Array, key: String, prefer_more: bool) -> int:
	var weights: Array[float] = []
	var tot := 0.0
	for c in COLS:
		var v: float = per_col[c][key]
		var w := (1.0 + v * 2.0) if prefer_more else 1.0 / (1.0 + v)
		weights.append(w)
		tot += w
	var r := randf() * tot
	for c in COLS:
		r -= weights[c]
		if r <= 0.0:
			return c
	return COLS - 1

## L'IA analyse ta défense et compose la vague qui la contre.
func _plan_wave() -> void:
	wave_queue.clear()
	scan_cols.clear()
	if wave >= 5:
		return
	var cnt := _counts()
	var per_col: Array = cnt["cols"]
	var budget: int = [0, 5, 15, 24, 34][wave]
	var gap: float = [0, 3.6, 2.1, 1.7, 1.5][wave]
	var types := ["crawler"]
	if wave >= 2: types.append("injector")
	if wave >= 3: types.append_array(["autonome", "gouffre"])
	if wave >= 4: types.append("poison")
	var wts := {
		"crawler": 3.0,
		"injector": 0.6 + cnt["turret"] * 0.7 + cnt["probe"] * 0.3,
		"autonome": 0.6 + cnt["wall"] * 0.9 + cnt["lure"] * 0.5,
		"gouffre": 0.3 + cnt["gen"] * 0.35,
		"poison": 0.8 + cnt["turret"] * 0.3,
	}
	var delay := 2.0 if wave == 1 else 0.0
	var guard := 0
	while budget > 0 and guard < 100:
		guard += 1
		# vague 4 : groupes coordonnés reliés par des fils de lumière
		if wave == 4 and randf() < 0.3 and budget >= 3:
			var lane0 := randi_range(0, COLS - 3)
			group_seq += 1
			for i in 3:
				wave_queue.append([delay, "crawler" if i != 1 else "autonome", lane0 + i, group_seq, i == 1])
			budget -= 4
			delay += gap * 1.5
			continue
		var tot := 0.0
		for k in types: tot += wts[k]
		var r := randf() * tot
		var kind: String = types[0]
		for k in types:
			r -= wts[k]
			if r <= 0.0:
				kind = k
				break
		var lane := 0
		match kind:
			"injector": lane = _pick_lane(per_col, "turret", true)
			"autonome": lane = _pick_lane(per_col, "wall", true)
			_:
				if wave == 1:
					lane = 2 if wave_queue.size() < 3 else randi_range(1, 3)
				elif randf() < 0.5:
					lane = _pick_lane(per_col, "all", false)
				else:
					lane = randi() % COLS
		if kind != "crawler" and not scan_cols.has(lane):
			scan_cols.append(lane)
		wave_queue.append([delay, kind, lane, -1, false])
		budget -= EN[kind]["pts"]
		delay += gap * randf_range(0.7, 1.3)
	if scan_cols.is_empty():
		scan_cols.append(randi() % COLS)

func spawn(kind: String, lane: int, group := -1, node := false) -> Enemy:
	var e := Enemy.new()
	var d: Dictionary = EN[kind]
	e.kind = kind
	e.lane = lane
	e.x = col_x(lane)
	e.y = grid_top - 40.0
	e.maxhp = d["hp"] * (1.0 + 0.2 * max(0, wave - 2))
	e.hp = e.maxhp
	e.speed = d["speed"] * randf_range(0.92, 1.08) * (0.8 if wave <= 1 else 1.0)
	e.dps = d["dps"]
	e.rad = d["r"]
	e.group = group
	e.is_node = node
	if node:
		e.rad *= 1.3
		e.maxhp *= 1.5
		e.hp = e.maxhp
	enemies.append(e)
	return e

func spawn_boss() -> void:
	var e := spawn("gouffre", 2)
	e.kind = "boss"
	e.boss = true
	e.maxhp = 2200.0
	e.hp = e.maxhp
	e.rad = 46.0
	e.speed = 7.0
	e.dps = 40.0
	e.y = grid_top - 30.0
	boss_hijack_t = 7.0
	boss_spawn_t = 2.0
	play("alarm")
	shake = 0.6

# ---------------------------------------------------------------- input
func _unhandled_input(ev: InputEvent) -> void:
	var p := Vector2.ZERO
	if ev is InputEventMouseButton or ev is InputEventMouseMotion:
		p = (ev.position - Vector2(vox, 0)) / vscale
	else:
		return
	if ev is InputEventMouseButton and ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_press(p)
		else:
			_release(p)
	elif ev is InputEventMouseMotion and pressing:
		drag_pos = p

func _press(p: Vector2) -> void:
	pressing = true
	drag_pos = p
	if state == State.MENU:
		if p.distance_to(Vector2(W / 2, H * 0.62)) < 140:
			start_game()
		return
	if state == State.WIN or state == State.LOSE:
		if end_t > 1.2 and p.distance_to(Vector2(W / 2, H * 0.72)) < 130:
			start_game()
		return
	# paquets d'énergie
	for pk in packets:
		var pp: Vector2 = view3d.world_to_screen(view3d.packet_pos(pk)) if use3d else pk.pos
		if pp.distance_to(p) < (64 if use3d else 52):
			energy += pk.value
			pk.life = -1.0
			play("collect", -3.0)
			return
	# cartes
	if p.y > card_y - 10:
		var i := int(p.x / (W / CARD_ORDER.size()))
		i = clampi(i, 0, CARD_ORDER.size() - 1)
		drag_kind = CARD_ORDER[i]
		drag_from = Vector2i(-1, -1)
		return
	var c := grid_cell(p)
	if c.x >= 0 and defs.has(c):
		var df: Defense = defs[c]
		if df.hijacked:
			if energy >= 25:
				energy -= 25
				_purge(df)
			else:
				say("énergie")
			return
		drag_kind = df.kind
		drag_from = c

func _release(p: Vector2) -> void:
	pressing = false
	if state != State.PLAY or drag_kind == "":
		drag_kind = ""
		return
	var c := grid_cell(p)
	if drag_from.x >= 0:
		# déplacer hors de la grille = recycler
		if c.x < 0 and defs.has(drag_from):
			var df: Defense = defs[drag_from]
			energy += int(DEF[df.kind]["cost"] / 2)
			burst(Vector2(col_x(df.c), row_y(df.r)), false, true)
			defs.erase(drag_from)
			play("purge", -6.0)
	elif c.x >= 0 and not defs.has(c):
		var cost: int = DEF[drag_kind]["cost"]
		if energy >= cost:
			energy -= cost
			var df := Defense.new()
			df.kind = drag_kind
			df.c = c.x
			df.r = c.y
			df.maxhp = DEF[drag_kind]["hp"]
			df.hp = df.maxhp
			df.born = t
			df.cd = 1.0
			defs[c] = df
			placed_any = true
			eye_look = Vector2(col_x(c.x), row_y(c.y))
			play("place")
		else:
			say("énergie")
	drag_kind = ""
	drag_from = Vector2i(-1, -1)

func _purge(df: Defense) -> void:
	df.hijacked = false
	df.hp = max(df.hp, df.maxhp * 0.5)
	df.flash = 0.5
	stats["purges"] += 1
	burst(Vector2(col_x(df.c), row_y(df.r)), false, true)
	play("purge")

func _hijack(df: Defense) -> void:
	if df.hijacked:
		return
	df.hijacked = true
	df.flash = 0.6
	stats["hijacks"] += 1
	burst(Vector2(col_x(df.c), row_y(df.r)), false, true)
	play("hijack", -2.0)

# ---------------------------------------------------------------- update
func _process(delta: float) -> void:
	if slowmo > 0.0:
		slowmo -= delta / Engine.time_scale
		Engine.time_scale = base_ts * (0.3 if slowmo > 0.0 else 1.0)
	t += delta
	shake = max(0.0, shake - delta)
	flash_screen = max(0.0, flash_screen - delta)
	msg_t -= delta
	if state == State.PLAY:
		_update_play(delta)
	elif state == State.WIN or state == State.LOSE:
		end_t += delta
	queue_redraw()

func _update_play(dt: float) -> void:
	play_time += dt
	energy_acc += dt
	if energy_acc >= 1.0:
		energy_acc -= 1.0
		energy += 1
	_update_waves(dt)
	_update_defs(dt)
	_update_enemies(dt)
	_update_bolts(dt)
	_update_packets(dt)
	if shields <= 0:
		_end(false)

func _update_waves(dt: float) -> void:
	phase_t -= dt
	match phase:
		"idle":
			if phase_t <= 0.0:
				next_wave()
		"scan":
			if phase_t <= 0.0:
				if wave >= 5:
					phase = "boss"
					spawn_boss()
				else:
					phase = "spawn"
					spawn_t = 0.0
					play("wave", -4.0)
		"spawn":
			spawn_t += dt
			while not wave_queue.is_empty() and wave_queue[0][0] <= spawn_t:
				var q: Array = wave_queue.pop_front()
				spawn(q[1], q[2], q[3], q[4])
			if wave_queue.is_empty():
				phase = "clear"
				phase_t = 8.0
		"clear":
			if enemies.is_empty() or phase_t <= 0.0:
				phase = "idle"
				phase_t = 2.5
		"boss":
			_update_boss(dt)

func _boss() -> Enemy:
	for e in enemies:
		if e.boss:
			return e
	return null

func _update_boss(dt: float) -> void:
	var b := _boss()
	if b == null:
		_end(true)
		return
	boss_spawn_t -= dt
	if boss_spawn_t <= 0.0:
		boss_spawn_t = 1.9
		spawn(["crawler", "crawler", "injector", "autonome"][randi() % 4], randi() % COLS)
	boss_hijack_t -= dt
	if boss_beam_col >= 0:
		boss_beam_t -= dt
		if boss_beam_t <= 0.0:
			# LE moment wow : toute la colonne bascule
			var n := 0
			for k in defs:
				var df: Defense = defs[k]
				if df.c == boss_beam_col and not df.hijacked:
					_hijack(df)
					n += 1
			if n > 0:
				slowmo = 1.2
				shake = 0.8
				flash_screen = 0.5
				play("alarm", -2.0)
			boss_beam_col = -1
	elif boss_hijack_t <= 0.0:
		boss_hijack_t = 9.0
		var per_col: Array = _counts()["cols"]
		var best_c := 0
		var best_v := -1.0
		for c in COLS:
			var v: float = per_col[c]["turret"] * 3 + per_col[c]["all"]
			if v > best_v:
				best_v = v
				best_c = c
		boss_beam_col = best_c
		boss_beam_t = 1.6
		play("scan")

func _update_defs(dt: float) -> void:
	var poisoned_cols := {}
	for e in enemies:
		if e.kind == "poison" and e.y > grid_top:
			poisoned_cols[e.lane] = true
	var dead: Array = []
	for k in defs:
		var df: Defense = defs[k]
		df.flash = max(0.0, df.flash - dt)
		var slow := 2.0 if poisoned_cols.has(df.c) else 1.0
		if poisoned_cols.has(df.c):
			df.hp -= 2.5 * dt
		df.cd -= dt / slow
		var pos := Vector2(col_x(df.c), row_y(df.r))
		if df.hijacked:
			# une défense retournée attaque ses voisines
			for o in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var nk: Vector2i = k + o
				if defs.has(nk) and not defs[nk].hijacked:
					defs[nk].hp -= 8.0 * dt
			if df.kind == "gen":
				energy_acc -= dt * 2.0
			if df.kind == "turret" and df.cd <= 0.0:
				df.cd = 1.3
				_fire(df, true)
		else:
			match df.kind:
				"gen":
					if df.cd <= 0.0:
						df.cd = 8.0
						if t - df.born > 1.0:
							var pk := Packet.new()
							pk.pos = pos + Vector2(randf_range(-20, 20), -10)
							pk.target_y = pos.y - 30
							packets.append(pk)
				"turret":
					if df.cd <= 0.0:
						for e in enemies:
							if e.lane == df.c and e.y < pos.y and e.y > grid_top - 60 and absf(e.x - pos.x) < cell_w * 0.5:
								df.cd = 1.0
								_fire(df, false)
								break
				"probe":
					if df.cd <= 0.0:
						df.cd = 3.5
						df.flash = 0.35
						var purged := false
						for dx in [-1, 0, 1]:
							for dy in [-1, 0, 1]:
								var nk2: Vector2i = k + Vector2i(dx, dy)
								if defs.has(nk2):
									var o2: Defense = defs[nk2]
									if o2.hijacked:
										if not purged:
											_purge(o2)
											purged = true
									else:
										o2.hp = min(o2.maxhp, o2.hp + 20.0)
		if df.hp <= 0.0:
			dead.append(k)
	for k in dead:
		var df: Defense = defs[k]
		burst(Vector2(col_x(df.c), row_y(df.r)))
		defs.erase(k)
		play("hit", -4.0)

func _fire(df: Defense, down: bool) -> void:
	var b := Bolt.new()
	b.c = df.c
	b.x = col_x(df.c)
	b.y = row_y(df.r) + (cell_h * 0.4 if down else -cell_h * 0.4)
	b.down = down
	b.dmg = 15.0 if down else 20.0
	bolts.append(b)
	play("shot", -18.0)

func _blocker(e: Enemy) -> Defense:
	var front := e.y + e.rad
	for k in defs:
		var df: Defense = defs[k]
		if df.hijacked or df.c != e.lane:
			continue
		var top := grid_top + df.r * cell_h + 8
		var bot := top + cell_h - 16
		if front >= top and e.y < bot:
			return df
	return null

func _group_protected(e: Enemy) -> bool:
	if e.group < 0 or e.is_node:
		return false
	for o in enemies:
		if o.group == e.group and o.is_node and o.hp > 0:
			return true
	return false

func damage(e: Enemy, d: float) -> void:
	if _group_protected(e):
		d *= 0.4
	e.hp -= d
	e.flash = 0.12

func _update_enemies(dt: float) -> void:
	var gone: Array[Enemy] = []
	for e in enemies:
		e.flash = max(0.0, e.flash - dt)
		e.lane_cd -= dt
		var tx := col_x(e.lane)
		if e.boss:
			e.x = W / 2 + sin(t * 0.5) * (W / 2 - grid_x - cell_w * 0.5)
			e.lane = clampi(int((e.x - grid_x) / cell_w), 0, COLS - 1)
			e.y += e.speed * dt
			var bk := _blocker(e)
			if bk:
				bk.hp -= e.dps * dt
				e.y -= e.speed * dt * 0.7
			if e.y >= core_y:
				shields = 0
		elif absf(e.x - tx) > 2.0:
			e.x = move_toward(e.x, tx, 260.0 * dt)
		else:
			e.x = tx
			var bk := _blocker(e)
			if bk:
				e.blocked_t += dt
				if e.kind == "injector":
					_hijack(bk)
					e.hp = 0
				elif e.kind == "autonome" and e.blocked_t > 0.7 and e.lane_cd <= 0.0:
					var per_col: Array = _counts()["cols"]
					var opts: Array[int] = []
					for nl in [e.lane - 1, e.lane + 1]:
						if nl >= 0 and nl < COLS:
							opts.append(nl)
					opts.sort_custom(func(a, b): return per_col[a]["all"] < per_col[b]["all"])
					e.lane = opts[0]
					e.lane_cd = 2.0
					e.blocked_t = 0.0
				else:
					bk.hp -= e.dps * dt
					bk.flash = 0.05
			else:
				e.blocked_t = 0.0
				e.y += e.speed * dt
				# leurre : attire les couloirs voisins
				if not e.lured:
					for k in defs:
						var df: Defense = defs[k]
						if df.kind == "lure" and not df.hijacked and absi(df.c - e.lane) == 1:
							var ly := row_y(df.r)
							if ly - e.y > 0 and ly - e.y < cell_h * 2.5:
								e.lane = df.c
								e.lured = true
								break
		if e.kind == "gouffre" and e.y > grid_top:
			energy_acc -= dt * 3.0
		if not e.boss and e.y >= core_y:
			shields -= 1
			e.hp = -999
			shake = 0.5
			flash_screen = 0.4
			play("core")
		if e.hp <= 0:
			gone.append(e)
	for e in gone:
		if e.hp > -900:
			stats["kills"] += 1
			burst(Vector2(e.x, e.y), e.boss)
			if randf() < 0.18:
				var pk := Packet.new()
				pk.pos = Vector2(e.x, e.y)
				pk.target_y = e.y
				packets.append(pk)
			play("hit", -6.0)
		enemies.erase(e)
	while energy_acc <= -1.0:
		energy_acc += 1.0
		energy = max(0, energy - 1)

func _update_bolts(dt: float) -> void:
	var gone: Array[Bolt] = []
	for b in bolts:
		if b.down:
			b.y += 650.0 * dt
			for k in defs:
				var df: Defense = defs[k]
				if df.c == b.c and not df.hijacked and absf(row_y(df.r) - b.y) < cell_h * 0.35:
					df.hp -= b.dmg
					df.flash = 0.1
					gone.append(b)
					break
			if b.y > core_y:
				gone.append(b)
		else:
			b.y -= 750.0 * dt
			for e in enemies:
				if absf(e.x - b.x) < cell_w * 0.45 and absf(e.y - b.y) < e.rad + 10:
					damage(e, b.dmg)
					gone.append(b)
					break
			if b.y < grid_top - 80:
				gone.append(b)
	for b in gone:
		bolts.erase(b)

func _update_packets(dt: float) -> void:
	sky_t -= dt
	if sky_t <= 0.0:
		sky_t = randf_range(7.0, 10.0)
		var pk := Packet.new()
		pk.pos = Vector2(randf_range(grid_x + 40, W - grid_x - 40), grid_top - 40)
		pk.target_y = randf_range(grid_top + 100, core_y - 120)
		packets.append(pk)
	for pk in packets:
		pk.life -= dt
		if pk.pos.y < pk.target_y:
			pk.pos.y += 90.0 * dt
	packets = packets.filter(func(p): return p.life > 0.0)

func _end(win: bool) -> void:
	state = State.WIN if win else State.LOSE
	end_t = 0.0
	score = stats["kills"] * 10 + shields * 500 + energy + (1000 if win else wave * 100)
	if score > best:
		best = score
		_save_best()
	play("win" if win else "lose")
	if win:
		flash_screen = 1.0
		burst(Vector2(W / 2, 140), true)

func _load_best() -> void:
	if FileAccess.file_exists("user://best.txt"):
		var f := FileAccess.open("user://best.txt", FileAccess.READ)
		best = int(f.get_as_text())

func _save_best() -> void:
	var f := FileAccess.open("user://best.txt", FileAccess.WRITE)
	if f:
		f.store_string(str(best))

# ---------------------------------------------------------------- draw
func glow(p: Vector2, r: float, c: Color, a := 1.0) -> void:
	draw_circle(p, r * 2.2, Color(c, 0.06 * a))
	draw_circle(p, r * 1.5, Color(c, 0.12 * a))
	draw_circle(p, r, Color(c, a))

func text(s: String, p: Vector2, size: int, c: Color, align := HORIZONTAL_ALIGNMENT_CENTER) -> void:
	var w := 700.0
	var x := p.x - w / 2.0 if align == HORIZONTAL_ALIGNMENT_CENTER else p.x
	draw_string(font, Vector2(x, p.y), s, align, w, size, c)

func _draw() -> void:
	var off := Vector2.ZERO
	if shake > 0.0:
		off = Vector2(randf_range(-1, 1), randf_range(-1, 1)) * 14.0 * shake
	if use3d:
		off = Vector2.ZERO
		draw_set_transform(Vector2(vox, 0), 0.0, Vector2.ONE * vscale)
	else:
		draw_rect(Rect2(Vector2.ZERO, get_viewport_rect().size), Color(0, 0, 0))
		draw_set_transform(Vector2(vox, 0) + off * vscale, 0.0, Vector2.ONE * vscale)
		draw_rect(Rect2(-50, -50, W + 100, H + 100), BG)
	match state:
		State.MENU:
			_draw_menu()
		_:
			_draw_game()
			if state != State.PLAY:
				_draw_end()
	if flash_screen > 0.0:
		var fc := BLUE if state == State.WIN else RED
		draw_rect(Rect2(-50, -50, W + 100, H + 100), Color(fc, flash_screen * 0.35))

func _draw_eye(c: Vector2, r: float, open: float, look: Vector2, angry := 0.0) -> void:
	var pulse := 0.5 + 0.5 * sin(t * 2.5)
	draw_circle(c, r * 2.0, Color(RED, 0.05 + 0.05 * pulse))
	draw_circle(c, r * 1.4, Color(RED, 0.08 + 0.06 * pulse))
	if open <= 0.05:
		draw_line(c - Vector2(r, 0), c + Vector2(r, 0), Color(BLUE, 0.8), 5.0)
		return
	var pts := PackedVector2Array()
	for i in 33:
		var a := TAU * i / 32.0
		pts.append(c + Vector2(cos(a) * r * 1.25, sin(a) * r * 0.75 * open))
	draw_colored_polygon(pts, Color(0.25, 0.02, 0.05))
	draw_polyline(pts, Color(RED, 0.9), 4.0)
	var d := (look - c)
	var iris: Vector2 = c + d.normalized() * min(d.length() * 0.05, r * 0.4) if d.length() > 1 else c
	draw_circle(iris, r * 0.55 * min(1.0, open * 1.5), Color(1.0, 0.2 + 0.2 * angry, 0.25))
	draw_circle(iris, r * 0.22 * min(1.0, open * 1.5), Color(0, 0, 0))
	draw_circle(iris + Vector2(-r * 0.15, -r * 0.15), r * 0.07, Color(1, 1, 1, 0.7))

## dégradé vertical (pour lire le texte par-dessus la 3D)
func shade(y0: float, y1: float, a0: float, a1: float) -> void:
	var c0 := Color(0.0, 0.01, 0.03, a0)
	var c1 := Color(0.0, 0.01, 0.03, a1)
	draw_polygon(PackedVector2Array([Vector2(-400, y0), Vector2(W + 400, y0), Vector2(W + 400, y1), Vector2(-400, y1)]), PackedColorArray([c0, c0, c1, c1]))

func _draw_menu() -> void:
	if use3d:
		shade(H * 0.36, H * 0.5, 0.0, 0.75)
		shade(H * 0.5, H + 50, 0.75, 0.9)
	else:
		_draw_lanes(0.4)
		for i in 6:
			var y := fmod(t * 90.0 + i * 260.0, H)
			glow(Vector2(col_x(i % COLS), y), 10, RED, 0.7)
		_draw_eye(Vector2(W / 2, H * 0.24), 80, 1.0, Vector2(W / 2 + sin(t) * 300, H))
	text("PARE-FEU", Vector2(W / 2, H * 0.42), 96, Color(0.85, 0.95, 1.0))
	text("défends le cœur contre l'IA", Vector2(W / 2, H * 0.47), 30, Color(BLUE, 0.8))
	var bc := Vector2(W / 2, H * 0.62)
	var pr := 1.0 + 0.06 * sin(t * 4.0)
	glow(bc, 95 * pr, BLUE, 0.25)
	draw_arc(bc, 95 * pr, 0, TAU, 48, BLUE, 6.0)
	draw_colored_polygon(PackedVector2Array([bc + Vector2(-28, -42), bc + Vector2(-28, 42), bc + Vector2(44, 0)]), Color(0.85, 0.95, 1.0))
	if best > 0:
		text("record %d" % best, Vector2(W / 2, H * 0.78), 30, Color(1, 1, 1, 0.5))
	if not use3d:
		_draw_core(H * 0.88, 3)

func _draw_lanes(a: float) -> void:
	for c in COLS + 1:
		var x := grid_x + c * cell_w
		draw_line(Vector2(x, grid_top - 30), Vector2(x, core_y), Color(BLUE, 0.22 * a), 2.0)
	for r in ROWS + 1:
		var y := grid_top + r * cell_h
		draw_line(Vector2(grid_x, y), Vector2(W - grid_x, y), Color(BLUE, 0.07 * a), 1.0)

func _draw_core(y: float, sh: int) -> void:
	var pulse := 0.5 + 0.5 * sin(t * 3.0)
	draw_rect(Rect2(grid_x, y - 6, W - 2 * grid_x, 12), Color(BLUE, 0.3 + 0.3 * pulse))
	draw_rect(Rect2(grid_x, y - 2, W - 2 * grid_x, 4), Color(0.8, 0.95, 1.0))
	for i in 3:
		var p := Vector2(W / 2 + (i - 1) * 60, y)
		if i < sh:
			glow(p, 14, BLUE)
		else:
			draw_circle(p, 12, Color(RED, 0.5))

func _draw_game() -> void:
	if use3d:
		_draw_game_3d()
		return
	_draw_lanes(1.0)
	# scan de l'IA avant chaque vague
	if state == State.PLAY and phase == "scan":
		var k := 1.0 - phase_t / 2.0
		var y := grid_top + k * (core_y - grid_top)
		draw_line(Vector2(grid_x, y), Vector2(W - grid_x, y), Color(RED, 0.8), 3.0)
		draw_rect(Rect2(grid_x, grid_top, W - 2 * grid_x, y - grid_top), Color(RED, 0.04))
		if k > 0.5:
			for c in scan_cols:
				draw_rect(Rect2(grid_x + c * cell_w, grid_top, cell_w, core_y - grid_top), Color(RED, 0.10 * (0.6 + 0.4 * sin(t * 12))))
	if boss_beam_col >= 0:
		var bx := grid_x + boss_beam_col * cell_w
		var a := 0.15 + 0.25 * (1.0 - boss_beam_t / 1.6)
		draw_rect(Rect2(bx, grid_top, cell_w, core_y - grid_top), Color(RED, a * (0.7 + 0.3 * sin(t * 25))))
		var b := _boss()
		if b:
			draw_line(Vector2(b.x, b.y), Vector2(bx + cell_w / 2, core_y), Color(RED, 0.9), 6.0)
	# poison
	for e in enemies:
		if e.kind == "poison" and e.y > grid_top:
			draw_rect(Rect2(grid_x + e.lane * cell_w + 4, grid_top, cell_w - 8, e.y - grid_top), Color(0.6, 1.0, 0.25, 0.07))
	# défenses
	for k in defs:
		_draw_def(defs[k])
	# liens entre agents coordonnés
	for e in enemies:
		if e.group >= 0 and e.is_node:
			for o in enemies:
				if o.group == e.group and o != e:
					draw_line(Vector2(e.x, e.y), Vector2(o.x, o.y), Color(1, 0.4, 0.5, 0.6 + 0.3 * sin(t * 8)), 3.0)
	for e in enemies:
		_draw_enemy(e)
	for b in bolts:
		var bc := RED if b.down else Color(0.6, 0.9, 1.0)
		draw_line(Vector2(b.x, b.y - 14), Vector2(b.x, b.y + 14), Color(bc, 0.35), 10.0)
		draw_line(Vector2(b.x, b.y - 12), Vector2(b.x, b.y + 12), bc, 4.0)
	for pk in packets:
		var a := clampf(pk.life, 0.0, 1.0)
		var bob := sin(t * 4 + pk.pos.x) * 4
		var p := pk.pos + Vector2(0, bob)
		glow(p, 18, Color(1.0, 0.9, 0.3), a)
		draw_colored_polygon(PackedVector2Array([p + Vector2(3, -14), p + Vector2(-8, 3), p + Vector2(0, 3), p + Vector2(-3, 14), p + Vector2(8, -3), p + Vector2(0, -3)]), Color(0.15, 0.1, 0.0, a))
	_draw_core(core_y, shields)
	# haut : œil de l'IA, énergie, vagues
	var ec := Vector2(W / 2, 120)
	var look := eye_look
	if phase == "scan" or boss_beam_col >= 0:
		look = Vector2(W / 2 + sin(t * 6) * 300, core_y)
	var open := 1.0
	if state == State.WIN:
		open = max(0.0, 1.0 - end_t * 1.5)
	var b := _boss()
	if b == null:
		_draw_eye(ec, 52, open, look, 1.0 if state == State.LOSE else 0.0)
	else:
		draw_line(ec, Vector2(b.x, b.y), Color(RED, 0.25), 3.0)
		_draw_eye(ec, 40, 1.0, Vector2(b.x, b.y))
	_draw_hud()

func _draw_hud() -> void:
	# énergie
	draw_colored_polygon(PackedVector2Array([Vector2(48, 92), Vector2(30, 122), Vector2(44, 122), Vector2(38, 148), Vector2(60, 112), Vector2(46, 112), Vector2(54, 92)]), Color(1.0, 0.85, 0.3))
	text(str(energy), Vector2(72, 136), 44, Color(1.0, 0.9, 0.5), HORIZONTAL_ALIGNMENT_LEFT)
	# vagues
	for i in 5:
		var p := Vector2(W - 170 + i * 32, 120)
		if i < wave:
			glow(p, 9, RED if i == 4 else Color(1, 0.5, 0.5))
		else:
			draw_arc(p, 9, 0, TAU, 16, Color(1, 1, 1, 0.3), 2.0)
	if msg_t > 0.0:
		text(msg, Vector2(W / 2, card_y - 60), 34, Color(1, 0.9, 0.5, min(1.0, msg_t)))
	if state == State.PLAY:
		_draw_cards()
		_draw_tutorial()

func _bar(p: Vector2, w: float, k: float, c: Color) -> void:
	draw_rect(Rect2(p.x - w / 2, p.y, w, 6), Color(0, 0, 0, 0.7))
	draw_rect(Rect2(p.x - w / 2, p.y, w * clampf(k, 0.0, 1.0), 6), c)

func _draw_game_3d() -> void:
	shade(-50, 200, 0.85, 0.0)
	if state == State.PLAY:
		shade(card_y - 60, H + 50, 0.0, 0.9)
	# défenses : vie, indice de purge
	for k in defs:
		var df: Defense = defs[k]
		var p := scr(Vector2(col_x(df.c), row_y(df.r)), 0.0)
		var col: Color = RED if df.hijacked else DEF[df.kind]["col"]
		if df.hijacked and state == State.PLAY:
			var q := scr(Vector2(col_x(df.c), row_y(df.r)), 0.5)
			var kk := fmod(t * 1.5 + df.c * 0.3, 1.0)
			draw_arc(q, 30 + 40 * kk, 0, TAU, 24, Color(1, 1, 1, 0.7 * (1.0 - kk)), 3.0)
			text("25", q + Vector2(34, -24), 24, Color(1, 0.9, 0.5, 0.95))
		if df.hp < df.maxhp:
			_bar(p + Vector2(0, 18), 70, df.hp / df.maxhp, col)
	# liens entre agents coordonnés
	for e in enemies:
		if e.group >= 0 and e.is_node:
			for o in enemies:
				if o.group == e.group and o != e:
					draw_line(scr(Vector2(e.x, e.y), 0.35), scr(Vector2(o.x, o.y), 0.35), Color(1, 0.4, 0.5, 0.6 + 0.3 * sin(t * 8)), 3.0)
	for e in enemies:
		if e.boss:
			var bp := scr(Vector2(e.x, e.y), 2.4)
			_bar(bp, 200, e.hp / e.maxhp, RED)
		elif e.hp < e.maxhp:
			var ep := scr(Vector2(e.x, e.y), 0.75)
			_bar(ep, 44, e.hp / e.maxhp, EN[e.kind]["col"])
	_draw_hud()

func _draw_def_shape(kind: String, p: Vector2, s: float, col: Color, hij := false) -> void:
	match kind:
		"gen":
			var pts := PackedVector2Array()
			for i in 7:
				var a := TAU * i / 6.0 + PI / 6
				pts.append(p + Vector2(cos(a), sin(a)) * s * 0.42)
			draw_polyline(pts, col, 4.0)
			glow(p, s * (0.13 + 0.04 * sin(t * 5)), col if hij else Color(1.0, 0.9, 0.4), col.a)
		"turret":
			draw_arc(p, s * 0.32, 0, TAU, 24, col, 4.0)
			var dir := 1.0 if hij else -1.0
			draw_line(p, p + Vector2(0, dir * s * 0.5), col, 8.0)
			draw_circle(p, s * 0.14, col)
		"wall":
			for i in 3:
				draw_rect(Rect2(p.x - s * 0.42, p.y - s * 0.3 + i * s * 0.22, s * 0.84, s * 0.14), col)
		"lure":
			var k := s * (0.38 + 0.04 * sin(t * 6))
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -k), p + Vector2(k, 0), p + Vector2(0, k), p + Vector2(-k, 0)]), Color(col, 0.85 * col.a))
			draw_circle(p, s * 0.1, Color(1, 1, 1, 0.9 * col.a))
		"probe":
			draw_arc(p, s * 0.36, 0, TAU, 24, col, 4.0)
			draw_line(p - Vector2(s * 0.18, 0), p + Vector2(s * 0.18, 0), col, 6.0)
			draw_line(p - Vector2(0, s * 0.18), p + Vector2(0, s * 0.18), col, 6.0)

func _draw_def(df: Defense) -> void:
	var p := Vector2(col_x(df.c), row_y(df.r))
	var col: Color = RED if df.hijacked else DEF[df.kind]["col"]
	var s: float = min(cell_w, cell_h)
	var grow: float = clampf((t - df.born) * 6.0, 0.0, 1.0)
	s *= 0.6 + 0.4 * grow
	draw_rect(Rect2(p.x - cell_w / 2 + 6, p.y - cell_h / 2 + 6, cell_w - 12, cell_h - 12), Color(col, 0.08 + (0.25 if df.hijacked else 0.0) * (0.5 + 0.5 * sin(t * 10))))
	if df.flash > 0.0:
		draw_circle(p, s * 0.55, Color(1, 1, 1, df.flash))
	if df.kind == "probe" and df.flash > 0.0:
		draw_arc(p, cell_w * (1.5 - df.flash * 2), 0, TAU, 40, Color(col, df.flash * 2), 3.0)
	_draw_def_shape(df.kind, p, s, col, df.hijacked)
	if df.hijacked and state == State.PLAY:
		# indice : toucher pour purger (25 d'énergie)
		var k := fmod(t * 1.5 + df.c * 0.3, 1.0)
		draw_arc(p, s * (0.3 + 0.4 * k), 0, TAU, 24, Color(1, 1, 1, 0.6 * (1.0 - k)), 3.0)
		text("25", p + Vector2(cell_w * 0.28, -cell_h * 0.22), 22, Color(1, 0.9, 0.5, 0.9))
	if df.hp < df.maxhp:
		var w := cell_w - 30
		draw_rect(Rect2(p.x - w / 2, p.y + cell_h / 2 - 16, w, 5), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(p.x - w / 2, p.y + cell_h / 2 - 16, w * max(0.0, df.hp / df.maxhp), 5), col)

func _draw_enemy(e: Enemy) -> void:
	var p := Vector2(e.x, e.y)
	var col: Color = Color(1, 1, 1) if e.flash > 0.0 else (RED if e.boss else EN[e.kind]["col"])
	var r := e.rad
	if e.boss:
		_draw_eye(p, r, 1.0, Vector2(p.x, core_y), 1.0)
		var w := 160.0
		draw_rect(Rect2(p.x - w / 2, p.y - r - 26, w, 8), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(p.x - w / 2, p.y - r - 26, w * e.hp / e.maxhp, 8), RED)
		return
	glow(p, r * 0.6, col, 0.5)
	match e.kind:
		"crawler":
			draw_colored_polygon(PackedVector2Array([p + Vector2(-r, -r * 0.7), p + Vector2(r, -r * 0.7), p + Vector2(0, r)]), col)
		"injector":
			draw_colored_polygon(PackedVector2Array([p + Vector2(0, -r), p + Vector2(r * 0.8, 0), p + Vector2(0, r * 1.4), p + Vector2(-r * 0.8, 0)]), col)
			draw_line(p, p + Vector2(0, r * 1.9), Color(col, 0.8), 3.0)
		"autonome":
			var a := t * 3.0
			var pts := PackedVector2Array()
			for i in 4:
				pts.append(p + Vector2(cos(a + i * PI / 2), sin(a + i * PI / 2)) * r)
			draw_colored_polygon(pts, col)
		"gouffre":
			draw_circle(p, r, Color(0.05, 0.0, 0.1))
			draw_arc(p, r, t * 4.0, t * 4.0 + PI * 1.4, 20, col, 5.0)
			draw_arc(p, r * 0.6, -t * 6.0, -t * 6.0 + PI, 16, col, 3.0)
		"poison":
			draw_circle(p, r * 0.8, col)
			for i in 4:
				draw_circle(p + Vector2(sin(t * 3 + i) * 6, -r - i * 14), 5 - i, Color(col, 0.6 - i * 0.12))
	if e.is_node:
		draw_arc(p, r * 1.6, 0, TAU, 24, Color(1, 0.5, 0.6, 0.9), 3.0)
	if e.hp < e.maxhp:
		draw_rect(Rect2(p.x - r, p.y - r - 12, r * 2, 4), Color(0, 0, 0, 0.6))
		draw_rect(Rect2(p.x - r, p.y - r - 12, r * 2 * max(0.0, e.hp / e.maxhp), 4), col)

func _draw_cards() -> void:
	var n := CARD_ORDER.size()
	var cw := W / n
	for i in n:
		var kind: String = CARD_ORDER[i]
		var cost: int = DEF[kind]["cost"]
		var ok := energy >= cost
		var r := Rect2(i * cw + 8, card_y, cw - 16, 132)
		var col: Color = DEF[kind]["col"]
		if use3d:
			draw_rect(r, Color(0.01, 0.02, 0.05, 0.75))
		draw_rect(r, Color(col, 0.12 if ok else 0.04))
		draw_rect(r, Color(col, 0.7 if ok else 0.2), false, 3.0)
		_draw_def_shape(kind, r.get_center() - Vector2(0, 16), 90, Color(col, 1.0 if ok else 0.3))
		text(str(cost), Vector2(r.get_center().x, card_y + 122), 28, Color(1, 0.9, 0.5, 1.0 if ok else 0.4))
	if drag_kind != "":
		var c := grid_cell(drag_pos)
		if c.x >= 0 and drag_from.x < 0 and not use3d:
			var free := not defs.has(c)
			draw_rect(Rect2(grid_x + c.x * cell_w, grid_top + c.y * cell_h, cell_w, cell_h), Color(BLUE if free else RED, 0.2))
		if drag_from.x >= 0 and c.x < 0:
			text("♻ +%d" % int(DEF[drag_kind]["cost"] / 2), drag_pos + Vector2(0, -70), 34, Color(0.6, 1, 0.7))
		_draw_def_shape(drag_kind, drag_pos + Vector2(0, -40), 110, Color(DEF[drag_kind]["col"], 0.8))

func _draw_tutorial() -> void:
	if placed_any or wave > 1:
		return
	var k := fmod(t, 2.2) / 1.6
	if k > 1.0:
		return
	var a := Vector2(W / CARD_ORDER.size() * 1.5, card_y + 60)
	var b := scr(Vector2(col_x(2), row_y(ROWS - 2)))
	var p := a.lerp(b, ease(k, -2.0))
	draw_circle(p, 26, Color(1, 1, 1, 0.25))
	draw_circle(p, 14, Color(1, 1, 1, 0.8))

func _draw_end() -> void:
	var a := clampf(end_t * 2.0, 0.0, 0.85)
	draw_rect(Rect2(-50, -50, W + 100, H + 100), Color(BG, a))
	if end_t < 0.4:
		return
	if state == State.WIN:
		_draw_eye(Vector2(W / 2, H * 0.28), 90, 0.0, Vector2.ZERO)
		text("PARE-FEU TENU", Vector2(W / 2, H * 0.42), 70, Color(0.75, 0.95, 1.0))
	else:
		var grow: float = 1.0 + minf(end_t, 1.5) * 0.6
		_draw_eye(Vector2(W / 2, H * 0.28), 90 * grow, 1.0, Vector2(W / 2, H), 1.0)
		text("INTRUSION", Vector2(W / 2, H * 0.45), 80, RED)
	text(str(score), Vector2(W / 2, H * 0.55), 64, Color(1, 0.9, 0.5))
	text("record %d" % best, Vector2(W / 2, H * 0.59), 28, Color(1, 1, 1, 0.5))
	if end_t > 1.2:
		var bc := Vector2(W / 2, H * 0.72)
		glow(bc, 80, BLUE, 0.25)
		draw_arc(bc, 80, 0, TAU, 48, BLUE, 6.0)
		draw_arc(bc, 36, -PI * 0.2, PI * 1.5, 24, Color(0.85, 0.95, 1.0), 8.0)
		var tip := bc + Vector2(cos(PI * 1.5), sin(PI * 1.5)) * 36
		draw_colored_polygon(PackedVector2Array([tip + Vector2(-2, -14), tip + Vector2(18, 0), tip + Vector2(-2, 14)]), Color(0.85, 0.95, 1.0))
