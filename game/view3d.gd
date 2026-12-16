extends Node3D
## Vue 3D de Pare-feu : la logique reste dans game.gd (coordonnées 2D logiques),
## cette scène lit l'état à chaque image et l'affiche en 3D néon.
## 1 unité 3D = 1 case. X = colonne, Z = profondeur (0 = cœur, négatif = vers l'IA).

const Game = preload("res://game/game.gd")
var g
var cam: Camera3D
var env: Environment
var floor_mat: ShaderMaterial
var portal_eye: Node3D
var eye_mat: ShaderMaterial
var core_mat: StandardMaterial3D
var core_node: MeshInstance3D
var shield_orbs: Array[MeshInstance3D] = []
var portal_ring_mat: StandardMaterial3D
var vortex_mat: ShaderMaterial
var wall_mat: ShaderMaterial
var beam: MeshInstance3D
var beam_mat: StandardMaterial3D
var red_light: OmniLight3D
var blue_light: OmniLight3D

var def_nodes := {}    # Defense -> Node3D
var en_nodes := {}     # Enemy -> Node3D
var bolt_pool: Array[MeshInstance3D] = []
var pk_pool: Array[Node3D] = []

var metal_mat: StandardMaterial3D
var dark_mat: StandardMaterial3D
var fx_burst: EffekseerEffect = preload("res://fx/Simple_Turbulence_Fireworks.efkefc")
var fx_ring: EffekseerEffect = preload("res://fx/Simple_Ring_Shape2.efkefc")
var cam_base := Vector3.ZERO
var cam_target := Vector3.ZERO

const FLOOR_SHADER := """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D rough_tex : hint_roughness_g, filter_linear_mipmap, repeat_enable;
uniform float far_z = -7.2;
uniform float time_s = 0.0;
uniform float scan_z = 99.0;
uniform float scan_a = 0.0;
uniform float red_cols[5];
uniform float green_cols[5];
uniform vec4 hover = vec4(0.0, 0.0, 0.0, 0.0); // x, z, actif, libre
uniform float grid_a = 1.0;
varying vec3 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
float line(float v, float w) { float d = abs(fract(v + 0.5) - 0.5); return 1.0 - smoothstep(0.0, w, d); }
void fragment() {
	vec2 uv = wp.xz * 0.5;
	vec3 a = texture(albedo_tex, uv).rgb;
	ALBEDO = a * vec3(0.16, 0.18, 0.24);
	NORMAL_MAP = texture(normal_tex, uv).rgb;
	ROUGHNESS = 0.25 + 0.5 * texture(rough_tex, uv).g;
	METALLIC = 0.85;
	float in_x = step(-2.5, wp.x) * step(wp.x, 2.5);
	float in_z = step(far_z, wp.z) * step(wp.z, 0.0);
	float inside = in_x * in_z;
	vec3 em = vec3(0.0);
	// lignes des couloirs
	float lx = line(wp.x + 0.5, 0.025) * step(far_z - 0.6, wp.z) * step(wp.z, 0.2) * step(-2.6, wp.x) * step(wp.x, 2.6);
	float lz = line(wp.z - far_z, 0.012) * inside;
	// impulsion de données qui court vers le cœur
	float pulse = pow(fract(wp.z * 0.12 + time_s * 0.35), 12.0);
	em += vec3(0.15, 0.55, 1.0) * (lx * (0.9 + 2.5 * pulse) + lz * 0.25) * grid_a;
	// colonnes visées par l'IA, poison
	int col = int(floor(wp.x + 2.5));
	if (inside > 0.5 && col >= 0 && col < 5) {
		float fc = fract(wp.x + 2.5);
		float edge = 1.0 - smoothstep(0.0, 0.06, min(fc, 1.0 - fc));
		em += vec3(1.0, 0.08, 0.15) * red_cols[col] * (0.35 + edge * 1.5);
		em += vec3(0.4, 1.0, 0.1) * green_cols[col] * (0.18 + 0.12 * sin(time_s * 6.0 + wp.z * 3.0));
	}
	// balayage rouge
	float sd = wp.z - scan_z;
	em += vec3(1.0, 0.1, 0.2) * scan_a * in_x * (smoothstep(-0.08, 0.0, sd) * (1.0 - smoothstep(0.0, 0.08, sd)) * 4.0 + step(sd, 0.0) * step(far_z, wp.z) * 0.12);
	// case survolée
	if (hover.z > 0.5) {
		vec2 d = abs(wp.xz - hover.xy);
		float box = step(d.x, 0.47) * step(d.y, 0.47);
		float brd = box * (1.0 - step(d.x, 0.42) * step(d.y, 0.42));
		vec3 hc = hover.w > 0.5 ? vec3(0.2, 0.7, 1.0) : vec3(1.0, 0.15, 0.2);
		em += hc * (box * 0.25 + brd * 2.0);
	}
	EMISSION = em;
}
"""

const RACK_SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float time_s = 0.0;
uniform float seed = 0.0;
uniform vec3 led_col : source_color = vec3(0.2, 0.7, 1.0);
uniform float alarm = 0.0;
varying vec3 lp;
varying vec3 ln;
void vertex() { lp = VERTEX; ln = NORMAL; }
float h(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	ALBEDO = texture(albedo_tex, UV * vec2(1.0, 3.0)).rgb * 0.22;
	METALLIC = 0.7;
	ROUGHNESS = 0.45;
	vec3 em = vec3(0.0);
	if (abs(ln.x) > 0.5) {
		vec2 g = vec2(lp.z * 9.0, lp.y * 14.0);
		vec2 cell = floor(g);
		vec2 f = fract(g);
		float dotm = step(0.25, f.x) * step(f.x, 0.6) * step(0.4, f.y) * step(f.y, 0.62);
		float r = h(cell + seed);
		float blink = step(0.5, fract(r * 7.0 + time_s * (0.3 + r * 2.0)));
		float on = step(0.3, r) * blink;
		vec3 c = mix(led_col, vec3(1.0, 0.1, 0.2), max(alarm, step(0.97, r)));
		em += c * dotm * on * 4.0;
		// bandeaux
		float band = step(0.94, fract(lp.y * 1.6)) * 0.25;
		em += led_col * band;
	}
	EMISSION = em;
}
"""

const WALL_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform float time_s = 0.0;
uniform float alarm = 0.0;
float h(float x) { return fract(sin(x * 91.7) * 43758.5453); }
void fragment() {
	vec2 p = UV * vec2(64.0, 36.0);
	vec2 c = floor(p);
	vec2 f = fract(p);
	float sp = 0.5 + h(c.x) * 2.5;
	float rain = fract(-time_s * sp * 0.08 + h(c.x + 3.0) + c.y * 0.02);
	float head = pow(rain, 18.0);
	float glyph = step(0.2, f.x) * step(f.x, 0.8) * step(0.15, f.y) * step(f.y, 0.85) * step(0.35, h(c.x * 7.0 + c.y + floor(time_s * sp)));
	float v = glyph * (pow(rain, 4.0) * 0.6 + head * 2.0);
	vec3 base = mix(vec3(0.6, 0.05, 0.12), vec3(1.0, 0.1, 0.2), alarm);
	float fade = smoothstep(0.0, 0.35, UV.y) * (1.0 - smoothstep(0.75, 1.0, UV.y));
	vec2 q = UV - vec2(0.5, 0.62);
	float halo = exp(-dot(q, q) * 14.0) * 0.25;
	ALBEDO = base * (v * fade * 0.9) + vec3(0.5, 0.03, 0.08) * halo;
}
"""

const EYE_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform float open = 1.0;
uniform float angry = 0.0;
uniform float time_s = 0.0;
varying vec3 lp;
void vertex() { lp = normalize(VERTEX); }
void fragment() {
	float z = lp.z;
	// paupières : on garde une bande autour de l'équateur horizontal
	float lid = 1.0 - smoothstep(open * 0.75, open * 0.75 + 0.05, abs(lp.y));
	vec3 sclera = vec3(0.25, 0.01, 0.03);
	float iris = smoothstep(0.80, 0.83, z);
	float pupil = smoothstep(0.95, 0.955, z);
	float ring = smoothstep(0.80, 0.81, z) * (1.0 - smoothstep(0.81, 0.83, z));
	vec3 ic = mix(vec3(1.0, 0.15, 0.2), vec3(1.0, 0.5, 0.1), angry);
	float vein = pow(abs(sin(atan(lp.y, lp.x) * 18.0 + time_s)), 30.0) * (1.0 - iris) * 0.6;
	vec3 c = sclera + vec3(0.6, 0.0, 0.05) * vein;
	c = mix(c, ic * (1.6 + 0.4 * sin(time_s * 3.0)), iris);
	c = mix(c, vec3(0.0), pupil);
	c += vec3(1.0, 0.6, 0.6) * ring * 2.0;
	ALBEDO = c * lid;
	ALPHA = 1.0;
}
"""

const VORTEX_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled;
uniform float time_s = 0.0;
uniform float power = 1.0;
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float a = atan(p.y, p.x);
	float s = sin(a * 5.0 + r * 10.0 - time_s * 3.0) * 0.5 + 0.5;
	float k = (1.0 - smoothstep(0.6, 1.0, r)) * (0.3 + 0.7 * s) * r;
	ALBEDO = vec3(1.0, 0.08, 0.18) * k * 0.9 * power;
}
"""

const HOLO_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never;
uniform vec3 col : source_color = vec3(0.4, 0.75, 1.0);
uniform float time_s = 0.0;
uniform float power = 1.0;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float fres = pow(1.0 - abs(dot(NORMAL, VIEW)), 2.0);
	float scan = 0.5 + 0.5 * sin(lp.y * 40.0 - time_s * 6.0);
	float hexl = step(0.92, fract(lp.x * 8.0)) + step(0.92, fract(lp.y * 8.0));
	ALBEDO = col * (0.12 + fres * 0.9 + scan * 0.1 + hexl * 0.25) * power;
}
"""

func setup(game) -> void:
	g = game
	_build_env()
	_build_world()
	_build_pools()

# ------------------------------------------------------------------ build
func _emit(c: Color, e := 2.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c * 0.3
	m.emission_enabled = true
	m.emission = c
	m.emission_energy_multiplier = e
	m.metallic = 0.3
	m.roughness = 0.4
	return m

func _mi(mesh: Mesh, mat: Material, parent: Node3D, pos := Vector3.ZERO) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = mat
	m.position = pos
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(m)
	return m

func _build_env() -> void:
	var we := WorldEnvironment.new()
	env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.005, 0.008, 0.02)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.25, 0.3, 0.5)
	env.ambient_light_energy = 0.35
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.95
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_strength = 1.0
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 0.85
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	for i in 7:
		env.set_glow_level(i, i >= 1 and i <= 5)
	env.fog_enabled = true
	env.fog_light_color = Color(0.03, 0.05, 0.12)
	env.fog_density = 0.035
	env.fog_sky_affect = 0.0
	we.environment = env
	add_child(we)
	cam = Camera3D.new()
	cam.fov = 48.0
	cam.near = 0.1
	cam.far = 60.0
	add_child(cam)
	cam.current = true
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(0.55, 0.65, 1.0)
	sun.light_energy = 0.6
	sun.rotation_degrees = Vector3(-60, 25, 0)
	add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(0.7, 0.8, 1.0)
	fill.light_energy = 1.4
	fill.rotation_degrees = Vector3(-35, 0, 0)
	add_child(fill)

func _build_world() -> void:
	var alb: Texture2D = load("res://assets/tex/metal_albedo.jpg")
	metal_mat = StandardMaterial3D.new()
	metal_mat.albedo_texture = alb
	metal_mat.albedo_color = Color(0.75, 0.8, 0.9)
	metal_mat.metallic = 0.55
	metal_mat.roughness_texture = load("res://assets/tex/metal_rough.jpg")
	metal_mat.normal_enabled = true
	metal_mat.normal_texture = load("res://assets/tex/metal_normal.jpg")
	metal_mat.uv1_scale = Vector3(0.5, 0.5, 0.5)
	dark_mat = StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.12, 0.13, 0.17)
	dark_mat.metallic = 0.8
	dark_mat.roughness = 0.35
	# sol
	var fl := PlaneMesh.new()
	fl.size = Vector2(9, 18)
	floor_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = FLOOR_SHADER
	floor_mat.shader = sh
	floor_mat.set_shader_parameter("albedo_tex", alb)
	floor_mat.set_shader_parameter("normal_tex", load("res://assets/tex/metal_normal.jpg"))
	floor_mat.set_shader_parameter("rough_tex", load("res://assets/tex/metal_rough.jpg"))
	_mi(fl, floor_mat, self, Vector3(0, 0, -5))
	# baies de serveurs de chaque côté
	var rsh := Shader.new()
	rsh.code = RACK_SHADER
	for side in [-1, 1]:
		for i in 14:
			var bm := BoxMesh.new()
			var h := 2.6 + fmod(i * 0.73, 1.4)
			bm.size = Vector3(0.9, h, 1.05)
			var rm := ShaderMaterial.new()
			rm.shader = rsh
			rm.set_shader_parameter("albedo_tex", alb)
			rm.set_shader_parameter("seed", i * 3.1 + side * 7.0)
			var m := _mi(bm, rm, self, Vector3(side * 3.25, h / 2, 1.0 - i * 1.15))
			m.set_meta("rack", true)
	# mur de données au fond
	var bw := QuadMesh.new()
	bw.size = Vector2(16, 9)
	var bwm := ShaderMaterial.new()
	var bws := Shader.new()
	bws.code = WALL_SHADER
	bwm.shader = bws
	wall_mat = bwm
	_mi(bw, bwm, self, Vector3(0, 4.0, _z(g.grid_top) - 5.0))
	# poussière de données qui flotte
	var dust := CPUParticles3D.new()
	dust.amount = 90
	dust.lifetime = 8.0
	dust.preprocess = 8.0
	dust.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	dust.emission_box_extents = Vector3(3.0, 1.5, 6.0)
	dust.position = Vector3(0, 1.5, -4.0)
	dust.gravity = Vector3(0, 0.05, 0)
	dust.direction = Vector3(0, 1, 0)
	dust.spread = 180.0
	dust.initial_velocity_min = 0.02
	dust.initial_velocity_max = 0.12
	var dq := SphereMesh.new()
	dq.radius = 0.018
	dq.height = 0.036
	dq.radial_segments = 4
	dq.rings = 2
	dq.material = _emit(Color(0.4, 0.8, 1.0), 4.0)
	dust.mesh = dq
	add_child(dust)
	# bord lumineux le long des couloirs
	for side in [-1, 1]:
		var strip := BoxMesh.new()
		strip.size = Vector3(0.06, 0.05, 9.5)
		_mi(strip, _emit(Color(0.2, 0.6, 1.0), 3.0), self, Vector3(side * 2.62, 0.03, -3.9))
	# portail de l'IA au fond
	var far := _z(g.grid_top) - 1.4
	var portal := Node3D.new()
	portal.position = Vector3(0, 1.9, far)
	add_child(portal)
	var tor := TorusMesh.new()
	tor.inner_radius = 1.75
	tor.outer_radius = 1.95
	tor.rings = 48
	portal_ring_mat = _emit(Color(1.0, 0.1, 0.2), 4.0)
	var ring := _mi(tor, portal_ring_mat, portal)
	ring.rotation_degrees.x = 90
	var tor2 := TorusMesh.new()
	tor2.inner_radius = 2.05
	tor2.outer_radius = 2.12
	var ring2 := _mi(tor2, _emit(Color(1.0, 0.3, 0.3), 1.5), portal)
	ring2.rotation_degrees.x = 90
	var disc := QuadMesh.new()
	disc.size = Vector2(3.6, 3.6)
	vortex_mat = ShaderMaterial.new()
	var vs := Shader.new()
	vs.code = VORTEX_SHADER
	vortex_mat.shader = vs
	_mi(disc, vortex_mat, portal, Vector3(0, 0, -0.05))
	portal_eye = Node3D.new()
	portal.add_child(portal_eye)
	var sp := SphereMesh.new()
	sp.radius = 1.0
	sp.height = 2.0
	sp.radial_segments = 48
	sp.rings = 24
	eye_mat = ShaderMaterial.new()
	var es := Shader.new()
	es.code = EYE_SHADER
	eye_mat.shader = es
	var eye := _mi(sp, eye_mat, portal_eye)
	eye.scale = Vector3.ONE * 1.05
	# piliers du portail
	for side in [-1, 1]:
		var pil := BoxMesh.new()
		pil.size = Vector3(0.35, 4.6, 0.5)
		_mi(pil, dark_mat, self, Vector3(side * 2.45, 2.3, far))
		var ps := BoxMesh.new()
		ps.size = Vector3(0.05, 4.2, 0.52)
		_mi(ps, _emit(Color(1, 0.12, 0.2), 3.0), self, Vector3(side * 2.27, 2.3, far))
	red_light = OmniLight3D.new()
	red_light.light_color = Color(1, 0.15, 0.2)
	red_light.light_energy = 2.5
	red_light.omni_range = 7.0
	red_light.position = Vector3(0, 1.5, far + 1.0)
	add_child(red_light)
	# cœur
	var core := BoxMesh.new()
	core.size = Vector3(5.2, 0.14, 0.22)
	core_mat = _emit(Color(0.3, 0.75, 1.0), 1.2)
	core_node = _mi(core, core_mat, self, Vector3(0, 0.1, 0.3))
	for i in 3:
		var o := SphereMesh.new()
		o.radius = 0.12
		o.height = 0.24
		shield_orbs.append(_mi(o, _emit(Color(0.3, 0.75, 1.0), 4.0), self, Vector3((i - 1) * 0.7, 0.45, 0.55)))
	blue_light = OmniLight3D.new()
	blue_light.light_color = Color(0.3, 0.7, 1.0)
	blue_light.light_energy = 1.5
	blue_light.omni_range = 4.5
	blue_light.position = Vector3(0, 1.0, 0.6)
	add_child(blue_light)
	# rayon du boss
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.12
	cyl.bottom_radius = 0.12
	cyl.height = 1.0
	beam_mat = _emit(Color(1, 0.1, 0.2), 6.0)
	beam = _mi(cyl, beam_mat, self)
	beam.visible = false

func _build_pools() -> void:
	var cap := CapsuleMesh.new()
	cap.radius = 0.05
	cap.height = 0.5
	var mb := _emit(Color(0.5, 0.85, 1.0), 6.0)
	var mr := _emit(Color(1.0, 0.15, 0.25), 6.0)
	for i in 40:
		var m := _mi(cap, mb, self)
		m.rotation_degrees.x = 90
		m.visible = false
		m.set_meta("mb", mb)
		m.set_meta("mr", mr)
		bolt_pool.append(m)
	var oct := SphereMesh.new()
	oct.radius = 0.16
	oct.height = 0.32
	oct.radial_segments = 4
	oct.rings = 2
	var pm := _emit(Color(1.0, 0.85, 0.25), 5.0)
	for i in 12:
		var n := Node3D.new()
		add_child(n)
		_mi(oct, pm, n).scale = Vector3(1, 1.5, 1)
		var halo := TorusMesh.new()
		halo.inner_radius = 0.24
		halo.outer_radius = 0.27
		_mi(halo, _emit(Color(1.0, 0.8, 0.2), 2.0), n)
		n.visible = false
		pk_pool.append(n)

# ------------------------------------------------------------------ helpers
func _x(x: float) -> float:
	return (x - Game.W / 2.0) / g.cell_w

func _z(y: float) -> float:
	return (y - g.core_y) / g.cell_h

func to3(p: Vector2, h := 0.0) -> Vector3:
	return Vector3(_x(p.x), h, _z(p.y))

## Position à l'écran, en coordonnées logiques 2D (celles du dessin de game.gd).
func to_screen(p: Vector2, h := 0.0) -> Vector2:
	var s := cam.unproject_position(to3(p, h))
	return (s - Vector2(g.vox, 0)) / g.vscale

func world_to_screen(v: Vector3) -> Vector2:
	return (cam.unproject_position(v) - Vector2(g.vox, 0)) / g.vscale

## Point du sol (coordonnées logiques de jeu) sous un point d'écran logique.
func screen_to_logic(p: Vector2) -> Vector2:
	var s: Vector2 = Vector2(g.vox, 0) + p * g.vscale
	var o := cam.project_ray_origin(s)
	var d := cam.project_ray_normal(s)
	if absf(d.y) < 0.0001:
		return Vector2(-999, -999)
	var k := -o.y / d.y
	var hit := o + d * k
	return Vector2(hit.x * g.cell_w + Game.W / 2.0, hit.z * g.cell_h + g.core_y)

func burst(p: Vector2, big := false, ring := false, h := 0.4) -> void:
	var em := EffekseerEmitter3D.new()
	em.effect = fx_ring if ring else fx_burst
	add_child(em)
	em.position = to3(p, h)
	em.scale = Vector3.ONE * (0.6 if big else 0.22)
	em.play()
	get_tree().create_timer(3.0).timeout.connect(em.queue_free)

# ------------------------------------------------------------------ défenses
func _make_def(df) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var col: Color = Game.DEF[df.kind]["col"]
	var mats: Array = []
	var em := _emit(col, 1.0)
	mats.append(em)
	var pad := BoxMesh.new()
	pad.size = Vector3(0.86, 0.04, 0.86)
	_mi(pad, dark_mat, n, Vector3(0, 0.02, 0))
	var padl := BoxMesh.new()
	padl.size = Vector3(0.9, 0.02, 0.9)
	var pl := _emit(col, 0.6)
	mats.append(pl)
	_mi(padl, pl, n, Vector3(0, 0.005, 0))
	var spin := Node3D.new()
	n.add_child(spin)
	match df.kind:
		"gen":
			var c := CylinderMesh.new()
			c.radial_segments = 6
			c.top_radius = 0.3
			c.bottom_radius = 0.36
			c.height = 0.3
			_mi(c, metal_mat, n, Vector3(0, 0.17, 0))
			var core := SphereMesh.new()
			core.radius = 0.15
			core.height = 0.3
			var cm := _emit(Color(1.0, 0.75, 0.15), 1.0)
			_mi(core, cm, spin, Vector3(0, 0.55, 0))
			var r := TorusMesh.new()
			r.inner_radius = 0.24
			r.outer_radius = 0.28
			var rr := _mi(r, em, spin, Vector3(0, 0.55, 0))
			rr.rotation_degrees.x = 70
			spin.set_meta("spin", 2.0)
		"turret":
			var b := CylinderMesh.new()
			b.top_radius = 0.22
			b.bottom_radius = 0.32
			b.height = 0.25
			_mi(b, metal_mat, n, Vector3(0, 0.14, 0))
			var br := TorusMesh.new()
			br.inner_radius = 0.26
			br.outer_radius = 0.31
			_mi(br, em, n, Vector3(0, 0.06, 0))
			var head := BoxMesh.new()
			head.size = Vector3(0.42, 0.28, 0.46)
			_mi(head, metal_mat, spin, Vector3(0, 0.4, 0))
			var bar := CylinderMesh.new()
			bar.top_radius = 0.07
			bar.bottom_radius = 0.09
			bar.height = 0.5
			var bb := _mi(bar, dark_mat, spin, Vector3(0, 0.42, -0.35))
			bb.rotation_degrees.x = 90
			var tip := SphereMesh.new()
			tip.radius = 0.07
			tip.height = 0.14
			_mi(tip, em, spin, Vector3(0, 0.42, -0.6))
			var eyeb := BoxMesh.new()
			eyeb.size = Vector3(0.34, 0.07, 0.02)
			_mi(eyeb, em, spin, Vector3(0, 0.45, -0.235))
			for sd in [-1, 1]:
				var fin := BoxMesh.new()
				fin.size = Vector3(0.03, 0.12, 0.4)
				_mi(fin, em, spin, Vector3(sd * 0.225, 0.4, 0))
			spin.set_meta("turret", true)
		"wall":
			for s in [-1, 1]:
				var p := BoxMesh.new()
				p.size = Vector3(0.12, 0.8, 0.16)
				_mi(p, metal_mat, n, Vector3(s * 0.4, 0.4, 0))
				var pe := BoxMesh.new()
				pe.size = Vector3(0.03, 0.7, 0.17)
				_mi(pe, em, n, Vector3(s * 0.34, 0.4, 0))
			var sh := BoxMesh.new()
			sh.size = Vector3(0.72, 0.72, 0.08)
			var hm := ShaderMaterial.new()
			var hs := Shader.new()
			hs.code = HOLO_SHADER
			hm.shader = hs
			hm.set_shader_parameter("col", col)
			_mi(sh, hm, n, Vector3(0, 0.42, 0))
			n.set_meta("holo", hm)
		"lure":
			var o := SphereMesh.new()
			o.radius = 0.22
			o.height = 0.44
			o.radial_segments = 4
			o.rings = 2
			var m := _mi(o, em, spin, Vector3(0, 0.6, 0))
			m.scale = Vector3(1, 1.6, 1)
			var base := CylinderMesh.new()
			base.top_radius = 0.12
			base.bottom_radius = 0.28
			base.height = 0.2
			_mi(base, metal_mat, n, Vector3(0, 0.1, 0))
			spin.set_meta("spin", 1.5)
			spin.set_meta("bob", true)
		"probe":
			var base := CylinderMesh.new()
			base.top_radius = 0.06
			base.bottom_radius = 0.2
			base.height = 0.5
			_mi(base, metal_mat, n, Vector3(0, 0.25, 0))
			var r := TorusMesh.new()
			r.inner_radius = 0.28
			r.outer_radius = 0.32
			_mi(r, em, spin, Vector3(0, 0.55, 0))
			var r2 := TorusMesh.new()
			r2.inner_radius = 0.18
			r2.outer_radius = 0.21
			var rr := _mi(r2, em, spin, Vector3(0, 0.55, 0))
			rr.rotation_degrees.z = 90
			var c := SphereMesh.new()
			c.radius = 0.09
			c.height = 0.18
			_mi(c, _emit(Color(0.8, 1, 0.9), 2.0), spin, Vector3(0, 0.55, 0))
			spin.set_meta("spin", 3.0)
			var wave := TorusMesh.new()
			wave.inner_radius = 0.95
			wave.outer_radius = 1.0
			var wm := _emit(col, 3.0)
			wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			var w := _mi(wave, wm, n, Vector3(0, 0.1, 0))
			w.visible = false
			n.set_meta("wave", w)
	n.set_meta("spin_node", spin)
	n.set_meta("mats", mats)
	n.set_meta("col", col)
	return n

func _update_defs() -> void:
	var t: float = g.t
	var seen := {}
	for k in g.defs:
		var df = g.defs[k]
		seen[df] = true
		var n: Node3D = def_nodes.get(df)
		if n == null:
			n = _make_def(df)
			def_nodes[df] = n
		n.position = to3(Vector2(g.col_x(df.c), g.row_y(df.r)))
		var grow: float = clampf((t - df.born) * 4.0, 0.0, 1.0)
		var s: float = ease(grow, 0.4) if grow < 1.0 else 1.0
		n.scale = Vector3(1, s, 1) * (0.6 + 0.4 * s) * 1.2
		var col: Color = Game.RED if df.hijacked else n.get_meta("col")
		var bright: float = 1.0 + df.flash * 6.0
		if df.hijacked:
			bright *= 0.8 + 0.6 * sin(t * 10.0)
		for m in n.get_meta("mats"):
			m.emission = col
			m.albedo_color = col * 0.3
		n.get_meta("mats")[0].emission_energy_multiplier = 1.0 * bright
		var spin: Node3D = n.get_meta("spin_node")
		if spin.has_meta("spin"):
			spin.rotation.y = t * float(spin.get_meta("spin")) * (3.0 if df.hijacked else 1.0)
		if spin.has_meta("bob"):
			spin.position.y = sin(t * 3.0 + df.c) * 0.06
		if spin.has_meta("turret"):
			var target := PI if df.hijacked else 0.0
			spin.rotation.y = lerp_angle(spin.rotation.y, target + sin(t * 1.3 + df.r) * 0.12, 0.15)
		if n.has_meta("holo"):
			var hm: ShaderMaterial = n.get_meta("holo")
			hm.set_shader_parameter("col", col)
			hm.set_shader_parameter("time_s", t)
			hm.set_shader_parameter("power", 0.6 + 0.4 * df.hp / df.maxhp + df.flash * 3.0)
		if n.has_meta("wave"):
			var w: MeshInstance3D = n.get_meta("wave")
			w.visible = df.flash > 0.0
			var kw: float = 1.0 - df.flash / 0.35
			w.scale = Vector3.ONE * (0.3 + kw * 1.3)
	for df in def_nodes.keys():
		if not seen.has(df):
			def_nodes[df].queue_free()
			def_nodes.erase(df)

# ------------------------------------------------------------------ ennemis
func _make_enemy(e) -> Node3D:
	var n := Node3D.new()
	add_child(n)
	var body := Node3D.new()
	n.add_child(body)
	var col: Color = Game.RED if e.boss else Game.EN[e.kind]["col"]
	var em := _emit(col, 3.0)
	var kind: String = e.kind
	if e.boss:
		var sp := SphereMesh.new()
		sp.radius = 0.75
		sp.height = 1.5
		sp.radial_segments = 40
		sp.rings = 20
		var m := ShaderMaterial.new()
		var es := Shader.new()
		es.code = EYE_SHADER
		m.shader = es
		_mi(sp, m, body)
		n.set_meta("eye_mat", m)
		for i in 3:
			var tr := TorusMesh.new()
			tr.inner_radius = 0.95 + i * 0.22
			tr.outer_radius = 1.0 + i * 0.22
			var rr := _mi(tr, _emit(Color(1, 0.15 + i * 0.1, 0.2), 3.0), n)
			rr.set_meta("ring", i)
		var spikes := Node3D.new()
		n.add_child(spikes)
		for i in 10:
			var cone := CylinderMesh.new()
			cone.top_radius = 0.0
			cone.bottom_radius = 0.08
			cone.height = 0.5
			var c := _mi(cone, dark_mat, spikes)
			var a := TAU * i / 10.0
			c.position = Vector3(cos(a), sin(a), 0) * 0.85
			c.rotation.z = a - PI / 2
		n.set_meta("spikes", spikes)
		var l := OmniLight3D.new()
		l.light_color = Color(1, 0.15, 0.2)
		l.light_energy = 3.0
		l.omni_range = 5.0
		n.add_child(l)
	else:
		match kind:
			"crawler":
				var c := CylinderMesh.new()
				c.top_radius = 0.0
				c.bottom_radius = 0.17
				c.height = 0.42
				c.radial_segments = 3
				var m := _mi(c, em, body)
				m.rotation_degrees.x = 90
				for s in [-1, 1]:
					for j in 2:
						var leg := BoxMesh.new()
						leg.size = Vector3(0.3, 0.03, 0.03)
						var lg := _mi(leg, dark_mat, body, Vector3(s * 0.14, -0.05, -0.05 + j * 0.12))
						lg.set_meta("leg", s * (j * 2 - 1))
			"injector":
				var c := CapsuleMesh.new()
				c.radius = 0.12
				c.height = 0.5
				var m := _mi(c, em, body)
				m.rotation_degrees.x = 90
				var nd := CylinderMesh.new()
				nd.top_radius = 0.0
				nd.bottom_radius = 0.035
				nd.height = 0.35
				var nn := _mi(nd, _emit(Color(1, 0.7, 1), 4.0), body, Vector3(0, 0, 0.4))
				nn.rotation_degrees.x = 90
			"autonome":
				var b := BoxMesh.new()
				b.size = Vector3(0.3, 0.3, 0.3)
				var m := _mi(b, em, body)
				m.rotation_degrees = Vector3(45, 0, 35)
				m.set_meta("tumble", true)
				var cage := BoxMesh.new()
				cage.size = Vector3(0.42, 0.42, 0.42)
				var cm := StandardMaterial3D.new()
				cm.albedo_color = Color(col, 0.15)
				cm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				cm.emission_enabled = true
				cm.emission = col
				cm.emission_energy_multiplier = 0.5
				_mi(cage, cm, body).set_meta("tumble", true)
			"gouffre":
				var s := SphereMesh.new()
				s.radius = 0.26
				s.height = 0.52
				var bm := StandardMaterial3D.new()
				bm.albedo_color = Color(0, 0, 0)
				bm.roughness = 0.1
				bm.metallic = 1.0
				_mi(s, bm, body)
				for i in 2:
					var tr := TorusMesh.new()
					tr.inner_radius = 0.3 + i * 0.1
					tr.outer_radius = 0.34 + i * 0.1
					var rr := _mi(tr, em, body)
					rr.set_meta("ring", i)
			"poison":
				var s := SphereMesh.new()
				s.radius = 0.22
				s.height = 0.4
				_mi(s, em, body)
				var p := CPUParticles3D.new()
				p.amount = 14
				p.lifetime = 0.9
				p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
				p.emission_sphere_radius = 0.18
				p.gravity = Vector3(0, -1.2, 0)
				p.initial_velocity_min = 0.1
				p.initial_velocity_max = 0.3
				p.scale_amount_min = 0.6
				p.scale_amount_max = 1.0
				var pq := SphereMesh.new()
				pq.radius = 0.035
				pq.height = 0.07
				pq.radial_segments = 6
				pq.rings = 3
				pq.material = _emit(col, 3.0)
				p.mesh = pq
				n.add_child(p)
	if not e.boss:
		# traînée
		var tr := CPUParticles3D.new()
		tr.amount = 10
		tr.lifetime = 0.45
		tr.local_coords = false
		tr.gravity = Vector3.ZERO
		tr.initial_velocity_min = 0.0
		tr.initial_velocity_max = 0.05
		tr.scale_amount_min = 0.5
		tr.scale_amount_max = 1.0
		var curve := Curve.new()
		curve.add_point(Vector2(0, 1))
		curve.add_point(Vector2(1, 0))
		tr.scale_amount_curve = curve
		var q := SphereMesh.new()
		q.radius = 0.06
		q.height = 0.12
		q.radial_segments = 6
		q.rings = 3
		q.material = _emit(col, 3.0)
		tr.mesh = q
		n.add_child(tr)
	if e.is_node:
		var r := TorusMesh.new()
		r.inner_radius = 0.38
		r.outer_radius = 0.42
		_mi(r, _emit(Color(1, 0.5, 0.6), 3.0), n).set_meta("node_ring", true)
	if e.boss:
		n.scale = Vector3.ONE * 1.5
	n.set_meta("body", body)
	n.set_meta("em", em)
	n.set_meta("col", col)
	return n

func _update_enemies() -> void:
	var t: float = g.t
	var seen := {}
	for e in g.enemies:
		seen[e] = true
		var n: Node3D = en_nodes.get(e)
		if n == null:
			n = _make_enemy(e)
			en_nodes[e] = n
			n.position = to3(Vector2(e.x, e.y), 0.35)
		var h := 0.35 + sin(t * 6.0 + e.x) * 0.05
		if e.boss:
			h = 1.3 + sin(t * 1.5) * 0.15
		var target := to3(Vector2(e.x, e.y), h)
		# apparition : sortie du portail
		var age: float = n.get_meta("age", 0.0) + get_process_delta_time()
		n.set_meta("age", age)
		if age < 0.5 and not e.boss:
			target.y += (0.5 - age) * 3.0
		n.position = target
		var body: Node3D = n.get_meta("body")
		var em: StandardMaterial3D = n.get_meta("em")
		em.emission = Color(1, 1, 1) if e.flash > 0.0 else n.get_meta("col")
		em.emission_energy_multiplier = 8.0 if e.flash > 0.0 else 3.0
		for c in body.get_children():
			if c.has_meta("leg"):
				c.rotation.y = sin(t * 18.0 + float(c.get_meta("leg"))) * 0.5
			if c.has_meta("tumble"):
				c.rotation = Vector3(t * 2.0, t * 2.7, t * 1.3)
			if c.has_meta("ring"):
				var i: int = c.get_meta("ring")
				c.rotation = Vector3(t * (2.0 + i), 0.6 * i, t * 1.3)
		for c in n.get_children():
			if c.has_meta("ring"):
				var i: int = c.get_meta("ring")
				c.rotation = Vector3(t * (0.7 + i * 0.4), t * 0.5 * (i - 1), 0.4 * i)
			if c.has_meta("node_ring"):
				c.rotation.y = t * 3.0
		if e.boss:
			var bm: ShaderMaterial = n.get_meta("eye_mat")
			bm.set_shader_parameter("time_s", t)
			bm.set_shader_parameter("angry", 1.0)
			body.look_at(Vector3(_x(e.x), 0, 0.3), Vector3.UP, true)
			n.get_meta("spikes").rotation.z = t * 0.6
			n.get_meta("spikes").look_at(cam.global_position, Vector3.UP, true)
		else:
			body.rotation.y = 0.0
	for e in en_nodes.keys():
		if not seen.has(e):
			en_nodes[e].queue_free()
			en_nodes.erase(e)

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	if g == null:
		return
	var t: float = g.t
	var playing: bool = g.state != Game.State.MENU
	# caméra
	var s := get_viewport().get_visible_rect().size
	var aspect: float = s.x / max(1.0, s.y)
	var depth := absf(_z(g.grid_top))
	if aspect > 0.6:
		cam.keep_aspect = Camera3D.KEEP_HEIGHT
		cam.fov = 84.0
	else:
		cam.keep_aspect = Camera3D.KEEP_WIDTH
		cam.fov = 54.0
	cam_target = Vector3(0, 0, -depth * 0.53)
	cam_base = Vector3(0, 6.0, 1.0)
	var pos := cam_base
	var look := cam_target
	if not playing:
		var a := t * 0.2
		pos = Vector3(sin(a) * 1.0, 1.6, 1.0)
		look = Vector3(0, -2.9, -depth - 1.4)
	if g.shake > 0.0:
		pos += Vector3(randf_range(-1, 1), randf_range(-1, 1), 0) * 0.12 * g.shake
	cam.position = cam.position.lerp(pos, 0.08) if cam.position != Vector3.ZERO else pos
	cam.look_at(look, Vector3.UP)
	# sol
	floor_mat.set_shader_parameter("time_s", t)
	floor_mat.set_shader_parameter("far_z", _z(g.grid_top))
	var reds := PackedFloat32Array([0, 0, 0, 0, 0])
	var greens := PackedFloat32Array([0, 0, 0, 0, 0])
	if g.state == Game.State.PLAY and g.phase == "scan":
		var k: float = 1.0 - g.phase_t / 2.0
		floor_mat.set_shader_parameter("scan_z", _z(g.grid_top + k * (g.core_y - g.grid_top)))
		floor_mat.set_shader_parameter("scan_a", 1.0)
		if k > 0.5:
			for c in g.scan_cols:
				reds[c] = 0.4 * (0.6 + 0.4 * sin(t * 12.0))
	else:
		floor_mat.set_shader_parameter("scan_a", 0.0)
	if g.boss_beam_col >= 0:
		reds[g.boss_beam_col] = (0.6 + 0.8 * (1.0 - g.boss_beam_t / 1.6)) * (0.7 + 0.3 * sin(t * 25.0))
	for e in g.enemies:
		if e.kind == "poison" and e.y > g.grid_top:
			greens[e.lane] = 1.0
	floor_mat.set_shader_parameter("red_cols", reds)
	floor_mat.set_shader_parameter("green_cols", greens)
	# case survolée pendant un glisser
	var hv := Vector4.ZERO
	if g.drag_kind != "" and g.state == Game.State.PLAY:
		var c: Vector2i = g.grid_cell(g.drag_pos)
		if c.x >= 0 and g.drag_from.x < 0:
			var cp := to3(Vector2(g.col_x(c.x), g.row_y(c.y)))
			hv = Vector4(cp.x, cp.z, 1.0, 0.0 if g.defs.has(c) else 1.0)
	floor_mat.set_shader_parameter("hover", hv)
	# baies : alarme quand l'IA frappe
	var alarm := 0.0
	if g.boss_beam_col >= 0 or g.flash_screen > 0.0 or (g.phase == "scan" and playing):
		alarm = 0.5 + 0.5 * sin(t * 14.0)
	for c in get_children():
		if c is MeshInstance3D and c.has_meta("rack"):
			var rm: ShaderMaterial = c.material_override
			rm.set_shader_parameter("time_s", t)
			rm.set_shader_parameter("alarm", alarm)
	wall_mat.set_shader_parameter("time_s", t)
	wall_mat.set_shader_parameter("alarm", alarm)
	# portail + œil
	vortex_mat.set_shader_parameter("time_s", t)
	var boss = g._boss() if playing else null
	vortex_mat.set_shader_parameter("power", 2.0 if boss else 1.0)
	eye_mat.set_shader_parameter("time_s", t)
	var open := 1.0
	if g.state == Game.State.WIN:
		open = max(0.0, 1.0 - g.end_t * 1.5)
	eye_mat.set_shader_parameter("open", open)
	eye_mat.set_shader_parameter("angry", 1.0 if g.state == Game.State.LOSE else 0.0)
	var lk: Vector3
	if not playing:
		lk = cam.global_position
	elif boss:
		lk = to3(Vector2(boss.x, boss.y), 1.3)
	elif g.phase == "scan" or g.boss_beam_col >= 0:
		lk = Vector3(sin(t * 6.0) * 4.0, 0, 0)
	else:
		lk = to3(g.eye_look) if g.eye_look != Vector2.ZERO else cam.global_position
	var want := portal_eye.global_transform.looking_at(lk, Vector3.UP, true).basis
	portal_eye.global_basis = portal_eye.global_basis.slerp(want.orthonormalized(), 0.12).orthonormalized()
	portal_ring_mat.emission_energy_multiplier = 3.0 + 1.5 * sin(t * 2.5) + (4.0 if boss else 0.0)
	red_light.light_energy = 2.0 + sin(t * 2.5) + g.flash_screen * 6.0
	# cœur
	core_mat.emission_energy_multiplier = 1.0 + 0.4 * sin(t * 3.0)
	core_node.visible = playing
	for i in 3:
		var o := shield_orbs[i]
		o.visible = playing
		var alive: bool = i < g.shields or not playing
		var om: StandardMaterial3D = o.material_override
		om.emission = Color(0.3, 0.75, 1.0) if alive else Color(1, 0.1, 0.15)
		om.emission_energy_multiplier = 1.6 if alive else 0.5
		o.position.y = 0.45 + sin(t * 2.0 + i) * 0.06
		o.scale = Vector3.ONE * (1.0 if alive else 0.6)
	# entités
	for n in def_nodes.values():
		n.visible = playing
	_update_defs()
	_update_enemies()
	# rayon du boss
	beam.visible = boss != null and g.boss_beam_col >= 0
	if beam.visible:
		var a := to3(Vector2(boss.x, boss.y), 1.3)
		var b := to3(Vector2(g.col_x(g.boss_beam_col), g.core_y - g.cell_h * 3.5), 0.1)
		beam.position = (a + b) / 2.0
		beam.look_at(b, Vector3.UP)
		beam.rotate_object_local(Vector3.RIGHT, PI / 2)
		beam.scale = Vector3(1.0 + 0.5 * sin(t * 30.0), a.distance_to(b), 1.0 + 0.5 * sin(t * 30.0))
	# tirs
	var i := 0
	for b in g.bolts:
		if i >= bolt_pool.size():
			break
		var m := bolt_pool[i]
		m.visible = true
		m.position = to3(Vector2(b.x, b.y), 0.42)
		m.material_override = m.get_meta("mr") if b.down else m.get_meta("mb")
		i += 1
	for j in range(i, bolt_pool.size()):
		bolt_pool[j].visible = false
	# paquets d'énergie
	i = 0
	for pk in g.packets:
		if i >= pk_pool.size():
			break
		var n := pk_pool[i]
		n.visible = true
		n.position = packet_pos(pk)
		n.rotation.y = t * 3.0
		var a := clampf(pk.life, 0.0, 1.0)
		n.scale = Vector3.ONE * (0.3 + 0.7 * a)
		i += 1
	for j in range(i, pk_pool.size()):
		pk_pool[j].visible = false

func packet_pos(pk) -> Vector3:
	var fall: float = maxf(0.0, pk.target_y - pk.pos.y) / g.cell_h
	return to3(Vector2(pk.pos.x, pk.target_y), 0.7 + fall * 0.9 + sin(g.t * 4.0 + pk.pos.x) * 0.06)
