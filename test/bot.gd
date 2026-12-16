extends Node
## Bot d'équilibrage : joue comme un joueur moyen, en accéléré, sans affichage.
var g
var acc := 0.0
var seed_i := 0
var collect_rate := 0.7
var purge_rate := 0.6
var results := []

func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() > 0: collect_rate = float(args[0])
	if args.size() > 1: purge_rate = float(args[1])
	Engine.time_scale = 1.0
	_new_game()

func _new_game() -> void:
	if g: g.queue_free()
	seed(seed_i * 7919 + 13)
	g = load("res://game/main.tscn").instantiate()
	add_child(g)
	await get_tree().process_frame
	g.start_game()

func place(kind: String, c: int, r: int) -> bool:
	var k := Vector2i(c, r)
	if g.defs.has(k) or g.energy < g.DEF[kind]["cost"]: return false
	g.drag_kind = kind
	g.drag_from = Vector2i(-1, -1)
	g.pressing = true
	g._release(Vector2(g.col_x(c), g.row_y(r)))
	return true

func _process(dt: float) -> void:
	if g == null or g.state == g.State.MENU: return
	if g.state != g.State.PLAY:
		results.append([seed_i, "WIN" if g.state == g.State.WIN else "LOSE", g.wave, snappedf(g.play_time, 0.1), g.shields, g.stats])
		print(results[-1])
		seed_i += 1
		if seed_i >= 6:
			get_tree().quit()
			return
		_new_game()
		return
	acc += dt
	if acc < 0.6: return
	acc = 0.0
	for pk in g.packets:
		if pk.life < 7.0 and randf() < collect_rate:
			g.energy += pk.value
			pk.life = -1.0
	for k in g.defs:
		var df = g.defs[k]
		if df.hijacked and g.energy >= 25 and randf() < purge_rate:
			g.energy -= 25
			g._purge(df)
	# plan de construction typique
	var plan := [["gen",2,6],["turret",2,5],["gen",1,6],["turret",1,5],["turret",3,5],["gen",3,6],["turret",0,5],["turret",4,5],["gen",0,6],["wall",2,2],["probe",2,4],["turret",2,4],["turret",1,4],["turret",3,4],["wall",1,2],["wall",3,2],["probe",0,4],["probe",4,4],["turret",0,4],["turret",4,4],["lure",2,1],["wall",0,2],["wall",4,2],["gen",4,6]]
	for s in plan:
		if not g.defs.has(Vector2i(s[1], s[2])):
			place(s[0], s[1], s[2])
			break
