extends Node2D
# Test d'export à vide : grille néon, FPS, effet Effekseer au toucher.

var fx_a: EffekseerEffect = preload("res://fx/Simple_Turbulence_Fireworks.efkefc")
var fx_b: EffekseerEffect = preload("res://fx/Simple_Ring_Shape2.efkefc")
var t := 0.0
var taps := 0
@onready var info: Label = $Info

func _ready() -> void:
	_burst(Vector2(360, 640), fx_b)

func _unhandled_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.pressed:
		taps += 1
		_burst(e.position, fx_a if taps % 2 == 0 else fx_b)

func _burst(p: Vector2, fx: EffekseerEffect) -> void:
	var em := EffekseerEmitter2D.new()
	em.effect = fx
	em.position = p
	em.scale = Vector2(40, 40)
	add_child(em)
	em.play()
	get_tree().create_timer(4.0).timeout.connect(em.queue_free)

func _process(d: float) -> void:
	t += d
	info.text = "PARE-FEU · test web\nFPS %d · touches %d" % [Engine.get_frames_per_second(), taps]
	queue_redraw()

func _draw() -> void:
	var s := get_viewport_rect().size
	var cw := s.x / 5.0
	for i in 6:
		draw_line(Vector2(i * cw, 0), Vector2(i * cw, s.y), Color(0.1, 0.5, 1.0, 0.35), 2.0)
	# l'oeil de l'IA
	var c := Vector2(s.x / 2, 140)
	var pulse := 0.6 + 0.4 * sin(t * 3.0)
	draw_circle(c, 70, Color(1, 0.1, 0.2, 0.15 * pulse))
	draw_circle(c, 40, Color(1, 0.15, 0.25, 0.9))
	draw_circle(c + Vector2(sin(t) * 10, 0), 14, Color(0, 0, 0))
	# le coeur
	draw_circle(Vector2(s.x / 2, s.y - 120), 50, Color(0.2, 0.7, 1.0, 0.8 * pulse))
	# agents qui descendent
	for i in 5:
		var y := fmod(t * 120.0 + i * 230.0, s.y)
		draw_circle(Vector2(cw * (i + 0.5), y), 12, Color(1, 0.2, 0.3))
