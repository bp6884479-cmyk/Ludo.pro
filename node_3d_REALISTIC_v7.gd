# THE LAST NIGHT - ABANDONED SOUL (Godot 4.x GDScript, v4)

extends Node3D

# ------------------------------------------------------------------------------
# 1. ENUMS & CONSTANTS
# ------------------------------------------------------------------------------
enum GameState { PLAYING, INVENTORY, DOCUMENT, KEYPAD, PUZZLE_TERMINAL, PAUSED, DEAD, ENDING }
enum Chapter {
	CH1_ARRIVAL,
	CH2_EMPTY_HOSPITAL,
	CH3_WATCHING,
	CH4_PATIENT_FILES,
	CH5_UNDERGROUND,
	CH6_EXPERIMENT,
	CH7_BROTHER,
	CH8_ESCAPE
}
enum EndingType { NONE, ESCAPE_ALONE, RESCUE_BROTHER, BROTHER_INVOLVED, TRAPPED }
enum MonsterState { PATROL, INVESTIGATE, CHASE, SEARCH, ATTACK }

# ---- GRAPHICS QUALITY ----
# QUALITY_HIGH = true  -> SSAO, glow, shadows (Forward+ / strong phones)
# QUALITY_HIGH = false -> lighter mode for weak phones
var QUALITY_HIGH: bool = false # now set from the HOME menu (GRAPHICS button)
const TEX_SIZE: int = 256
const DETAIL_NORMALS: bool = true # surface bump detail (fixes low-poly look)
const RENDER_SCALE: float = 0.9 # 3D resolution (lower = faster)
const POST_FX: bool = false # screen shader (heavy on phones)
const CULL_DISTANCE: float = 46.0 # rooms farther than this are hidden (big FPS gain)

const ITEM_FLASHLIGHT = "Flashlight"
const ITEM_BATTERY = "Battery"
const ITEM_CARD_BLUE = "Blue Access Card"
const ITEM_CARD_RED = "Red Access Card"
const ITEM_CARD_MASTER = "Master Security Card"
const ITEM_WIRE_CUTTERS = "Wire Cutters"
const ITEM_FUSE = "High Voltage Fuse"
const ITEM_CHEM_A = "Chemical Reagent A"
const ITEM_CHEM_B = "Chemical Reagent B"
const ITEM_ANTIDOTE = "Stabilized Antidote"
const ITEM_MEDKIT = "Medical First-Aid Kit"
const ITEM_BROTHER_TAPE = "Brother Audio Tape"
const ITEM_KEY_BASEMENT = "Basement Heavy Key"

# ------------------------------------------------------------------------------
# 2. RUNTIME STATE
# ------------------------------------------------------------------------------
var current_state: int = GameState.PLAYING
var current_chapter: int = Chapter.CH1_ARRIVAL

var player_health: float = 100.0
var max_health: float = 100.0
var player_stamina: float = 100.0
var max_stamina: float = 100.0
var is_sprinting: bool = false
var is_crouching: bool = false
var is_hiding: bool = false

var has_flashlight: bool = true
var flashlight_on: bool = true
var battery_level: float = 100.0
var battery_drain_rate: float = 0.6

var inventory: Array[Dictionary] = []
var max_inventory_slots: int = 8
var selected_inventory_index: int = -1

var puzzle_keypad_solved: bool = false
var puzzle_power_restored: bool = false
var puzzle_breakers: Array[bool] = [false, false, false]
var puzzle_chemicals_mixed: bool = false
var puzzle_cipher_decrypted: bool = false
var puzzle_exit_unlocked: bool = false
var brother_involved_evidence: bool = false

# ------------------------------------------------------------------------------
# 3. NODE REFERENCES
# ------------------------------------------------------------------------------
var world_env: WorldEnvironment
var directional_light: DirectionalLight3D
var map_root: Node3D

var player_body: CharacterBody3D
var player_cam: Camera3D
var player_flashlight: SpotLight3D
var player_interact_ray: RayCast3D
var hand_mesh_slot: Node3D

var monster_body: CharacterBody3D
var monster_eyes: SpotLight3D

var hud_root: Control
var crosshair_label: Label
var interact_prompt: Label
var battery_bar: ProgressBar
var health_bar: ProgressBar
var stamina_bar: ProgressBar
var objective_label: Label
var chapter_label: Label
var blood_vignette: ColorRect

# UI Windows
var document_panel: Panel
var document_content: RichTextLabel
var keypad_panel: Panel
var keypad_display: Label
var keypad_buffer: String = ""
var terminal_panel: Panel
var terminal_display: RichTextLabel
var inventory_panel: Panel
var inventory_grid: GridContainer
var death_screen: Panel
var ending_screen: Panel
var pause_menu: Panel

# Audio
var sfx_player: AudioStreamPlayer
var ambient_player: AudioStreamPlayer

# Mobile Analog Joystick
var joystick_touch_id: int = -1
var joystick_center: Vector2 = Vector2.ZERO
var joystick_vector: Vector2 = Vector2.ZERO
var joystick_bg: Control
var joystick_knob: Control
var joystick_radius: float = 65.0

# Monster AI
var monster_state: int = MonsterState.PATROL
var monster_target_pos: Vector3 = Vector3.ZERO
var monster_speed: float = 2.5
var monster_detection_range: float = 18.0
var monster_patrol_index: int = 0
var monster_patrol_points: Array[Vector3] = []
var monster_search_timer: float = 0.0

var doors_list: Array[Node3D] = []
var interactive_items: Array[Node3D] = []
var hiding_spots: Array[Node3D] = []
var gate_panels: Array[Node3D] = []

# ==============================================================================
# INITIALIZATION
# ==============================================================================
func _ready() -> void:
	_load_settings()
	QUALITY_HIGH = g_quality_high
	set_process(true)
	set_physics_process(true)
	_build_menu_layer()
	if g_skip_menu:
		g_skip_menu = false
		_start_loading()
	elif g_player_name == "":
		_show_page("login")
	else:
		_show_page("home")


# ==============================================================================
# MENU SYSTEM: LOGIN -> HOME -> LOADING -> GAME   (+ restart after death)
# ==============================================================================
static var g_skip_menu: bool = false
static var g_player_name: String = ""
static var g_quality_high: bool = false
const SAVE_PATH: String = "user://last_night_save.cfg"
const LOAD_TIPS: Array = [
	"Tip: Hospital ke andar daudna monster ko bula leta hai.",
	"Tip: Torch band karke chhup jao, monster paas aaye to.",
	"Tip: Wardrobe ya bed ke andar chhupne ke liye INTERACT dabao.",
	"Tip: Batteries har room me nahi milti. Soch ke use karo.",
	"Tip: Records Office me keypad code ka raaz hai."
]

var game_started: bool = false
var menu_layer: CanvasLayer
var menu_pages: Dictionary = {}
var load_bar: ProgressBar
var load_tip: Label
var name_edit: LineEdit
var home_greet: Label
var hq_btn: Button

func _load_settings() -> void:
	var cf = ConfigFile.new()
	if cf.load(SAVE_PATH) == OK:
		if g_player_name == "":
			g_player_name = str(cf.get_value("player", "name", ""))
		g_quality_high = bool(cf.get_value("player", "hq", false))

func _save_settings() -> void:
	var cf = ConfigFile.new()
	cf.set_value("player", "name", g_player_name)
	cf.set_value("player", "hq", g_quality_high)
	cf.save(SAVE_PATH)

func _menu_style(col: Color, border: Color) -> StyleBoxFlat:
	var sb = StyleBoxFlat.new()
	sb.bg_color = col
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 20
	sb.content_margin_right = 20
	return sb

func _menu_btn(text: String, cb: Callable) -> Button:
	var b = Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(340, 60)
	b.add_theme_font_size_override("font_size", 24)
	b.add_theme_stylebox_override("normal", _menu_style(Color(0.12, 0.02, 0.02, 0.92), Color(0.55, 0.08, 0.08)))
	b.add_theme_stylebox_override("hover", _menu_style(Color(0.25, 0.04, 0.04, 0.95), Color(0.9, 0.15, 0.15)))
	b.add_theme_stylebox_override("pressed", _menu_style(Color(0.45, 0.06, 0.06, 1.0), Color(1.0, 0.3, 0.3)))
	b.pressed.connect(cb)
	return b

func _menu_label(text: String, fsize: int, col: Color) -> Label:
	var l = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", fsize)
	l.add_theme_color_override("font_color", col)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return l

func _menu_page(page_name: String) -> VBoxContainer:
	var root: Control = menu_layer.get_node("MenuRoot")
	var cc = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(cc)
	var vb = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 12)
	cc.add_child(vb)
	menu_pages[page_name] = cc
	return vb

func _build_menu_layer() -> void:
	menu_layer = CanvasLayer.new()
	menu_layer.layer = 100
	add_child(menu_layer)
	var root = Control.new()
	root.name = "MenuRoot"
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu_layer.add_child(root)
	var bg = ColorRect.new()
	bg.color = Color(0.015, 0.012, 0.02)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_child(bg)
	var glow = ColorRect.new()
	glow.color = Color(0.35, 0.02, 0.02, 0.22)
	glow.set_anchors_preset(Control.PRESET_FULL_RECT)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(glow)
	var gtw = create_tween().set_loops()
	gtw.tween_property(glow, "color:a", 0.08, 1.6)
	gtw.tween_property(glow, "color:a", 0.26, 0.9)

	# ---------------- LOGIN PAGE ----------------
	var lp = _menu_page("login")
	var t1 = _menu_label("THE LAST NIGHT", 58, Color(0.8, 0.08, 0.08))
	lp.add_child(t1)
	lp.add_child(_menu_label("ABANDONED SOUL", 24, Color(0.6, 0.6, 0.65)))
	lp.add_child(_menu_label("LOGIN", 22, Color(0.9, 0.9, 0.9)))
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Apna naam likho"
	name_edit.max_length = 14
	name_edit.custom_minimum_size = Vector2(340, 56)
	name_edit.add_theme_font_size_override("font_size", 24)
	name_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	lp.add_child(name_edit)
	lp.add_child(_menu_btn("LOGIN", Callable(self, "_on_login")))
	lp.add_child(_menu_btn("PLAY AS GUEST", Callable(self, "_on_guest")))

	# ---------------- HOME PAGE ----------------
	var hp = _menu_page("home")
	var t2 = _menu_label("THE LAST NIGHT", 58, Color(0.8, 0.08, 0.08))
	hp.add_child(t2)
	hp.add_child(_menu_label("ABANDONED SOUL", 24, Color(0.6, 0.6, 0.65)))
	home_greet = _menu_label("", 22, Color(0.9, 0.9, 0.9))
	hp.add_child(home_greet)
	hp.add_child(_menu_btn("PLAY", Callable(self, "_start_loading")))
	hq_btn = _menu_btn("", Callable(self, "_on_toggle_quality"))
	hp.add_child(hq_btn)
	hp.add_child(_menu_btn("LOGOUT", Callable(self, "_on_logout")))
	hp.add_child(_menu_btn("QUIT", Callable(self, "_on_quit")))

	# ---------------- LOADING PAGE ----------------
	var ld = _menu_page("loading")
	ld.add_child(_menu_label("LOADING...", 40, Color(0.85, 0.85, 0.85)))
	load_bar = ProgressBar.new()
	load_bar.custom_minimum_size = Vector2(420, 22)
	load_bar.max_value = 100.0
	load_bar.show_percentage = false
	ld.add_child(load_bar)
	load_tip = _menu_label(LOAD_TIPS[0], 18, Color(0.65, 0.65, 0.7))
	ld.add_child(load_tip)

	for t in [t1, t2]:
		var tw = create_tween().set_loops()
		tw.tween_property(t, "modulate:a", 1.0, 1.4)
		tw.tween_property(t, "modulate:a", 0.45, 0.1)
		tw.tween_property(t, "modulate:a", 1.0, 0.12)
		tw.tween_property(t, "modulate:a", 0.7, 0.08)
		tw.tween_property(t, "modulate:a", 1.0, 0.9)

func _show_page(page_name: String) -> void:
	menu_layer.visible = true
	for k in menu_pages.keys():
		menu_pages[k].visible = (k == page_name)
	home_greet.text = "Welcome, " + g_player_name
	hq_btn.text = "GRAPHICS: HIGH" if g_quality_high else "GRAPHICS: NORMAL"

func _on_login() -> void:
	var n = name_edit.text.strip_edges()
	g_player_name = n if n != "" else "Survivor"
	_save_settings()
	_show_page("home")

func _on_guest() -> void:
	g_player_name = "Guest"
	_save_settings()
	_show_page("home")

func _on_logout() -> void:
	g_player_name = ""
	_save_settings()
	name_edit.text = ""
	_show_page("login")

func _on_toggle_quality() -> void:
	g_quality_high = not g_quality_high
	_save_settings()
	_show_page("home")

func _on_quit() -> void:
	get_tree().quit()

func _start_loading() -> void:
	_show_page("loading")
	_boot_game()

func _load_step(pct: float) -> void:
	load_bar.value = pct
	load_tip.text = LOAD_TIPS[randi() % LOAD_TIPS.size()]
	await get_tree().process_frame
	await get_tree().process_frame

func _boot_game() -> void:
	QUALITY_HIGH = g_quality_high
	await _load_step(5.0)
	get_viewport().msaa_3d = Viewport.MSAA_2X
	get_viewport().scaling_3d_scale = RENDER_SCALE
	_setup_lighting_and_environment()
	await _load_step(15.0)
	_generate_hospital_world()
	await _load_step(60.0)
	_setup_audio_system()
	_setup_player()
	_setup_monster()
	await _load_step(75.0)
	_setup_ui()
	_setup_virtual_joystick()
	await _load_step(88.0)
	_apply_realism_pass(map_root)
	_setup_post_process()
	if QUALITY_HIGH:
		_setup_dust_particles()
	_tune_flashlight()
	await _load_step(100.0)
	await get_tree().create_timer(0.5).timeout
	interact_prompt.text = "Walk to the Hospital Gates. Use Left Joystick to move."
	current_state = GameState.PLAYING
	game_started = true
	menu_layer.visible = false

func _restart_game() -> void:
	g_skip_menu = true
	get_tree().reload_current_scene()

func _to_main_menu() -> void:
	g_skip_menu = false
	get_tree().reload_current_scene()

func _make_end_panel(title: String, body: String, title_col: Color, buttons: Array) -> Panel:
	var p = Panel.new()
	p.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.visible = false
	var sb = StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.0, 0.0, 0.94)
	p.add_theme_stylebox_override("panel", sb)
	var cc = CenterContainer.new()
	cc.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.add_child(cc)
	var vb = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 14)
	cc.add_child(vb)
	vb.add_child(_menu_label(title, 44, title_col))
	var bl = _menu_label(body, 20, Color(0.8, 0.8, 0.8))
	bl.name = "EndingText"
	vb.add_child(bl)
	for b in buttons:
		vb.add_child(_menu_btn(b[0], b[1]))
	return p

# ==============================================================================
# ROOM THEMES: har room ka apna floor / wall / light look (procedural textures)
# ==============================================================================
var _theme_cache: Dictionary = {}
var _ptex_cache: Dictionary = {}


# ==============================================================================
# GPU SURFACE SHADER (v7): har wall / floor real 3D lagti hai - bump, cracks,
# grime, tile grout, wooden planks, wet floor shine. Texture file ki zaroorat nahi.
# ==============================================================================
const SURF_SHADER_CODE := """
shader_type spatial;

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform int kind = 0;
uniform vec4 c1 : source_color = vec4(0.5, 0.5, 0.5, 1.0);
uniform vec4 c2 : source_color = vec4(0.3, 0.3, 0.3, 1.0);
uniform vec4 wain_col : source_color = vec4(0.2, 0.1, 0.05, 1.0);
uniform float tile = 0.6;
uniform float wain_h = 0.0;
uniform float dirt = 0.6;
uniform float gloss = 0.3;
uniform float bump = 0.8;

varying vec3 wp;
varying vec3 wn;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float nz(vec2 uv, float s) {
	return texture(noise_tex, uv * s).r;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = normalize(wn);
	vec3 an = abs(n);
	bool horiz = an.y > 0.5;
	vec2 uv = horiz ? wp.xz : (an.x > an.z ? wp.zy : wp.xy);
	float n1 = nz(uv, 0.06);
	float n2 = nz(uv, 0.35);
	float n3 = nz(uv, 2.0);
	vec3 col = c1.rgb;
	float h = n3 * 0.4;
	float rough = 0.85;
	float metal = 0.0;

	if (kind == 1 || kind == 2) {
		vec2 g = uv / tile;
		vec2 id = floor(g);
		vec2 f = fract(g);
		float grout = clamp(step(f.x, 0.04) + step(f.y, 0.04), 0.0, 1.0);
		bool alt = (kind == 2) && (mod(id.x + id.y, 2.0) > 0.5);
		col = alt ? c2.rgb : c1.rgb;
		col *= 0.88 + 0.24 * hash21(id);
		col = mix(col, col * 0.22, grout);
		h = h * 0.3 - grout * 0.8;
		rough = mix(0.3, 0.9, grout);
	} else if (kind == 3) {
		float pw = 0.22;
		float pid = floor(uv.x / pw);
		float pf = fract(uv.x / pw);
		float off = hash21(vec2(pid, 3.0)) * 4.0;
		float jid = floor(uv.y / 1.4 + off);
		float jf = fract(uv.y / 1.4 + off);
		col = mix(c1.rgb, c2.rgb, hash21(vec2(pid, jid)));
		float grain = texture(noise_tex, vec2(uv.x * 3.0, uv.y * 0.25)).r;
		col *= 0.7 + 0.6 * grain;
		float gap = clamp(step(pf, 0.05) + step(jf, 0.012), 0.0, 1.0);
		col = mix(col, col * 0.15, gap);
		h = grain * 0.3 - gap * 0.7;
		rough = 0.6;
	} else if (kind == 4) {
		vec2 f = fract(uv / 0.14);
		float hole = step(0.22, f.x) * step(f.x, 0.78) * step(0.22, f.y) * step(f.y, 0.78);
		col = mix(c1.rgb * (0.7 + 0.6 * n3), c2.rgb, hole);
		h = -hole;
		rough = 0.45;
		metal = 0.6 * (1.0 - hole);
	} else if (kind == 5) {
		col = mix(c1.rgb, c2.rgb, clamp(n1 * 0.6 + n2 * 0.6, 0.0, 1.0));
		col *= 0.85 + 0.3 * n3;
		float pits = step(0.78, nz(uv, 3.7));
		col *= 1.0 - 0.35 * pits;
		h = n3 - pits * 0.8;
		rough = 0.92;
	} else {
		col = mix(c1.rgb, c2.rgb, n2);
		col *= 0.9 + 0.2 * n3;
	}

	if (!horiz && wain_h > 0.0 && wp.y < wain_h) {
		float rail = step(wain_h - 0.08, wp.y);
		float pan = step(fract(uv.x / 0.7), 0.03);
		col = wain_col.rgb * (0.8 + 0.4 * n2);
		col = mix(col, wain_col.rgb * 0.45, clamp(rail + pan, 0.0, 1.0));
		h = n3 * 0.2 - pan * 0.5;
		rough = 0.55;
	}

	float vert = horiz ? 0.0 : 1.0;
	float low = 1.0 - smoothstep(0.0, 1.2, wp.y);
	float high = smoothstep(2.4, 3.3, wp.y);
	float streak = smoothstep(0.55, 0.85, texture(noise_tex, vec2(uv.x * 1.7, wp.y * 0.07)).r);
	float blot = smoothstep(0.6, 0.92, n1);
	float d = dirt * (0.35 * low + 0.3 * high * vert + 0.35 * streak * vert + 0.45 * blot);
	col *= 1.0 - clamp(d, 0.0, 0.85);

	float cr = abs(nz(uv, 0.8) - 0.5);
	float crack = (1.0 - smoothstep(0.003, 0.014, cr)) * step(0.5, n1);
	crack *= (kind == 1) ? 0.0 : 1.0;
	col *= 1.0 - crack * 0.85;
	h -= crack;

	float wet = horiz ? smoothstep(0.58, 0.74, n1) * gloss : 0.0;
	rough = mix(rough, 0.06, wet);

	float hh = h * 0.015;
	vec3 dpx = dFdx(wp);
	vec3 dpy = dFdy(wp);
	float dhx = dFdx(hh);
	float dhy = dFdy(hh);
	vec3 r1 = cross(dpy, n);
	vec3 r2 = cross(n, dpx);
	float det = dot(dpx, r1);
	vec3 grad = sign(det) * (dhx * r1 + dhy * r2);
	vec3 nb = normalize(abs(det) * n - bump * grad);

	ALBEDO = col;
	ROUGHNESS = rough;
	METALLIC = metal;
	NORMAL = normalize((VIEW_MATRIX * vec4(nb, 0.0)).xyz);
}
"""

const WEB_SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

void fragment() {
	vec2 p = vec2(abs(UV.x - 0.5) * 2.0, UV.y);
	float r = length(p);
	float a = atan(p.y, p.x);
	float da = abs(fract(a / 0.2618 + 0.5) - 0.5) * 0.2618 * r;
	float spoke = 1.0 - smoothstep(0.0, 0.006, da);
	float rr = abs(fract(r * 8.0 + 0.5) - 0.5) / 8.0;
	float ring = 1.0 - smoothstep(0.0, 0.006, rr + sin(a * 13.0) * 0.003);
	float fade = 1.0 - smoothstep(0.7, 1.0, r);
	ALBEDO = vec3(0.7);
	ALPHA = max(spoke, ring) * fade * 0.55;
}
"""

var _surf_shader: Shader
var _surf_noise: Texture2D
var _web_mat: ShaderMaterial
var _lamp_cache: Dictionary = {}

func _surf_mat(kind: int, c1: Color, c2: Color, tile: float, wain_h: float, wain_col: Color, dirt: float, gloss: float, bump: float) -> ShaderMaterial:
	if _surf_shader == null:
		_surf_shader = Shader.new()
		_surf_shader.code = SURF_SHADER_CODE
		_surf_noise = _make_noise_tex(0.03, 5, 0.0, 1.0, false)
	var m = ShaderMaterial.new()
	m.shader = _surf_shader
	m.set_shader_parameter("noise_tex", _surf_noise)
	m.set_shader_parameter("kind", kind)
	m.set_shader_parameter("c1", c1)
	m.set_shader_parameter("c2", c2)
	m.set_shader_parameter("tile", tile)
	m.set_shader_parameter("wain_h", wain_h)
	m.set_shader_parameter("wain_col", wain_col)
	m.set_shader_parameter("dirt", dirt)
	m.set_shader_parameter("gloss", gloss)
	m.set_shader_parameter("bump", bump)
	return m

func _create_sphere(parent: Node, pos: Vector3, r: float, mat: Material) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var sm = SphereMesh.new()
	sm.radius = r
	sm.height = r * 2.0
	sm.radial_segments = 10
	sm.rings = 6
	mi.mesh = sm
	mi.position = pos
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _create_cobweb(room: Node3D, pos: Vector3, sz: float) -> void:
	if _web_mat == null:
		var sh = Shader.new()
		sh.code = WEB_SHADER_CODE
		_web_mat = ShaderMaterial.new()
		_web_mat.shader = sh
	var q = MeshInstance3D.new()
	var qm = QuadMesh.new()
	qm.size = Vector2(sz, sz)
	q.mesh = qm
	q.material_override = _web_mat
	q.position = pos
	q.rotation.y = atan2(-pos.x, -pos.z)
	room.add_child(q)

func _add_room_webs(room: Node3D, size: Vector3) -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = int(room.position.x * 5.0 + room.position.z * 3.0) + 11
	var corners = [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]
	for i in range(2):
		var c: Vector2 = corners[rng.randi() % 4]
		var sz: float = rng.randf_range(1.0, 1.6)
		_create_cobweb(room, Vector3(c.x * (size.x / 2.0 - 0.25), size.y - 0.05 - sz / 2.0, c.y * (size.z / 2.0 - 0.25)), sz)

func _add_corridor_details(seg: Node3D, th: Dictionary) -> void:
	var beam = _pm("beam", Color(0.07, 0.05, 0.04), 0.8)
	_create_box(seg, Vector3(0, 4.55, 0), Vector3(8.0, 0.4, 0.5), beam)
	for sx in [-1.0, 1.0]:
		for z in [-5.0, 5.0]:
			_create_box(seg, Vector3(sx * 3.72, 2.5, z), Vector3(0.36, 5.0, 0.6), th["wall"])

func _add_lobby_details(reception: Node3D, wall_mat: Material) -> void:
	var beam = _pm("beam", Color(0.07, 0.05, 0.04), 0.8)
	for z in [-8.0, 8.0]:
		_create_box(reception, Vector3(0, 5.6, z), Vector3(24.0, 0.5, 0.6), beam)
	for sx in [-1.0, 1.0]:
		for z in [-8.0, -4.0, 4.0, 8.0]:
			_create_box(reception, Vector3(sx * 11.6, 3.0, z), Vector3(0.5, 6.0, 0.7), wall_mat)

func _add_theme_lamp(room: Node3D, size: Vector3, col: Color) -> void:
	var key = col.to_html()
	if not _lamp_cache.has(key):
		var m = StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = col.lerp(Color.WHITE, 0.5)
		_lamp_cache[key] = m
	var housing = _pm("lamp_housing", Color(0.07, 0.07, 0.08), 0.5, 0.5)
	_create_box(room, Vector3(0, size.y - 0.07, 0), Vector3(1.7, 0.08, 0.34), housing)
	for dz in [-0.08, 0.08]:
		_create_cyl(room, Vector3(0, size.y - 0.13, dz), 0.03, 1.5, _lamp_cache[key], Vector3(0, 0, 90), 6)

func _build_wood_door_wing(wing: Node3D, signed_w: float) -> void:
	var w: float = abs(signed_w)
	var cx: float = signed_w / 2.0
	var wood = _get_wood_mat()
	var panel = _pm("door_panel", Color(0.16, 0.09, 0.05), 0.6)
	var brass = _pm("brass", Color(0.75, 0.6, 0.25), 0.35, 0.8)
	_create_box(wing, Vector3(cx, 1.75, 0), Vector3(w, 3.5, 0.09), wood)
	for side in [-1.0, 1.0]:
		_create_box(wing, Vector3(cx, 0.95, side * 0.05), Vector3(w - 0.3, 1.2, 0.03), panel)
		_create_box(wing, Vector3(cx, 2.65, side * 0.05), Vector3(w - 0.3, 1.1, 0.03), panel)
		_create_sphere(wing, Vector3(signed_w - sign(signed_w) * 0.18, 1.15, side * 0.1), 0.05, brass)
	_create_box(wing, Vector3(cx, 0.08, 0), Vector3(w, 0.16, 0.12), panel)

func _spot_visual(spot: Node3D, spot_name: String) -> void:
	var wood = _get_wood_mat()
	var dark = _pm("wd_dark", Color(0.10, 0.06, 0.035), 0.7)
	var brass = _pm("brass", Color(0.75, 0.6, 0.25), 0.35, 0.8)
	if spot_name.contains("Bed"):
		var steel = _pm("bed_steel", Color(0.6, 0.62, 0.64), 0.35, 0.6)
		var sheet = _pm("bed_sheet", Color(0.82, 0.82, 0.78), 0.9)
		var blood = _pm("bed_blood", Color(0.35, 0.02, 0.02), 0.3)
		for lx in [-0.45, 0.45]:
			for lz in [-0.9, 0.9]:
				_create_box(spot, Vector3(lx, 0.25, lz), Vector3(0.06, 0.5, 0.06), steel)
		_create_box(spot, Vector3(0, 0.52, 0), Vector3(0.95, 0.06, 1.95), steel)
		_create_box(spot, Vector3(0, 0.66, 0), Vector3(0.9, 0.2, 1.9), sheet)
		_create_box(spot, Vector3(0, 0.95, -0.97), Vector3(0.95, 0.8, 0.06), steel)
		_create_box(spot, Vector3(0, 0.82, -0.7), Vector3(0.5, 0.12, 0.3), sheet)
		_create_box(spot, Vector3(0.1, 0.77, 0.25), Vector3(0.38, 0.012, 0.45), blood)
		for sx in [-1.0, 1.0]:
			_create_box(spot, Vector3(sx * 0.46, 0.5, 0.35), Vector3(0.04, 0.45, 1.0), sheet)
	elif spot_name.contains("Cabinet"):
		var glass = _pm("cab_glass", Color(0.25, 0.35, 0.4), 0.15, 0.2)
		_create_box(spot, Vector3(0, 1.1, 0), Vector3(1.3, 2.2, 0.55), dark)
		for sx in [-1.0, 1.0]:
			_create_box(spot, Vector3(sx * 0.33, 1.15, 0.29), Vector3(0.58, 1.9, 0.03), glass)
			_create_sphere(spot, Vector3(sx * 0.05, 1.1, 0.33), 0.035, brass)
		for sy in [0.5, 1.0, 1.5]:
			_create_box(spot, Vector3(0, sy, 0.1), Vector3(1.2, 0.04, 0.4), wood)
	elif spot_name.contains("Crate"):
		_create_box(spot, Vector3(0, 0.45, 0), Vector3(1.2, 0.9, 1.0), wood)
		_create_box(spot, Vector3(0.1, 1.15, 0.05), Vector3(0.9, 0.5, 0.8), wood)
		for sy in [0.2, 0.7]:
			_create_box(spot, Vector3(0, sy, 0.51), Vector3(1.22, 0.08, 0.03), dark)
	elif spot_name.contains("Locker"):
		var steel2 = _pm("locker_steel", Color(0.28, 0.34, 0.38), 0.45, 0.5)
		_create_box(spot, Vector3(0, 1.3, 0), Vector3(1.2, 2.6, 0.7), steel2)
		for sx in [-1.0, 1.0]:
			_create_box(spot, Vector3(sx * 0.29, 1.3, 0.36), Vector3(0.55, 2.4, 0.03), steel2)
			for sy in [2.0, 2.15, 2.3]:
				_create_box(spot, Vector3(sx * 0.29, sy, 0.38), Vector3(0.35, 0.03, 0.02), dark)
			_create_box(spot, Vector3(sx * 0.07, 1.2, 0.39), Vector3(0.04, 0.2, 0.04), brass)
	else:
		_create_box(spot, Vector3(0, 1.35, 0), Vector3(1.5, 2.7, 0.9), wood)
		_create_box(spot, Vector3(0, 2.78, 0), Vector3(1.64, 0.14, 1.02), dark)
		for sx in [-1.0, 1.0]:
			_create_box(spot, Vector3(sx * 0.37, 1.3, 0.46), Vector3(0.66, 2.3, 0.04), dark)
			_create_sphere(spot, Vector3(sx * 0.08, 1.25, 0.5), 0.04, brass)
		for fx in [-0.65, 0.65]:
			_create_box(spot, Vector3(fx, 0.05, 0.35), Vector3(0.1, 0.1, 0.1), dark)


# [floorKind, floorC1, floorC2, wallKind, wallC1, wallC2, lightColor, lightEnergy]
func _theme(kind: String) -> Dictionary:
	if _theme_cache.has(kind):
		return _theme_cache[kind]
	var tbl: Dictionary = {
		"ward": ["checker", Color(0.58, 0.55, 0.45), Color(0.42, 0.40, 0.32), "plaster", Color(0.50, 0.64, 0.54), Color(0.34, 0.44, 0.38), Color(0.85, 0.95, 0.85), 2.4],
		"corridor": ["checker", Color(0.55, 0.58, 0.50), Color(0.20, 0.30, 0.28), "plaster", Color(0.26, 0.45, 0.45), Color(0.16, 0.28, 0.30), Color(0.85, 0.92, 1.0), 2.4],
		"morgue": ["tiles", Color(0.62, 0.68, 0.72), Color(0.5, 0.55, 0.6), "tiles", Color(0.70, 0.76, 0.80), Color(0.5, 0.55, 0.6), Color(0.6, 0.8, 1.0), 2.6],
		"lab": ["checker", Color(0.45, 0.52, 0.48), Color(0.25, 0.32, 0.30), "plaster", Color(0.32, 0.50, 0.42), Color(0.20, 0.32, 0.28), Color(0.7, 0.98, 0.8), 2.6],
		"theatre": ["tiles", Color(0.18, 0.36, 0.38), Color(0.1, 0.2, 0.22), "tiles", Color(0.78, 0.82, 0.82), Color(0.55, 0.6, 0.6), Color(0.95, 1.0, 1.0), 3.2],
		"records": ["planks", Color(0.30, 0.18, 0.10), Color(0.20, 0.11, 0.06), "planks", Color(0.40, 0.25, 0.14), Color(0.28, 0.16, 0.09), Color(1.0, 0.78, 0.45), 2.2],
		"staff": ["tiles", Color(0.66, 0.36, 0.20), Color(0.5, 0.26, 0.15), "plaster", Color(0.62, 0.56, 0.42), Color(0.42, 0.36, 0.26), Color(1.0, 0.85, 0.6), 2.4],
		"pharmacy": ["tiles", Color(0.78, 0.80, 0.80), Color(0.6, 0.62, 0.62), "plaster", Color(0.52, 0.62, 0.72), Color(0.34, 0.42, 0.52), Color(0.8, 0.9, 1.0), 2.4],
		"nurse": ["checker", Color(0.72, 0.74, 0.70), Color(0.30, 0.44, 0.36), "plaster", Color(0.72, 0.68, 0.54), Color(0.5, 0.46, 0.36), Color(0.95, 1.0, 0.9), 2.4],
		"xray": ["tiles", Color(0.55, 0.52, 0.52), Color(0.4, 0.38, 0.38), "tiles", Color(0.72, 0.68, 0.68), Color(0.5, 0.46, 0.46), Color(1.0, 0.12, 0.08), 3.0],
		"icu": ["tiles", Color(0.34, 0.42, 0.50), Color(0.22, 0.28, 0.34), "plaster", Color(0.45, 0.55, 0.65), Color(0.28, 0.36, 0.46), Color(0.5, 0.7, 1.0), 2.6],
		"isolation": ["grate", Color(0.16, 0.16, 0.17), Color(0.04, 0.04, 0.05), "plaster", Color(0.42, 0.34, 0.30), Color(0.26, 0.2, 0.18), Color(1.0, 0.3, 0.12), 2.8],
		"clinic": ["checker", Color(0.78, 0.74, 0.66), Color(0.58, 0.54, 0.46), "plaster", Color(0.76, 0.60, 0.50), Color(0.55, 0.42, 0.34), Color(1.0, 0.95, 0.85), 2.4],
		"storage": ["plaster", Color(0.32, 0.31, 0.30), Color(0.2, 0.2, 0.2), "plaster", Color(0.42, 0.40, 0.36), Color(0.26, 0.25, 0.22), Color(1.0, 0.9, 0.55), 2.0],
		"psych": ["grate", Color(0.20, 0.22, 0.20), Color(0.05, 0.06, 0.05), "plaster", Color(0.50, 0.56, 0.48), Color(0.32, 0.36, 0.30), Color(0.7, 0.92, 0.6), 2.4],
		"security": ["grate", Color(0.14, 0.16, 0.18), Color(0.03, 0.04, 0.05), "plaster", Color(0.22, 0.28, 0.32), Color(0.12, 0.16, 0.2), Color(0.4, 0.85, 1.0), 2.8],
		"basement": ["plaster", Color(0.30, 0.28, 0.26), Color(0.18, 0.16, 0.14), "plaster", Color(0.46, 0.34, 0.24), Color(0.26, 0.18, 0.12), Color(1.0, 0.5, 0.15), 3.2],
		"emergency": ["tiles", Color(0.72, 0.70, 0.70), Color(0.5, 0.48, 0.48), "tiles", Color(0.74, 0.72, 0.72), Color(0.5, 0.45, 0.45), Color(1.0, 0.45, 0.4), 2.8],
		"cafeteria": ["tiles", Color(0.64, 0.34, 0.20), Color(0.48, 0.24, 0.14), "plaster", Color(0.58, 0.54, 0.40), Color(0.40, 0.36, 0.26), Color(1.0, 0.85, 0.6), 2.4]
	}
	var e: Array = tbl.get(kind, tbl["ward"])
	var kmap: Dictionary = {"plaster": 0, "tiles": 1, "checker": 2, "planks": 3, "grate": 4}
	var fk: int = int(kmap[e[0]])
	if e[0] == "plaster":
		fk = 5
	var wk: int = int(kmap[e[3]])
	var ftile: float = 0.75 if fk == 2 else 0.6
	var fgloss: float = 0.5 if (fk == 1 or fk == 2) else 0.2
	var fm = _surf_mat(fk, e[1], e[2], ftile, 0.0, Color.BLACK, 0.8, fgloss, 0.9)
	var wwain: float = 1.1 if wk == 0 else 0.0
	var wtile: float = 0.3 if wk == 1 else 0.6
	var wm = _surf_mat(wk, e[4], e[5], wtile, wwain, e[5] * 0.55, 0.9, 0.0, 0.8)
	var d: Dictionary = {"floor": fm, "wall": wm, "light": e[6], "energy": e[7]}
	_theme_cache[kind] = d
	return d

func _add_blood_decals(room: Node3D, size: Vector3, n: int) -> void:
	var rng = RandomNumberGenerator.new()
	rng.seed = int(room.position.x * 13.0 + room.position.z * 7.0) + 99
	var m = StandardMaterial3D.new()
	m.albedo_color = Color(0.32, 0.01, 0.01)
	m.roughness = 0.12
	for i in range(n):
		var r: float = rng.randf_range(0.3, 0.9)
		var px: float = rng.randf_range(-size.x / 2.0 + 2.0, size.x / 2.0 - 2.0)
		var pz: float = rng.randf_range(-size.z / 2.0 + 2.0, size.z / 2.0 - 2.0)
		var st = _create_cyl(room, Vector3(px, 0.014, pz), r, 0.004, m, Vector3.ZERO, 10)
		st.scale = Vector3(1.0, 1.0, rng.randf_range(0.5, 1.6))


# ------------------------------------------------------------------------------
# ENVIRONMENT & MOONLIGHT
# ------------------------------------------------------------------------------
func _setup_lighting_and_environment() -> void:
	world_env = WorldEnvironment.new()
	var env = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.01, 0.015, 0.03)

	# Dark, moody ambient - flashlight and lamps now do the real work
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.28, 0.33, 0.42)
	env.ambient_light_energy = 0.5

	# Atmospheric fog (cheap, no volumetric)
	env.fog_enabled = true
	env.fog_light_color = Color(0.05, 0.07, 0.11)
	env.fog_density = 0.022
	env.fog_aerial_perspective = 0.4
	env.volumetric_fog_enabled = false

	# Cinematic colour grading (AAA horror look)
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.05
	env.tonemap_white = 6.0
	env.adjustment_enabled = QUALITY_HIGH
	env.adjustment_contrast = 1.12
	env.adjustment_saturation = 0.82
	env.adjustment_brightness = 1.0

	if QUALITY_HIGH:
		# SSAO / SSIL work on Forward+ renderer (ignored safely on Mobile/Compat)
		env.ssao_enabled = true
		env.ssao_radius = 1.6
		env.ssao_intensity = 2.2
		env.ssil_enabled = true
		env.ssil_intensity = 0.8
		env.glow_enabled = true
		env.glow_intensity = 0.55
		env.glow_bloom = 0.08
		env.glow_hdr_threshold = 1.1
	else:
		env.glow_enabled = false

	world_env.environment = env
	add_child(world_env)

	directional_light = DirectionalLight3D.new()
	directional_light.light_color = Color(0.45, 0.55, 0.85) # cold moonlight
	directional_light.light_energy = 0.55 if QUALITY_HIGH else 0.2
	directional_light.rotation_degrees = Vector3(-55, 130, 0)
	directional_light.shadow_enabled = QUALITY_HIGH
	directional_light.directional_shadow_max_distance = 40.0
	add_child(directional_light)

# ------------------------------------------------------------------------------
# PROCEDURAL PBR SHADERS & MATERIALS (REALISTIC HOSPITAL LOOK)
# ------------------------------------------------------------------------------

func _create_checkered_tile_shader() -> Material:
	var mat = StandardMaterial3D.new()
	mat.albedo_texture = _make_tile_texture()
	mat.albedo_color = Color(1, 1, 1)
	mat.roughness = 0.4
	mat.uv1_scale = Vector3(0.42, 0.42, 0.42)
	if DETAIL_NORMALS:
		mat.normal_enabled = true
		mat.normal_texture = _make_noise_tex(0.08, 3, 0.0, 1.0, true, 2.5)
	return mat

func _create_two_tone_wall_shader() -> Material:
	var mat = StandardMaterial3D.new()
	mat.albedo_texture = _make_noise_tex(0.035, 4, 0.5, 1.0, false)
	mat.albedo_color = Color(0.5, 0.46, 0.35) * 1.3
	mat.roughness = 0.9
	mat.uv1_scale = Vector3(0.22, 0.22, 0.22)
	if DETAIL_NORMALS:
		mat.normal_enabled = true
		mat.normal_texture = _make_noise_tex(0.12, 4, 0.0, 1.0, true, 4.0)
	return mat

# ------------------------------------------------------------------------------
# PROCEDURAL TEXTURE GENERATORS (no external files needed)
# ------------------------------------------------------------------------------
var _tex_cache: Dictionary = {}

func _make_noise_tex(freq: float, octaves: int, dark: float, bright: float, as_normal: bool, bump: float = 2.0, stretch_y: float = 1.0) -> Texture2D:
	var key = "%s_%s_%s_%s_%s_%s" % [freq, octaves, dark, bright, as_normal, bump]
	if _tex_cache.has(key):
		return _tex_cache[key]
	var n = FastNoiseLite.new()
	n.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n.frequency = freq
	n.fractal_type = FastNoiseLite.FRACTAL_FBM
	n.fractal_octaves = octaves
	n.seed = randi() % 9999
	var t = NoiseTexture2D.new()
	t.width = TEX_SIZE
	t.height = TEX_SIZE
	t.noise = n
	t.seamless = true
	t.generate_mipmaps = true
	if as_normal:
		t.as_normal_map = true
		t.bump_strength = bump
	else:
		var g = Gradient.new()
		g.set_color(0, Color(dark, dark, dark))
		g.set_color(1, Color(bright, bright, bright))
		t.color_ramp = g
		t.normalize = true
	_tex_cache[key] = t
	return t

func _make_tile_texture() -> Texture2D:
	var size = 128
	var img = Image.create(size, size, true, Image.FORMAT_RGB8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 1337
	var half = size / 2
	for y in range(size):
		for x in range(size):
			var tx = int(x / half)
			var ty = int(y / half)
			var light = ((tx + ty) % 2 == 0)
			var base = 0.60 if light else 0.13
			var lx = x % half
			var ly = y % half
			# grout
			if lx < 2 or ly < 2:
				base = 0.10
			else:
				base += rng.randf_range(-0.045, 0.045)
				# dirt towards edges of each tile
				var edge = min(min(lx, half - lx), min(ly, half - ly)) / float(half)
				base -= (0.18 - edge * 0.5) * 0.25 if edge < 0.36 else 0.0
			base = clamp(base, 0.03, 1.0)
			img.set_pixel(x, y, Color(base * 0.96, base, base * 1.02))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

# Adds grain / normal / grime detail to EVERY plain material in the world
func _apply_realism_pass(root: Node) -> void:
	var done: Dictionary = {}
	_realism_walk(root, done)

func _realism_walk(node: Node, done: Dictionary) -> void:
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node
		var m = mi.material_override
		if m is StandardMaterial3D and not done.has(m.get_instance_id()):
			done[m.get_instance_id()] = true
			_upgrade_material(m)
	for c in node.get_children():
		_realism_walk(c, done)


func _upgrade_material(m: StandardMaterial3D) -> void:
	if m.albedo_texture != null or m.emission_enabled:
		return
	var c: Color = m.albedo_color
	if m.metallic > 0.5:
		m.metallic = 0.35
		m.roughness = 0.5
		m.albedo_texture = _make_noise_tex(0.06, 4, 0.35, 1.0, false)
		m.albedo_color = Color(c.r * 1.4 + 0.03, c.g * 1.35 + 0.02, c.b * 1.3 + 0.02)
	elif m.roughness >= 0.75:
		m.albedo_texture = _make_noise_tex(0.05, 4, 0.5, 1.0, false)
		m.albedo_color = c * 1.3
	else:
		m.albedo_texture = _make_noise_tex(0.04, 4, 0.55, 1.0, false)
		m.albedo_color = c * 1.2
	m.uv1_scale = Vector3(0.35, 0.35, 0.35)
	if DETAIL_NORMALS:
		m.normal_enabled = true
		m.normal_texture = _make_noise_tex(0.14, 4, 0.0, 1.0, true, 3.5)

# ------------------------------------------------------------------------------
# POST PROCESS: film grain, vignette, slight chromatic aberration, breathing
# ------------------------------------------------------------------------------
var post_layer: CanvasLayer
var post_rect: ColorRect
var post_mat: ShaderMaterial
var flicker_lights: Array[Dictionary] = []
var _time_acc: float = 0.0

func _setup_post_shader() -> void:
	post_layer = CanvasLayer.new()
	post_layer.layer = -1 # under HUD, over the 3D world
	add_child(post_layer)
	post_rect = ColorRect.new()
	post_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh = Shader.new()
	sh.code = """
shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float grain : hint_range(0.0, 0.3) = 0.07;
uniform float vignette : hint_range(0.0, 1.5) = 0.75;
uniform float aberration : hint_range(0.0, 0.01) = 0.0018;
uniform float fear : hint_range(0.0, 1.0) = 0.0;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}
void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 d = uv - vec2(0.5);
	float dist = length(d);
	float ab = aberration * (0.4 + dist * 2.0) * (1.0 + fear * 3.0);
	vec3 col;
	col.r = texture(screen_tex, uv + d * ab).r;
	col.g = texture(screen_tex, uv).g;
	col.b = texture(screen_tex, uv - d * ab).b;
	// film grain
	float g = hash(uv * vec2(1920.0, 1080.0) + vec2(TIME * 61.0, TIME * 37.0)) - 0.5;
	col += g * grain * (1.0 - dot(col, vec3(0.33)) * 0.7);
	// vignette
	float v = smoothstep(0.85, 0.2, dist * (vignette + fear * 0.6));
	col *= mix(0.25, 1.0, v);
	// cold horror tint
	col = mix(col, col * vec3(0.9, 1.0, 1.1), 0.35);
	COLOR = vec4(col, 1.0);
}
"""
	post_mat = ShaderMaterial.new()
	post_mat.shader = sh
	post_mat.set_shader_parameter("fear", 0.0)
	post_rect.material = post_mat
	post_layer.add_child(post_rect)


var vignette_rect: TextureRect

func _setup_post_process() -> void:
	if POST_FX:
		_setup_post_shader()
		return
	post_layer = CanvasLayer.new()
	post_layer.layer = -1
	add_child(post_layer)
	var grad = Gradient.new()
	grad.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	grad.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.05), Color(0, 0, 0, 0.8)])
	var gt = GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 128
	gt.height = 128
	vignette_rect = TextureRect.new()
	vignette_rect.texture = gt
	vignette_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	vignette_rect.stretch_mode = TextureRect.STRETCH_SCALE
	vignette_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	vignette_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	post_layer.add_child(vignette_rect)

var _cull_timer: float = 0.0

func _update_culling() -> void:
	if not map_root or not player_body:
		return
	var pp = player_body.global_position
	for c in map_root.get_children():
		if c is Node3D and c.name != "MasterSafetyGround":
			c.visible = c.global_position.distance_to(pp) < CULL_DISTANCE

func _setup_dust_particles() -> void:
	var p = CPUParticles3D.new()
	p.name = "DustMotes"
	p.amount = 60
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = Vector3(7, 3, 7)
	p.direction = Vector3(0.1, 0.05, 0.1)
	p.gravity = Vector3(0, -0.01, 0)
	p.initial_velocity_min = 0.02
	p.initial_velocity_max = 0.12
	var q = QuadMesh.new()
	q.size = Vector2(0.025, 0.025)
	var qm = StandardMaterial3D.new()
	qm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	qm.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	qm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	qm.albedo_color = Color(0.8, 0.85, 0.95, 0.35)
	q.material = qm
	p.mesh = q
	player_body.add_child(p)

func _tune_flashlight() -> void:
	player_flashlight.light_color = Color(1.0, 0.94, 0.82)
	player_flashlight.light_energy = 5.0
	player_flashlight.spot_attenuation = 0.8
	player_flashlight.spot_angle_attenuation = 1.4
	player_flashlight.spot_range = 28.0
	player_flashlight.shadow_enabled = QUALITY_HIGH
	player_flashlight.shadow_bias = 0.04
	player_flashlight.light_specular = 1.2

func _process(delta: float) -> void:
	if not game_started:
		return
	_time_acc += delta
	_cull_timer -= delta
	if _cull_timer <= 0.0:
		_cull_timer = 0.3
		_update_culling()
	if vignette_rect:
		var vt = 1.0 if monster_state == MonsterState.CHASE else 0.8
		vignette_rect.modulate.a = lerp(vignette_rect.modulate.a, vt, delta * 2.0)
	# lamp flicker
	for f in flicker_lights:
		var l: OmniLight3D = f["node"]
		if is_instance_valid(l):
			var n = sin(_time_acc * f["speed"]) * sin(_time_acc * f["speed"] * 2.7 + f["phase"])
			var dead = (fmod(_time_acc * 0.37 + f["phase"], 11.0) > 10.6)
			l.light_energy = 0.0 if dead else f["base"] * (0.85 + 0.15 * n)
	# low battery flashlight stutter
	if flashlight_on and player_flashlight and battery_level < 20.0 and player_flashlight.visible:
		player_flashlight.light_energy = 5.0 * (0.55 + 0.45 * randf())
	elif player_flashlight:
		player_flashlight.light_energy = lerp(player_flashlight.light_energy, 5.0, 0.2)
	# fear effect when monster chasing
	if post_mat:
		var target = 1.0 if monster_state == MonsterState.CHASE else 0.0
		var cur: float = float(post_mat.get_shader_parameter("fear"))
		post_mat.set_shader_parameter("fear", lerp(cur, target, delta * 2.0))

# ------------------------------------------------------------------------------
# 14 HOSPITAL LOCATIONS WITH ZERO COLLISION GAPS
# ------------------------------------------------------------------------------
func _generate_hospital_world() -> void:
	map_root = Node3D.new()
	map_root.name = "HospitalMap"
	add_child(map_root)
	
	var tile_mat = _surf_mat(2, Color(0.66, 0.68, 0.72), Color(0.09, 0.09, 0.11), 0.9, 0.0, Color.BLACK, 0.7, 0.6, 0.9)
	var wall_mat = _surf_mat(0, Color(0.60, 0.54, 0.38), Color(0.36, 0.31, 0.22), 1.0, 1.15, Color(0.33, 0.17, 0.10), 0.9, 0.0, 0.8)
	
	var asphalt_mat = StandardMaterial3D.new()
	asphalt_mat.albedo_color = Color(0.16, 0.17, 0.19)
	asphalt_mat.roughness = 0.55 # wet asphalt reflects lamp light
	asphalt_mat.metallic_specular = 0.7
	
	var stone_mat = StandardMaterial3D.new()
	stone_mat.albedo_color = Color(0.3, 0.32, 0.35)
	stone_mat.roughness = 0.9
	
	var iron_mat = StandardMaterial3D.new()
	iron_mat.albedo_color = Color(0.1, 0.1, 0.12)
	iron_mat.metallic = 0.4
	iron_mat.roughness = 0.5
	iron_mat.albedo_color = Color(0.17, 0.16, 0.15)
	
	# --------------------------------------------------------------------------
	# CONTINUOUS MASTER GROUND COLLIDER (PREVENTS FALLING INTO THE VOID!)
	# --------------------------------------------------------------------------
	var master_floor = StaticBody3D.new()
	master_floor.name = "MasterSafetyGround"
	master_floor.position = Vector3(0, -0.25, -110)
	var mf_col = CollisionShape3D.new()
	var mf_box = BoxShape3D.new()
	# Giant unbreakable 120m x 200m solid ground
	mf_box.size = Vector3(160, 0.5, 330)
	mf_col.shape = mf_box
	master_floor.add_child(mf_col)
	map_root.add_child(master_floor)
	
	# --------------------------------------------------------------------------
	# 1. OUTDOOR COURTYARD & ILLUMINATED ENTRANCE
	# --------------------------------------------------------------------------
	var courtyard = Node3D.new()
	courtyard.name = "1_Hospital_Courtyard"
	map_root.add_child(courtyard)
	
	# Visible asphalt ground
	_create_box(courtyard, Vector3(0, -0.1, 0), Vector3(32, 0.2, 32), asphalt_mat)
	# Perimeter boundary walls
	_create_box_collider(courtyard, Vector3(-16, 2.5, 0), Vector3(0.6, 5, 32), stone_mat)
	_create_box_collider(courtyard, Vector3(16, 2.5, 0), Vector3(0.6, 5, 32), stone_mat)
	_create_box_collider(courtyard, Vector3(0, 2.5, 16), Vector3(32, 5, 0.6), stone_mat)
	
	# 2 Large street lanterns illuminating the facade
	_create_tall_street_lantern(courtyard, Vector3(-8, 0, 6), Color(1.0, 0.88, 0.65), 3.5)
	_create_tall_street_lantern(courtyard, Vector3(8, 0, 6), Color(1.0, 0.88, 0.65), 3.5)
	
	# Hospital Facade Wall with Archway Cutout
	_create_facade_with_arch(courtyard, Vector3(0, 0, -16), 32.0, 7.0, 6.0, stone_mat)
	
	# Realistic Double Gothic Iron Gates
	_create_realistic_iron_gates(courtyard, Vector3(0, 0, -16), iron_mat, stone_mat)
	
	# --------------------------------------------------------------------------
	# 2. RECEPTION & LOBBY (Begins immediately at Z = -16)
	# --------------------------------------------------------------------------
	var reception = Node3D.new()
	reception.name = "2_Reception_Lobby"
	reception.position = Vector3(0, 0, -28)
	map_root.add_child(reception)
	_build_room_seamless(reception, Vector3(24, 6, 24), tile_mat, wall_mat, true, true, [0.0], [0.0])
	_create_counter_desk(reception, Vector3(0, 0, -4))
	_create_flickering_light(reception, Vector3(0, 5.2, 0), Color(0.95, 0.9, 0.75), 3.0)
	
	# --------------------------------------------------------------------------
	# 3. MAIN CORRIDOR: 8 segments x 16 m (z -40 .. -168), 16 side rooms
	# --------------------------------------------------------------------------
	var corridor_segs: Array = []
	var cth: Dictionary = _theme("corridor")
	for k in range(8):
		var seg = Node3D.new()
		seg.name = "3_Main_Corridor_%d" % k
		seg.position = Vector3(0, 0, -48.0 - 16.0 * k)
		map_root.add_child(seg)
		_build_room_seamless(seg, Vector3(8, 5, 16), cth["floor"], cth["wall"], false, false, [0.0], [0.0], true)
		_add_corridor_details(seg, cth)
		var lc = Color(0.85, 0.9, 1.0) if k % 3 != 2 else Color(0.95, 0.2, 0.15)
		_create_flickering_light(seg, Vector3(0, 4.4, 0), lc, 2.4)
		corridor_segs.append(seg)
	_create_doorway_wall(map_root, Vector3(0, 0, -168.25), 8.0, 5.0, 3.4, wall_mat)
	var exit_red = StandardMaterial3D.new()
	exit_red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	exit_red.albedo_color = Color(1.0, 0.08, 0.05)
	_create_box(map_root, Vector3(0, 4.3, -167.9), Vector3(0.7, 0.22, 0.05), exit_red)

	# 16 rooms: [name, side(-1 left / +1 right), index, kind, locked, key]
	var room_defs = [
		["Ward A", -1, 0, "ward", false, ""],
		["Ward B", -1, 1, "ward", false, ""],
		["Ward C", -1, 2, "ward", false, ""],
		["Pharmacy", -1, 3, "pharmacy", true, ITEM_CARD_RED],
		["Records Office", -1, 4, "records", false, ""],
		["Nurse Station", -1, 5, "nurse", false, ""],
		["Staff Room", -1, 6, "staff", false, ""],
		["Morgue", -1, 7, "morgue", true, ITEM_KEY_BASEMENT],
		["Operation Theatre", 1, 0, "theatre", true, ITEM_CARD_RED],
		["Medical Lab", 1, 1, "lab", true, ITEM_CARD_RED],
		["X-Ray Room", 1, 2, "xray", false, ""],
		["ICU", 1, 3, "icu", false, ""],
		["Isolation Ward", 1, 4, "isolation", true, ITEM_KEY_BASEMENT],
		["Clinic", 1, 5, "clinic", false, ""],
		["Storage Room", 1, 6, "storage", false, ""],
		["Psych Ward", 1, 7, "psych", false, ""]
	]
	for d in room_defs:
		var rname: String = d[0]
		var side: float = float(d[1])
		var cz: float = -48.0 - 16.0 * float(d[2])
		var room = Node3D.new()
		room.name = "R%d_%s" % [int(d[2]) + (0 if side < 0.0 else 8), rname.replace(" ", "_")]
		room.position = Vector3(16.0 * side, 0, cz)
		map_root.add_child(room)
		var gl: Array = [0.0] if side > 0.0 else []
		var gr: Array = [0.0] if side < 0.0 else []
		var th: Dictionary = _theme(String(d[3]))
		_build_room_seamless(room, Vector3(16, 5, 14), th["floor"], th["wall"], false, false, gl, gr)
		_create_flickering_light(room, Vector3(0, 4.2, 0), th["light"], th["energy"])
		_add_theme_lamp(room, Vector3(16, 5, 14), th["light"])
		_add_blood_decals(room, Vector3(16, 5, 14), 3)
		_add_room_webs(room, Vector3(16, 5, 14))
		_create_connector_x(Vector3(6.0 * side, 0, cz), th["floor"], th["wall"])
		_create_interactive_door(Vector3(6.0 * side, 0, cz), rname + " Door", d[4], d[5], 90.0, true)
		var seg_node: Node3D = corridor_segs[int(d[2]) + 0]
		var sx = -3.7 * side
		_create_wall_sign(seg_node, Vector3(sx, 4.3, 0.0), rname.to_upper(), 90.0 * side * -1.0)
		_fill_room(room, String(d[3]), side)
		_room_loot(room, rname, side)
	# hiding spots in the corridor wall alcoves
	_create_hiding_spot(Vector3(-3.2, 0, -57), "Metal Wardrobe Locker")
	_create_hiding_spot(Vector3(3.2, 0, -105), "Metal Wardrobe Locker")
	_create_hiding_spot(Vector3(-3.2, 0, -137), "Metal Wardrobe Locker")
	for k in range(8):
		var cs: Node3D = corridor_segs[k]
		if k % 2 == 0:
			_create_wheelchair(cs, Vector3(2.4, 0, 3.0), 200.0 + k * 20.0)
		else:
			_create_trolley(cs, Vector3(-2.6, 0, -4.0), 80.0)
		if k % 3 == 0:
			_create_stool(cs, Vector3(2.5, 0, -5.0))
		if k % 4 == 1:
			_create_iv_stand(cs, Vector3(-2.9, 0, 5.0))

	# --------------------------------------------------------------------------
	# 7. SECURITY ROOM + 8. BASEMENT
	# --------------------------------------------------------------------------
	var sec_room = Node3D.new()
	sec_room.name = "7_Security_Room"
	sec_room.position = Vector3(0, 0, -178)
	map_root.add_child(sec_room)
	var sth: Dictionary = _theme("security")
	_build_room_seamless(sec_room, Vector3(16, 5, 16), sth["floor"], sth["wall"], true, true)
	_add_blood_decals(sec_room, Vector3(16, 5, 16), 2)
	_create_terminal_console(sec_room, Vector3(0, 0, -3))
	_create_flickering_light(sec_room, Vector3(0, 4.2, 0), Color(0.4, 0.8, 0.9), 2.6)
	var basement = Node3D.new()
	basement.name = "8_Basement_Power"
	basement.position = Vector3(0, 0, -200)
	map_root.add_child(basement)
	var bth: Dictionary = _theme("basement")
	_build_room_seamless(basement, Vector3(20, 5, 24), bth["floor"], bth["wall"], true, true)
	_add_blood_decals(basement, Vector3(20, 5, 24), 4)
	_create_power_breakers(basement, Vector3(-7, 0, 0))
	_create_flickering_light(basement, Vector3(0, 4.2, 0), Color(0.95, 0.5, 0.1), 3.2)
	_create_connector_z(Vector3(0, 0, -169), tile_mat, wall_mat)
	_create_connector_z(Vector3(0, 0, -187), tile_mat, wall_mat)
	_create_interactive_door(Vector3(0, 0, -40), "Reception Corridor Door", true, ITEM_CARD_BLUE)
	_create_interactive_door(Vector3(0, 0, -170), "Security Access Door", true, "KEYPAD_CODE")
	_create_interactive_door(Vector3(0, 0, -188), "Basement Heavy Door", true, ITEM_CARD_MASTER)
	_create_interactive_door(Vector3(0, 0, -212), "Final Forest Escape Gate", true, "PUZZLE_EXIT")
	_create_table(map_root, Vector3(0, 0, -206))
	_spawn_collectible(Vector3(0, 0.95, -206), ITEM_BROTHER_TAPE, "Brother Audio Tape")
	_add_hub_props(reception, sec_room, basement)
	_build_reception_wings(reception, tile_mat, wall_mat)
	_add_lobby_details(reception, wall_mat)

	# Reception items
	_create_hiding_spot(Vector3(-7, 0, -28), "Metal Wardrobe Locker")
	_create_table(map_root, Vector3(4, 0, -30))
	_spawn_collectible(Vector3(4, 0.95, -30), ITEM_CARD_BLUE, "Blue Access Card")
	_spawn_lore_note(Vector3(0, 1.0, -30), "RECEPTION MEMORANDUM",
		"ADMINISTRATIVE NOTICE (1988):\nSub-Level B is quarantined.\nScreams in the vents are not human.\nWard rooms hold the keys. Records Office has the keypad code.\nDo not proceed unarmed.")



# ------------------------------------------------------------------------------
# RECEPTION SIDE WINGS (left + right gates, each with its own room)
# ------------------------------------------------------------------------------
func _build_reception_wings(reception: Node3D, tile_mat: Material, wall_mat: Material) -> void:
	var wings = [
		["Emergency Room", -1.0, "icu", ITEM_MEDKIT, "Medical First-Aid Kit", "emergency"],
		["Waiting Cafeteria", 1.0, "staff", ITEM_BATTERY, "Flashlight Battery", "cafeteria"]
	]
	for w in wings:
		var rname: String = w[0]
		var side: float = w[1]
		var cz: float = -28.0
		var room = Node3D.new()
		room.name = "W_%s" % rname.replace(" ", "_")
		room.position = Vector3(24.0 * side, 0, cz)
		map_root.add_child(room)
		var gl: Array = [0.0] if side > 0.0 else []
		var gr: Array = [0.0] if side < 0.0 else []
		var wth: Dictionary = _theme(String(w[5]))
		_build_room_seamless(room, Vector3(16, 5, 16), wth["floor"], wth["wall"], false, false, gl, gr)
		_create_flickering_light(room, Vector3(0, 4.2, 0), wth["light"], wth["energy"])
		_add_theme_lamp(room, Vector3(16, 5, 16), wth["light"])
		_add_blood_decals(room, Vector3(16, 5, 16), 3)
		_add_room_webs(room, Vector3(16, 5, 16))
		# connector tunnel between reception wall (x=12) and room wall (x=16)
		var gate_pos = Vector3(14.0 * side, 0, cz)
		_create_connector_x(gate_pos, wth["floor"], wth["wall"])
		_create_interactive_door(gate_pos, rname + " Door", false, "", 90.0, true)
		# sign inside reception above the gate
		_create_wall_sign(reception, Vector3(11.7 * side, 4.0, 0.0), rname.to_upper(), -90.0 * side, Color(1.0, 0.35, 0.3))
		_fill_room(room, String(w[2]), side)
		# loot + hiding spot
		var spot = room.position + Vector3(5.0 * side, 0, -5.0)
		_create_table(map_root, spot)
		_spawn_collectible(spot + Vector3(0, 0.95, 0), String(w[3]), String(w[4]))
		_create_hiding_spot(room.position + Vector3(5.0 * side, 0, 6.0), "Metal Wardrobe Locker")

# ------------------------------------------------------------------------------
# REALISTIC GOTHIC ASYLUM GATES & ARCHWAY
# ------------------------------------------------------------------------------
func _create_facade_with_arch(parent: Node3D, pos: Vector3, total_w: float, wall_h: float, arch_w: float, mat: Material) -> void:
	var side_w = (total_w - arch_w) / 2.0
	var arch_h = 4.2
	
	# Left facade
	_create_box_collider(parent, pos + Vector3(-arch_w / 2.0 - side_w / 2.0, wall_h / 2.0, 0), Vector3(side_w, wall_h, 0.8), mat)
	# Right facade
	_create_box_collider(parent, pos + Vector3(arch_w / 2.0 + side_w / 2.0, wall_h / 2.0, 0), Vector3(side_w, wall_h, 0.8), mat)
	# Top arch banner
	var top_h = wall_h - arch_h
	_create_box_collider(parent, pos + Vector3(0, arch_h + top_h / 2.0, 0), Vector3(arch_w, top_h, 0.8), mat)
	
	# Illuminated Hospital Sign
	var sign_mesh = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = Vector3(arch_w - 0.4, 1.1, 0.3)
	sign_mesh.mesh = b
	sign_mesh.position = pos + Vector3(0, arch_h + 0.8, 0.5)
	
	var sign_mat = StandardMaterial3D.new()
	sign_mat.albedo_color = Color(0.08, 0.12, 0.18)
	sign_mat.emission_enabled = true
	sign_mat.emission = Color(0.2, 0.5, 0.9)
	sign_mat.emission_energy_multiplier = 2.0
	sign_mesh.material_override = sign_mat
	parent.add_child(sign_mesh)

func _create_realistic_iron_gates(parent: Node3D, pos: Vector3, iron_mat: Material, stone_mat: Material) -> void:
	# 2 Massive Stone Pillars flanking the gate
	_create_box_collider(parent, pos + Vector3(-2.8, 2.4, 0), Vector3(1.0, 4.8, 1.0), stone_mat)
	_create_box_collider(parent, pos + Vector3(2.8, 2.4, 0), Vector3(1.0, 4.8, 1.0), stone_mat)
	
	# Left Gate Wing (Hinged at x = -2.3)
	var left_gate = Node3D.new()
	left_gate.name = "LeftGateWing"
	left_gate.position = pos + Vector3(-2.3, 0, 0)
	_build_gate_bars(left_gate, 2.2, 3.8, iron_mat)
	parent.add_child(left_gate)
	gate_panels.append(left_gate)
	
	# Right Gate Wing (Hinged at x = 2.3)
	var right_gate = Node3D.new()
	right_gate.name = "RightGateWing"
	right_gate.position = pos + Vector3(2.3, 0, 0)
	_build_gate_bars(right_gate, -2.2, 3.8, iron_mat)
	parent.add_child(right_gate)
	gate_panels.append(right_gate)
	
	# Register gate node for interaction
	var gate_interact = Node3D.new()
	gate_interact.name = "Gate_HospitalEntrance"
	gate_interact.position = pos
	gate_interact.set_meta("is_gate", true)
	gate_interact.set_meta("is_open", false)
	
	var trig_col = CollisionShape3D.new()
	var trig_box = BoxShape3D.new()
	trig_box.size = Vector3(5.0, 4.0, 2.0)
	trig_col.shape = trig_box
	var trig_body = StaticBody3D.new()
	trig_body.add_child(trig_col)
	gate_interact.add_child(trig_body)
	parent.add_child(gate_interact)
	doors_list.append(gate_interact)

func _build_gate_bars(parent: Node3D, width: float, height: float, mat: Material, num_bars: int = 7) -> void:
	var step = width / float(num_bars)
	
	# Horizontal top and bottom crossbars
	var top_bar = MeshInstance3D.new()
	var tb = BoxMesh.new()
	tb.size = Vector3(abs(width), 0.1, 0.1)
	top_bar.mesh = tb
	top_bar.position = Vector3(width / 2.0, height - 0.2, 0)
	top_bar.material_override = mat
	parent.add_child(top_bar)
	
	var bot_bar = MeshInstance3D.new()
	var bb = BoxMesh.new()
	bb.size = Vector3(abs(width), 0.1, 0.1)
	bot_bar.mesh = bb
	bot_bar.position = Vector3(width / 2.0, 0.4, 0)
	bot_bar.material_override = mat
	parent.add_child(bot_bar)
	
	# Vertical cylindrical iron bars with spear tips
	for i in range(num_bars):
		var bar = MeshInstance3D.new()
		var cyl = CylinderMesh.new()
		cyl.top_radius = 0.04
		cyl.bottom_radius = 0.04
		cyl.height = height
		cyl.radial_segments = 8
		cyl.rings = 1
		bar.mesh = cyl
		bar.position = Vector3(step * (i + 0.5), height / 2.0, 0)
		bar.material_override = mat
		parent.add_child(bar)
		var tip = MeshInstance3D.new()
		var cone = CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.07
		cone.height = 0.24
		cone.radial_segments = 6
		cone.rings = 1
		tip.mesh = cone
		tip.position = Vector3(step * (i + 0.5), height + 0.1, 0)
		tip.material_override = mat
		parent.add_child(tip)

# ------------------------------------------------------------------------------
# SEAMLESS ROOM BUILDER (NO GAPS)
# ------------------------------------------------------------------------------

func _build_room_seamless(parent: Node3D, size: Vector3, floor_m: Material, wall_m: Material, front_door: bool, back_door: bool, gap_l: Array = [], gap_r: Array = [], open_ends: bool = false) -> void:
	_create_box(parent, Vector3(0, -0.05, 0), Vector3(size.x, 0.1, size.z), floor_m)
	_create_box_collider(parent, Vector3(0, size.y + 0.15, 0), Vector3(size.x, 0.3, size.z), wall_m)
	var half_x = size.x / 2.0
	var half_z = size.z / 2.0
	var wall_h = size.y
	_side_wall(parent, -half_x, size.z, wall_h, gap_l, wall_m)
	_side_wall(parent, half_x, size.z, wall_h, gap_r, wall_m)
	if not open_ends:
		if front_door:
			_create_doorway_wall(parent, Vector3(0, 0, half_z), size.x, wall_h, 3.4, wall_m)
		else:
			_create_box_collider(parent, Vector3(0, wall_h / 2.0, half_z), Vector3(size.x, wall_h, 0.5), wall_m)
		if back_door:
			_create_doorway_wall(parent, Vector3(0, 0, -half_z), size.x, wall_h, 3.4, wall_m)
		else:
			_create_box_collider(parent, Vector3(0, wall_h / 2.0, -half_z), Vector3(size.x, wall_h, 0.5), wall_m)
	_detail_room(parent, size, front_door, back_door, gap_l, gap_r, open_ends)

func _side_wall(parent: Node3D, x: float, length: float, wall_h: float, gaps: Array, mat: Material) -> void:
	if gaps.is_empty():
		_create_box_collider(parent, Vector3(x, wall_h / 2.0, 0), Vector3(0.5, wall_h, length), mat)
		return
	var sorted = gaps.duplicate()
	sorted.sort()
	var cur: float = -length / 2.0
	for g in sorted:
		var a: float = g - 1.7
		if a > cur + 0.01:
			_create_box_collider(parent, Vector3(x, wall_h / 2.0, (cur + a) / 2.0), Vector3(0.5, wall_h, a - cur), mat)
		cur = g + 1.7
		_create_box_collider(parent, Vector3(x, 3.6 + (wall_h - 3.6) / 2.0, g), Vector3(0.5, wall_h - 3.6, 3.4), mat)
	if length / 2.0 > cur + 0.01:
		_create_box_collider(parent, Vector3(x, wall_h / 2.0, (cur + length / 2.0) / 2.0), Vector3(0.5, wall_h, length / 2.0 - cur), mat)

func _create_doorway_wall(parent: Node3D, pos: Vector3, total_w: float, wall_h: float, door_w: float, mat: Material) -> void:
	var side_w = (total_w - door_w) / 2.0
	var door_h = 3.6
	_create_box_collider(parent, pos + Vector3(-door_w / 2.0 - side_w / 2.0, wall_h / 2.0, 0), Vector3(side_w, wall_h, 0.5), mat)
	_create_box_collider(parent, pos + Vector3(door_w / 2.0 + side_w / 2.0, wall_h / 2.0, 0), Vector3(side_w, wall_h, 0.5), mat)
	var header_h = wall_h - door_h
	if header_h > 0:
		_create_box_collider(parent, pos + Vector3(0, door_h + header_h / 2.0, 0), Vector3(door_w, header_h, 0.5), mat)


var _boxmesh_cache: Dictionary = {}

func _box_mesh_uv(size: Vector3) -> ArrayMesh:
	var key = "%.3f_%.3f_%.3f" % [size.x, size.y, size.z]
	if _boxmesh_cache.has(key):
		return _boxmesh_cache[key]
	var st = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hs = size / 2.0
	var faces = [
		[Vector3(0, 0, 1), Vector3(1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(0, 0, -1), Vector3(-1, 0, 0), Vector3(0, 1, 0)],
		[Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0)],
		[Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 0)],
		[Vector3(0, 1, 0), Vector3(1, 0, 0), Vector3(0, 0, -1)],
		[Vector3(0, -1, 0), Vector3(1, 0, 0), Vector3(0, 0, 1)]
	]
	for f in faces:
		var n: Vector3 = f[0]
		var a: Vector3 = f[1]
		var b: Vector3 = f[2]
		var hn = abs(n.x * hs.x + n.y * hs.y + n.z * hs.z)
		var ha = abs(a.x * hs.x + a.y * hs.y + a.z * hs.z)
		var hb = abs(b.x * hs.x + b.y * hs.y + b.z * hs.z)
		var p0 = n * hn - a * ha - b * hb
		var p1 = n * hn + a * ha - b * hb
		var p2 = n * hn + a * ha + b * hb
		var p3 = n * hn - a * ha + b * hb
		var u1 = ha * 2.0
		var v1 = hb * 2.0
		var uv0 = Vector2(0, v1)
		var uv1 = Vector2(u1, v1)
		var uv2 = Vector2(u1, 0)
		var uv3 = Vector2(0, 0)
		for tri in [[p0, p2, p1, uv0, uv2, uv1], [p0, p3, p2, uv0, uv3, uv2]]:
			for k in range(3):
				st.set_normal(n)
				st.set_uv(tri[3 + k])
				st.add_vertex(tri[k])
	st.generate_tangents()
	var m = st.commit()
	_boxmesh_cache[key] = m
	return m

func _create_box(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> MeshInstance3D:
	var mesh_inst = MeshInstance3D.new()
	mesh_inst.mesh = _box_mesh_uv(size)
	mesh_inst.position = pos
	if mat:
		mesh_inst.material_override = mat
	parent.add_child(mesh_inst)
	return mesh_inst

func _create_box_collider(parent: Node, pos: Vector3, size: Vector3, mat: Material) -> StaticBody3D:
	var body = StaticBody3D.new()
	body.position = pos
	
	var col = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = size
	col.shape = box
	body.add_child(col)
	
	var mesh_inst = MeshInstance3D.new()
	mesh_inst.mesh = _box_mesh_uv(size)
	if mat:
		mesh_inst.material_override = mat
	body.add_child(mesh_inst)
	
	parent.add_child(body)
	return body

func _create_tall_street_lantern(parent: Node3D, pos: Vector3, col: Color, energy: float) -> void:
	var pole_mat = StandardMaterial3D.new()
	pole_mat.albedo_color = Color(0.12, 0.12, 0.14)
	pole_mat.metallic = 0.4
	
	var post = Node3D.new()
	post.position = pos
	parent.add_child(post)
	
	_create_box_collider(post, Vector3(0, 3.0, 0), Vector3(0.3, 6.0, 0.3), pole_mat)
	
	var bulb = OmniLight3D.new()
	bulb.position = Vector3(0, 6.2, 0)
	bulb.light_color = col
	bulb.light_energy = energy
	bulb.omni_range = 16.0
	bulb.shadow_enabled = false
	post.add_child(bulb)

func _create_flickering_light(parent: Node3D, pos: Vector3, col: Color, energy: float) -> void:
	var l = OmniLight3D.new()
	l.position = pos
	l.light_color = col
	l.light_energy = energy
	l.omni_range = 10.0
	l.shadow_enabled = false
	parent.add_child(l)
	flicker_lights.append({"node": l, "base": energy, "speed": randf_range(6.0, 17.0), "phase": randf() * 20.0})

# ------------------------------------------------------------------------------
# PROPS: BEDS, COUNTERS, SURGERY TABLES
# ------------------------------------------------------------------------------
func _create_counter_desk(parent: Node3D, pos: Vector3) -> void:
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.35, 0.22, 0.15)
	_create_box_collider(parent, pos + Vector3(0, 0.6, 0), Vector3(7.0, 1.2, 1.8), mat)

func _create_hospital_bed_detailed(parent: Node3D, pos: Vector3) -> void:
	var metal_mat = StandardMaterial3D.new()
	metal_mat.albedo_color = Color(0.4, 0.42, 0.45)
	metal_mat.metallic = 0.8
	
	var sheet_mat = StandardMaterial3D.new()
	sheet_mat.albedo_color = Color(0.78, 0.8, 0.82)
	sheet_mat.roughness = 0.9
	
	var bed_node = Node3D.new()
	bed_node.position = pos
	parent.add_child(bed_node)
	
	# Metal Frame & Legs
	_create_box_collider(bed_node, Vector3(0, 0.4, 0), Vector3(1.6, 0.3, 3.2), metal_mat)
	# Mattress
	_create_box_collider(bed_node, Vector3(0, 0.7, 0), Vector3(1.5, 0.3, 3.0), sheet_mat)
	# Headboard
	_create_box_collider(bed_node, Vector3(0, 0.9, -1.5), Vector3(1.6, 0.9, 0.15), metal_mat)

func _create_surgery_table_detailed(parent: Node3D, pos: Vector3) -> void:
	var steel_mat = StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.5, 0.52, 0.55)
	steel_mat.metallic = 0.9
	steel_mat.roughness = 0.25
	
	var blood_mat = StandardMaterial3D.new()
	blood_mat.albedo_color = Color(0.65, 0.05, 0.05)
	blood_mat.roughness = 0.3
	
	var table = Node3D.new()
	table.position = pos
	parent.add_child(table)
	
	_create_box_collider(table, Vector3(0, 0.5, 0), Vector3(1.8, 1.0, 3.4), steel_mat)
	_create_box(table, Vector3(0, 1.01, 0), Vector3(1.5, 0.02, 2.6), blood_mat)

func _create_lab_bench(parent: Node3D, pos: Vector3) -> void:
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.35, 0.38)
	_create_box_collider(parent, pos + Vector3(0, 0.6, 0), Vector3(6.0, 1.2, 1.8), mat)

func _create_centrifuge_node(parent: Node3D, pos: Vector3) -> void:
	var node = Node3D.new()
	node.name = "Puzzle_Centrifuge"
	node.position = pos
	node.set_meta("is_centrifuge", true)
	
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.6, 0.5)
	_create_box_collider(node, Vector3.ZERO, Vector3(1.2, 1.0, 1.2), mat)
	parent.add_child(node)

func _create_terminal_console(parent: Node3D, pos: Vector3) -> void:
	var node = Node3D.new()
	node.name = "Puzzle_Terminal"
	node.position = pos
	node.set_meta("is_terminal", true)
	
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.12, 0.22, 0.22)
	_create_box_collider(node, Vector3(0, 0.7, 0), Vector3(3.2, 1.4, 1.2), mat)
	parent.add_child(node)

func _create_power_breakers(parent: Node3D, pos: Vector3) -> void:
	for i in range(3):
		var breaker = Node3D.new()
		breaker.name = "Breaker_" + str(i + 1)
		breaker.position = pos + Vector3(0, 1.5, float(i) * 1.5)
		breaker.set_meta("is_breaker", true)
		breaker.set_meta("breaker_index", i)
		breaker.set_meta("is_switched", false)
		
		var mat = StandardMaterial3D.new()
		mat.albedo_color = Color(0.7, 0.25, 0.1)
		_create_box_collider(breaker, Vector3.ZERO, Vector3(0.5, 0.8, 0.5), mat)
		parent.add_child(breaker)

# ------------------------------------------------------------------------------
# INTERACTIVE DOORS & HIDING SPOTS
# ------------------------------------------------------------------------------

func _create_interactive_door(pos: Vector3, door_name: String, locked: bool, key_req: String, rot_y: float = 0.0, wood: bool = false) -> void:
	var door_node = Node3D.new()
	door_node.name = "Door_" + door_name
	door_node.position = pos
	door_node.rotation_degrees.y = rot_y
	door_node.set_meta("is_door", true)
	door_node.set_meta("door_name", door_name)
	door_node.set_meta("is_locked", locked)
	door_node.set_meta("key_required", key_req)
	door_node.set_meta("is_open", false)
	var iron = _get_iron_mat()
	var hw = 1.7
	var wing_l = Node3D.new()
	wing_l.position = Vector3(-hw, 0, 0)
	if wood:
		_build_wood_door_wing(wing_l, hw - 0.05)
	else:
		_build_gate_bars(wing_l, hw - 0.05, 3.5, iron, 8)
	door_node.add_child(wing_l)
	var wing_r = Node3D.new()
	wing_r.position = Vector3(hw, 0, 0)
	if wood:
		_build_wood_door_wing(wing_r, -(hw - 0.05))
	else:
		_build_gate_bars(wing_r, -(hw - 0.05), 3.5, iron, 8)
	door_node.add_child(wing_r)
	# extra horizontal rail + lock box on left wing
	if not wood:
		_create_box(wing_l, Vector3((hw - 0.05) / 2.0, 1.8, 0), Vector3(hw - 0.05, 0.08, 0.08), iron)
		_create_box(wing_r, Vector3(-(hw - 0.05) / 2.0, 1.8, 0), Vector3(hw - 0.05, 0.08, 0.08), iron)
	var lock_mat = StandardMaterial3D.new()
	lock_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lock_mat.emission_enabled = true
	var lock_box = _create_box(wing_l, Vector3(hw - 0.12, 1.25, 0.1), Vector3(0.2, 0.28, 0.1), iron)
	var lock_led = _create_box(wing_l, Vector3(hw - 0.12, 1.32, 0.17), Vector3(0.08, 0.08, 0.04), lock_mat)
	# stone/iron frame
	var frame: Material = _pm("door_frame", Color(0.10, 0.065, 0.04), 0.7) if wood else iron
	_create_box(door_node, Vector3(-hw - 0.1, 1.85, 0), Vector3(0.25, 3.7, 0.4), frame)
	_create_box(door_node, Vector3(hw + 0.1, 1.85, 0), Vector3(0.25, 3.7, 0.4), frame)
	_create_box(door_node, Vector3(0, 3.62, 0), Vector3(3.6, 0.2, 0.4), frame)
	# invisible blocker (collision + interaction ray target)
	var blocker = StaticBody3D.new()
	blocker.name = "Blocker"
	blocker.collision_layer = 2 # gates stop the player but not the monster
	blocker.collision_mask = 0
	var col = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(3.4, 3.6, 0.3)
	col.shape = box
	col.position = Vector3(0, 1.8, 0)
	blocker.add_child(col)
	door_node.add_child(blocker)
	door_node.set_meta("wing_l", wing_l)
	door_node.set_meta("wing_r", wing_r)
	door_node.set_meta("blocker_col", col)
	door_node.set_meta("lock_mat", lock_mat)
	map_root.add_child(door_node)
	doors_list.append(door_node)
	_refresh_door_light(door_node)

var _iron_cache: StandardMaterial3D

func _get_iron_mat() -> StandardMaterial3D:
	if _iron_cache == null:
		_iron_cache = StandardMaterial3D.new()
		_iron_cache.albedo_color = Color(0.17, 0.16, 0.15)
		_iron_cache.metallic = 0.4
		_iron_cache.roughness = 0.5
	return _iron_cache

func _refresh_door_light(d: Node3D) -> void:
	var lm = d.get_meta("lock_mat")
	if lm == null:
		return
	var locked = d.get_meta("is_locked")
	var col = Color(1.0, 0.1, 0.05) if locked else Color(0.1, 1.0, 0.25)
	lm.albedo_color = col
	lm.emission = col
	lm.emission_energy_multiplier = 1.6

func _create_hiding_spot(pos: Vector3, spot_name: String) -> void:
	var spot = Node3D.new()
	spot.name = "Hiding_" + spot_name
	spot.position = pos
	spot.set_meta("is_hiding_spot", true)
	spot.set_meta("spot_name", spot_name)
	var body = StaticBody3D.new()
	body.position = Vector3(0, 1.5, 0)
	var cs = CollisionShape3D.new()
	var bs = BoxShape3D.new()
	bs.size = Vector3(1.6, 3.0, 1.4)
	cs.shape = bs
	body.add_child(cs)
	spot.add_child(body)
	_spot_visual(spot, spot_name)
	map_root.add_child(spot)
	hiding_spots.append(spot)

# ------------------------------------------------------------------------------
# COLLECTIBLES & LORE NOTES
# ------------------------------------------------------------------------------
func _spawn_collectible(pos: Vector3, item_id: String, display_name: String) -> void:
	var item = Node3D.new()
	item.name = "Item_" + item_id
	item.position = pos
	item.set_meta("is_collectible", true)
	item.set_meta("item_id", item_id)
	item.set_meta("display_name", display_name)
	
	var body = StaticBody3D.new()
	var col = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(0.6, 0.6, 0.6)
	col.shape = box
	body.add_child(col)
	
	var mesh = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = Vector3(0.45, 0.3, 0.35)
	mesh.mesh = b
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.9, 0.2)
	mat.emission_enabled = true
	mat.emission = Color(0.4, 0.35, 0.1)
	mesh.material_override = mat
	body.add_child(mesh)
	
	item.add_child(body)
	map_root.add_child(item)
	interactive_items.append(item)

func _spawn_lore_note(pos: Vector3, title: String, text: String) -> void:
	var note = Node3D.new()
	note.name = "LoreNote_" + title
	note.position = pos
	note.set_meta("is_document", true)
	note.set_meta("doc_title", title)
	note.set_meta("doc_text", text)
	
	var body = StaticBody3D.new()
	var col = CollisionShape3D.new()
	var box = BoxShape3D.new()
	box.size = Vector3(0.5, 0.2, 0.5)
	col.shape = box
	body.add_child(col)
	
	var mesh = MeshInstance3D.new()
	var b = BoxMesh.new()
	b.size = Vector3(0.4, 0.05, 0.4)
	mesh.mesh = b
	var mat = StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.95, 0.88)
	mesh.material_override = mat
	body.add_child(mesh)
	
	note.add_child(body)
	map_root.add_child(note)
	interactive_items.append(note)

# ------------------------------------------------------------------------------
# FIRST PERSON PLAYER
# ------------------------------------------------------------------------------
func _setup_player() -> void:
	player_body = CharacterBody3D.new()
	player_body.name = "Player"
	# Spawns in front of the illuminated hospital gate facing forward
	player_body.position = Vector3(0, 1.2, 8.0)
	
	var col = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.8
	col.shape = capsule
	player_body.add_child(col)
	
	player_cam = Camera3D.new()
	player_cam.name = "PlayerCamera"
	player_cam.position = Vector3(0, 0.7, 0)
	player_cam.current = true
	player_body.add_child(player_cam)
	
	# High-Power Flashlight
	player_flashlight = SpotLight3D.new()
	player_flashlight.name = "PlayerFlashlight"
	player_flashlight.position = Vector3(0.25, -0.2, -0.2)
	player_flashlight.light_energy = 3.6
	player_flashlight.spot_range = 25.0
	player_flashlight.spot_angle = 38.0
	player_flashlight.shadow_enabled = true
	player_flashlight.visible = true
	player_cam.add_child(player_flashlight)
	
	hand_mesh_slot = Node3D.new()
	hand_mesh_slot.name = "HandItemSlot"
	hand_mesh_slot.position = Vector3(0.3, -0.3, -0.5)
	player_cam.add_child(hand_mesh_slot)
	
	player_interact_ray = RayCast3D.new()
	player_interact_ray.name = "InteractRay"
	player_interact_ray.target_position = Vector3(0, 0, -3.4)
	player_interact_ray.enabled = true
	player_interact_ray.collision_mask = 3
	player_body.collision_mask = 3
	player_cam.add_child(player_interact_ray)
	
	add_child(player_body)

# ------------------------------------------------------------------------------
# MONSTER AI
# ------------------------------------------------------------------------------
func _setup_monster() -> void:
	monster_body = CharacterBody3D.new()
	monster_body.name = "MonsterCreature"
	monster_body.position = Vector3(0, 1.5, -135.0)
	monster_body.collision_mask = 1
	
	var col = CollisionShape3D.new()
	var capsule = CapsuleShape3D.new()
	capsule.radius = 0.55
	capsule.height = 2.8
	col.shape = capsule
	monster_body.add_child(col)
	
	var body_mesh = MeshInstance3D.new()
	var cap_mesh = CapsuleMesh.new()
	cap_mesh.radius = 0.5
	cap_mesh.height = 2.8
	body_mesh.mesh = cap_mesh
	
	var monster_mat = StandardMaterial3D.new()
	monster_mat.albedo_color = Color(0.55, 0.52, 0.5)
	monster_mat.albedo_texture = _make_noise_tex(0.06, 5, 0.3, 1.0, false)
	monster_mat.roughness = 0.6
	monster_mat.normal_enabled = true
	monster_mat.normal_texture = _make_noise_tex(0.2, 4, 0.0, 1.0, true, 6.0)
	monster_mat.normal_scale = 1.6
	monster_mat.rim_enabled = true
	monster_mat.rim = 0.6
	monster_mat.rim_tint = 0.2
	monster_mat.uv1_triplanar = true
	monster_mat.uv1_scale = Vector3(0.8, 0.8, 0.8)
	monster_mat.emission_enabled = true
	monster_mat.emission = Color(0.12, 0.0, 0.0)
	body_mesh.material_override = monster_mat
	monster_body.add_child(body_mesh)
	
	monster_eyes = SpotLight3D.new()
	monster_eyes.position = Vector3(0, 1.2, -0.3)
	monster_eyes.light_color = Color(1.0, 0.05, 0.05)
	monster_eyes.light_energy = 4.0
	monster_eyes.spot_range = 7.0
	monster_eyes.spot_angle = 50.0
	monster_body.add_child(monster_eyes)
	
	monster_patrol_points = [
		Vector3(0, 1.0, -60), Vector3(0, 1.0, -64), Vector3(-16, 1.0, -64), Vector3(0, 1.0, -64),
		Vector3(0, 1.0, -96), Vector3(16, 1.0, -96), Vector3(0, 1.0, -96),
		Vector3(0, 1.0, -128), Vector3(-16, 1.0, -128), Vector3(0, 1.0, -128),
		Vector3(0, 1.0, -160), Vector3(16, 1.0, -160), Vector3(0, 1.0, -160),
		Vector3(0, 1.0, -176), Vector3(0, 1.0, -100)
	]
	monster_target_pos = monster_patrol_points[0]
	
	add_child(monster_body)

# ------------------------------------------------------------------------------
# AUDIO
# ------------------------------------------------------------------------------
func _setup_audio_system() -> void:
	sfx_player = AudioStreamPlayer.new()
	add_child(sfx_player)
	
	ambient_player = AudioStreamPlayer.new()
	add_child(ambient_player)

func _play_sfx_tone(freq: float, duration: float, vol: float = 0.0) -> void:
	var sample_rate = 22050
	var num_samples = int(sample_rate * duration)
	var buffer = PackedByteArray()
	buffer.resize(num_samples * 2)
	
	for i in range(num_samples):
		var t = float(i) / sample_rate
		var wave = sin(2.0 * PI * freq * t) * exp(-3.2 * t)
		var val = int(clamp(wave, -1.0, 1.0) * 32767.0)
		buffer.encode_s16(i * 2, val)
		
	var stream = AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = sample_rate
	stream.data = buffer
	sfx_player.stream = stream
	sfx_player.volume_db = vol
	sfx_player.play()

# ------------------------------------------------------------------------------
# UI & HUD
# ------------------------------------------------------------------------------
func _setup_ui() -> void:
	hud_root = Control.new()
	hud_root.name = "HUD"
	hud_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud_root.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(hud_root)
	
	blood_vignette = ColorRect.new()
	blood_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	blood_vignette.color = Color(0.65, 0.0, 0.0, 0.0)
	blood_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud_root.add_child(blood_vignette)
	
	crosshair_label = Label.new()
	crosshair_label.text = "+"
	crosshair_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	crosshair_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	crosshair_label.set_anchors_preset(Control.PRESET_CENTER)
	crosshair_label.position = Vector2(-10, -10)
	hud_root.add_child(crosshair_label)
	
	interact_prompt = Label.new()
	interact_prompt.text = ""
	interact_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interact_prompt.set_anchors_preset(Control.PRESET_CENTER)
	interact_prompt.position = Vector2(-280, 50)
	interact_prompt.size = Vector2(560, 45)
	interact_prompt.mouse_filter = Control.MOUSE_FILTER_STOP
	interact_prompt.gui_input.connect(func(ev: InputEvent):
		if (ev is InputEventScreenTouch or ev is InputEventMouseButton) and ev.is_pressed():
			_on_interact_action()
	)
	hud_root.add_child(interact_prompt)
	
	chapter_label = Label.new()
	chapter_label.text = "Chapter 1: The Arrival"
	chapter_label.position = Vector2(25, 20)
	hud_root.add_child(chapter_label)
	
	objective_label = Label.new()
	objective_label.text = "Objective: Enter the abandoned hospital."
	objective_label.position = Vector2(25, 45)
	hud_root.add_child(objective_label)
	
	health_bar = _create_stat_bar(Vector2(25, 80), Color(0.85, 0.1, 0.1), "HP")
	stamina_bar = _create_stat_bar(Vector2(25, 105), Color(0.2, 0.7, 0.95), "STM")
	battery_bar = _create_stat_bar(Vector2(25, 130), Color(0.9, 0.85, 0.2), "BAT")
	
	_setup_document_ui()
	_setup_keypad_ui()
	_setup_terminal_ui()
	_setup_inventory_ui()
	_setup_screens_ui()
	_setup_action_buttons()

func _create_stat_bar(pos: Vector2, col: Color, label_text: String) -> ProgressBar:
	var lbl = Label.new()
	lbl.text = label_text
	lbl.position = pos
	hud_root.add_child(lbl)
	
	var bar = ProgressBar.new()
	bar.position = pos + Vector2(50, 2)
	bar.size = Vector2(160, 16)
	bar.max_value = 100.0
	bar.value = 100.0
	bar.show_percentage = false
	hud_root.add_child(bar)
	return bar

func _setup_document_ui() -> void:
	document_panel = Panel.new()
	document_panel.set_anchors_preset(Control.PRESET_CENTER)
	document_panel.size = Vector2(540, 440)
	document_panel.position = -document_panel.size / 2.0
	document_panel.visible = false
	
	document_content = RichTextLabel.new()
	document_content.size = Vector2(500, 350)
	document_content.position = Vector2(20, 20)
	document_content.bbcode_enabled = true
	document_panel.add_child(document_content)
	
	var close_btn = Button.new()
	close_btn.text = "Close Document [E]"
	close_btn.size = Vector2(220, 36)
	close_btn.position = Vector2(160, 385)
	close_btn.pressed.connect(func(): document_panel.visible = false; current_state = GameState.PLAYING)
	document_panel.add_child(close_btn)
	hud_root.add_child(document_panel)

func _setup_keypad_ui() -> void:
	keypad_panel = Panel.new()
	keypad_panel.set_anchors_preset(Control.PRESET_CENTER)
	keypad_panel.size = Vector2(300, 380)
	keypad_panel.position = -keypad_panel.size / 2.0
	keypad_panel.visible = false
	
	keypad_display = Label.new()
	keypad_display.text = "----"
	keypad_display.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	keypad_display.size = Vector2(260, 40)
	keypad_display.position = Vector2(20, 20)
	keypad_panel.add_child(keypad_display)
	
	var grid = GridContainer.new()
	grid.columns = 3
	grid.position = Vector2(40, 80)
	grid.size = Vector2(220, 240)
	
	for i in range(1, 10):
		var btn = Button.new()
		btn.text = str(i)
		btn.custom_minimum_size = Vector2(65, 55)
		var val_str = str(i)
		btn.pressed.connect(func():
			if keypad_buffer.length() < 4:
				keypad_buffer += val_str
				keypad_display.text = keypad_buffer
				_play_sfx_tone(700.0, 0.05, -2.0)
		)
		grid.add_child(btn)
		
	var clear_btn = Button.new()
	clear_btn.text = "C"
	clear_btn.custom_minimum_size = Vector2(65, 55)
	clear_btn.pressed.connect(func(): keypad_buffer = ""; keypad_display.text = "----")
	grid.add_child(clear_btn)
	
	var zero_btn = Button.new()
	zero_btn.text = "0"
	zero_btn.custom_minimum_size = Vector2(65, 55)
	zero_btn.pressed.connect(func():
		if keypad_buffer.length() < 4:
			keypad_buffer += "0"
			keypad_display.text = keypad_buffer
	)
	grid.add_child(zero_btn)
	
	var enter_btn = Button.new()
	enter_btn.text = "ENT"
	enter_btn.custom_minimum_size = Vector2(65, 55)
	enter_btn.pressed.connect(func():
		if keypad_buffer == "4821":
			puzzle_keypad_solved = true
			keypad_display.text = "GRANTED"
			_play_sfx_tone(1100.0, 0.3, 0.0)
			for d in doors_list:
				if str(d.get_meta("key_required", "")) == "KEYPAD_CODE":
					d.set_meta("is_locked", false)
					_refresh_door_light(d)
			await get_tree().create_timer(0.6).timeout
			keypad_panel.visible = false
			current_state = GameState.PLAYING
		else:
			keypad_display.text = "ERROR"
			_play_sfx_tone(150.0, 0.4, 2.0)
	)
	grid.add_child(enter_btn)
	keypad_panel.add_child(grid)
	hud_root.add_child(keypad_panel)

func _setup_terminal_ui() -> void:
	terminal_panel = Panel.new()
	terminal_panel.set_anchors_preset(Control.PRESET_CENTER)
	terminal_panel.size = Vector2(500, 340)
	terminal_panel.position = -terminal_panel.size / 2.0
	terminal_panel.visible = false
	
	terminal_display = RichTextLabel.new()
	terminal_display.size = Vector2(460, 240)
	terminal_display.position = Vector2(20, 20)
	terminal_display.bbcode_enabled = true
	terminal_display.text = "[color=green]SECURITY TERMINAL DECRYPTION\n\nEnter Researcher ID to decrypt Project Soul files:\nHint: Brother (SOUL-702)[/color]"
	terminal_panel.add_child(terminal_display)
	
	var decrypt_btn = Button.new()
	decrypt_btn.text = "DECRYPT WITH SOUL-702"
	decrypt_btn.size = Vector2(220, 36)
	decrypt_btn.position = Vector2(140, 280)
	decrypt_btn.pressed.connect(func():
		puzzle_cipher_decrypted = true
		brother_involved_evidence = true
		terminal_display.text = "[color=yellow]DECRYPTED LOG #994:\nDr. Julian Prasad deliberately released Specimen 19.[/color]"
		await get_tree().create_timer(1.2).timeout
		terminal_panel.visible = false
		current_state = GameState.PLAYING
	)
	terminal_panel.add_child(decrypt_btn)
	hud_root.add_child(terminal_panel)

func _setup_inventory_ui() -> void:
	inventory_panel = Panel.new()
	inventory_panel.set_anchors_preset(Control.PRESET_CENTER)
	inventory_panel.size = Vector2(620, 380)
	inventory_panel.position = -inventory_panel.size / 2.0
	inventory_panel.visible = false
	
	var title = Label.new()
	title.text = "SURVIVAL INVENTORY (CLICK ITEM TO EQUIP IN HAND)"
	title.position = Vector2(25, 18)
	inventory_panel.add_child(title)
	
	inventory_grid = GridContainer.new()
	inventory_grid.columns = 4
	inventory_grid.position = Vector2(30, 65)
	inventory_grid.size = Vector2(560, 250)
	inventory_panel.add_child(inventory_grid)
	hud_root.add_child(inventory_panel)

func _setup_screens_ui() -> void:
	death_screen = _make_end_panel("YOU DIED", "Raat ne tumhe nigal liya...", Color(0.85, 0.05, 0.05), [
		["TRY AGAIN", Callable(self, "_restart_game")],
		["MAIN MENU", Callable(self, "_to_main_menu")]
	])
	hud_root.add_child(death_screen)
	ending_screen = _make_end_panel("THE LAST NIGHT", "Ending Achieved", Color(0.9, 0.9, 0.9), [
		["PLAY AGAIN", Callable(self, "_restart_game")],
		["MAIN MENU", Callable(self, "_to_main_menu")]
	])
	hud_root.add_child(ending_screen)

func _setup_action_buttons() -> void:
	_create_hud_btn(Vector2(-125, -125), "INTERACT [E]", Callable(self, "_on_interact_action"))
	_create_hud_btn(Vector2(-240, -125), "LIGHT [F]", Callable(self, "_toggle_flashlight"))
	_create_hud_btn(Vector2(-125, -235), "RUN", Callable(self, "_toggle_sprint"))
	_create_hud_btn(Vector2(-240, -235), "CROUCH", Callable(self, "_toggle_crouch"))
	_create_hud_btn(Vector2(-125, -345), "BAG [TAB]", Callable(self, "_toggle_inventory"))

func _create_hud_btn(pos_offset: Vector2, label: String, callback: Callable) -> void:
	var btn = Button.new()
	btn.text = label
	btn.size = Vector2(105, 85)
	btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	btn.position = pos_offset
	btn.pressed.connect(callback)
	btn.button_down.connect(callback) # Trigger immediately on touch down
	btn.gui_input.connect(func(ev: InputEvent):
		if (ev is InputEventScreenTouch or ev is InputEventMouseButton) and ev.is_pressed():
			callback.call()
	)
	hud_root.add_child(btn)

# ------------------------------------------------------------------------------
# 360-DEGREE ANALOG VIRTUAL JOYSTICK FOR MOBILE
# ------------------------------------------------------------------------------
func _setup_virtual_joystick() -> void:
	# Fixed base at bottom left
	joystick_bg = Control.new()
	joystick_bg.name = "JoystickBase"
	joystick_bg.size = Vector2(130, 130)
	joystick_bg.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	joystick_bg.position = Vector2(40, -170)
	joystick_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	# Draw base circle
	joystick_bg.draw.connect(func():
		var center = Vector2(65, 65)
		joystick_bg.draw_circle(center, 60.0, Color(0.2, 0.2, 0.25, 0.5))
		joystick_bg.draw_arc(center, 60.0, 0, TAU, 32, Color(0.7, 0.75, 0.85, 0.8), 3.0)
	)
	
	# Inner thumb knob
	joystick_knob = Control.new()
	joystick_knob.name = "JoystickKnob"
	joystick_knob.size = Vector2(60, 60)
	joystick_knob.position = Vector2(35, 35) # Centered
	joystick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	
	joystick_knob.draw.connect(func():
		joystick_knob.draw_circle(Vector2(30, 30), 26.0, Color(0.9, 0.95, 1.0, 0.75))
		joystick_knob.draw_arc(Vector2(30, 30), 26.0, 0, TAU, 24, Color(1.0, 1.0, 1.0, 0.9), 2.0)
	)
	
	joystick_bg.add_child(joystick_knob)
	hud_root.add_child(joystick_bg)

# ------------------------------------------------------------------------------
# TOUCH INPUT & TOUCH CAMERA ROTATION
# ------------------------------------------------------------------------------
func _input(event: InputEvent) -> void:
	if not game_started:
		return
	var vp_size = get_viewport().get_visible_rect().size
	
	# Check if touch is in action button zone (bottom-right)
	var is_action_zone = false
	if event is InputEventScreenTouch or event is InputEventScreenDrag:
		if event.position.x > vp_size.x * 0.62 and event.position.y > vp_size.y * 0.45:
			is_action_zone = true
	
	# Handle screen touches for mobile joystick
	if event is InputEventScreenTouch:
		if event.pressed:
			# Left side of screen = Touch joystick
			if event.position.x < vp_size.x * 0.45 and event.position.y > vp_size.y * 0.35:
				joystick_touch_id = event.index
				_update_joystick(event.position)
				return
		else:
			if event.index == joystick_touch_id:
				joystick_touch_id = -1
				joystick_vector = Vector2.ZERO
				joystick_knob.position = Vector2(35, 35)
				joystick_bg.queue_redraw()
				joystick_knob.queue_redraw()
				return
		return
		
	if event is InputEventScreenDrag:
		# Touch dragging joystick on left side
		if event.index == joystick_touch_id:
			_update_joystick(event.position)
			return
		# Touch dragging look: NEVER drag when finger is over action buttons!
		if not is_action_zone and event.position.x > vp_size.x * 0.35:
			player_body.rotate_y(-event.relative.x * 0.005)
			player_cam.rotate_x(-event.relative.y * 0.005)
			player_cam.rotation.x = clamp(player_cam.rotation.x, -deg_to_rad(85), deg_to_rad(85))
			return
			
	# Mouse look for PC
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		if not is_hiding:
			player_body.rotate_y(-event.relative.x * 0.003)
			player_cam.rotate_x(-event.relative.y * 0.003)
			player_cam.rotation.x = clamp(player_cam.rotation.x, -deg_to_rad(85), deg_to_rad(85))
			
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_E:
			_on_interact_action()
		elif event.keycode == KEY_F:
			_toggle_flashlight()
		elif event.keycode == KEY_TAB:
			_toggle_inventory()

func _update_joystick(screen_pos: Vector2) -> void:
	var base_global = joystick_bg.global_position + Vector2(65, 65)
	var diff = screen_pos - base_global
	var dist = diff.length()
	if dist > joystick_radius:
		diff = diff.normalized() * joystick_radius
		
	joystick_vector = diff / joystick_radius
	# Update visual knob
	joystick_knob.position = Vector2(35, 35) + diff
	joystick_knob.queue_redraw()

# ------------------------------------------------------------------------------
# MAIN GAME LOOP & SAFETY COLLISION CLAMP
# ------------------------------------------------------------------------------
func _physics_process(delta: float) -> void:
	if not game_started or current_state != GameState.PLAYING:
		return
		
	# SAFETY CLAMP: Never allow player to fall below floor level!
	if player_body.global_position.y < 0.2:
		player_body.global_position.y = 1.2
		player_body.velocity.y = 0.0
		
	_process_player_movement(delta)
	_process_flashlight(delta)
	_process_interaction_ray()
	_process_monster_ai(delta)
	_check_chapter_triggers()

# ------------------------------------------------------------------------------
# PLAYER MOVEMENT (FULL 360 ANALOG + WASD)
# ------------------------------------------------------------------------------
func _process_player_movement(delta: float) -> void:
	if is_hiding:
		player_body.velocity = Vector3.ZERO
		return
		
	var move_dir = Vector3.ZERO
	# Keyboard WASD
	if Input.is_key_pressed(KEY_W):
		move_dir -= player_body.global_transform.basis.z
	if Input.is_key_pressed(KEY_S):
		move_dir += player_body.global_transform.basis.z
	if Input.is_key_pressed(KEY_A):
		move_dir -= player_body.global_transform.basis.x
	if Input.is_key_pressed(KEY_D):
		move_dir += player_body.global_transform.basis.x
		
	# Analog Mobile Virtual Joystick Vector
	if joystick_vector != Vector2.ZERO:
		move_dir -= player_body.global_transform.basis.z * (-joystick_vector.y)
		move_dir += player_body.global_transform.basis.x * joystick_vector.x
		
	move_dir.y = 0
	if move_dir.length() > 0.05:
		move_dir = move_dir.normalized()
	else:
		move_dir = Vector3.ZERO
		
	is_sprinting = Input.is_key_pressed(KEY_SHIFT) and move_dir != Vector3.ZERO and player_stamina > 0.0
	is_crouching = Input.is_key_pressed(KEY_CTRL)
	
	var target_speed = 3.8
	if is_sprinting:
		target_speed = 6.4
		player_stamina = max(0.0, player_stamina - 20.0 * delta)
		_emit_player_sound(20.0)
	else:
		player_stamina = min(max_stamina, player_stamina + 12.0 * delta)
		if move_dir != Vector3.ZERO:
			_emit_player_sound(7.0)
			
	if is_crouching:
		target_speed = 1.9
		player_cam.position.y = lerp(player_cam.position.y, 0.25, 8.0 * delta)
	else:
		player_cam.position.y = lerp(player_cam.position.y, 0.7, 8.0 * delta)
		
	stamina_bar.value = player_stamina
	health_bar.value = player_health
	
	player_body.velocity.x = move_dir.x * target_speed
	player_body.velocity.z = move_dir.z * target_speed
	player_body.move_and_slide()

func _emit_player_sound(noise_radius: float) -> void:
	var dist = monster_body.global_position.distance_to(player_body.global_position)
	if dist <= noise_radius and monster_state != MonsterState.CHASE:
		monster_state = MonsterState.INVESTIGATE
		monster_target_pos = player_body.global_position

# ------------------------------------------------------------------------------
# FLASHLIGHT
# ------------------------------------------------------------------------------
func _toggle_flashlight() -> void:
	flashlight_on = not flashlight_on
	player_flashlight.visible = flashlight_on
	_play_sfx_tone(800.0, 0.08, -5.0)

func _process_flashlight(delta: float) -> void:
	if flashlight_on:
		battery_level = max(0.0, battery_level - battery_drain_rate * delta)
		battery_bar.value = battery_level
		if battery_level <= 0.0:
			player_flashlight.visible = false
			flashlight_on = false
		elif player_flashlight.visible:
			var to_monster = monster_body.global_position - player_cam.global_position
			var forward = -player_cam.global_transform.basis.z
			if to_monster.length() < 24.0 and forward.dot(to_monster.normalized()) > 0.85:
				if monster_state != MonsterState.CHASE:
					monster_state = MonsterState.CHASE
					_play_sfx_tone(220.0, 0.6, 4.0)

# ------------------------------------------------------------------------------
# INTERACTION SYSTEM & GATE OPENING
# ------------------------------------------------------------------------------
func _process_interaction_ray() -> void:
	interact_prompt.text = ""
	if not player_interact_ray.is_colliding():
		return
		
	var collider = player_interact_ray.get_collider()
	if not collider:
		return
	var parent_node = collider.get_parent()
	if not parent_node:
		return
		
	if parent_node.has_meta("is_gate"):
		var is_open = parent_node.get_meta("is_open")
		if is_open:
			interact_prompt.text = "[E] Hospital Gate is OPEN (Walk through into Lobby)"
		else:
			interact_prompt.text = "[E] Push Open Hospital Iron Gates"
	elif parent_node.has_meta("is_door"):
		var door_name = parent_node.get_meta("door_name")
		var is_locked = parent_node.get_meta("is_locked")
		if is_locked:
			interact_prompt.text = "[E] " + door_name + " (Locked: " + str(parent_node.get_meta("key_required")) + ")"
		else:
			interact_prompt.text = "[E] Open / Close " + door_name
	elif parent_node.has_meta("is_collectible"):
		interact_prompt.text = "[E] Pick up " + str(parent_node.get_meta("display_name"))
	elif parent_node.has_meta("is_document"):
		interact_prompt.text = "[E] Read " + str(parent_node.get_meta("doc_title"))
	elif parent_node.has_meta("is_hiding_spot"):
		if is_hiding:
			interact_prompt.text = "[E] Exit " + str(parent_node.get_meta("spot_name"))
		else:
			interact_prompt.text = "[E] Hide in " + str(parent_node.get_meta("spot_name"))

func _on_interact_action() -> void:
	if is_hiding:
		_exit_hiding()
		return
		
	# Proximity check for Hospital Gate (GUARANTEED TO OPEN ON TOUCH!)
	var gate = get_node_or_null("World/Courtyard/Gate_HospitalEntrance")
	if gate and not gate.get_meta("is_open"):
		var dist_to_gate = (player_body.global_position - Vector3(0, 0, -16)).length()
		if dist_to_gate < 5.0:
			_open_hospital_gates(gate)
			return
			
	if not player_interact_ray.is_colliding():
		# Check proximity to any interactive items/doors
		for itm in interactive_items:
			if is_instance_valid(itm) and (player_body.global_position - itm.global_position).length() < 2.5:
				if itm.has_meta("is_collectible"):
					_handle_item_pickup(itm)
					return
				elif itm.has_meta("is_document"):
					_open_document(itm.get_meta("doc_title"), itm.get_meta("doc_text"))
					return
		return
		
	var collider = player_interact_ray.get_collider()
	if not collider:
		return
	var parent_node = collider.get_parent()
	if not parent_node:
		return
		
	# Hospital Iron Gate Interaction
	if parent_node.has_meta("is_gate"):
		_open_hospital_gates(parent_node)
	elif parent_node.has_meta("is_door"):
		_handle_door_interaction(parent_node)
	elif parent_node.has_meta("is_collectible"):
		_handle_item_pickup(parent_node)
	elif parent_node.has_meta("is_document"):
		_open_document(parent_node.get_meta("doc_title"), parent_node.get_meta("doc_text"))
	elif parent_node.has_meta("is_hiding_spot"):
		_enter_hiding(parent_node)

func _open_hospital_gates(gate_node: Node3D) -> void:
	var is_open = gate_node.get_meta("is_open")
	if is_open:
		return
	gate_node.set_meta("is_open", true)
	
	# Smoothly swing open left and right iron gate panels wide!
	if gate_panels.size() >= 2:
		var left_wing = gate_panels[0]
		var right_wing = gate_panels[1]
		var tween = create_tween()
		tween.set_parallel(true)
		tween.tween_property(left_wing, "rotation:y", deg_to_rad(115), 1.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(right_wing, "rotation:y", deg_to_rad(-115), 1.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		
	# Disable all collisions on the gate so the player walks straight into the lobby!
	for col in gate_node.find_children("*", "CollisionShape3D", true, false):
		col.set_deferred("disabled", true)
	for body in gate_node.find_children("*", "CollisionObject3D", true, false):
		body.collision_layer = 0
		body.collision_mask = 0
		
	_play_sfx_tone(180.0, 1.2, 5.0) # Heavy iron creaking sound
	interact_prompt.text = "Hospital Gates Opened! Walk inside into the Reception Lobby."
	
	# Advance Chapter to Chapter 2
	chapter_label.text = "Chapter 2: The Empty Hospital"
	objective_label.text = "Objective: Search reception desk for Master Keycard."


func _handle_door_interaction(door_node: Node3D) -> void:
	var is_locked = door_node.get_meta("is_locked")
	var key_req = str(door_node.get_meta("key_required"))
	if is_locked:
		if key_req == "KEYPAD_CODE":
			current_state = GameState.KEYPAD
			keypad_panel.visible = true
			keypad_buffer = ""
			keypad_display.text = "----"
			return
		elif key_req == "PUZZLE_EXIT":
			if _has_item(ITEM_FUSE) and _has_item(ITEM_CHEM_A) and _has_item(ITEM_CHEM_B):
				door_node.set_meta("is_locked", false)
				_refresh_door_light(door_node)
				_play_sfx_tone(900.0, 0.5, 0.0)
				_trigger_ending()
			else:
				interact_prompt.text = "Exit needs: High Voltage Fuse + Chemical A + Chemical B"
				_play_sfx_tone(140.0, 0.35, 0.0)
				return
		elif _has_item(key_req):
			door_node.set_meta("is_locked", false)
			_refresh_door_light(door_node)
			interact_prompt.text = "Unlocked with " + key_req + "!"
			_play_sfx_tone(620.0, 0.25, 0.0)
		else:
			interact_prompt.text = "Gate is locked! Requires: " + key_req
			_play_sfx_tone(140.0, 0.35, 0.0)
			return
	var is_open = door_node.get_meta("is_open")
	if is_open and (player_body.global_position - door_node.global_position).length() < 1.8:
		return # don't close the gate on top of the player
	door_node.set_meta("is_open", not is_open)
	var ang = 0.0 if is_open else 105.0
	var wl: Node3D = door_node.get_meta("wing_l")
	var wr: Node3D = door_node.get_meta("wing_r")
	var tween = create_tween()
	tween.set_parallel(true)
	tween.tween_property(wl, "rotation:y", deg_to_rad(ang), 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(wr, "rotation:y", deg_to_rad(-ang), 0.9).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	var bc: CollisionShape3D = door_node.get_meta("blocker_col")
	bc.set_deferred("disabled", not is_open)
	_play_sfx_tone(160.0, 0.6, 3.0)

func _handle_item_pickup(item_node: Node3D) -> void:
	var item_id = str(item_node.get_meta("item_id"))
	var display_name = str(item_node.get_meta("display_name"))
	
	if item_id == ITEM_BATTERY:
		battery_level = 100.0
		battery_bar.value = 100.0
	elif item_id == ITEM_MEDKIT:
		player_health = min(max_health, player_health + 40.0)
		blood_vignette.color = Color(0.65, 0.0, 0.0, (100.0 - player_health) / 100.0)
	else:
		_add_inventory_item(item_id, display_name)
		
	_play_sfx_tone(900.0, 0.15, 0.0)
	interactive_items.erase(item_node)
	item_node.queue_free()

func _enter_hiding(spot_node: Node3D) -> void:
	is_hiding = true
	player_body.global_position = spot_node.global_position + Vector3(0, 0.5, 0)
	if monster_state == MonsterState.CHASE:
		monster_state = MonsterState.SEARCH
		monster_search_timer = 9.0

func _exit_hiding() -> void:
	if not is_hiding:
		return
	is_hiding = false
	player_body.global_position += -player_body.global_transform.basis.z * 1.8

# ------------------------------------------------------------------------------
# MONSTER AI
# ------------------------------------------------------------------------------
func _process_monster_ai(delta: float) -> void:
	var dist_to_player = monster_body.global_position.distance_to(player_body.global_position)
	
	match monster_state:
		MonsterState.PATROL:
			monster_speed = 2.4
			var target = monster_patrol_points[monster_patrol_index]
			_move_monster(target, delta)
			if monster_body.global_position.distance_to(target) < 2.0:
				monster_patrol_index = (monster_patrol_index + 1) % monster_patrol_points.size()
			if not is_hiding and dist_to_player < monster_detection_range:
				monster_state = MonsterState.CHASE
				_play_sfx_tone(180.0, 0.8, 5.0)
				
		MonsterState.INVESTIGATE:
			monster_speed = 3.2
			_move_monster(monster_target_pos, delta)
			if monster_body.global_position.distance_to(monster_target_pos) < 2.5:
				monster_state = MonsterState.SEARCH
				monster_search_timer = 6.0
				
		MonsterState.CHASE:
			monster_speed = 5.6
			if not is_hiding:
				monster_target_pos = player_body.global_position
			_move_monster(monster_target_pos, delta)
			
			if dist_to_player < 1.8 and not is_hiding:
				player_health -= 45.0 * delta
				blood_vignette.color = Color(0.7, 0.0, 0.0, (100.0 - player_health) / 100.0)
				_play_sfx_tone(120.0, 0.25, 6.0)
				if player_health <= 0.0:
					current_state = GameState.DEAD
					death_screen.visible = true
			elif is_hiding and dist_to_player < 3.0:
				monster_state = MonsterState.SEARCH
				monster_search_timer = 7.0
				
		MonsterState.SEARCH:
			monster_speed = 1.8
			monster_search_timer -= delta
			if monster_search_timer <= 0.0:
				monster_state = MonsterState.PATROL

func _door_z(z: float) -> float:
	return -48.0 - 16.0 * round((-z - 48.0) / 16.0)

func _nav_point(from: Vector3, target: Vector3) -> Vector3:
	var f_w: bool = abs(from.x) > 12.2 and from.z > -37.0 and from.z < -19.0
	var t_w: bool = abs(target.x) > 12.2 and target.z > -37.0 and target.z < -19.0
	if f_w or t_w:
		if f_w and t_w and sign(from.x) == sign(target.x):
			return target
		if f_w:
			if abs(from.z + 28.0) > 1.0:
				return Vector3(from.x, from.y, -28.0)
			return Vector3(sign(from.x) * 9.0, from.y, -28.0)
		if abs(from.z + 28.0) > 1.5 and abs(from.x) < 12.0:
			return Vector3(sign(target.x) * 9.0, from.y, -28.0)
		return Vector3(target.x, from.y, -28.0)
	if from.z > -42.0 or from.z < -168.0 or target.z > -42.0 or target.z < -168.0:
		return target
	var f_room = abs(from.x) > 4.3
	var t_room = abs(target.x) > 4.3
	var fz = _door_z(from.z)
	var tz = _door_z(target.z)
	if f_room:
		if t_room and fz == tz and sign(from.x) == sign(target.x):
			return target
		if abs(from.z - fz) > 1.0:
			return Vector3(from.x, from.y, fz)
		return Vector3(0.0, from.y, fz)
	if t_room:
		if abs(from.z - tz) > 1.0:
			return Vector3(clamp(from.x, -3.0, 3.0), from.y, tz)
	return target

func _move_monster(target: Vector3, delta: float) -> void:
	var wp = _nav_point(monster_body.global_position, target)
	var dir = (wp - monster_body.global_position)
	dir.y = 0
	if dir.length() > 0.1:
		dir = dir.normalized()
		monster_body.look_at(monster_body.global_position - dir, Vector3.UP)
		monster_body.velocity = dir * monster_speed
		monster_body.move_and_slide()

# ------------------------------------------------------------------------------
# INVENTORY
# ------------------------------------------------------------------------------
func _add_inventory_item(item_id: String, item_name: String) -> void:
	if inventory.size() >= max_inventory_slots:
		interact_prompt.text = "Inventory Full!"
		return
	inventory.append({"id": item_id, "name": item_name})
	_refresh_inventory_grid()

func _has_item(item_id: String) -> bool:
	for item in inventory:
		if item["id"] == item_id:
			return true
	return false

func _toggle_inventory() -> void:
	if current_state == GameState.INVENTORY:
		inventory_panel.visible = false
		current_state = GameState.PLAYING
	elif current_state == GameState.PLAYING:
		inventory_panel.visible = true
		current_state = GameState.INVENTORY
		_refresh_inventory_grid()

func _refresh_inventory_grid() -> void:
	for child in inventory_grid.get_children():
		child.queue_free()
	for i in range(inventory.size()):
		var item = inventory[i]
		var btn = Button.new()
		btn.text = item["name"]
		btn.custom_minimum_size = Vector2(125, 80)
		btn.pressed.connect(func(): _toggle_inventory())
		inventory_grid.add_child(btn)

func _open_document(title: String, text: String) -> void:
	current_state = GameState.DOCUMENT
	document_content.text = "[b]" + title + "[/b]\n\n" + text
	document_panel.visible = true

# ------------------------------------------------------------------------------
# CHAPTERS
# ------------------------------------------------------------------------------
func _check_chapter_triggers() -> void:
	var p_pos = player_body.global_position
	if current_chapter == Chapter.CH1_ARRIVAL and p_pos.z < -18.0:
		current_chapter = Chapter.CH2_EMPTY_HOSPITAL
		chapter_label.text = "Chapter 2: The Empty Hospital"
		objective_label.text = "Find the Blue Keycard in the Lobby."
		_play_sfx_tone(100.0, 0.8, 6.0)
	elif current_chapter == Chapter.CH2_EMPTY_HOSPITAL and _has_item(ITEM_CARD_BLUE):
		current_chapter = Chapter.CH3_WATCHING
		chapter_label.text = "Chapter 3: Something Is Watching"
		objective_label.text = "Unlock the Corridor Door and investigate."

func _toggle_sprint() -> void:
	is_sprinting = not is_sprinting

func _toggle_crouch() -> void:
	is_crouching = not is_crouching


# ------------------------------------------------------------------------------
# HOSPITAL DETAIL: connectors, trims, ceiling lamps, pipes, stains, props
# ------------------------------------------------------------------------------
var _pm_cache: Dictionary = {}

func _pm(key: String, col: Color, rough: float, metal: float = 0.0) -> StandardMaterial3D:
	if _pm_cache.has(key):
		return _pm_cache[key]
	var m = StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	_pm_cache[key] = m
	return m

func _lamp_mat(on: bool) -> StandardMaterial3D:
	var key = "lamp_on" if on else "lamp_off"
	if _pm_cache.has(key):
		return _pm_cache[key]
	var m = StandardMaterial3D.new()
	if on:
		m.albedo_color = Color(0.9, 0.95, 1.0)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		m.albedo_color = Color(0.12, 0.12, 0.13)
		m.roughness = 0.8
	_pm_cache[key] = m
	return m

func _create_cyl(parent: Node, pos: Vector3, radius: float, height: float, mat: Material, rot: Vector3 = Vector3.ZERO, segs: int = 8) -> MeshInstance3D:
	var mi = MeshInstance3D.new()
	var c = CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius
	c.height = height
	c.radial_segments = segs
	c.rings = 1
	mi.mesh = c
	mi.position = pos
	mi.rotation_degrees = rot
	mi.material_override = mat
	parent.add_child(mi)
	return mi

func _create_connector_x(c: Vector3, tile_mat: Material, wall_mat: Material) -> void:
	_create_box(map_root, c + Vector3(0, -0.05, 0), Vector3(4.2, 0.1, 3.4), tile_mat)
	_create_box_collider(map_root, c + Vector3(0, 5.15, 0), Vector3(4.2, 0.3, 3.4), wall_mat)
	_create_box_collider(map_root, c + Vector3(0, 2.5, 1.95), Vector3(4.2, 5, 0.5), wall_mat)
	_create_box_collider(map_root, c + Vector3(0, 2.5, -1.95), Vector3(4.2, 5, 0.5), wall_mat)
	_create_box(map_root, c + Vector3(0, 4.9, 0), Vector3(1.4, 0.06, 0.3), _lamp_mat(true))

func _create_connector_z(c: Vector3, tile_mat: Material, wall_mat: Material) -> void:
	_create_box(map_root, c + Vector3(0, -0.05, 0), Vector3(3.4, 0.1, 2.2), tile_mat)
	_create_box_collider(map_root, c + Vector3(0, 5.15, 0), Vector3(3.4, 0.3, 2.2), wall_mat)
	_create_box_collider(map_root, c + Vector3(1.95, 2.5, 0), Vector3(0.5, 5, 2.2), wall_mat)
	_create_box_collider(map_root, c + Vector3(-1.95, 2.5, 0), Vector3(0.5, 5, 2.2), wall_mat)

func _trim_wall(parent: Node3D, fixed: float, along_z: bool, length: float, gaps: Array) -> void:
	var sorted = gaps.duplicate()
	sorted.sort()
	var cur: float = -length / 2.0 + 0.5
	var end: float = length / 2.0 - 0.5
	for g in sorted:
		var a: float = g - 1.7
		if a > cur + 0.05:
			_trim_seg(parent, fixed, along_z, cur, a)
		cur = g + 1.7
	if end > cur + 0.05:
		_trim_seg(parent, fixed, along_z, cur, end)

func _trim_seg(parent: Node3D, fixed: float, along_z: bool, a: float, b: float) -> void:
	var seg_len = b - a
	var mid = (a + b) / 2.0
	var band = _get_wood_mat()
	var base = _pm("base", Color(0.04, 0.04, 0.045), 0.7)
	var rail = _pm("rail", Color(0.28, 0.2, 0.14), 0.6)
	var sgn = 1.0 if fixed > 0.0 else -1.0
	var off = 0.035 * sgn * -1.0
	if along_z:
		_create_box(parent, Vector3(fixed, 0.55, mid), Vector3(0.06, 1.1, seg_len), band)
		_create_box(parent, Vector3(fixed + off * 1.5, 0.11, mid), Vector3(0.1, 0.22, seg_len), base)
		_create_box(parent, Vector3(fixed + off * 1.5, 1.1, mid), Vector3(0.1, 0.07, seg_len), rail)
	else:
		_create_box(parent, Vector3(mid, 0.55, fixed), Vector3(seg_len, 1.1, 0.06), band)
		_create_box(parent, Vector3(mid, 0.11, fixed + off * 1.5), Vector3(seg_len, 0.22, 0.1), base)
		_create_box(parent, Vector3(mid, 1.1, fixed + off * 1.5), Vector3(seg_len, 0.07, 0.1), rail)

func _detail_room(parent: Node3D, size: Vector3, front_door: bool, back_door: bool, gap_l: Array, gap_r: Array, open_ends: bool = false) -> void:
	var half_x = size.x / 2.0
	var half_z = size.z / 2.0
	var rng = RandomNumberGenerator.new()
	rng.seed = int(parent.position.x * 31.0 + parent.position.z * 17.0) + 7
	# wall trims (wainscot + baseboard + handrail)
	_trim_wall(parent, -half_x + 0.28, true, size.z, gap_l)
	_trim_wall(parent, half_x - 0.28, true, size.z, gap_r)
	if not open_ends:
		_trim_wall(parent, half_z - 0.28, false, size.x, [0.0] if front_door else [])
		_trim_wall(parent, -half_z + 0.28, false, size.x, [0.0] if back_door else [])
	# ceiling lamps (some dead)
	var n = max(1, int(size.z / 7.0))
	for i in range(n):
		var z = -half_z + (i + 0.5) * size.z / float(n)
		var m = _lamp_mat(rng.randf() > 0.3)
		_create_box(parent, Vector3(0, size.y - 0.05, z), Vector3(1.8, 0.08, 0.35), m)
	# ceiling pipes
	var iron = _get_iron_mat()
	for sx in [-1.0, 1.0]:
		_create_cyl(parent, Vector3(sx * (half_x - 0.9), size.y - 0.35, 0), 0.1, size.z - 1.0, iron, Vector3(90, 0, 0))
	# floor stains / puddles
	var stain = _pm("stain", Color(0.09, 0.02, 0.02), 0.12)
	var count = int(size.x * size.z / 70.0) + 1
	for i in range(count):
		var r = rng.randf_range(0.4, 1.3)
		var st = _create_cyl(parent, Vector3(rng.randf_range(-half_x + 2.0, half_x - 2.0), 0.008, rng.randf_range(-half_z + 2.0, half_z - 2.0)), r, 0.004, stain, Vector3.ZERO, 10)
		st.scale = Vector3(1.0, 1.0, rng.randf_range(0.5, 1.4))
		st.rotation_degrees.y = rng.randf() * 180.0
	# scattered paper debris
	var paper = _pm("paper", Color(0.75, 0.75, 0.7), 0.9)
	for i in range(3):
		var p = _create_box(parent, Vector3(rng.randf_range(-half_x + 1.5, half_x - 1.5), 0.012, rng.randf_range(-half_z + 1.5, half_z - 1.5)), Vector3(0.3, 0.006, 0.21), paper)
		p.rotation_degrees.y = rng.randf() * 180.0
	_decorate_extra(parent, size, gap_l, gap_r, rng)

func _create_wall_sign(parent: Node3D, pos: Vector3, text: String, rot_y: float, col: Color = Color(0.85, 0.95, 0.9)) -> void:
	var back = _create_box(parent, pos, Vector3(2.4, 0.55, 0.05), _pm("signback", Color(0.05, 0.12, 0.1), 0.6))
	back.rotation_degrees.y = rot_y
	var lbl = Label3D.new()
	lbl.text = text
	lbl.font_size = 56
	lbl.pixel_size = 0.0075
	lbl.modulate = col
	lbl.outline_size = 6
	lbl.shaded = false
	lbl.double_sided = false
	lbl.position = pos
	lbl.rotation_degrees.y = rot_y
	lbl.translate_object_local(Vector3(0, 0, 0.04))
	parent.add_child(lbl)

func _create_chair(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var m = _pm("chair", Color(0.15, 0.24, 0.34), 0.6)
	var metal = _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3)
	_create_box(root, Vector3(0, 0.45, 0), Vector3(0.5, 0.06, 0.5), m)
	_create_box(root, Vector3(0, 0.78, -0.22), Vector3(0.5, 0.55, 0.06), m)
	for lx in [-0.2, 0.2]:
		for lz in [-0.2, 0.2]:
			_create_box(root, Vector3(lx, 0.22, lz), Vector3(0.04, 0.44, 0.04), metal)

func _create_wheelchair(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var m = _pm("plastic", Color(0.09, 0.09, 0.1), 0.45)
	var metal = _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3)
	_create_box(root, Vector3(0, 0.5, 0), Vector3(0.46, 0.05, 0.46), m)
	_create_box(root, Vector3(0, 0.85, -0.22), Vector3(0.46, 0.7, 0.05), m)
	_create_box(root, Vector3(-0.25, 0.68, 0), Vector3(0.04, 0.04, 0.4), metal)
	_create_box(root, Vector3(0.25, 0.68, 0), Vector3(0.04, 0.04, 0.4), metal)
	_create_cyl(root, Vector3(-0.3, 0.32, -0.08), 0.32, 0.04, m, Vector3(0, 0, 90), 14)
	_create_cyl(root, Vector3(0.3, 0.32, -0.08), 0.32, 0.04, m, Vector3(0, 0, 90), 14)
	_create_cyl(root, Vector3(-0.2, 0.08, 0.3), 0.08, 0.03, m, Vector3(0, 0, 90), 8)
	_create_cyl(root, Vector3(0.2, 0.08, 0.3), 0.08, 0.03, m, Vector3(0, 0, 90), 8)
	_create_box(root, Vector3(0, 1.22, -0.27), Vector3(0.5, 0.04, 0.05), metal)

func _create_iv_stand(parent: Node3D, pos: Vector3) -> void:
	var root = Node3D.new()
	root.position = pos
	parent.add_child(root)
	var metal = _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3)
	_create_cyl(root, Vector3(0, 1.0, 0), 0.015, 2.0, metal, Vector3.ZERO, 6)
	_create_box(root, Vector3(0, 0.04, 0), Vector3(0.55, 0.03, 0.05), metal)
	_create_box(root, Vector3(0, 0.04, 0), Vector3(0.05, 0.03, 0.55), metal)
	_create_box(root, Vector3(0.1, 2.0, 0), Vector3(0.24, 0.02, 0.02), metal)
	_create_box(root, Vector3(0.18, 1.82, 0), Vector3(0.14, 0.26, 0.05), _pm("bag", Color(0.65, 0.75, 0.68), 0.3))

func _create_curtain(parent: Node3D, pos: Vector3, w: float, rot_y: float) -> void:
	var c = _create_box(parent, pos, Vector3(w, 2.1, 0.05), _pm("cloth", Color(0.5, 0.55, 0.52), 0.95))
	c.rotation_degrees.y = rot_y
	var r = _create_box(parent, pos + Vector3(0, 1.08, 0), Vector3(w, 0.04, 0.06), _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3))
	r.rotation_degrees.y = rot_y

func _create_trolley(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var metal = _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3)
	_create_box(root, Vector3(0, 0.9, 0), Vector3(0.9, 0.04, 0.5), metal)
	_create_box(root, Vector3(0, 0.4, 0), Vector3(0.9, 0.03, 0.5), metal)
	for lx in [-0.42, 0.42]:
		for lz in [-0.22, 0.22]:
			_create_box(root, Vector3(lx, 0.45, lz), Vector3(0.03, 0.9, 0.03), metal)
	_create_box(root, Vector3(-0.2, 0.96, 0), Vector3(0.3, 0.06, 0.2), _pm("cloth", Color(0.5, 0.55, 0.52), 0.95))
	_create_box(root, Vector3(0.2, 0.93, 0), Vector3(0.25, 0.02, 0.18), _pm("stain", Color(0.09, 0.02, 0.02), 0.12))

func _add_hospital_props(reception: Node3D, corridor: Node3D, ward_a: Node3D, ward_b: Node3D, op_theatre: Node3D, lab: Node3D, sec_room: Node3D, basement: Node3D) -> void:
	# Reception waiting area
	for z in [-6.0, -3.5, -1.0, 1.5, 4.0]:
		_create_chair(reception, Vector3(-11.1, 0, z), 90.0)
	_create_wall_sign(reception, Vector3(-6.0, 3.3, -11.7), "RECEPTION", 0.0)
	_create_wall_sign(reception, Vector3(6.0, 3.3, -11.7), "EMERGENCY  ->", 0.0, Color(1.0, 0.35, 0.3))
	# Corridor signs + props
	_create_wall_sign(corridor, Vector3(-3.7, 4.3, 10.0), "WARD A", 90.0)
	_create_wall_sign(corridor, Vector3(3.7, 4.3, 10.0), "OPERATION THEATRE", -90.0, Color(1.0, 0.45, 0.4))
	_create_wall_sign(corridor, Vector3(-3.7, 4.3, -10.0), "WARD B", 90.0)
	_create_wall_sign(corridor, Vector3(3.7, 4.3, -10.0), "LABORATORY", -90.0, Color(0.5, 1.0, 0.7))
	_create_wheelchair(corridor, Vector3(2.4, 0, 3.0), 200.0)
	_create_trolley(corridor, Vector3(-2.6, 0, -4.0), 80.0)
	_create_iv_stand(corridor, Vector3(2.9, 0, -14.0))
	# Wards
	for w in [ward_a, ward_b]:
		_create_curtain(w, Vector3(-3.0, 1.05, 2.2), 3.4, 0.0)
		_create_curtain(w, Vector3(-3.0, 1.05, -2.2), 3.4, 0.0)
		_create_iv_stand(w, Vector3(-1.4, 0, 0.8))
		_create_hospital_bed_detailed(w, Vector3(-3.0, 0, 5.5))
		_create_chair(w, Vector3(-6.0, 0, -5.0), 40.0)
	# Surgery + lab
	_create_trolley(op_theatre, Vector3(3.0, 0, 2.5), 20.0)
	_create_trolley(op_theatre, Vector3(-3.5, 0, -3.0), 100.0)
	_create_iv_stand(op_theatre, Vector3(1.6, 0, 1.0))
	_create_trolley(lab, Vector3(-3.5, 0, 3.0), 60.0)
	_create_chair(lab, Vector3(-2.5, 0, -2.5), 150.0)
	_create_wall_sign(sec_room, Vector3(5.0, 3.4, 7.7), "SECURITY", 180.0, Color(0.5, 0.85, 1.0))
	_create_wall_sign(basement, Vector3(6.0, 3.4, 11.7), "BASEMENT - POWER", 180.0, Color(1.0, 0.7, 0.3))
	_create_chandelier(reception, Vector3(0, 6.0, 0))
	_create_curved_desk(reception, Vector3(3.0, 0, -2.0), 3.6, 140.0)
	_create_stool(corridor, Vector3(-2.6, 0, 12.0))
	_create_stool(corridor, Vector3(2.5, 0, -8.0))
	_create_wire_cage(basement, Vector3(-7.5, 0, 6.0), 4.0, 2.6, 90.0)
	_create_wire_cage(basement, Vector3(7.5, 0, -4.0), 4.0, 2.6, 90.0)
	_create_wire_cage(sec_room, Vector3(-7.5, 0, -4.0), 4.0, 2.6, 90.0)


# ------------------------------------------------------------------------------
# v3: ASYLUM LOOK (wood wainscot, windows + moonbeams, blood, chandelier, cages)
# ------------------------------------------------------------------------------
func _make_wood_texture() -> Texture2D:
	var size = 64
	var img = Image.create(size, size, true, Image.FORMAT_RGB8)
	var rng = RandomNumberGenerator.new()
	rng.seed = 99
	var tones = [0.9, 1.05, 0.8, 1.0]
	for x in range(size):
		var plank = int(x / 16)
		var streak = rng.randf_range(-0.05, 0.05)
		for y in range(size):
			var v = tones[plank % 4] + streak + rng.randf_range(-0.04, 0.04)
			if x % 16 < 1:
				v = 0.25
			img.set_pixel(x, y, Color(0.34 * v, 0.2 * v, 0.1 * v))
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)

func _get_wood_mat() -> StandardMaterial3D:
	if _pm_cache.has("wood"):
		return _pm_cache["wood"]
	var m = StandardMaterial3D.new()
	m.albedo_texture = _make_wood_texture()
	m.albedo_color = Color(1.1, 1.0, 0.95)
	m.roughness = 0.75
	m.uv1_scale = Vector3(0.8, 0.8, 0.8)
	_pm_cache["wood"] = m
	return m

func _additive_mat(col: Color) -> StandardMaterial3D:
	var key = "add_%s" % col.to_html()
	if _pm_cache.has(key):
		return _pm_cache[key]
	var m = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	m.albedo_color = col
	_pm_cache[key] = m
	return m

func _add_window(parent: Node3D, x_in: float, z: float, facing: float) -> void:
	var frame = _pm("frame", Color(0.07, 0.05, 0.04), 0.8)
	var glass = _additive_mat(Color(0.35, 0.47, 0.7, 0.55))
	_create_box(parent, Vector3(x_in + facing * 0.02, 2.5, z), Vector3(0.03, 1.8, 1.1), glass)
	_create_box(parent, Vector3(x_in + facing * 0.04, 2.5, z), Vector3(0.05, 1.9, 0.07), frame)
	_create_box(parent, Vector3(x_in + facing * 0.04, 2.5, z - 0.55), Vector3(0.07, 1.9, 0.07), frame)
	_create_box(parent, Vector3(x_in + facing * 0.04, 2.5, z + 0.55), Vector3(0.07, 1.9, 0.07), frame)
	_create_box(parent, Vector3(x_in + facing * 0.04, 3.45, z), Vector3(0.07, 0.07, 1.2), frame)
	_create_box(parent, Vector3(x_in + facing * 0.04, 1.55, z), Vector3(0.07, 0.07, 1.2), frame)
	_create_box(parent, Vector3(x_in + facing * 0.04, 2.5, z), Vector3(0.06, 0.05, 1.1), frame)
	# moonbeam + light patch on the floor
	if QUALITY_HIGH:
		var beam = _create_box(parent, Vector3(x_in + facing * 1.6, 1.85, z), Vector3(3.4, 0.7, 1.0), _additive_mat(Color(0.5, 0.62, 0.85, 0.07)))
		beam.rotation_degrees.z = -facing * 24.0
	_create_box(parent, Vector3(x_in + facing * 3.0, 0.012, z), Vector3(2.4, 0.003, 1.1), _additive_mat(Color(0.5, 0.62, 0.85, 0.16)))

func _wall_splatter(parent: Node3D, x_in: float, z: float, y: float, facing: float, rng: RandomNumberGenerator) -> void:
	var blood = _pm("blood", Color(0.32, 0.0, 0.01), 0.25)
	for k in range(7):
		var d = _create_cyl(parent, Vector3(x_in + facing * 0.012, y + rng.randf_range(-0.5, 0.5), z + rng.randf_range(-0.7, 0.7)), rng.randf_range(0.05, 0.28), 0.004, blood, Vector3(0, 0, 90), 8)
		d.scale = Vector3(1.0, 1.0, rng.randf_range(0.6, 1.5))
	for k in range(4):
		var h = rng.randf_range(0.3, 1.3)
		_create_box(parent, Vector3(x_in + facing * 0.012, y - 0.2 - h / 2.0, z + rng.randf_range(-0.6, 0.6)), Vector3(0.006, h, 0.03), blood)

func _create_picture(parent: Node3D, x_in: float, z: float, facing: float) -> void:
	_create_box(parent, Vector3(x_in + facing * 0.04, 2.1, z), Vector3(0.06, 0.85, 1.25), _pm("frame", Color(0.07, 0.05, 0.04), 0.8))
	_create_box(parent, Vector3(x_in + facing * 0.075, 2.1, z), Vector3(0.02, 0.7, 1.08), _pm("canvas", Color(0.1, 0.14, 0.14), 0.9))

func _decorate_extra(parent: Node3D, size: Vector3, gap_l: Array, gap_r: Array, rng: RandomNumberGenerator) -> void:
	var half_x = size.x / 2.0
	var half_z = size.z / 2.0
	var pname = String(parent.name)
	var dark_room = pname.contains("Basement") or pname.contains("Security") or pname.contains("Theatre") or pname.contains("Lab")
	# ceiling beams (arched-roof feel)
	var n = max(1, int(size.z / 7.0))
	for i in range(1, n):
		var bz = -half_z + i * size.z / float(n)
		_create_box(parent, Vector3(0, size.y - 0.22, bz), Vector3(size.x - 0.5, 0.4, 0.45), _pm("beam", Color(0.08, 0.06, 0.05), 0.8))
	for side in [-1.0, 1.0]:
		var gaps: Array = gap_l if side < 0.0 else gap_r
		var x_in = side * (half_x - 0.25) * 1.0
		var facing = -side
		# windows with moonbeams (not in underground rooms)
		if not dark_room:
			for zf in [-0.4, 0.0, 0.4]:
				var wz = zf * size.z
				var ok = true
				for g in gaps:
					if abs(wz - g) < 2.6:
						ok = false
				if ok:
					_add_window(parent, x_in, wz, facing)
		if gaps.is_empty():
			_create_picture(parent, x_in, -size.z * 0.25 + rng.randf_range(-1.0, 1.0), facing)
			if rng.randf() > 0.4:
				_wall_splatter(parent, x_in, size.z * 0.2 + rng.randf_range(-1.5, 1.5), rng.randf_range(1.6, 2.3), facing, rng)
	# floor blood trail
	var blood = _pm("blood", Color(0.32, 0.0, 0.01), 0.25)
	if rng.randf() > 0.3:
		var sx = rng.randf_range(-half_x + 2.0, half_x - 2.0)
		var sz = rng.randf_range(-half_z + 2.0, half_z - 2.0)
		for k in range(6):
			var t = _create_cyl(parent, Vector3(sx + k * 0.35, 0.011, sz + k * 0.5), rng.randf_range(0.1, 0.3), 0.004, blood, Vector3.ZERO, 8)
			t.scale = Vector3(1.0, 1.0, rng.randf_range(0.5, 1.6))
	# red EXIT signs at corridor ends
	if pname.contains("CorridorCap"):
		var red = StandardMaterial3D.new()
		red.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		red.albedo_color = Color(1.0, 0.08, 0.05)
		_create_box(parent, Vector3(0, 4.3, -half_z + 0.28), Vector3(0.7, 0.22, 0.05), red)
		var b = _create_box(parent, Vector3(0, 4.3, half_z - 0.28), Vector3(0.7, 0.22, 0.05), red)

func _create_chandelier(parent: Node3D, pos: Vector3) -> void:
	var root = Node3D.new()
	root.position = pos
	parent.add_child(root)
	var iron = _get_iron_mat()
	var bulb = StandardMaterial3D.new()
	bulb.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bulb.albedo_color = Color(1.0, 0.85, 0.5)
	_create_cyl(root, Vector3(0, -0.6, 0), 0.015, 1.2, iron, Vector3.ZERO, 6)
	_create_cyl(root, Vector3(0, -1.3, 0), 0.7, 0.04, iron, Vector3.ZERO, 16)
	for k in range(6):
		var a = TAU * k / 6.0
		var m = MeshInstance3D.new()
		var sp = SphereMesh.new()
		sp.radius = 0.14
		sp.height = 0.28
		sp.radial_segments = 8
		sp.rings = 4
		m.mesh = sp
		m.position = Vector3(cos(a) * 0.7, -1.4, sin(a) * 0.7)
		m.material_override = bulb
		root.add_child(m)
	var l = OmniLight3D.new()
	l.position = Vector3(0, -1.5, 0)
	l.light_color = Color(1.0, 0.8, 0.5)
	l.light_energy = 2.6
	l.omni_range = 12.0
	root.add_child(l)
	flicker_lights.append({"node": l, "base": 2.6, "speed": 9.0, "phase": 3.0})

func _create_curved_desk(parent: Node3D, center: Vector3, r: float, span: float) -> void:
	var wood = _get_wood_mat()
	var top = _pm("desktop", Color(0.1, 0.07, 0.05), 0.5)
	var seg = 7
	var da = deg_to_rad(span) / float(seg)
	for i in range(seg):
		var a = -deg_to_rad(span) / 2.0 + da * (i + 0.5)
		var chord = 2.0 * r * sin(da / 2.0) + 0.12
		var p = center + Vector3(cos(a) * r, 0.55, sin(a) * r)
		var body = _create_box_collider(parent, p, Vector3(0.7, 1.1, chord), wood)
		body.rotation_degrees.y = -rad_to_deg(a)
		var slab = _create_box(parent, center + Vector3(cos(a) * r, 1.13, sin(a) * r), Vector3(0.95, 0.06, chord), top)
		slab.rotation_degrees.y = -rad_to_deg(a)

func _create_stool(parent: Node3D, pos: Vector3) -> void:
	var wood = _get_wood_mat()
	_create_cyl(parent, pos + Vector3(0, 0.6, 0), 0.19, 0.05, wood, Vector3.ZERO, 10)
	for k in range(3):
		var a = TAU * k / 3.0
		_create_cyl(parent, pos + Vector3(cos(a) * 0.14, 0.3, sin(a) * 0.14), 0.02, 0.6, wood, Vector3(sin(a) * 8.0, 0, -cos(a) * 8.0), 5)

func _create_wire_cage(parent: Node3D, pos: Vector3, w: float, h: float, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var iron = _pm("cage", Color(0.06, 0.06, 0.06), 0.6, 0.2)
	_create_box(root, Vector3(0, h - 0.03, 0), Vector3(w, 0.06, 0.06), iron)
	_create_box(root, Vector3(0, 0.03, 0), Vector3(w, 0.06, 0.06), iron)
	_create_box(root, Vector3(-w / 2.0, h / 2.0, 0), Vector3(0.07, h, 0.07), iron)
	_create_box(root, Vector3(w / 2.0, h / 2.0, 0), Vector3(0.07, h, 0.07), iron)
	for k in range(1, 8):
		_create_box(root, Vector3(-w / 2.0 + k * w / 8.0, h / 2.0, 0), Vector3(0.02, h, 0.02), iron)
	for k in range(1, 6):
		_create_box(root, Vector3(0, k * h / 6.0, 0), Vector3(w, 0.02, 0.02), iron)


# ------------------------------------------------------------------------------
# v4: ROOM CONTENT (16 rooms), LOOT, HUB PROPS, ENDING
# ------------------------------------------------------------------------------
func _trigger_ending() -> void:
	await get_tree().create_timer(2.5).timeout
	current_state = GameState.ENDING
	ending_screen.visible = true

func _create_table(parent: Node3D, pos: Vector3) -> void:
	var wood = _get_wood_mat()
	_create_box(parent, pos + Vector3(0, 0.78, 0), Vector3(1.0, 0.06, 0.6), wood)
	for lx in [-0.45, 0.45]:
		for lz in [-0.25, 0.25]:
			_create_box(parent, pos + Vector3(lx, 0.38, lz), Vector3(0.06, 0.76, 0.06), wood)

func _create_desk(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var wood = _get_wood_mat()
	_create_box_collider(root, Vector3(0, 0.75, 0), Vector3(1.6, 0.06, 0.8), wood)
	_create_box(root, Vector3(-0.75, 0.37, 0), Vector3(0.06, 0.74, 0.7), wood)
	_create_box(root, Vector3(0.75, 0.37, 0), Vector3(0.06, 0.74, 0.7), wood)
	_create_chair(root, Vector3(0, 0, 0.9), 180.0)

func _create_shelf(parent: Node3D, pos: Vector3, rot_y: float, w: float = 2.0) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var metal = _pm("shelf", Color(0.3, 0.32, 0.32), 0.55, 0.2)
	var paper = _pm("carton", Color(0.55, 0.45, 0.32), 0.9)
	_create_box_collider(root, Vector3(0, 1.0, 0), Vector3(w, 2.0, 0.45), metal)
	for k in range(1, 4):
		_create_box(root, Vector3(0, k * 0.5, 0.26), Vector3(w, 0.05, 0.12), metal)
		for j in range(int(w / 0.55)):
			_create_box(root, Vector3(-w / 2.0 + 0.3 + j * 0.55, k * 0.5 + 0.12, 0.28), Vector3(0.4, 0.2, 0.14), paper)

func _create_locker_row(parent: Node3D, pos: Vector3, rot_y: float, n: int) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var metal = _pm("locker", Color(0.25, 0.3, 0.32), 0.5, 0.3)
	var dark = _pm("base", Color(0.04, 0.04, 0.045), 0.7)
	for k in range(n):
		_create_box_collider(root, Vector3(k * 0.52, 0.95, 0), Vector3(0.5, 1.9, 0.5), metal)
		_create_box(root, Vector3(k * 0.52, 1.0, 0.26), Vector3(0.04, 1.6, 0.02), dark)
		_create_box(root, Vector3(k * 0.52 + 0.15, 1.0, 0.27), Vector3(0.03, 0.12, 0.03), dark)

func _create_drawer_wall(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var steel = _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3)
	var dark = _pm("base", Color(0.04, 0.04, 0.045), 0.7)
	_create_box_collider(root, Vector3(0, 1.1, -0.05), Vector3(3.2, 2.2, 0.5), dark)
	for rx in range(3):
		for ry in range(3):
			_create_box(root, Vector3((rx - 1) * 1.02, 0.4 + ry * 0.7, 0.22), Vector3(0.95, 0.6, 0.06), steel)
			_create_box(root, Vector3((rx - 1) * 1.02, 0.5 + ry * 0.7, 0.27), Vector3(0.3, 0.04, 0.04), dark)

func _create_crates(parent: Node3D, pos: Vector3) -> void:
	var wood = _get_wood_mat()
	_create_box_collider(parent, pos + Vector3(0, 0.4, 0), Vector3(0.9, 0.8, 0.9), wood)
	_create_box_collider(parent, pos + Vector3(0.1, 1.1, 0), Vector3(0.7, 0.6, 0.7), wood)

func _create_monitor(parent: Node3D, pos: Vector3, rot_y: float) -> void:
	var root = Node3D.new()
	root.position = pos
	root.rotation_degrees.y = rot_y
	parent.add_child(root)
	var scr = StandardMaterial3D.new()
	scr.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	scr.albedo_color = Color(0.1, 0.9, 0.5)
	_create_box(root, Vector3(0, 1.4, 0), Vector3(0.5, 0.35, 0.12), _pm("plastic", Color(0.09, 0.09, 0.1), 0.45))
	_create_box(root, Vector3(0, 1.4, 0.07), Vector3(0.42, 0.27, 0.01), scr)
	_create_cyl(root, Vector3(0, 0.7, 0), 0.03, 1.4, _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3), Vector3.ZERO, 6)

func _fill_room(room: Node3D, kind: String, side: float) -> void:
	var far = 5.5 * side
	var back = -6.3
	match kind:
		"ward":
			_create_hospital_bed_detailed(room, Vector3(far, 0, -3.5))
			_create_hospital_bed_detailed(room, Vector3(far, 0, 3.5))
			_create_curtain(room, Vector3(far, 1.05, 0.0), 3.4, 0.0)
			_create_iv_stand(room, Vector3(far - side * 1.4, 0, -2.0))
			_create_chair(room, Vector3(-side * 2.5, 0, 5.0), 40.0)
		"theatre":
			_create_surgery_table_detailed(room, Vector3(far * 0.3, 0, 0))
			_create_trolley(room, Vector3(far * 0.3 + 2.4, 0, 2.0), 20.0)
			_create_trolley(room, Vector3(far * 0.3 - 2.4, 0, -2.0), 100.0)
			_create_iv_stand(room, Vector3(far * 0.3 + 1.4, 0, -1.2))
		"lab":
			_create_lab_bench(room, Vector3(0, 0, 0))
			_create_centrifuge_node(room, Vector3(3, 0.6, 0))
			_create_shelf(room, Vector3(-3, 0, back), 0.0)
			_create_shelf(room, Vector3(3, 0, back), 0.0)
			_create_chair(room, Vector3(-2.5, 0, 3.5), 150.0)
		"pharmacy":
			_create_counter_desk(room, Vector3(-side * 3.0, 0, 3.0))
			for x in [-4.5, -1.5, 1.5, 4.5]:
				_create_shelf(room, Vector3(x, 0, back), 0.0)
		"records":
			for x in [-4.5, -2.0, 0.5, 3.0]:
				_create_shelf(room, Vector3(x, 0, back), 0.0, 2.0)
			_create_desk(room, Vector3(far, 0, 3.5), 0.0)
		"nurse":
			_create_desk(room, Vector3(0, 0, -1.0), 0.0)
			_create_monitor(room, Vector3(0.4, 0, -1.2), 0.0)
			_create_chair(room, Vector3(-3.0, 0, 3.0), 30.0)
			_create_iv_stand(room, Vector3(far, 0, -4.0))
		"staff":
			_create_locker_row(room, Vector3(-4.0, 0, back), 0.0, 8)
			_create_table(room, Vector3(far * 0.3, 0, 1.0))
			_create_chair(room, Vector3(far * 0.3 + 1.0, 0, 1.0), 90.0)
			_create_chair(room, Vector3(far * 0.3 - 1.0, 0, 1.0), -90.0)
		"morgue":
			_create_drawer_wall(room, Vector3(far * 0.5, 0, back + 0.4), 0.0)
			_create_surgery_table_detailed(room, Vector3(-side * 2.0, 0, -1.0))
			_create_surgery_table_detailed(room, Vector3(-side * 2.0, 0, 3.0))
		"xray":
			_create_box_collider(room, Vector3(far, 1.1, -3.0), Vector3(1.4, 2.2, 1.0), _pm("plastic", Color(0.6, 0.62, 0.62), 0.5))
			_create_box(room, Vector3(far, 1.2, -1.8), Vector3(1.2, 0.2, 1.5), _pm("chrome", Color(0.5, 0.52, 0.55), 0.3, 0.3))
			_create_hospital_bed_detailed(room, Vector3(far, 0, 2.5))
			_create_trolley(room, Vector3(-side * 3.0, 0, -4.0), 10.0)
		"icu":
			for z in [-4.5, 0.0, 4.5]:
				_create_hospital_bed_detailed(room, Vector3(far, 0, z))
				_create_monitor(room, Vector3(far + side * 1.2, 0, z), 90.0 * side)
				_create_iv_stand(room, Vector3(far - side * 1.2, 0, z + 1.0))
		"isolation":
			_create_wire_cage(room, Vector3(far, 0, 0), 5.0, 2.6, 90.0)
			_create_hospital_bed_detailed(room, Vector3(far + side * 0.2, 0, 0))
			_create_iv_stand(room, Vector3(far - side * 1.5, 0, 1.5))
		"clinic":
			_create_desk(room, Vector3(far, 0, -3.0), 0.0)
			_create_hospital_bed_detailed(room, Vector3(far, 0, 3.5))
			_create_chair(room, Vector3(-side * 2.5, 0, -2.0), 70.0)
			_create_shelf(room, Vector3(-3.0, 0, back), 0.0)
		"storage":
			for p in [Vector3(-5.5, 0, -5.5), Vector3(-4.2, 0, -5.5), Vector3(5.5, 0, -5.5), Vector3(5.0, 0, 5.5), Vector3(-5.5, 0, 5.5), Vector3(0.5, 0, -5.5)]:
				_create_crates(room, p)
			_create_shelf(room, Vector3(2.5, 0, back), 0.0, 2.4)
		"psych":
			_create_hospital_bed_detailed(room, Vector3(far, 0, -3.5))
			_create_wire_cage(room, Vector3(far, 0, 3.5), 4.0, 2.6, 90.0)
			_create_chair(room, Vector3(-side * 2.0, 0, 0.0), 160.0)
			_create_wheelchair(room, Vector3(-side * 3.0, 0, 4.0), 120.0)

func _room_loot(room: Node3D, rname: String, side: float) -> void:
	var far = 5.0 * side
	var hide_pos = room.position + Vector3(5.0 * side, 0, 5.2)
	var spot = room.position + Vector3(far, 0, -5.0)
	var item_id = ""
	var item_name = ""
	var note_title = ""
	var note_text = ""
	match rname:
		"Ward A":
			item_id = ITEM_BATTERY
			item_name = "Flashlight Battery"
			_create_hiding_spot(hide_pos, "Patient Hospital Bed")
		"Ward B":
			item_id = ITEM_CARD_RED
			item_name = "Red Access Card"
		"Ward C":
			item_id = ITEM_MEDKIT
			item_name = "Medical First-Aid Kit"
		"Pharmacy":
			item_id = ITEM_CHEM_A
			item_name = "Chemical Reagent A"
		"Records Office":
			note_title = "KEYPAD CODE"
			note_text = "SECURITY MEMO:\nSecurity Access Door keypad code is 4-8-2-1.\nDo not write it anywhere else."
		"Nurse Station":
			item_id = ITEM_BATTERY
			item_name = "Flashlight Battery"
		"Staff Room":
			item_id = ITEM_KEY_BASEMENT
			item_name = "Basement Heavy Key"
			_create_hiding_spot(hide_pos, "Metal Wardrobe Locker")
		"Morgue":
			item_id = ITEM_CARD_MASTER
			item_name = "Master Security Card"
		"Operation Theatre":
			note_title = "SURGICAL LOG #402"
			note_text = "SUBJECT #19 ANATOMY:\nBone elongation confirmed. Hearing hypersensitivity is critical.\nAvoid running and extinguish your light when you hear breathing."
		"Medical Lab":
			item_id = ITEM_CHEM_B
			item_name = "Chemical Reagent B"
			_create_hiding_spot(hide_pos, "Laboratory Supply Cabinet")
		"X-Ray Room":
			item_id = ITEM_FUSE
			item_name = "High Voltage Fuse"
		"Isolation Ward":
			item_id = ITEM_BATTERY
			item_name = "Flashlight Battery"
		"Storage Room":
			_create_hiding_spot(hide_pos, "Storage Crate")
		"Psych Ward":
			note_title = "PATIENT 19"
			note_text = "He keeps whispering about his brother.\nThe fuse and both reagents open the forest gate.\nDo not look back."
	if item_id != "":
		_create_table(map_root, spot)
		_spawn_collectible(spot + Vector3(0, 0.95, 0), item_id, item_name)
	if note_title != "":
		_spawn_lore_note(spot + Vector3(0, 1.0, 0), note_title, note_text)

func _add_hub_props(reception: Node3D, sec_room: Node3D, basement: Node3D) -> void:
	for z in [-6.0, -3.5, -1.0, 1.5, 4.0]:
		_create_chair(reception, Vector3(-11.1, 0, z), 90.0)
	_create_wall_sign(reception, Vector3(-6.0, 3.3, -11.7), "RECEPTION", 0.0)
	_create_wall_sign(reception, Vector3(6.0, 3.3, -11.7), "WARDS ->", 0.0, Color(1.0, 0.35, 0.3))
	_create_chandelier(reception, Vector3(0, 6.0, 0))
	_create_curved_desk(reception, Vector3(3.0, 0, -2.0), 3.6, 140.0)
	_create_wall_sign(sec_room, Vector3(5.0, 3.4, 7.7), "SECURITY", 180.0, Color(0.5, 0.85, 1.0))
	_create_wall_sign(basement, Vector3(6.0, 3.4, 11.7), "BASEMENT - POWER", 180.0, Color(1.0, 0.7, 0.3))
	_create_wire_cage(basement, Vector3(-7.5, 0, 6.0), 4.0, 2.6, 90.0)
	_create_wire_cage(basement, Vector3(7.5, 0, -4.0), 4.0, 2.6, 90.0)
	_create_wire_cage(sec_room, Vector3(-7.5, 0, -4.0), 4.0, 2.6, 90.0)
