class_name VillagerFigure
extends Node2D
## Спрайт разворачивается вдоль маршрута, сетка двигает суставы и руки.
## Корень фигуры остаётся на земле вместе с подписью и глубиной.

signal arrived

enum State { IDLE, RUN, SCARED, DEAD, GONE }
enum ShelterPosition { OUTSIDE, THRESHOLD, INSIDE, EXITING }

var who: String = ""
var look: LookDef
var is_player: bool = false
var state: State = State.IDLE
var shelter_position := ShelterPosition.OUTSIDE
var body: Node2D

var _t: float = 0.0
var _phase: float = 0.0
var _face: float = 1.0
var _blink_in: float = 2.0
var _eyes_closed := false
var _font: Font
var _tw: Tween
var _door_fade: Tween
var _departing := false
var eye_level: int = 0
var badges: PackedStringArray = []
var pact: bool = false
var _eye_pop: float = 0.0
var highlight: bool = false        ## метка «Вы»: стрелка над головой и кольцо под ногами
var occluded := false

const MARK_X := 31.0       ## колонка отметок справа от головы
const MARK_SCALE := 1.0     ## отметки различимы при общем плане
const S := 0.62            ## масштаб рисунка жителя (Folk) в единицах посёлка
const FIG_TOP := 88.0      ## высота жителя с шапкой, логических единиц
const FIELD_FIGURE_SCALE := 1.16

var emotion: String = ""   ## временная эмоция: angry, shocked, happy, suspicious
var mood: String = ""      ## постоянное состояние (Feelings.main): grief, despair, guilt, fear, rage, exhaustion, hope
var night: float = 0.0
var lantern_light: PointLight2D
var _emotion_t: float = 0.0
var _talk_t: float = 0.0
var _speech_pose := 0.0
var _speech_time := 0.0
var _speech_focus_t: float = 0.0
var _point_dir: float = 0.0
var _last_face: String = ""
var working := false        ## занят делом: работает в охотку
var tool: String = ""       ## чем работает: bucket, axe, oar, can, chalk
var parcel := -1
var _parcel_lift := -1.0
const PARCEL_HANDLING_TIME := 0.7
const THRESHOLD_TRANSITION := 0.94
const THRESHOLD_STEP := 0.27
const CATCH_BASKET := preload("res://assets/village/realistic/jobs/fish.png")
static var _wood_parcel: AtlasTexture
var cold := false           ## ночью у двери: ёжится и дрожит
var turn: float = 0.0       ## куда повёрнута голова: −1 влево … 1 вправо (к тому, кто говорит)
var _walk: float = 0.0
var _work: float = 0.0
var _walk_weight: float = 0.0
var _gait_span := FolkMotion.WALK_CYCLE
var _gait_dir := Vector2.RIGHT
var _view: FolkMotion.View = FolkMotion.View.FRONT
var _gait_frame := -1
var _route_speed := 0.0
var _route_active := false
var _last_position := Vector2.INF
var _render_tilt := 0.0
var _turn_from_texture: Texture2D
var _turn_profile: Texture2D
var _stop_pose := 0.0
var _turn_from_face := 1.0
var _turn_blend := 1.0
var _tap_glow := 0.0
var identity_id := 0
var identity_color := Color.WHITE
const IDENTITY_COLORS := [Color("bb7440"), Color("a83e59"), Color("4676b0"), Color("3e8b7c"),
	Color("ad913e"), Color("8461a6"), Color("c2b190"), Color("527e49"), Color("ae6048"),
	Color("4c91ab"), Color("936581"), Color("8c984f"), Color("ab8598")]
static var _foot_shadow_texture: Texture2D
var _turn_t: float = 0.0
var _knock_t: float = 0.0
const KNOCK_LEN := 0.24
var door_portrait := false
var door_tell: StringName = &"ordinary"
var _door_rig: Polygon2D
var _door_shadow: Polygon2D
var _cast_poly: Polygon2D        ## падающая тень в поле: та же сетка, прижатая к земле и сдвинутая вправо
var cast_alpha := 0.0           ## сила тени; ставит толпа вместе с ночью и погодой, 0 — тени нет
var _door_base := PackedVector2Array()
var _rig_mat: ShaderMaterial           ## общий материал сетки, тени и погоды: шейдер гнёт ноги, пояс и шею
var _rig_live := false                 ## фотография двигается шейдером, перерисовка тела не нужна
var _rig_key := ""
var _rig_info_cur: Dictionary = {}
var _rig_pushed := ""
var _rig_face := 0.0
var _rig_chest := Vector2.ZERO         ## на сколько сдвинулась грудь: значок едет вместе с ней
var _rig_body_motion := Vector4.ZERO
var _active_wrist_uv := Vector2(0.88, 0.5)
var _render_arm_angle := 0.0
var _gait_mix := 0.0
var _rig_grip := Vector2.ZERO
var _lamp_grip := Vector2.ZERO
var _work_side := 1.0
var fishing_water := Vector2.INF
var _fishing_rod: Node2D
var _chop_side := 1.0
var _water_contact := Vector2.INF
var _water_bench := Vector2.INF
var _oil_port := Vector2.INF
var _door_latch := Vector2.INF
var _door_reach := 0.0
var _work_duration := 3.0
var _field_work: FieldWorkRig
var _split_age := 1.0
const BARK := preload("res://assets/village/realistic/prop_stump_axe.png")
var _rig_dimensions := Vector2(52.0, 85.0)
var _arm_offset := Vector2.ZERO
var _work_item: Sprite2D
var _grip_overlay: Polygon2D
var _player_lamp: Sprite2D
var _brooch: Sprite2D
var _idle_rng := RandomNumberGenerator.new()
var _glance_in := 2.0                  ## когда следующий взгляд в сторону
var _glance_t := 0.0
var _glance_len := 1.4
var _glance_dir := 1.0
var _shuffle_in := 5.0                 ## когда следующий переступ с ноги на ногу
var _shuffle_t := 0.0
var _shuffle_len := 0.9
var _shuffle_side := 1.0
var _door_weights := PackedFloat32Array()
var _left_wrist_weights := PackedFloat32Array()

## Жизнь на площади (задача 44): между репликами житель что-то делает — чешет затылок,
## смотрит на небо, потягивается, скрещивает руки, переминается. Включает толпа, только днём.
## Поза меняется в начале и в конце действия (у «почесать» — ещё раз посередине): две-три перерисовки.
const FIDGETS: PackedStringArray = ["scratch", "sky", "stretch", "arms", "shift", "listen", "warm"]
var fidgets_on := false
var fidget: String = ""
var fidget_count := 0          ## сколько действий сделал — для самотеста
var fidgets_managed := false   ## дневную очередь задаёт Crowd, чтобы жители не двигались хором
var _fidget_t := 0.0
var _fidget_len := 0.0
var _fidget_in := 0.0
var _fidget_rng := RandomNumberGenerator.new()
var _fidget_history: PackedStringArray = []
var strolling := false          ## вышел прогуляться на несколько шагов и вернётся на своё место
var stroll_count := 0
var _home := Vector2.INF
var _stroll_move := false
var _stroll_generation := 0
var _lean := 0.0               ## отшатнулся (обвинили) или наклонился к соседу (шепчет)
var _lean_t := 0.0

var lantern_id := "classic"     ## фонарь игрока (Cosmetics.LANTERNS) — только картинка и цвет света
var brooch_id := "none"

## Тело — картинка из листов жителей (assets/folk/f1..f16): первый лист — старуха, мужик с бородой,
## девушка в кокошнике, парень, старик с клюкой, девочка, кузнец, охотник; второй — четыре женщины,
## рыбак, крестьянин, мальчик и священник. 0 — рисовать кодом (примерка в гардеробе).
## Двигается кодом: дыхание, шаг, наклон, дрожь; эмоция — знак над головой.
const FOLK_DIR := "res://assets/folk/"
const FOLK_REALISTIC_DIR := "res://assets/folk/realistic/"
const FIELD_SPRITES := FOLK_REALISTIC_DIR + "field/"
const ITEM_SPRITES := FOLK_REALISTIC_DIR + "items/"
const GAIT_SPRITES := FOLK_REALISTIC_DIR + "gait/"
const GAIT_FRAMES := 8
const TURN_BLEND_SECONDS := 0.18
const VIEW_SUFFIX := ["front", "side", "rear"]
const FOLK_FEMALE: PackedInt32Array = [1, 3, 6, 9, 10, 11, 12]
const FOLK_MALE: PackedInt32Array = [2, 4, 5, 7, 8, 13, 14, 15, 16]
## Герой игрока — с фонарём в руке; варианты шапок лежат рядом как hero_m_<hat> / hero_f_<hat>.
const HERO_M := 101
const HERO_F := 102
const HERO_HAT_IDS: PackedStringArray = ["top_hat", "beret", "straw", "ushanka", "flower", "jester"]
## Гости кампании — свои картинки assets/folk/guest_<id>.png.
const GUEST_SPRITES := {"soldier": 201, "widow": 202, "merchant": 203, "worker": 204, "clerk": 205}
const GAIT_BY_VIEW := {
	FolkMotion.View.FRONT: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 101, 102, 201, 202, 203, 204, 205],
	FolkMotion.View.SIDE: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 101, 102, 201, 202, 203, 204, 205],
	FolkMotion.View.REAR: [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 101, 102, 201, 202, 203, 204, 205],
}
const GAIT_ATLASES := {
	2: {"path": GAIT_SPRITES + "f2/side_sheet.png", "columns": 4, "rows": 2},
	1: {"path": GAIT_SPRITES + "f1/side_sheet.png", "columns": 4, "rows": 2},
	5: {"path": GAIT_SPRITES + "f5/side_sheet_v2.png", "columns": 4, "rows": 2},
	9: {"path": GAIT_SPRITES + "f9/side_sheet.png", "columns": 4, "rows": 2},
	14: {"path": GAIT_SPRITES + "f14/side_sheet.png", "columns": 4, "rows": 2},
	16: {"path": GAIT_SPRITES + "f16/side_sheet.png", "columns": 4, "rows": 2},
	3: {"path": GAIT_SPRITES + "f3/side_sheet.png", "columns": 4, "rows": 2},
	6: {"path": GAIT_SPRITES + "f6/side_sheet.png", "columns": 4, "rows": 2},
	4: {"path": GAIT_SPRITES + "f4/side_sheet.png", "columns": 4, "rows": 2},
	7: {"path": GAIT_SPRITES + "f7/side_sheet.png", "columns": 4, "rows": 2},
	8: {"path": GAIT_SPRITES + "f8/side_sheet.png", "columns": 4, "rows": 2},
	10: {"path": GAIT_SPRITES + "f10/side_sheet.png", "columns": 4, "rows": 2},
	11: {"path": GAIT_SPRITES + "f11/side_sheet.png", "columns": 4, "rows": 2},
	13: {"path": GAIT_SPRITES + "f13/side_sheet.png", "columns": 4, "rows": 2},
	15: {"path": GAIT_SPRITES + "f15/side_sheet.png", "columns": 4, "rows": 2},
	201: {"path": GAIT_SPRITES + "guest_soldier/side_sheet.png", "columns": 4, "rows": 2},
	202: {"path": GAIT_SPRITES + "guest_widow/side_sheet.png", "columns": 4, "rows": 2},
	203: {"path": GAIT_SPRITES + "guest_merchant/side_sheet.png", "columns": 4, "rows": 2},
	204: {"path": GAIT_SPRITES + "guest_worker/side_sheet.png", "columns": 4, "rows": 2},
	205: {"path": GAIT_SPRITES + "guest_clerk/side_sheet.png", "columns": 4, "rows": 2},
}
const GAIT_FRONT_ATLASES := {
	1: {"path": GAIT_SPRITES + "f1/front_sheet.png", "columns": 4, "rows": 2},
	2: {"path": GAIT_SPRITES + "f2/front_sheet.png", "columns": 4, "rows": 2},
	3: {"path": GAIT_SPRITES + "f3/front_sheet.png", "columns": 4, "rows": 2},
	4: {"path": GAIT_SPRITES + "f4/front_sheet.png", "columns": 4, "rows": 2},
	5: {"path": GAIT_SPRITES + "f5/front_sheet.png", "columns": 4, "rows": 2},
	6: {"path": GAIT_SPRITES + "f6/front_sheet.png", "columns": 4, "rows": 2},
	7: {"path": GAIT_SPRITES + "f7/front_sheet.png", "columns": 4, "rows": 2},
	8: {"path": GAIT_SPRITES + "f8/front_sheet.png", "columns": 4, "rows": 2},
	9: {"path": GAIT_SPRITES + "f9/front_sheet.png", "columns": 4, "rows": 2},
	10: {"path": GAIT_SPRITES + "f10/front_sheet.png", "columns": 4, "rows": 2},
	11: {"path": GAIT_SPRITES + "f11/front_sheet.png", "columns": 4, "rows": 2},
	12: {"path": GAIT_SPRITES + "f12/front_sheet.png", "columns": 4, "rows": 2},
	13: {"path": GAIT_SPRITES + "f13/front_sheet.png", "columns": 4, "rows": 2},
	14: {"path": GAIT_SPRITES + "f14/front_sheet.png", "columns": 4, "rows": 2},
	15: {"path": GAIT_SPRITES + "f15/front_sheet.png", "columns": 4, "rows": 2},
	16: {"path": GAIT_SPRITES + "f16/front_sheet.png", "columns": 4, "rows": 2},
	201: {"path": GAIT_SPRITES + "guest_soldier/front_sheet.png", "columns": 4, "rows": 2},
	202: {"path": GAIT_SPRITES + "guest_widow/front_sheet.png", "columns": 4, "rows": 2},
	203: {"path": GAIT_SPRITES + "guest_merchant/front_sheet.png", "columns": 4, "rows": 2},
	204: {"path": GAIT_SPRITES + "guest_worker/front_sheet.png", "columns": 4, "rows": 2},
	205: {"path": GAIT_SPRITES + "guest_clerk/front_sheet.png", "columns": 4, "rows": 2},
	101: {"path": GAIT_SPRITES + "hero_m/front_sheet.png", "columns": 4, "rows": 2},
	102: {"path": GAIT_SPRITES + "hero_f/front_sheet.png", "columns": 4, "rows": 2},
}
const GAIT_REAR_ATLASES := {
	1: {"path": GAIT_SPRITES + "f1/rear_sheet.png", "columns": 4, "rows": 2},
	2: {"path": GAIT_SPRITES + "f2/rear_sheet.png", "columns": 4, "rows": 2},
	3: {"path": GAIT_SPRITES + "f3/rear_sheet.png", "columns": 4, "rows": 2},
	4: {"path": GAIT_SPRITES + "f4/rear_sheet.png", "columns": 4, "rows": 2},
	5: {"path": GAIT_SPRITES + "f5/rear_sheet.png", "columns": 4, "rows": 2},
	6: {"path": GAIT_SPRITES + "f6/rear_sheet.png", "columns": 4, "rows": 2},
	7: {"path": GAIT_SPRITES + "f7/rear_sheet.png", "columns": 4, "rows": 2},
	8: {"path": GAIT_SPRITES + "f8/rear_sheet.png", "columns": 4, "rows": 2},
	9: {"path": GAIT_SPRITES + "f9/rear_sheet.png", "columns": 4, "rows": 2},
	10: {"path": GAIT_SPRITES + "f10/rear_sheet.png", "columns": 4, "rows": 2},
	11: {"path": GAIT_SPRITES + "f11/rear_sheet.png", "columns": 4, "rows": 2},
	13: {"path": GAIT_SPRITES + "f13/rear_sheet.png", "columns": 4, "rows": 2},
	14: {"path": GAIT_SPRITES + "f14/rear_sheet.png", "columns": 4, "rows": 2},
	15: {"path": GAIT_SPRITES + "f15/rear_sheet.png", "columns": 4, "rows": 2},
	16: {"path": GAIT_SPRITES + "f16/rear_sheet.png", "columns": 4, "rows": 2},
	201: {"path": GAIT_SPRITES + "guest_soldier/rear_sheet.png", "columns": 4, "rows": 2},
	202: {"path": GAIT_SPRITES + "guest_widow/rear_sheet.png", "columns": 4, "rows": 2},
	203: {"path": GAIT_SPRITES + "guest_merchant/rear_sheet.png", "columns": 4, "rows": 2},
	204: {"path": GAIT_SPRITES + "guest_worker/rear_sheet.png", "columns": 4, "rows": 2},
	205: {"path": GAIT_SPRITES + "guest_clerk/rear_sheet.png", "columns": 4, "rows": 2},
	101: {"path": GAIT_SPRITES + "hero_m/rear_sheet.png", "columns": 4, "rows": 2},
	102: {"path": GAIT_SPRITES + "hero_f/rear_sheet.png", "columns": 4, "rows": 2},
}
const HERO_LANTERN := [HERO_M, HERO_F]
const CARRIED_LAMP_HEIGHT := 0.24
const CARRIED_LAMP_HANDLE := Vector2(0.5, 0.085)
const CARRIED_LAMP_WICK_Y := 0.67
const WORK_PROP_HEIGHTS := {"can": 0.23, "oar": 0.49, "chalk": 0.085}
## Точки крепления реквизита остальных действий к кисти на исходных PNG.
const WORK_PROP_GRIPS := {"can": Vector2(0.21, 0.43), "oar": Vector2(0.32, 0.33), "chalk": Vector2(0.47, 0.62)}
static var _folk_tex: Dictionary = {}
static var _hero_hat_tex: Dictionary = {}
static var _field_tex: Dictionary = {}
static var _item_tex: Dictionary = {}
static var _gait_tex_cache: Dictionary = {}
var sprite_id: int = 0
var hero_hat_id: String = "own"
var tag: Node2D               ## слой подписи над всем посёлком
var _tag_in_field := true
var label_shift := Vector2.ZERO ## небольшое смещение плашки, чтобы имена не перекрывались
var marks_left := false        ## у правого края отметки переходят на левую сторону фигуры
var map_show_name := true

const CAST_KX := 0.4        ## те же числа, что у теней домов (VillageView.SHADOW_KX / SHADOW_KY)
const CAST_KY := 0.17
const REAL_SWAY := 1.0         ## таз уходит вбок над опорной ногой, единиц
const REAL_LEAN := 0.04        ## наклон верха вперёд на ходу, рад
const REAL_ARM_SWING := Vector2(6.0, 2.4) ## ход кисти у фигур на процедурном риге
const WALK_SPEED := 94.0    ## единиц посёлка в секунду


func setup(name: String, l: LookDef, player: bool) -> void:
	who = name
	look = l
	is_player = player
	_font = ThemeFactory.font_bold()
	_phase = float(absi(name.hash()) % 628) / 100.0
	_blink_in = 1.0 + fmod(_phase, 3.0)
	set_fidget_seed(absi(name.hash()) + 1)
	_idle_rng.seed = absi(name.hash()) + 17
	_glance_in = _idle_rng.randf_range(1.0, 5.0)
	_shuffle_in = _idle_rng.randf_range(3.0, 9.0)
	body = Node2D.new()
	add_child(body)
	body.draw.connect(_draw_body)
	_door_shadow = Polygon2D.new()
	_door_shadow.show_behind_parent = true
	_door_shadow.modulate = Color(0, 0, 0, 0.2)
	_door_shadow.visible = false
	body.add_child(_door_shadow)
	_cast_poly = Polygon2D.new()
	_cast_poly.show_behind_parent = true
	_cast_poly.visible = false
	body.add_child(_cast_poly)
	_door_rig = Polygon2D.new()
	_door_rig.show_behind_parent = true
	_door_rig.visible = false
	body.add_child(_door_rig)
	_work_item = Sprite2D.new()
	_work_item.visible = false
	body.add_child(_work_item)
	_fishing_rod = Node2D.new()
	_fishing_rod.hide()
	_fishing_rod.draw.connect(_draw_fishing_rod)
	body.add_child(_fishing_rod)
	_player_lamp = Sprite2D.new()
	_player_lamp.visible = false
	body.add_child(_player_lamp)
	_brooch = Sprite2D.new()
	_brooch.visible = false
	body.add_child(_brooch)
	_grip_overlay = Polygon2D.new()
	_grip_overlay.visible = false
	_grip_overlay.antialiased = true
	body.add_child(_grip_overlay)
	_field_work = FieldWorkRig.new()
	_field_work.hide()
	body.add_child(_field_work)
	set_identity_color(0 if player else absi(name.hash()) % IDENTITY_COLORS.size())
	# имя, отметки и стрелка «Вы» — поверх домов и колодца: житель у угла дома не теряет подпись
	tag = Node2D.new()
	tag.z_index = 2
	add_child(tag)
	tag.draw.connect(_draw_tag)
	sprite_id = hero_for(l) if player else sprite_pref(l)[0]
	if player:
		lantern_light = PointLight2D.new()
		lantern_light.texture = LightHalo.point_light_texture()
		lantern_light.position = _hero_lantern_pos()
		lantern_light.texture_scale = 1.45
		lantern_light.color = Color(1.0, 0.8, 0.5)
		lantern_light.energy = 0.0
		lantern_light.visible = false
		add_child(lantern_light)


func set_fidget_seed(seed_value: int) -> void:
	_fidget_rng.seed = absi(seed_value) + 1
	_fidget_in = _fidget_rng.randf_range(2.0, 8.0)


func set_identity_color(id: int) -> void:
	identity_id = posmod(id, IDENTITY_COLORS.size())
	identity_color = IDENTITY_COLORS[identity_id]
	if _door_rig != null:
		_door_rig.material = null
		_refresh_fx()
	if body != null:
		body.queue_redraw()
	if tag != null:
		tag.queue_redraw()


## Картинка гостя или 0, если её нет.
static func guest_sprite(guest_id: String) -> int:
	var id: int = GUEST_SPRITES.get(guest_id, 0)
	var file := "guest_" + guest_id + ".png"
	return id if id > 0 and (ResourceLoader.exists(FOLK_REALISTIC_DIR + file) or ResourceLoader.exists(FOLK_DIR + file)) else 0


## Именные жители кампании (TASK-108): лицо закреплено за личной историей, а не берётся из пула по полу и возрасту.
## Так один и тот же человек выглядит одинаково в партии, на двери, в Книге и в комиксах (tools/slides/cast.py).
## Ключ: место в списке имён (Villager.story_id), значение: номер картинки f<N>. Возраст из SocialContent.AGES учтён.
const NAMED_SPRITES := {0: 9, 1: 2, 2: 12, 3: 4, 4: 10, 5: 13, 6: 7, 7: 3, 8: 8, 9: 11, 10: 14, 11: 1}


## Закреплённое лицо жителя или 0: гости и жители вне первых двенадцати историй берут лицо из пула.
static func named_sprite(v: Villager) -> int:
	if v.is_player or not v.guest_id.is_empty() or not NAMED_SPRITES.has(v.story_id):
		return 0
	var id: int = NAMED_SPRITES[v.story_id]
	return id if FOLK_FEMALE.has(id) == v.female else 0


static func pick_cast_sprite(v: Villager, used: Dictionary) -> int:
	var named := named_sprite(v)
	if named > 0:
		used[named] = true
		return named
	var candidates: PackedInt32Array
	if v.female:
		candidates = PackedInt32Array([9, 3, 10]) if v.age < 28 else (PackedInt32Array([11, 12, 1]) if v.age >= 55 else PackedInt32Array([10, 3, 9]))
	else:
		candidates = PackedInt32Array([4, 14, 8, 7, 2, 13]) if v.age < 28 else (PackedInt32Array([5, 16, 8, 2]) if v.age >= 55 else PackedInt32Array([13, 7, 8, 2, 14]))
	for id: int in candidates:
		if not used.has(id):
			used[id] = true
			return id
	# своего возраста картинки кончились: берём любую свободную того же пола, повтор только потом
	for id: int in (FOLK_FEMALE if v.female else FOLK_MALE):
		if not used.has(id):
			used[id] = true
			return id
	return candidates[posmod(v.story_id, candidates.size())]


## Картинка с закрытыми глазами для моргания портрета (TASK-076): рядом с оригиналом, имя с суффиксом
## _blink. Нет файла — null, моргания у этого жителя нет.
static var _blink_tex: Dictionary = {}


static func blink_tex(id: int) -> Texture2D:
	if not _blink_tex.has(id):
		var path := FOLK_REALISTIC_DIR + _folk_file(id) + "_blink.png"
		_blink_tex[id] = load(path) if ResourceLoader.exists(path) else null
	return _blink_tex[id]


static func folk_tex(id: int) -> Texture2D:
	if not _folk_tex.has(id):
		var file := _folk_file(id)
		var realistic := FOLK_REALISTIC_DIR + file + ".png"
		var original := FOLK_DIR + file + ".png"
		_folk_tex[id] = load(realistic if ResourceLoader.exists(realistic) else original)
	return _folk_tex[id]


static func _folk_file(id: int) -> String:
	if GUEST_SPRITES.values().has(id):
		return "guest_" + String(GUEST_SPRITES.find_key(id))
	return "hero_m" if id == HERO_M else ("hero_f" if id == HERO_F else "f%d" % id)


static func directional_tex(id: int, angle: FolkMotion.View, hat: String = "own") -> Texture2D:
	if angle == FolkMotion.View.FRONT and not HERO_LANTERN.has(id):
		return null
	var suffix: String = VIEW_SUFFIX[angle]
	var variant := "_" + hat if HERO_LANTERN.has(id) and hat != "own" else ""
	var path := FIELD_SPRITES + _folk_file(id) + variant + "_" + suffix + ".png"
	return _cached_field_texture(path)


static func _has_gait(id: int, angle: FolkMotion.View) -> bool:
	var sprites: Variant = GAIT_BY_VIEW.get(angle)
	return sprites != null and sprites.has(id)


static func gait_tex(id: int, angle: FolkMotion.View, frame: int) -> Texture2D:
	if not _has_gait(id, angle) or frame < 0 or frame >= GAIT_FRAMES:
		return null
	var atlas_info: Dictionary = {}
	match angle:
		FolkMotion.View.SIDE:
			atlas_info = GAIT_ATLASES.get(id, {})
		FolkMotion.View.FRONT:
			atlas_info = GAIT_FRONT_ATLASES.get(id, {})
		FolkMotion.View.REAR:
			atlas_info = GAIT_REAR_ATLASES.get(id, {})
	if not atlas_info.is_empty():
		var cache_key := "%d:%d:%d" % [id, angle, frame]
		if _gait_tex_cache.has(cache_key):
			return _gait_tex_cache[cache_key]
		var sheet := _cached_field_texture(String(atlas_info.path))
		if sheet == null:
			return null
		var columns := int(atlas_info.columns)
		var rows := int(atlas_info.rows)
		var cell := sheet.get_size() / Vector2(columns, rows)
		var column := frame % columns
		var row := frame / columns
		var inset_ratio := 0.18 if angle == FolkMotion.View.SIDE else 0.08
		var width_ratio := 0.64 if angle == FolkMotion.View.SIDE else 0.84
		var clip := AtlasTexture.new()
		clip.atlas = sheet
		clip.region = Rect2(Vector2(column * cell.x + cell.x * inset_ratio, row * cell.y),
			Vector2(cell.x * width_ratio, cell.y))
		clip.filter_clip = true
		_gait_tex_cache[cache_key] = clip
		return clip
	return _cached_field_texture("%s%s/%s_%d.png" % [GAIT_SPRITES, _folk_file(id), VIEW_SUFFIX[angle], frame])


static func _cached_field_texture(path: String) -> Texture2D:
	if not _field_tex.has(path):
		_field_tex[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _field_tex[path]


static func item_texture(kind: String, id: String) -> Texture2D:
	if id in ["", "none", "own"]:
		return null
	var path := ITEM_SPRITES + kind + "_" + id + ".png"
	if not _item_tex.has(path):
		_item_tex[path] = load(path) as Texture2D if ResourceLoader.exists(path) else null
	return _item_tex[path]


## Вариант портрета героя с выбранной шапкой. Пустой ресурс позволит тесту поймать недостающий файл.
static func hero_hat_texture(id: int, hat_id: String) -> Texture2D:
	if id not in [HERO_M, HERO_F] or not HERO_HAT_IDS.has(hat_id):
		return null
	var gender := "hero_m" if id == HERO_M else "hero_f"
	var file := gender + "_" + hat_id + ".png"
	var realistic := FOLK_REALISTIC_DIR + file
	var path := realistic if ResourceLoader.exists(realistic) else FOLK_DIR + file
	if not _hero_hat_tex.has(path):
		var texture: Texture2D = null
		if ResourceLoader.exists(path):
			texture = load(path) as Texture2D
		_hero_hat_tex[path] = texture
	return _hero_hat_tex[path] as Texture2D


## Картинка героя игрока по полу.
static func hero_for(l: LookDef) -> int:
	return HERO_F if l != null and l.female else HERO_M


## Какие картинки подходят внешности, лучшие первыми: пол, возраст, борода, рост.
static func sprite_pref(l: LookDef) -> PackedInt32Array:
	if l == null:
		return PackedInt32Array([4])
	if l.female:
		if l.age >= 2:
			return PackedInt32Array([11, 12, 1, 3, 6, 9, 10])
		if l.height < 0.95:
			return PackedInt32Array([6, 9, 3, 10, 1, 11, 12])
		if l.age == 0:
			return PackedInt32Array([9, 3, 10, 6, 11, 12, 1])
		return PackedInt32Array([10, 9, 3, 6, 11, 12, 1])
	if l.age >= 2:
		return PackedInt32Array([5, 16, 13, 2, 7, 8, 14, 4, 15])
	if l.beard == LookDef.Beard.FULL:
		return PackedInt32Array([16, 13, 2, 7, 8, 5, 14, 4, 15])
	if l.age == 0:
		if l.height < 0.95:
			return PackedInt32Array([15, 4, 8, 14, 13, 7, 2, 5, 16])
		return PackedInt32Array([4, 15, 8, 14, 13, 7, 2, 5, 16])
	return PackedInt32Array([13, 14, 7, 8, 2, 4, 5, 16, 15])


## Картинка для жителя в толпе: подходящая и ещё не занятая; когда своего пола не осталось — повтор.
static func pick_sprite(l: LookDef, used: Dictionary) -> int:
	var pref := sprite_pref(l)
	for id: int in pref:
		if not used.has(id):
			used[id] = true
			return id
	var least := pref[0]
	for id: int in pref:
		if int(used.get(id, 0)) < int(used.get(least, 0)):
			least = id
	used[least] = int(used.get(least, 1)) + 1
	return least


func set_sprite(id: int) -> void:
	sprite_id = id
	if lantern_light != null:
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
	body.queue_redraw()


func set_hero_hat(id: String) -> void:
	hero_hat_id = id if id == "own" or HERO_HAT_IDS.has(id) else "own"
	if lantern_light != null:
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
	body.queue_redraw()


## Свет фонаря — там, где фонарь у героя на картинке; у жителя, нарисованного кодом, — в правой руке.
func _hero_lantern_pos() -> Vector2:
	if not HERO_LANTERN.has(sprite_id):
		return Vector2(24 * S, -41 * S)
	var tex := _active_texture()
	if tex == null:
		return Vector2(24 * S, -41 * S)
	var h := _sprite_height(tex)
	var w := h * tex.get_width() / tex.get_height()
	var r := lantern_rect(tex)
	if r.size.x <= 0.0:
		var hand := _separate_lamp_hand() - Vector2(0.5, 1.0)
		return hand * Vector2(w, h) + Vector2(0.0, _lamp_handle_to_wick(h))
	var c := r.get_center()
	return Vector2((c.x - 0.5) * w, (c.y - 1.0) * h)


## Картинка героя, которую сейчас видно: с шапкой или без.
func _hero_texture() -> Texture2D:
	if hero_hat_id != "own":
		var t := hero_hat_texture(sprite_id, hero_hat_id)
		if t != null:
			return t
	var front := directional_tex(sprite_id, FolkMotion.View.FRONT)
	return front if front != null else folk_tex(sprite_id)


func _active_texture() -> Texture2D:
	if not door_portrait:
		if _gait_frame >= 0 and state == State.RUN and hero_hat_id == "own":
			var frame := gait_tex(sprite_id, _view, _gait_frame)
			if frame != null:
				return frame
		var directional := directional_tex(sprite_id, _view, hero_hat_id)
		if directional != null:
			return directional
	return _hero_texture() if (is_player or hero_hat_id != "own") and not door_portrait else folk_tex(sprite_id)


func _sprite_height(tex: Texture2D) -> float:
	var height := _figure_height() * 0.97
	if is_player and HERO_LANTERN.has(sprite_id) and hero_hat_id != "own":
		if tex.resource_path.begins_with(FIELD_SPRITES):
			# Поворотные спрайты собраны с отдельным запасом над головой.
			var original := hero_hat_texture(sprite_id, hero_hat_id)
			if original != null:
				height *= float(original.get_height()) / float(folk_tex(sprite_id).get_height())
		elif tex != folk_tex(sprite_id):
			height *= float(tex.get_height()) / float(folk_tex(sprite_id).get_height())
	return height


func _figure_height() -> float:
	var map_scale := 1.0 if door_portrait else FIELD_FIGURE_SCALE
	return FIG_TOP * (look.height if look != null else 1.0) * map_scale


static var _lantern_rects: Dictionary = {}


## Где на картинке фонарь, в долях текстуры: самое крупное пятно тёплого огня в правой половине,
## с запасом на стекло и корпус. Считается один раз на картинку.
static func lantern_rect(tex: Texture2D) -> Rect2:
	if tex == null:
		return Rect2()
	var key := tex.resource_path if tex.resource_path != "" else str(tex.get_instance_id())
	if _lantern_rects.has(key):
		return _lantern_rects[key]
	# На этих исходниках рука поднята, но место под фонарь справа пустое.
	if key == FOLK_REALISTIC_DIR + "hero_f_top_hat.png" or key == FOLK_REALISTIC_DIR + "hero_f.png":
		_lantern_rects[key] = Rect2()
		return Rect2()
	var r := Rect2()
	var img := tex.get_image()
	if img != null:
		if img.is_compressed():
			img.decompress()
		var lo := Vector2i(img.get_width(), img.get_height())
		var hi := Vector2i(-1, -1)
		var directional := tex.resource_path.begins_with(FIELD_SPRITES)
		var right_margin := int(img.get_width() * (0.62 if directional else 0.72))
		var left_margin := int(img.get_width() * 0.38) if directional else 0
		# Стекло ниже кисти. Тёплые точки на коже и рукаве не входят в маску.
		for y in range(int(img.get_height() * 0.39), int(img.get_height() * 0.77), 2):
			for x in range(0 if directional else right_margin, img.get_width(), 2):
				if x >= left_margin and x < right_margin:
					continue
				var c := img.get_pixel(x, y)
				if c.a > 0.5 and c.r > 0.85 and c.g > 0.55 and c.b < 0.6 and c.r - c.b > 0.35:
					lo = Vector2i(mini(lo.x, x), mini(lo.y, y))
					hi = Vector2i(maxi(hi.x, x), maxi(hi.y, y))
		if hi.x >= 0:
			var w := float(img.get_width())
			var h := float(img.get_height())
			r = Rect2(lo.x / w, lo.y / h, (hi.x - lo.x + 1) / w, (hi.y - lo.y + 1) / h).grow(0.035)
	_lantern_rects[key] = r
	return r


static var _rig_infos: Dictionary = {}


## Где на картинке пояс и шея и разведены ли ноги: по прозрачности редких точек силуэта, один раз на картинку.
## hip, neck и foot в долях роста сверху, cx, blend и hipw в долях ширины, legs 1 если между ногами виден просвет, 0.6 если ноги видны только ниже подола.
static func rig_info(tex: Texture2D) -> Dictionary:
	var key := tex.resource_path if tex.resource_path != "" else str(tex.get_instance_id())
	if _rig_infos.has(key):
		return _rig_infos[key]
	var info := {"hip": 0.55, "ramp": 0.07, "neck": 0.17, "cx": 0.0, "legs": 0.0, "blend": 0.14, "hipw": 0.08, "foot": 1.0}
	var img := tex.get_image()
	if img != null and not img.is_empty():
		if img.is_compressed():
			img.decompress()
		var iw := img.get_width()
		var ih := img.get_height()
		# ось ног: середина между левой и правой стопой (25 и 75 процентов точек у земли)
		var xs := PackedInt32Array()
		for yy in range(int(ih * 0.94), int(ih * 0.995), 3):
			for xx in range(0, iw, 2):
				if img.get_pixel(xx, yy).a > 0.5:
					xs.append(xx)
		var cxp := iw * 0.5
		if xs.size() >= 8:
			xs.sort()
			cxp = 0.5 * (xs[xs.size() / 4] + xs[xs.size() * 3 / 4])
		info["cx"] = cxp / iw - 0.5
		# просвет между ногами: идём от земли вверх, пока в узкой полосе по оси ног прозрачно, а с боков есть ткань
		var hw := maxi(2, int(iw * 0.012))
		var reach := int(iw * 0.22)
		var gap_top := 0.96
		var y := int(ih * 0.96)
		var floor_y := int(ih * 0.40)
		while y > floor_y:
			var clear := true
			for xx in range(int(cxp) - hw, int(cxp) + hw + 1):
				if xx >= 0 and xx < iw and img.get_pixel(xx, y).a > 0.25:
					clear = false
					break
			if clear:
				var left := false
				var right := false
				for d in range(hw + 1, reach, 2):
					if not left and int(cxp) - d >= 0 and img.get_pixel(int(cxp) - d, y).a > 0.5:
						left = true
					if not right and int(cxp) + d < iw and img.get_pixel(int(cxp) + d, y).a > 0.5:
						right = true
					if left and right:
						break
				clear = left and right
			if not clear:
				break
			gap_top = float(y) / ih
			y -= 3
		var gap_len := 0.96 - gap_top
		if gap_len >= 0.02:
			# ноги видны: у штанов с просветом от паха, у длинного пальто только ниже подола
			var full := gap_len >= 0.11
			info["legs"] = 1.0 if full else 0.6
			info["hip"] = clampf(gap_top - (0.025 if full else 0.02), 0.40, 0.93)
			info["ramp"] = 0.035 if full else 0.02
			info["blend"] = 0.03
			info["hipw"] = 0.09
			info["foot"] = 0.925
		else:
			# платье и юбка до земли: двигается только подол
			info["legs"] = 0.0
			info["hip"] = 0.55
			info["ramp"] = 0.07
			info["blend"] = 0.14
			info["hipw"] = 0.08
			info["foot"] = 1.0
		# шея: самое узкое место силуэта между головой и плечами
		var best_w := 99999
		var best_y := 0.17
		for yy in range(int(ih * 0.10), int(ih * 0.235), 3):
			var l := -1
			var r := -1
			for xx in range(0, iw, 2):
				if img.get_pixel(xx, yy).a > 0.5:
					l = xx
					break
			for xx in range(iw - 1, 0, -2):
				if img.get_pixel(xx, yy).a > 0.5:
					r = xx
					break
			if l >= 0 and r - l < best_w:
				best_w = r - l
				best_y = float(yy) / ih
		info["neck"] = clampf(best_y, 0.12, 0.22)
	_rig_infos[key] = info
	return info


const FIGURE_FX := preload("res://shaders/figure_weather.gdshader")
var fx_frost := 0.0                 ## иней на плечах и шапке, 0..1 (TASK-067)
var fx_wet := 0.0                   ## влажный блеск, 0..1
var fx_fog := 0.0
var fx_fog_tint := Color("b8c2c6")
var _lantern_tex: Texture2D


## Погода на фигуре: один шейдер даёт иней, влагу и цвет фонаря. Без погоды и с обычным фонарём материала нет.
func set_weather_fx(frost: float, wet: float) -> void:
	fx_frost = clampf(frost, 0.0, 1.0)
	fx_wet = clampf(wet, 0.0, 1.0)
	_refresh_fx()


func set_fog_strength(amount: float, tint: Color) -> void:
	var next := clampf(amount, 0.0, 0.7)
	if absf(next - fx_fog) < 0.015 and tint.is_equal_approx(fx_fog_tint):
		return
	fx_fog = next
	fx_fog_tint = tint
	_refresh_fx()


func _refresh_fx() -> void:
	if _door_rig == null:
		return
	var tinted := is_player and lantern_id != "classic" and _lantern_tex != null
	if fx_frost <= 0.01 and fx_wet <= 0.01 and fx_fog <= 0.005 and not tinted and not _rig_live:
		if _door_rig.material != null:
			_door_rig.material = null
		_grip_overlay.material = null
		return
	var mat := _door_rig.material as ShaderMaterial
	if mat == null or mat.shader != FIGURE_FX:
		mat = ShaderMaterial.new()
		mat.shader = FIGURE_FX
		_door_rig.material = mat
		_cast_poly.material = mat
		_door_shadow.material = mat
		_grip_overlay.material = mat
	_rig_mat = mat
	if tinted:
		var r := lantern_rect(_lantern_tex)
		mat.set_shader_parameter("lantern_rect", Vector4(r.position.x, r.position.y, r.size.x, r.size.y))
		mat.set_shader_parameter("glass", Cosmetics.lantern(lantern_id).glass)
		mat.set_shader_parameter("strength", 0.85 if r.size.x > 0.0 else 0.0)
	else:
		mat.set_shader_parameter("strength", 0.0)
	mat.set_shader_parameter("frost", fx_frost)
	mat.set_shader_parameter("wet", fx_wet)
	mat.set_shader_parameter("night", night)
	mat.set_shader_parameter("fog_strength", fx_fog)
	mat.set_shader_parameter("fog_tint", fx_fog_tint)


## Цвет фонаря героя: стекло перекрашивает тот же шейдер. У обычного фонаря картинка как есть.
func _apply_lantern_tint(tex: Texture2D) -> void:
	_lantern_tex = tex
	_refresh_fx()


## Ночью фонарь игрока светит, днём погашен; ночью у всех встревоженные лица.
func set_night(n: float) -> void:
	night = n
	if body != null:
		var night_tint := Color(0.63, 0.69, 0.83) if is_player else Color(0.50, 0.57, 0.73)
		body.modulate = Color(Color.WHITE.lerp(night_tint, n), body.modulate.a)
	if _door_rig != null and _door_rig.material is ShaderMaterial:
		(_door_rig.material as ShaderMaterial).set_shader_parameter("night", n)
	if lantern_light != null:
		lantern_light.visible = n > 0.05 and not _uses_work_rig()
		lantern_light.energy = 0.62 * n


## Эмоция на время: обвинили — shocked, обвиняет — angry (и показывает пальцем в сторону point_dir).
func set_emotion(e: String, seconds: float, point_dir: float = 0.0) -> void:
	if state == State.DEAD or state == State.GONE:
		return
	emotion = e
	_emotion_t = seconds
	_point_dir = point_dir
	if point_dir != 0.0:
		_face = signf(point_dir)
	body.queue_redraw()


## Говорит — рот открывается и закрывается, пока висит пузырь.
func talk(seconds: float) -> void:
	if _talk_t <= 0.0 and _speech_pose <= 0.01:
		_speech_time = 0.0
	_talk_t = maxf(_talk_t, seconds)
	_speech_focus_t = maxf(_speech_focus_t, seconds)


## Короткий замах у двери: кодовая фигура поднимает руку, спрайт наклоняется к створке.
func knock() -> void:
	if state == State.DEAD or state == State.GONE:
		return
	_knock_t = KNOCK_LEN
	_talk_t = maxf(_talk_t, KNOCK_LEN)
	look_at_x(position.x + 80.0, KNOCK_LEN)
	body.queue_redraw()


func current_face() -> String:
	if state == State.SCARED:
		return "scared"
	if _emotion_t > 0.0 and emotion != "":
		return "suspicious" if emotion == "point" else emotion
	if _talk_t > 0.0:
		return "talk" if fmod(_t * 6.0, 1.0) < 0.5 else "neutral"
	if _eyes_closed:
		return "blink"
	if working:
		return "relieved" if fmod(_t * 0.5 + _phase, 2.0) < 0.4 else "neutral"
	if cold:
		return "cold"
	match mood:
		"grief", "despair", "guilt", "exhaustion":
			return "sad"
		"fear":
			return "cold"         # дрожит и днём
		"rage":
			return "angry"
		"hope":
			return "relieved" if fmod(_t * 0.3 + _phase, 3.0) < 1.0 else "neutral"
	return "neutral"


## Повернуть голову к точке на поле (x в координатах посёлка) на seconds секунд.
## Дальше 160 единиц — до упора.
func look_at_x(x: float, seconds: float = 2.5) -> void:
	var t := clampf((x - position.x) / 160.0, -1.0, 1.0) * 0.8
	_turn_t = seconds
	if state == State.IDLE and absf(t) > 0.27 and not working and parcel < 0 and not door_portrait:
		_face_route(Vector2(signf(t), 0.0))
	if absf(t - turn) > 0.05:
		turn = t
		body.queue_redraw()


func look_ahead() -> void:
	if turn != 0.0:
		turn = 0.0
		body.queue_redraw()


## Начальный взгляд жителя задаётся относительно площади, чтобы толпа не была развёрнута в одну сторону.
func face_toward_x(x: float) -> void:
	var direction := signf(x - position.x)
	if is_zero_approx(direction):
		return
	_face = direction
	turn = 0.0
	_turn_t = 0.0
	_turn_from_texture = null
	_turn_blend = 1.0
	if lantern_light != null:
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
	body.scale = Vector2(_face, 1.0)
	body.queue_redraw()


## Отшатнуться от того, кто обвиняет: верх тела уходит в сторону dir (−1 / 1).
func recoil(dir: float, seconds: float = 1.4) -> void:
	lean_for(0.16 * signf(dir) if dir != 0.0 else 0.16, seconds)


func lean_for(amount: float, seconds: float) -> void:
	if state == State.DEAD or state == State.GONE:
		return
	_lean = amount
	_lean_t = seconds
	body.queue_redraw()


## Шепнуть соседу, который стоит в стороне x: повернуться, наклониться, пошевелить губами.
func whisper_to(x: float, seconds: float = 1.6) -> bool:
	if state != State.IDLE or working:
		return false
	look_at_x(x, seconds)
	lean_for(0.1 * signf(x - position.x), seconds)
	talk(seconds)
	return _talk_t > 0.0 and _lean != 0.0


## Начать действие сейчас (самотест и толпа). Пустое имя — случайное.
func start_fidget(f: String = "") -> void:
	if state != State.IDLE or working or cold:
		return
	if f == "":
		var choices := PackedStringArray()
		for candidate: String in FIDGETS:
			if not _fidget_history.has(candidate):
				choices.append(candidate)
		if choices.is_empty():
			choices = FIDGETS.duplicate()
		f = choices[_fidget_rng.randi_range(0, choices.size() - 1)]
	fidget = f
	_fidget_len = _fidget_rng.randf_range(1.8, 2.6)
	_fidget_t = _fidget_len
	fidget_count += 1
	_fidget_history.append(f)
	if _fidget_history.size() > 2:
		_fidget_history.remove_at(0)
	body.queue_redraw()


## Прогулка: несколько шагов в сторону, пауза и обратно на своё место. Только по свободному ходу без домов и стен.
func stroll(offset: Vector2, pause: float, arrived: Callable = Callable(), max_walk: float = 0.0) -> bool:
	if not is_free() or Juice.instant:
		return false
	var target := position + offset
	var path := _path_to(target)
	if path.is_empty() or path[-1].distance_to(target) > 2.0:
		return false
	if (max_walk <= 0.0 and path.size() != 1) or (max_walk > 0.0 and _path_length(path) > max_walk):
		return false
	_home = position
	_stroll_generation += 1
	strolling = true
	stroll_count += 1
	_stroll_move = true
	var started := _move_path(path, _path_length(path) / WALK_SPEED, 0.0, _stroll_rest.bind(pause, arrived, _stroll_generation))
	_stroll_move = false
	strolling = started
	return started


func _stroll_rest(pause: float, arrived: Callable, generation: int) -> void:
	if generation != _stroll_generation or not strolling or not is_inside_tree():
		return
	if arrived.is_valid():
		arrived.call()
	var waiting := create_tween()
	waiting.tween_interval(pause)
	waiting.tween_callback(_return_from_stroll.bind(generation))


func _return_from_stroll(generation: int) -> void:
	if generation != _stroll_generation:
		return
	if not strolling or not is_inside_tree() or state != State.IDLE:
		strolling = false
		return
	_stroll_move = true
	if not walk_to(_home, func() -> void: strolling = false):
		strolling = false
	_stroll_move = false


## Стоит без дела: можно шепнуть ему или начать действие.
func is_free() -> bool:
	return state == State.IDLE and shelter_position == ShelterPosition.OUTSIDE and not working and not cold \
		and parcel < 0 and not strolling and _talk_t <= 0.0 and fidget == "" and (_emotion_t <= 0.0 or emotion == "")


func _next_fidget_in() -> float:
	return _fidget_rng.randf_range(9.0, 16.0)


func set_cold(on: bool) -> void:
	if cold != on:
		cold = on
		body.queue_redraw()


const LABEL_SIZE := 14


func body_scale() -> Vector2:
	return body.scale


## Прямоугольники для раскладки и самотестов, в координатах фигурки.
## Длинное имя уменьшается до ширины таблички, не залезая на соседнее поле.
const LABEL_MAX_W := 72.0
const LABEL_MIN := 10


func label_size() -> int:
	var preferred := maxi(LABEL_MIN, roundi(LABEL_SIZE * ThemeFactory.text_scale))
	var w := _font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, preferred).x
	if w <= LABEL_MAX_W:
		return preferred
	return maxi(LABEL_MIN, floori(float(preferred) * LABEL_MAX_W / w))


func label_width() -> float:
	return _font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size()).x


func _map_view() -> VillageView:
	var parent := get_parent()
	return (parent as Crowd).view if parent is Crowd else null


func label_rect_local() -> Rect2:
	var w := label_width()
	var rect := Rect2(-w * 0.5 - 10.0, 6.0, w + 20.0, 24.0)
	rect.position += label_shift
	return rect


func body_rect_local() -> Rect2:
	var height := rendered_height()
	var extra := 26.0 if highlight and is_player else 0.0
	# Отметки переходят на свободную сторону, у поля оставляем одинаковый запас.
	var left := MARK_X + 12.0 if marks_left and has_marks() else 23.0
	var right := MARK_X + 12.0 if not marks_left and has_marks() else 23.0
	return Rect2(-left, -height - extra, left + right, height + 2 + extra)


## Высота по текущей анимации или исходному силуэту, общая для реплик, меток и столкновений.
func rendered_height() -> float:
	if _rig_live:
		return maxf(_rig_dimensions.y, 1.0)
	return _figure_height()


func has_marks() -> bool:
	return eye_level > 0 or not badges.is_empty() or pact


func set_highlight(on: bool) -> void:
	highlight = on
	_redraw()


## Где стрелка метки «Вы» — для самотестов, в координатах экрана.
func marker_rect_global() -> Rect2:
	var tip := _highlight_tip()
	return _tag_global_rect(Rect2(tip - Vector2(9.0, 12.0), Vector2(18.0, 12.0)))


func _highlight_tip() -> Vector2:
	var top := Vector2(0.0, -rendered_height())
	if body != null and tag != null and is_inside_tree():
		top = tag.get_global_transform_with_canvas().affine_inverse() * (body.get_global_transform_with_canvas() * top)
	return top + Vector2(0.0, -8.0 + 2.0 * sin(_t * 5.0))


## Зона касания в координатах экрана: не меньше 84×108 px (≈ 48 dp), даже если фигурка мелкая.
func hit_rect_global() -> Rect2:
	var height := rendered_height()
	var canvas := get_global_transform_with_canvas()
	var c := canvas * Vector2(0, -height * 0.5)
	var sc := canvas.get_scale().abs()
	var half := Vector2(maxf(42.0, 30.0 * sc.x), maxf(54.0, (height * 0.5 + 6.0) * sc.y))
	return Rect2(c - half, half * 2.0)


func hit_label(global_pos: Vector2) -> bool:
	return map_show_name and tag != null and tag.is_visible_in_tree() and label_rect_global().has_point(global_pos)


func hit_badge(global_pos: Vector2) -> bool:
	if not has_marks() or tag == null or not tag.is_visible_in_tree():
		return false
	var point := tag.get_global_transform_with_canvas().affine_inverse() * global_pos
	var x := -MARK_X if marks_left else MARK_X
	if absf(point.x - x) > 12:
		return false
	if eye_level > 0 and absf(point.y + 66) <= 12:
		return true
	for i in mini(2, badges.size()):
		if absf(point.y + 47 - i * 25) <= 12:
			return true
	return false


func set_marks(level: int, b: PackedStringArray, has_pact: bool) -> void:
	var grew := level > eye_level
	eye_level = level
	badges = b
	pact = has_pact
	_redraw()
	if grew and not Juice.instant:
		var t := create_tween()
		t.tween_method(func(v: float) -> void:
			_eye_pop = v
			_redraw(), 1.0, 0.0, 0.5).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Отклик на тап: обводка подписи, тело сохраняет форму.
func poke() -> void:
	if state != State.IDLE or Juice.instant:
		return
	var t := create_tween()
	t.tween_method(func(value: float) -> void:
		_tap_glow = value
		tag.queue_redraw(), 1.0, 0.0, 0.35)


func _global_rect(r: Rect2) -> Rect2:
	var t := get_global_transform_with_canvas()
	var a := t * r.position
	var b := t * r.end
	return Rect2(a, b - a).abs()


func _tag_global_rect(r: Rect2) -> Rect2:
	var t := tag.get_global_transform_with_canvas() if tag != null else get_global_transform_with_canvas()
	var a := t * r.position
	var b := t * r.end
	return Rect2(a, b - a).abs()


## Точка над головой — сюда указывает хвостик пузыря с репликой.
func head_global() -> Vector2:
	var source := body if body != null else self
	return source.get_global_transform_with_canvas() * Vector2(0, -rendered_height())


## Палец на голове или на значках справа от неё (выше плеч), а не у ног.
func over_marks(global_pos: Vector2) -> bool:
	if hit_badge(global_pos):
		return true
	var shoulders := (get_global_transform_with_canvas() * Vector2(0, -rendered_height() * 0.62)).y
	return global_pos.y < shoulders


func label_rect_global() -> Rect2:
	return _tag_global_rect(label_rect_local())


## Расстояние таблички от ног с учётом масштаба камеры, в экранных пикселях.
func label_shift_screen() -> float:
	if tag == null or not is_inside_tree():
		return label_shift.length()
	return tag.get_global_transform_with_canvas().basis_xform(label_shift).length()


func body_rect_global() -> Rect2:
	return _global_rect(body_rect_local())


## На краю поля подпись остаётся видимой, пока на экране видна часть тела.
func at_field_edge_or_inside() -> bool:
	var map_view := _map_view()
	if map_view == null:
		return true
	var field := map_view.field_rect_global()
	if not field.has_area():
		return true
	return field.grow(7.0).intersects(body_rect_global())


## Самый высокий рост среди внешностей (config/looks*.tres); проверяется тестом --crowd.
const LOOK_HEIGHT_MAX := 1.07



# =============================================================
# Состояния
# =============================================================
## Поворот рассчитывается для каждого отрезка, в том числе при обходе стены.
func run_to(target: Vector2, dur: float = 0.75, delay: float = 0.0, door_house: int = -1,
		finished: Callable = Callable()) -> bool:
	strolling = false
	return _move_path(_path_to(target, door_house), dur, delay, finished)


## Для шага фактическая длина маршрута определяет длительность.
func walk_to(target: Vector2, finished: Callable = Callable()) -> bool:
	if not _stroll_move:
		strolling = false
	var path := _path_to(target)
	return _move_path(path, _path_length(path) / WALK_SPEED, 0.0, finished)


func carry_to(kind: JobDef.Kind, destination: Vector2, finished: Callable) -> bool:
	if kind not in [JobDef.Kind.WATER, JobDef.Kind.WOOD, JobDef.Kind.FISH]:
		return false
	if state in [State.DEAD, State.GONE] or shelter_position == ShelterPosition.INSIDE:
		return false
	var path := _path_to(destination)
	if path.is_empty() or path[-1].distance_to(destination) > 2.0:
		return false
	stop_route()
	var set_down := func() -> void: _handle_parcel(kind, 1.0, 0.0, finished)
	var carry := func() -> void:
		if _move_path(path, _path_length(path) / WALK_SPEED, 0.0, set_down):
			parcel = kind
	if absf(path[0].x - position.x) > 2.0:
		_face_route(path[0] - position)
	_handle_parcel(kind, 0.0, 1.0, carry)
	return true


func _handle_parcel(kind: JobDef.Kind, from: float, to: float, finished: Callable) -> void:
	parcel = kind
	_parcel_lift = from
	_route_active = true
	body.queue_redraw()
	_tw = create_tween()
	_tw.tween_property(self, "_parcel_lift", to, PARCEL_HANDLING_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_tw.tween_callback(func() -> void:
		_tw = null
		_parcel_lift = -1.0
		parcel = -1
		_route_active = false
		body.queue_redraw()
		finished.call())


## Отменяет текущий маршрут, сохраняя фигуру на достигнутом месте.
func stop_route() -> void:
	_interrupt_threshold_exit()
	parcel = -1
	_parcel_lift = -1.0
	if not _route_active or state in [State.DEAD, State.GONE]:
		return
	if _tw != null and _tw.is_valid():
		_tw.kill()
	_tw = null
	_route_active = false
	_route_speed = 0.0
	_turn_t = 0.0
	turn = 0.0
	_turn_from_texture = null
	_turn_blend = 1.0
	_gait_frame = -1
	_last_position = position
	strolling = false
	_settle_idle()
	_redraw()


func _move_path(path: PackedVector2Array, duration: float, delay: float, finished: Callable) -> bool:
	parcel = -1
	_parcel_lift = -1.0
	if state == State.DEAD or state == State.GONE or shelter_position == ShelterPosition.INSIDE:
		return false
	if _tw != null:
		_tw.kill()
		_tw = null
	if path.is_empty():
		_route_active = false
		_settle_idle()
		return false
	_interrupt_threshold_exit()
	var target := path[path.size() - 1]
	var total := _path_length(path)
	if Juice.instant or total < 0.25:
		position = target
		_finish_motion(finished)
		return true
	_turn_t = 0.0
	turn = 0.0
	var move_duration := FolkMotion.route_duration(total, duration)
	_route_active = true
	_route_speed = total / move_duration
	_gait_span = FolkMotion.cycle_distance(_route_speed)
	_last_position = position
	_settle_idle()
	_tw = create_tween()
	if delay > 0.0:
		_tw.tween_interval(delay)
	var here := position
	for i in path.size():
		var point := path[i]
		var offset := point - here
		var length := offset.length()
		if length > 0.01:
			var segment_time := move_duration * length / total
			_tw.tween_callback(_face_route.bind(offset))
			_tw.tween_callback(func() -> void: state = State.RUN)
			_tw.tween_property(self, "position", point, segment_time).set_trans(Tween.TRANS_LINEAR)
			if i + 1 < path.size():
				var next_heading := path[i + 1] - point
				_tw.parallel().tween_callback(_glance_at_corner.bind(next_heading)).set_delay(maxf(0.0, segment_time - FolkMotion.TURN_LOOK_SECONDS))
		here = point
	_tw.tween_callback(_finish_motion.bind(finished))
	return true


## Взгляд уходит к повороту на последних шагах текущего отрезка.
func _glance_at_corner(offset: Vector2) -> void:
	if absf(offset.x) > 0.01 and FolkMotion.view_for(offset, _view) == FolkMotion.View.SIDE:
		var side := signf(offset.x)
		if _view != FolkMotion.View.SIDE or side != _face:
			turn = side * 0.58
			_turn_t = FolkMotion.TURN_LOOK_SECONDS * 1.8
			body.queue_redraw()


func _face_route(offset: Vector2) -> void:
	var new_view := FolkMotion.view_for(offset, _view)
	var side := FolkMotion.facing_side(offset, new_view, _face)
	if new_view == _view and side == _face:
		return
	var previous_texture := _active_texture()
	var previous_face := _face
	var previous_view := _view
	_view = new_view
	_face = side
	body.scale = Vector2(_face, 1.0)
	_gait_frame = -1
	var next_texture := _active_texture()
	var image_changed := previous_texture != next_texture or previous_face != side
	if previous_texture != null and image_changed and _is_realistic_sprite(previous_texture) and _is_realistic_sprite(next_texture):
		_turn_from_texture = previous_texture
		_turn_profile = null
		if previous_view != FolkMotion.View.SIDE and new_view != FolkMotion.View.SIDE:
			var profile := directional_tex(sprite_id, FolkMotion.View.SIDE, hero_hat_id)
			if profile != previous_texture and profile != next_texture and _is_realistic_sprite(profile):
				_turn_profile = profile
		_turn_from_face = previous_face
		_turn_blend = 0.0
	else:
		_turn_from_texture = null
		_turn_blend = 1.0
	if lantern_light != null:
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
	body.queue_redraw()


func _finish_motion(callback: Callable) -> void:
	parcel = -1
	_route_active = false
	_route_speed = 0.0
	_settle_idle()
	if callback.is_valid():
		callback.call()
	# После прогулки или короткого перемещения житель не должен навсегда
	# сохранять направление последнего отрезка маршрута. Дела и новые пути
	# ниже зададут собственное направление через callback.
	if state == State.IDLE and not working and not door_portrait and not _door_latch.is_finite():
		var holder := get_parent()
		if holder is Crowd and (holder as Crowd).view != null:
			look_at_x((holder as Crowd).view.def.square_center.x, 1.6)
	arrived.emit()


func _path_to(target: Vector2, door_house: int = -1) -> PackedVector2Array:
	if not target.is_finite():
		return PackedVector2Array()
	var holder := get_parent()
	if holder is Crowd:
		return (holder as Crowd).walk_route(position, target, door_house)
	return PackedVector2Array([target])


func _path_length(path: PackedVector2Array) -> float:
	var total := 0.0
	var here := position
	for point in path:
		total += here.distance_to(point)
		here = point
	return total


## Встал к делу или отошёл. t — инструмент по виду дела.
func set_working(on: bool, t: String = "", site: JobDef = null, duration: float = 3.0) -> void:
	if working == on and (not on or t == tool):
		return
	working = on
	tool = t if on else ""
	_work_duration = maxf(duration, 0.1)
	_work = 0.0
	fishing_water = Vector2.INF
	_water_contact = Vector2.INF
	_water_bench = Vector2.INF
	_oil_port = Vector2.INF
	if tool in ["axe", "bucket", "can"]:
		_prepare_work_site(site)
	if get_parent() is Crowd:
		var owner_view := (get_parent() as Crowd).view
		if owner_view != null and owner_view.jobs_layer != null:
			owner_view.jobs_layer.invalidate_markers()
			if tool == "oar":
				fishing_water = owner_view.jobs_layer.fishing_cast(self)
				_chop_side = _face if absf(fishing_water.x - position.x) < 3.0 or not fishing_water.is_finite() else signf(fishing_water.x - position.x)
	_fishing_rod.visible = working and tool == "oar" and not _uses_work_rig() and not door_portrait
	queue_redraw()
	if working and is_player:
		_view = FolkMotion.View.FRONT
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
		lantern_light.visible = night > 0.05 and not _uses_work_rig()
	elif working and _view == FolkMotion.View.REAR:
		_face_route(Vector2(_face, 0.0))
	_work_item.hide()
	if not _uses_work_rig():
		_field_work.hide()
	body.queue_redraw()


func _prepare_work_site(site: JobDef) -> void:
	var kind := JobDef.Kind.WATER
	match tool:
		"axe": kind = JobDef.Kind.WOOD
		"can": kind = JobDef.Kind.LAMP
	var crowd := get_parent() as Crowd
	if site == null and crowd != null:
		var nearest := INF
		for candidate: JobDef in crowd.day_jobs:
			var distance := position.distance_squared_to(candidate.pos)
			if candidate.kind == kind and distance < nearest:
				nearest = distance
				site = candidate
	_chop_side = _face
	_split_age = 1.0
	if site == null:
		return
	if tool == "bucket":
		var anchor := JobLayer.station_anchor(site)
		_water_contact = anchor - Vector2(0, JobLayer.station_height(site) * 0.73)
		_water_bench = anchor + JobLayer.WATER_BENCH_OFFSET - Vector2(0, JobLayer.WATER_BENCH_HEIGHT * 0.75)
		_chop_side = 1.0 if _water_contact.x >= position.x else -1.0
	elif tool == "can":
		_oil_port = JobLayer.lamp_fill_point(site)
		_chop_side = 1.0 if _oil_port.x >= position.x else -1.0
	else:
		_chop_side = -1.0 if position.x > site.pos.x else 1.0


func _uses_work_rig() -> bool:
	return not door_portrait and sprite_id > 0 and (
		(working and (tool in ["axe", "bucket", "can"] or (tool == "oar" and fishing_water.is_finite())))
		or parcel >= 0 or _door_latch.is_finite())


## Инструмент для вида дела.
static func tool_for(kind: JobDef.Kind) -> String:
	match kind:
		JobDef.Kind.WATER: return "bucket"
		JobDef.Kind.WOOD: return "axe"
		JobDef.Kind.LAMP: return "can"
		JobDef.Kind.FISH: return "oar"
		JobDef.Kind.TALISMAN: return "chalk"
	return ""


func scare(seconds: float = 1.2) -> void:
	if state != State.IDLE:
		return
	state = State.SCARED
	body.queue_redraw()
	if Juice.instant:
		_settle_idle()
		return
	var recovery := create_tween()
	recovery.tween_interval(seconds)
	recovery.tween_callback(func() -> void:
		if state == State.SCARED:
			_settle_idle())


func die() -> void:
	if state == State.DEAD or state == State.GONE:
		return
	_reset_threshold_pose()
	if _tw != null:
		_tw.kill()
	_route_active = false
	parcel = -1
	_parcel_lift = -1.0
	_route_speed = 0.0
	_turn_from_texture = null
	_walk_weight = 0.0
	_gait_frame = -1
	set_working(false)
	state = State.DEAD
	body.queue_redraw()
	if Juice.instant:
		body.visible = false
		_redraw()
		return
	_tw = create_tween()
	_tw.tween_property(body, "rotation", -0.08 * _face, 0.10).set_trans(Tween.TRANS_SINE)
	_tw.tween_property(body, "rotation", 0.48 * _face, 0.17).set_trans(Tween.TRANS_SINE)
	_tw.parallel().tween_property(body, "position", Vector2(3.0 * _face, 2.0), 0.17)
	_tw.tween_property(body, "rotation", 1.47 * _face, 0.23).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_tw.parallel().tween_property(body, "position", Vector2(10.0 * _face, 0.0), 0.23)
	_tw.tween_property(body, "rotation", 1.41 * _face, 0.09).set_trans(Tween.TRANS_SINE)
	_tw.tween_property(body, "modulate:a", 0.0, 0.24)
	_tw.tween_callback(func() -> void:
		body.visible = false
		_redraw())


func walk_off(dir: float) -> void:
	if state == State.GONE or _departing:
		return
	_departing = true
	if Juice.instant:
		state = State.GONE
		visible = false
		return
	var crowd := get_parent() as Crowd
	var exit := position + Vector2(dir * 240.0, 30.0)
	if crowd != null:
		exit = crowd.walk_clamp(exit)
	if not walk_to(exit, _fade_out_of_village):
		_fade_out_of_village()


func _fade_out_of_village() -> void:
	state = State.GONE
	_door_fade = create_tween()
	_door_fade.tween_property(self, "modulate:a", 0.0, 0.28)
	_door_fade.tween_callback(hide)


func wait_at_shelter() -> void:
	shelter_position = ShelterPosition.THRESHOLD


func enter_shelter(point: Vector2, animated: bool, opened: Callable = Callable(),
		latch: Vector2 = Vector2.INF, inside: Vector2 = Vector2.INF) -> void:
	if shelter_position == ShelterPosition.INSIDE:
		return
	wait_at_shelter()
	var cross_threshold := func() -> void:
		if latch.is_finite() and inside.is_finite():
			_reach_threshold(latch, inside, opened)
			return
		if opened.is_valid():
			opened.call()
		if animated and not Juice.instant:
			_door_fade = create_tween()
			_door_fade.tween_property(self, "modulate:a", 0.0, 0.21)
			_door_fade.tween_callback(_sit_inside)
		else:
			_sit_inside()
	if animated and not Juice.instant and point.is_finite() and position.distance_to(point) <= 95.0:
		if run_to(point, 0.36, 0.0, -1, cross_threshold):
			return
	# При открытии главы и тихом обновлении поля люди уже находятся внутри по состоянию матча.
	# Анимация издалека не должна переносить видимого человека прямо через стену.
	if animated:
		return
	if _tw != null:
		_tw.kill()
		_tw = null
	_sit_inside()


func _reach_threshold(latch: Vector2, inside: Vector2, opened: Callable) -> void:
	_door_latch = latch
	_door_reach = 0.0
	_face = 1.0 if latch.x >= position.x else -1.0
	body.queue_redraw()
	_door_fade = create_tween()
	_door_fade.tween_property(self, "_door_reach", 1.0, 0.23).set_trans(Tween.TRANS_SINE)
	_door_fade.tween_callback(func() -> void:
		if opened.is_valid():
			opened.call())
	_door_fade.tween_interval(0.04)
	_door_fade.tween_property(self, "_door_reach", 0.0, 0.08)
	_door_fade.tween_callback(func() -> void:
		_door_latch = Vector2.INF
		_threshold_stride(inside))
	_door_fade.tween_property(self, "position", inside, THRESHOLD_STEP)
	_door_fade.parallel().tween_property(self, "modulate:a", 0.0, 0.17).set_delay(0.10)
	_door_fade.tween_callback(_sit_inside)


func _threshold_stride(target: Vector2) -> void:
	_face_route(target - position)
	state = State.RUN
	_gait_span = FolkMotion.cycle_distance(WALK_SPEED)
	_last_position = position
	body.queue_redraw()


func _sit_inside() -> void:
	_door_latch = Vector2.INF
	_door_reach = 0.0
	shelter_position = ShelterPosition.INSIDE
	state = State.IDLE
	hide()


func exit_shelter(point: Vector2, target: Vector2, inside: Vector2 = Vector2.INF) -> void:
	if not point.is_finite():
		return
	var animated := not Juice.instant
	restore_alive(inside if animated and inside.is_finite() else point)
	shelter_position = ShelterPosition.EXITING
	if not animated:
		_walk_from_threshold(target)
		return
	modulate.a = 0.0
	_door_fade = create_tween()
	_door_fade.tween_property(self, "modulate:a", 1.0, 0.19)
	if position.distance_to(point) > 1.0:
		_threshold_stride(point)
		_door_fade.parallel().tween_property(self, "position", point, THRESHOLD_STEP)
	_door_fade.tween_callback(_walk_from_threshold.bind(target))


func _walk_from_threshold(target: Vector2) -> void:
	_door_fade = null
	if not walk_to(target, _finish_exit):
		_finish_exit()


func _finish_exit() -> void:
	shelter_position = ShelterPosition.OUTSIDE


func _interrupt_threshold_exit() -> void:
	if shelter_position != ShelterPosition.EXITING or _door_fade == null:
		return
	_reset_threshold_pose()
	modulate.a = 1.0
	_finish_exit()
	_settle_idle()


func _reset_threshold_pose() -> void:
	if _door_fade != null:
		_door_fade.kill()
		_door_fade = null
	_door_latch = Vector2.INF
	_door_reach = 0.0


## Модель матча имеет приоритет над старой анимацией ухода или смерти.
func restore_alive(target: Vector2) -> void:
	if _tw != null and _tw.is_running():
		_tw.kill()
	_tw = null
	_route_active = false
	parcel = -1
	_parcel_lift = -1.0
	_route_speed = 0.0
	_reset_threshold_pose()
	shelter_position = ShelterPosition.OUTSIDE
	_departing = false
	state = State.IDLE
	position = target
	_last_position = target
	_walk_weight = 0.0
	_view = FolkMotion.View.FRONT
	_gait_frame = -1
	if lantern_light != null:
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
	visible = true
	modulate.a = 1.0
	if body != null:
		body.visible = true
		body.modulate.a = 1.0
		body.rotation = 0.0
		body.position = Vector2.ZERO
		body.scale = Vector2(_face, 1.0)
		body.queue_redraw()
	if tag != null:
		tag.visible = true
	_redraw()


func _settle_idle() -> void:
	if state == State.RUN and _walk_weight > 0.12:
		_stop_pose = _walk_weight
	state = State.IDLE
	body.position = Vector2.ZERO
	body.scale = Vector2(_face, 1.0)
	body.queue_redraw()


func _process(delta: float) -> void:
	if tag != null:
		var in_field := at_field_edge_or_inside()
		if in_field != _tag_in_field:
			_tag_in_field = in_field
			tag.queue_redraw()
		var map_view := _map_view()
		var zoom := maxf(map_view.scale.x, 0.01) if map_view != null else 1.0
		var tag_scale := 1.0 / zoom
		if not is_equal_approx(tag.scale.x, tag_scale):
			tag.scale = Vector2.ONE * tag_scale
		if has_marks() and map_view != null:
			var bounds := map_view.field_rect_global()
			var screen_x := tag.get_global_transform_with_canvas().origin.x
			var left_room := screen_x - bounds.position.x
			var right_room := bounds.end.x - screen_x
			var tag_scale_x := maxf(absf(tag.get_global_transform_with_canvas().basis_xform(Vector2.RIGHT).x), 0.01)
			var next_marks_left := right_room < left_room and right_room < (MARK_X + 20.0) * tag_scale_x
			if next_marks_left != marks_left:
				marks_left = next_marks_left
				tag.queue_redraw()
	_t += delta
	var offset := position - _last_position if _last_position.is_finite() else Vector2.ZERO
	var travelled := offset.length()
	_last_position = position
	if _turn_from_texture != null:
		_turn_blend = minf(1.0, _turn_blend + delta / TURN_BLEND_SECONDS)
		body.queue_redraw()
		if _turn_blend >= 1.0:
			_turn_from_texture = null
	if _knock_t > 0.0:
		_knock_t = maxf(0.0, _knock_t - delta)
		_anim_step(delta)
	var walk_target := 1.0 if state == State.RUN and travelled > 0.0 and not Juice.instant else 0.0
	_walk_weight = move_toward(_walk_weight, walk_target, delta * (7.5 if walk_target > 0.0 else 5.2))
	var next_frame := -1
	var next_mix := 0.0
	if walk_target > 0.0:
		var previous_foot := floori(_walk * 2.0)
		_gait_dir = offset / travelled
		_walk = fmod(_walk + travelled / _gait_span, 1.0)
		if previous_foot != floori(_walk * 2.0) and get_parent() is Crowd:
			(get_parent() as Crowd).play_footfall(self)
		if _has_gait(sprite_id, _view):
			var frame := _walk * GAIT_FRAMES
			next_frame = floori(frame)
			next_mix = smoothstep(0.83, 1.0, frame - next_frame)
	if next_frame != _gait_frame or not is_equal_approx(next_mix, _gait_mix):
		_gait_frame = next_frame
		_gait_mix = next_mix
		body.queue_redraw()
	if state == State.IDLE and working:
		if tool in ["bucket", "can", "oar"] and _uses_work_rig():
			_work = minf(_work + delta / _work_duration, 1.0)
		else:
			_work = fmod(_work + delta * (0.62 if tool == "axe" else 0.9), 1.0)
	var pose: Dictionary = pose_now()[1]
	var speech_target := 1.0 if _talk_t > 0.0 and state == State.IDLE and not working and parcel < 0 else 0.0
	_speech_pose = move_toward(_speech_pose, speech_target, delta * 5.0)
	if _speech_pose > 0.0:
		_speech_time += delta
	_stop_pose = move_toward(_stop_pose, 0.0, delta * 4.5)
	var tilt_target := float(pose.get("lean", 0.0)) * 0.45 + float(pose.get("tilt", 0.0)) * 0.25
	var tilt_before := _render_tilt
	_render_tilt = lerpf(_render_tilt, tilt_target, 1.0 - exp(-9.0 * delta))
	if absf(_render_tilt - tilt_before) > 0.0001:
		body.queue_redraw()
	if _field_work.visible and _uses_work_rig():
		_update_field_work()
	elif _rig_live and _rig_mat != null:
		_rig_step(delta, pose)
	if _parcel_lift >= 0.0 or _door_latch.is_finite():
		body.queue_redraw()
	if _work_item.visible or _player_lamp.visible or _brooch.visible:
		_place_items(pose)
	if _fishing_rod.visible:
		if fishing_water.is_finite() and absf(fishing_water.x - position.x) > 2.0:
			_face = signf(fishing_water.x - position.x) * _work_side
		_fishing_rod.queue_redraw()
	if highlight:
		_redraw()
	if _emotion_t > 0.0:
		_emotion_t -= delta
		if _emotion_t <= 0.0:
			emotion = ""
			_point_dir = 0.0
	if _talk_t > 0.0:
		_talk_t -= delta
	if _speech_focus_t > 0.0:
		_speech_focus_t = maxf(0.0, _speech_focus_t - delta)
		if tag != null:
			tag.queue_redraw()
	if _turn_t > 0.0:
		_turn_t -= delta
		if _turn_t <= 0.0:
			look_ahead()
	if _lean_t > 0.0:
		_lean_t -= delta
		if _lean_t <= 0.0:
			_lean = 0.0
			body.queue_redraw()
	_fidget_step(delta)
	var f := current_face()
	if f != _last_face:
		_last_face = f
		body.queue_redraw()
	match state:
		State.IDLE:
			_blink_in -= delta
			if _blink_in <= 0.0:
				_eyes_closed = not _eyes_closed
				_blink_in = 0.12 if _eyes_closed else 2.2 + fmod(_t * 0.37 + _phase, 2.5)
				body.queue_redraw()
			if working:
				# Запросы перерисовки объединяются движком до игрового кадра.
				if tool == "axe":
					_split_age += delta
					queue_redraw()
				_anim_step(delta)
				body.scale = Vector2(_face, 1.0)
				body.position = Vector2.ZERO
				return
			if _walk_weight > 0.01:
				_anim_step(delta)
			elif fidget != "":
				_anim_step(delta)
			# Дыхание уже рассчитано для грудной клетки в _rig_step.
			body.scale = Vector2(_face, 1.0)
			var chill_speed := 2.4
			var sway_size := 0.22 if cold else 0.10
			body.position = Vector2(sin(_t * chill_speed + _phase) * sway_size, 0.0)
			if door_portrait:
				body.queue_redraw()
		State.RUN:
			body.scale = Vector2(_face, 1.0)
			body.position = Vector2.ZERO
			_anim_step(delta)
		State.SCARED:
			body.position.x = sin(_t * 3.5 + _phase) * 0.25


func _fidget_step(delta: float) -> void:
	if fidget != "":
		var half_before := _fidget_t > _fidget_len * 0.5
		_fidget_t -= delta
		var busy := state != State.IDLE or working or parcel >= 0 or cold or (_emotion_t > 0.0 and emotion != "")
		if _fidget_t <= 0.0 or busy:
			fidget = ""
			_fidget_in = _next_fidget_in()
			body.queue_redraw()
		elif fidget == "scratch" and half_before and _fidget_t <= _fidget_len * 0.5:
			body.queue_redraw()      # рука переходит на другое место затылка
		return
	if not fidgets_on or fidgets_managed or state != State.IDLE or working or parcel >= 0 or cold or _talk_t > 0.0:
		return
	if _fidget_in <= 0.0:
		_fidget_in = _fidget_rng.randf_range(2.0, 8.0)
	_fidget_in -= delta
	if _fidget_in <= 0.0:
		start_fidget()


## Поза действия поверх обычной.
func _fidget_pose(pose: Dictionary) -> String:
	match fidget:
		"scratch":
			var progress := 1.0 - _fidget_t / maxf(_fidget_len, 0.01)
			var reach := smoothstep(0.04, 0.3, progress) * (1.0 - smoothstep(0.68, 0.96, progress))
			pose["arm_r"] = lerpf(0.12, 2.75, reach)
			pose["tilt"] = 0.12 * reach
			return "confused"
		"sky":
			pose["look"] = Vector2(sin(_t * 1.2 + _phase) * 0.3, -1.0)
			pose["tilt"] = -0.14 + sin(_t * 0.9 + _phase) * 0.025
			return ""
		"stretch":
			pose["arm_l"] = 2.85
			pose["arm_r"] = 2.85
			pose["breath"] = 1.0
			return "relieved"
		"arms":
			pose["arm_l"] = 1.15
			pose["arm_r"] = 1.15
			return ""
		"shift":
			pose["walk"] = fmod((1.0 - _fidget_t / maxf(_fidget_len, 0.01)) * 0.5, 1.0)
			pose["amp"] = 0.45
			pose["lean"] = 0.05
			return ""
		"listen":
			pose["look"] = Vector2(0.7 * _face, -0.15)
			pose["tilt"] = 0.08 + sin(_t * 2.0 + _phase) * 0.02
			return "suspicious"
		"warm":
			pose["arm_l"] = 1.15 + sin(_t * 5.0 + _phase) * 0.07
			pose["arm_r"] = 1.15 - sin(_t * 5.0 + _phase) * 0.07
			pose["shiver"] = true
			return "cold"
	return ""


## Движение обновляется каждый игровой кадр. CanvasItem объединяет запросы до отрисовки,
## поэтому отдельный предел 24 Гц давал заметные рывки при лимите игры 60 кадров.
func _anim_step(_delta: float) -> void:
	if (_rig_live or _field_work.visible) and not door_portrait:
		return       # фотографию двигает шейдер, перерисовывать тело не нужно
	body.queue_redraw()
	queue_redraw()


# =============================================================
# Рисование
# =============================================================
func _redraw() -> void:
	queue_redraw()
	if tag != null:
		tag.queue_redraw()


static func _foot_shadow() -> Texture2D:
	if _foot_shadow_texture != null:
		return _foot_shadow_texture
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color(0.015, 0.012, 0.02, 0.38), Color(0.015, 0.012, 0.02, 0.12), Color(0.015, 0.012, 0.02, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.width = 96
	texture.height = 40
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(0.5, 0.0)
	_foot_shadow_texture = texture
	return _foot_shadow_texture


## Тень, кольцо «Вы» и надгробие — на земле, в общем порядке по глубине.
const MEMORIAL := preload("res://assets/village/realistic/prop_graves.png")


func strike_point() -> Vector2:
	var height := _figure_height() * 0.97
	return Vector2(_chop_side * height * 0.34, -height * 0.29)


func split_log() -> void:
	_split_age = 0.0
	queue_redraw()


func _draw_chopping_block() -> void:
	var hit := strike_point()
	var base := Vector2(hit.x, 1.0)
	var length := clampf(-hit.y * 0.48, 9.0, 16.0)
	var top := hit + Vector2(0, length)
	draw_colored_polygon(Art.ellipse(base, Vector2(14, 3.6), 16), Color(0.04, 0.02, 0.01, 0.48))
	draw_texture_rect_region(BARK, Rect2(top - Vector2(10, 0), Vector2(20, base.y - top.y)), Rect2(33, 132, 218, 125))
	draw_colored_polygon(Art.ellipse(top, Vector2(10, 2.9), 20), Color("926842"))
	draw_colored_polygon(Art.ellipse(top, Vector2(8.7, 2.2), 20), Color("b18c64"))
	var fall := smoothstep(0.0, 0.36, _split_age) if _split_age < 0.58 else 0.0
	for side: int in [-1, 1]:
		var foot := top + Vector2(side * (2.9 + fall * 6.0), fall * fall * (base.y - top.y - 2.5))
		draw_set_transform(foot, side * fall * 1.50)
		draw_texture_rect_region(BARK, Rect2(-2.9, -length, 5.8, length), Rect2(116 + side * 42, 139, 60, 113))
		draw_colored_polygon(Art.ellipse(Vector2(0, -length), Vector2(2.95, 1.2), 10), Color("d2a773"))
		if fall > 0.02:
			draw_line(Vector2(-side * 2.4, -length), Vector2(-side * 2.4, 0), Color("cd9c63"), 1.1)
	draw_set_transform(Vector2.ZERO)


func _draw() -> void:
	if state == State.GONE:
		return
	var shadow_alpha := lerpf(0.15, 0.25, night)
	draw_texture_rect(_foot_shadow(), Rect2(-23, -5, 46, 15), false, Color(1, 1, 1, shadow_alpha))
	if working and tool == "axe" and _rig_dimensions.y > 0 and state == State.IDLE:
		_draw_chopping_block()
	if state == State.DEAD:
		# Центральный камень из группы у кладбища.
		var tint := Color.WHITE.lerp(Color("8393af"), night)
		draw_texture_rect_region(MEMORIAL, Rect2(-11, -34, 22, 36), Rect2(151, 0, 150, 247), tint)
	if highlight and state != State.DEAD:
		var p := 0.5 + 0.5 * sin(_t * 4.0)
		var ring := _ellipse(Vector2(0, 2), Vector2(24.0 + 4.0 * p, 8.0 + 1.5 * p), 26)
		ring.append(ring[0])
		draw_polyline(ring, Color(ThemeFactory.LAMP, 0.5 + 0.45 * p), 3.0, true)


## Отметки, стрелка «Вы» и имя в тёмной капсуле.
func _draw_tag() -> void:
	if state == State.GONE or not at_field_edge_or_inside():
		return
	if state != State.DEAD:
		_draw_marks()
	if highlight and is_player and state != State.DEAD:
		var tip := _highlight_tip()
		tag.draw_colored_polygon(PackedVector2Array([tip + Vector2(-9.0, -12.0), tip + Vector2(9.0, -12.0), tip]), ThemeFactory.LAMP)
	if not map_show_name:
		return
	var lr := label_rect_local()
	var label_anchor := Vector2(
		clampf(0.0, lr.position.x + 5.0, lr.end.x - 5.0),
		clampf(0.0, lr.position.y, lr.end.y)
	)
	if label_shift_screen() > 10.0:
		tag.draw_line(Vector2.ZERO, label_anchor, Color(Art.INK, 0.88), 3.2, true)
		tag.draw_line(Vector2.ZERO, label_anchor, Color(ThemeFactory.LAMP_D, 0.96), 1.35, true)
	var col := ThemeFactory.LAMP if is_player or highlight else Color(1, 1, 1, 0.95 if state != State.DEAD else 0.45)
	var plaque_shade := Color(0.83, 0.84, 0.86, 0.70) if state == State.DEAD else Color.WHITE
	if is_player:
		plaque_shade = Color(1.3, 1.12, 0.92)
	PhotoArt.panel(tag, lr, &"wood", plaque_shade)
	if state != State.DEAD:
		var speaking := _speech_focus_t > 0.0
		if speaking:
			var focus_alpha := 0.34 + 0.36 * clampf(_speech_focus_t, 0.0, 1.0)
			Art.shape(tag, Art.rrect(lr.grow(2.0), 8.0), Color(0, 0, 0, 0), Color(ThemeFactory.LAMP, focus_alpha), 2.2)
		var name_line := ThemeFactory.LAMP if speaking else identity_color
		var line_alpha := 0.95 if speaking else 0.9 + 0.1 * _tap_glow
		var line_width := 2.8 if speaking else 2.0 + _tap_glow
		tag.draw_line(Vector2(lr.position.x + 9, lr.end.y - 2.0), Vector2(lr.end.x - 9, lr.end.y - 2.0), Color(name_line, line_alpha), line_width)
	var w := _font.get_string_size(who, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size()).x
	var baseline := Vector2(lr.get_center().x - w * 0.5, lr.end.y - 6.0)
	tag.draw_string_outline(_font, baseline, who, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size(), 2, Color(Art.INK, 0.9))
	tag.draw_string(_font, baseline, who, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size(), col)


const EYE_COLORS := [Color(0, 0, 0, 0), Color("8fa3ab"), Color("d9a24e"), Color("d0683a"), Color("c23a33")]


## Штрихи над глазом подозрения: по одному на уровень, веером.
static func eye_strokes(level: int, c: Vector2, s: float = 1.0) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var n := clampi(level, 0, 4)
	for i in range(n):
		var a := -PI * 0.5 + (float(i) - (n - 1) * 0.5) * 0.42
		var d := Vector2(cos(a), sin(a))
		out.append(PackedVector2Array([c + d * 12.0 * s, c + d * 17.0 * s]))
	return out


const BADGE_SHAPES := {"street": "circle", "liar": "square", "death": "diamond", "fake": "hex", "tunnel": "pill", "sabotage": "triangle"}


## Рамка значка улики: силуэт по виду улики, радиус ~9.
static func badge_outline(b: String, c: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	match BADGE_SHAPES.get(b, "square"):
		"circle":
			for i in range(16):
				var a := TAU * i / 16.0
				pts.append(c + Vector2(cos(a), sin(a)) * 9.5)
		"diamond":
			pts = PackedVector2Array([c + Vector2(0, -11), c + Vector2(11, 0), c + Vector2(0, 11), c + Vector2(-11, 0)])
		"hex":
			for i in range(6):
				var a := TAU * i / 6.0
				pts.append(c + Vector2(cos(a), sin(a)) * 10.0)
		"pill":
			for i in range(8):
				var a := -PI * 0.5 + PI * i / 7.0
				pts.append(c + Vector2(4, 0) + Vector2(cos(a), sin(a)) * 7.5)
			for i in range(8):
				var a := PI * 0.5 + PI * i / 7.0
				pts.append(c + Vector2(-4, 0) + Vector2(cos(a), sin(a)) * 7.5)
		"triangle":
			pts = PackedVector2Array([c + Vector2(0, -11), c + Vector2(11, 8.5), c + Vector2(-11, 8.5)])
		_:
			pts = PackedVector2Array([c + Vector2(-9, -9), c + Vector2(9, -9), c + Vector2(9, 9), c + Vector2(-9, 9)])
	return pts


var drawn_strokes := 0                 ## для самотеста: сколько штрихов у глаза нарисовано
var drawn_frames: PackedInt32Array = [] ## для самотеста: вершины рамок значков


func _draw_marks() -> void:
	drawn_frames.clear()
	drawn_strokes = 0
	if pact:
		paint_pact(tag, Vector2(0, 2))
	var mark_x := -MARK_X if marks_left else MARK_X
	if eye_level > 0:
		drawn_strokes = paint_eye(tag, Vector2(mark_x, -66), eye_level, MARK_SCALE * (1.0 + 0.5 * _eye_pop))
	var y := -47.0
	for b: String in badges.slice(0, 2):
		drawn_frames.append(paint_badge(tag, b, Vector2(mark_x, y)))
		y += 25.0


## Отметки рисуются одними и теми же функциями на поле и в пояснении «что значат значки».
static func paint_pact(ci: CanvasItem, c: Vector2) -> void:
	PhotoArt.draw_icon(ci, "mark_pact", c, 19.0, Color(1.16, 1.10, 0.88))


## Глаз подозрения; возвращает число штрихов над ним.
static func paint_eye(ci: CanvasItem, c: Vector2, level: int, s: float = 1.0) -> int:
	var col: Color = EYE_COLORS[clampi(level, 0, 4)]
	PhotoArt.draw_icon(ci, "mark_eye", c + Vector2(0.0, 2.0) * s, 27.5 * s,
		Color.WHITE.lerp(Color(col.lightened(0.35), 1.0), 0.50))
	# штрихи над глазом: сколько штрихов, столько уровней подозрения — различимо без цвета
	var n := 0
	for seg: PackedVector2Array in eye_strokes(level, c, s):
		ci.draw_line(seg[0], seg[1], col, 2.0)
		n += 1
	return n


## Значок улики в своей рамке; возвращает число вершин рамки (для самотеста силуэтов).
static func paint_badge(ci: CanvasItem, b: String, c: Vector2, icon_scale: float = 1.0, origin: Vector2 = Vector2.ZERO) -> int:
	var badge_scale := MARK_SCALE * icon_scale
	ci.draw_set_transform(origin + c * (1.0 - badge_scale), 0.0, Vector2.ONE * badge_scale)
	var frame := badge_outline(b, c)
	var edge := ThemeFactory.LAMP_D
	if b in ["liar", "death", "sabotage"]:
		edge = Color("aa5d46")
	Art.shape(ci, frame, Color("171513", 0.77), Color(edge, 0.48), 1.15)
	PhotoArt.draw_icon(ci, "mark_" + b, c, 22.0, Color(1.29, 1.20, 1.07))
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	return frame.size()


static func _oval(c: Vector2, r: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(10):
		var a := TAU * i / 10.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	return pts




func _bright(c: Color) -> Color:
	return Color.from_hsv(c.h, minf(1.0, c.s * 1.3 + 0.08), minf(1.0, c.v * 1.45 + 0.08), c.a)


func _draw_body() -> void:
	if _uses_work_rig() and _draw_field_work():
		return
	_field_work.hide()
	var fp := pose_now()
	# Если PNG выбранной шапки недоступен, используем запасное рисование героя кодом.
	# Так шапка остаётся видна на поле; загруженный PNG-вариант сохранит исходный стиль.
	var missing_hero_hat := is_player and hero_hat_id != "own" and hero_hat_texture(sprite_id, hero_hat_id) == null
	if sprite_id <= 0 or missing_hero_hat:
		_work_item.hide()
		_player_lamp.hide()
		_brooch.hide()
		Folk.figure(body, Vector2.ZERO, S, look, fp[0], fp[1], Folk.palette(look))
		if is_player:
			_draw_brooch(Vector2(-4, -FIG_TOP * 0.63))
		return
	_draw_sprite(fp[0], fp[1])


static func parcel_texture(kind: int) -> Texture2D:
	match kind:
		JobDef.Kind.WATER: return item_texture("tool", "bucket")
		JobDef.Kind.FISH: return CATCH_BASKET
		JobDef.Kind.WOOD:
			if _wood_parcel == null:
				_wood_parcel = PhotoArt.icon("wood")
			return _wood_parcel
	return null


func _draw_field_work() -> bool:
	var source := directional_tex(sprite_id, FolkMotion.View.FRONT)
	if source == null:
		source = folk_tex(sprite_id)
	var item := parcel_texture(parcel) if parcel >= 0 else item_texture("tool", tool)
	if source == null or (item == null and (parcel >= 0 or tool in ["axe", "bucket", "can"])):
		return false
	var height := _figure_height() * 0.97
	var hat := hero_hat_texture(sprite_id, hero_hat_id) if is_player and hero_hat_id != "own" else null
	_field_work.configure(source, hat, sprite_id, height, item)
	_rig_dimensions = Vector2(height * source.get_width() / source.get_height(), height)
	_rig_live = false
	_door_rig.hide()
	_door_shadow.hide()
	_cast_poly.hide()
	_grip_overlay.hide()
	_work_item.hide()
	_player_lamp.hide()
	_brooch.hide()
	_field_work.show()
	_update_field_work()
	return true


func _update_field_work() -> void:
	if working:
		_face = _chop_side
	body.scale = Vector2(_face, 1.0)
	var mirror := Vector2(_face, 1.0)
	_field_work.modulate = Color.WHITE.lerp(fx_fog_tint, fx_fog * 0.35).darkened(fx_wet * 0.08)
	if parcel >= 0:
		var stride := gait_tex(sprite_id, _view, _gait_frame) if state == State.RUN else null
		_field_work.pose_parcel(_parcel_lift if _parcel_lift >= 0.0 else 1.0, stride, _walk * TAU * _walk_weight, parcel)
		return
	if _door_latch.is_finite():
		_field_work.pose_door(_door_reach, (_door_latch - position) * mirror)
		return
	if tool == "can":
		var port := (_oil_port - position) * mirror if _oil_port.is_finite() else Vector2(30, -29)
		_field_work.pose_oil(_work, port)
		return
	if tool == "oar":
		_field_work.pose_fishing(_work, (fishing_water - position) * mirror)
		return
	var water := Vector2(_rig_dimensions.y * 0.34, -_rig_dimensions.y * 0.32)
	var bench := Vector2(water.x, -_rig_dimensions.y * 0.13)
	if _water_contact.is_finite():
		water = (_water_contact - position) * Vector2(_face, 1.0)
		bench = (_water_bench - position) * Vector2(_face, 1.0)
	_field_work.apply_pose(tool, _work, strike_point() * mirror, water, bench)


## Каждая сторона спрайта сохраняет возраст и одежду исходного персонажа.
func _draw_sprite(face: String, pose: Dictionary) -> void:
	var tex := _active_texture()
	if tex == null:
		return
	var h := _sprite_height(tex)
	var w := h * tex.get_width() / tex.get_height()
	var bob := 0.0
	var rot := _render_tilt
	if state == State.RUN and _gait_frame >= 0:
		bob = -2.0 * pow(sin(_walk * TAU), 2.0) * _walk_weight
		rot += clampf(_gait_dir.x * _face, -1.0, 1.0) * _walk_weight * 0.045
	var knock_motion: float = pose.get("knock", 0.0)
	var dx := 0.0
	var sway := 0.0
	var sprite_scale := Vector2.ONE
	if not door_portrait:
		body.draw_colored_polygon(_ellipse(Vector2(0, 1.5), Vector2(w * 0.42, 4.5)), Color(0, 0, 0, 0.28))
	body.draw_set_transform(Vector2(dx + sway, bob), rot, sprite_scale)
	var turning := not door_portrait and _turn_from_texture != null and _turn_blend < 1.0
	if turning:
		var from_h := _sprite_height(_turn_from_texture)
		var from_w := from_h * float(_turn_from_texture.get_width()) / float(_turn_from_texture.get_height())
		body.draw_set_transform(Vector2.ZERO, rot, Vector2(_turn_from_face / _face, 1.0))
		var outgoing := 1.0 - smoothstep(0.0, 0.56 if _turn_profile != null else 1.0, _turn_blend)
		body.draw_texture_rect(_turn_from_texture, Rect2(-from_w * 0.5, -from_h, from_w, from_h), false,
			Color(1.0, 1.0, 1.0, outgoing))
		body.draw_set_transform(Vector2(dx + sway, bob), rot, sprite_scale)
		if _turn_profile != null:
			var profile_h := _sprite_height(_turn_profile)
			var profile_w := profile_h * float(_turn_profile.get_width()) / _turn_profile.get_height()
			var profile_alpha := smoothstep(0.0, 0.52, _turn_blend) * (1.0 - smoothstep(0.53, 1.0, _turn_blend))
			body.draw_texture_rect(_turn_profile, Rect2(-profile_w * 0.5, -profile_h, profile_w, profile_h), false,
				Color(1.0, 1.0, 1.0, profile_alpha))
	if door_portrait:
		_draw_door_rig(tex, h, w, Vector2(dx + sway, bob), rot, sprite_scale, knock_motion)
		var exhale := pow(maxf(0.0, sin(_t * 1.9 + _phase)), 3.0)
		var mist := 0.025 if door_tell == &"breath" else 0.13
		for puff in range(3):
			body.draw_circle(Vector2(w * 0.15 + 4.0 + puff * 2.0, -h * 0.81 - puff * 1.1),
				2.2 + puff * 1.0, Color(0.71, 0.79, 0.85, mist * exhale / (puff + 1.0)))
	else:
		if state == State.RUN and _gait_frame >= 0 and _has_gait(sprite_id, _view):
			var gait := gait_tex(sprite_id, _view, _gait_frame)
			var alpha := _turn_incoming_alpha()
			if gait != null and hero_hat_id != "own":
				_draw_hat_gait_frame(gait, tex, h, w, alpha)
			elif gait != null:
				_draw_gait_frame(gait, h, w, alpha)
			else:
				_draw_realistic_sprite(tex, h, w, pose)
		elif _is_realistic_sprite(tex):
			_draw_realistic_sprite(tex, h, w, pose)
		else:
			_draw_field_rig(tex, h, w, pose)
	var bake_lamp := is_player and HERO_LANTERN.has(sprite_id) and lantern_rect(tex).has_area()
	if bake_lamp:
		_apply_lantern_tint(tex)
		lantern_light.position = _hero_lantern_pos() * Vector2(_face, 1.0)
	elif _lantern_tex != null:
		_lantern_tex = null
		_refresh_fx()
	_select_items(bake_lamp, pose)
	_place_items(pose)
	if parcel >= 0 and not door_portrait:
		_draw_parcel(h, w)
	body.draw_set_transform(Vector2.ZERO)
	if pose.get("emote", false):
		_emote_mark(face, Vector2(-w * 0.32, -h + 2.0))


func _draw_parcel(h: float, w: float) -> void:
	var swing := sin(_walk * TAU) * _walk_weight
	var side := _view == FolkMotion.View.SIDE
	var wrist := Vector2(w * (0.08 + swing * 0.11 if side else 0.30), -h * (0.455 + absf(swing) * 0.02))
	if _parcel_lift >= 0.0:
		var floor_grip := _parcel_floor_grip(h, w)
		var held := _posed_wrist()
		var in_hand := smoothstep(0.33, 0.56, _parcel_lift)
		var at_carry := smoothstep(0.72, 1.0, _parcel_lift)
		wrist = floor_grip.lerp(held.lerp(wrist, at_carry), in_hand)
	match parcel:
		JobDef.Kind.WATER:
			var bucket := item_texture("tool", "bucket")
			if bucket != null:
				var size := bucket.get_size() * (h * 0.2 / bucket.get_height())
				body.draw_texture_rect(bucket, Rect2(wrist - Vector2(size.x * 0.5, 1.0), size), false)
		JobDef.Kind.FISH:
			body.draw_texture_rect(CATCH_BASKET, Rect2(wrist - Vector2(0.1, 0.05) * h, Vector2(0.22, 0.164) * h), false)
		JobDef.Kind.WOOD:
			PhotoArt.draw_icon(body, "wood", wrist - Vector2(0, h * 0.07), h * 0.26)


func _parcel_floor_grip(h: float, w: float) -> Vector2:
	var below := 0.20 if parcel == JobDef.Kind.WATER else (0.114 if parcel == JobDef.Kind.FISH else 0.06)
	return Vector2(w * 0.4, -h * below)


static func _is_realistic_sprite(tex: Texture2D) -> bool:
	if tex is AtlasTexture:
		var source := (tex as AtlasTexture).atlas
		return source != null and source.resource_path.begins_with(FOLK_REALISTIC_DIR)
	return tex != null and tex.resource_path.begins_with(FOLK_REALISTIC_DIR)


## Во время бега тело берётся из покадрового атласа. Верх выбранного костюма
## накладывается отдельной областью исходного спрайта, без деформации всей фигуры.
func _draw_hat_gait_frame(gait: Texture2D, costume: Texture2D, h: float, w: float, alpha: float = 1.0) -> void:
	# Запас под шапку относится только к головному убору.
	var frame_height := _figure_height() * 0.97
	_draw_gait_frame(gait, frame_height, frame_height * gait.get_width() / gait.get_height(), alpha)
	if costume == null:
		return
	var source_size := costume.get_size()
	var head_height := minf(source_size.y * 0.22, 124.0)
	var destination_height := h * head_height / source_size.y
	var destination := Rect2(-w * 0.5, -h, w, destination_height)
	body.draw_texture_rect_region(costume, destination,
		Rect2(Vector2.ZERO, Vector2(source_size.x, head_height)), Color(1.0, 1.0, 1.0, alpha))


## Покадровый спрайт рисуется целиком. Сетка и шейдер изменения пропорций к нему не применяются.
func _draw_gait_frame(tex: Texture2D, h: float, w: float, alpha: float = 1.0) -> void:
	_rig_live = false
	_rig_dimensions = Vector2(w, h)
	_door_rig.visible = false
	_door_shadow.visible = false
	_cast_poly.visible = false
	_work_item.hide()
	_grip_overlay.hide()
	var rect := Rect2(-w * 0.5, -h, w, h)
	var next := gait_tex(sprite_id, _view, (_gait_frame + 1) % GAIT_FRAMES) if _gait_mix > 0.0 else null
	if next == null:
		body.draw_texture_rect(tex, rect, false, Color(1.0, 1.0, 1.0, alpha))
	else:
		body.draw_texture_rect(tex, rect, false, Color(1.0, 1.0, 1.0, alpha * (1.0 - _gait_mix)))
		body.draw_texture_rect(next, rect, false, Color(1.0, 1.0, 1.0, alpha * _gait_mix))


## Фотография стоит на частой сетке: шаг, дыхание, перенос веса и повороты головы считает шейдер (_rig_step даёт ему углы).
## Тело перерисовывается только при смене позы и вида: двигается сетка, а не рисунок.
func _draw_realistic_sprite(tex: Texture2D, h: float, w: float, _pose: Dictionary) -> void:
	_build_sprite_rig(tex, h, w)
	_rig_live = true
	_refresh_fx()
	_push_rig_anatomy(h, w)
	_door_rig.position = Vector2.ZERO
	_door_rig.rotation = 0.0
	_door_rig.scale = Vector2.ONE
	_door_rig.visible = true
	_door_rig.modulate.a = _turn_incoming_alpha()
	_door_shadow.visible = false
	_place_cast_shadow_rig()
	if _turn_from_texture != null:
		_cast_poly.modulate.a = cast_alpha * _turn_incoming_alpha()


func _turn_incoming_alpha() -> float:
	if _turn_from_texture == null:
		return 1.0
	return smoothstep(0.44 if _turn_profile != null else 0.0, 1.0, _turn_blend)


## Размеры и суставы этой картинки для шейдера: пояс, шея, ось ног, начало стопы.
func _push_rig_anatomy(h: float, w: float) -> void:
	if _rig_mat == null or _rig_pushed == _rig_key:
		return
	_rig_pushed = _rig_key
	var info := _rig_info_cur
	_rig_mat.set_shader_parameter("fig", Vector2(w, h))
	_rig_mat.set_shader_parameter("anat", Vector4(float(info.hip), float(info.ramp), float(info.neck), float(info.cx)))
	_rig_mat.set_shader_parameter("anat2", Vector4(float(info.legs), float(info.blend), float(info.hipw), float(info.foot)))
	_rig_mat.set_shader_parameter("wrist_at", _rig_grip)
	_rig_mat.set_shader_parameter("rig_gait", 0.0 if _rig_key.begins_with(GAIT_SPRITES) else 1.0)
	_rig_mat.set_shader_parameter("protect_profile", _view == FolkMotion.View.SIDE and not _rig_key.begins_with(GAIT_SPRITES))


## Углы ног, наклон пояса и поворот головы на этот кадр. Ноги качаются по очереди (мах вперёд с подъёмом стопы, потом опора),
## на опоре таз уходит над ногой, тело проседает, когда ноги разведены шире всего. В покое: вдох, перенос веса, взгляд в сторону, переступ.
func _rig_step(delta: float, pose: Dictionary) -> void:
	if not is_visible_in_tree() or not body.visible or state == State.DEAD or state == State.GONE:
		return
	var info := _rig_info_cur
	var legs_k := float(info.get("legs", 0.0))
	# При остановке после покадровой ходьбы не накладываем остаток
	# процедурного шага на стоящую фигуру.
	var walking := 0.0 if _has_gait(sprite_id, _view) and not door_portrait else _walk_weight
	var idle := 1.0 - walking
	var phase := _walk * TAU
	var left := FolkMotion.foot(_walk, _gait_span)
	var right := FolkMotion.foot(_walk + 0.5, _gait_span)
	var local_forward := Vector2(_gait_dir.x * _face, _gait_dir.y)
	var lstep := left.x * local_forward * walking
	var rstep := right.x * local_forward * walking
	var leg_swing := sin(phase) * 0.18 * walking
	var ang_l := -leg_swing
	var ang_r := leg_swing
	var lift_l := left.y * walking * 0.75
	var lift_r := right.y * walking * 0.75
	var drop := 0.55 * absf(cos(phase * 2.0)) * walking
	var sway := REAL_SWAY * (0.55 + 0.45 * legs_k) * cos(phase) * walking + sin(_t * 0.43 + _phase * 1.7) * 0.7 * idle
	var breath := (0.5 + 0.5 * sin(_t * 1.7 + _phase)) * (0.85 * idle + 0.35 * walking)
	var bend := _render_tilt * 1.6 + REAL_LEAN * walking + 0.004 * sin(_t * 1.7 + _phase)
	var settle := sin(_stop_pose * PI)
	drop += settle * 1.4
	bend += settle * 0.045 * _face
	var speech_cycle := fposmod(_speech_time, 1.35) / 1.35
	var gesture := smoothstep(0.04, 0.28, speech_cycle) * (1.0 - smoothstep(0.48, 0.85, speech_cycle)) * _speech_pose
	if door_portrait:
		gesture *= 0.42
	bend += 0.035 * gesture
	var calm := state == State.IDLE and walking < 0.05 and not working and fidget == ""
	var idle_glance := 0.0
	# взгляд в сторону и переступ с ноги на ногу: у каждого свои срок и сторона
	if calm:
		if _glance_t > 0.0:
			_glance_t = maxf(0.0, _glance_t - delta)
		else:
			_glance_in -= delta
			if _glance_in <= 0.0:
				_glance_len = _idle_rng.randf_range(1.1, 2.3)
				_glance_t = _glance_len
				_glance_dir = -1.0 if _idle_rng.randf() < 0.5 else 1.0
				_glance_in = _idle_rng.randf_range(3.0, 8.0)
		if _shuffle_t > 0.0:
			_shuffle_t = maxf(0.0, _shuffle_t - delta)
		else:
			_shuffle_in -= delta
			if _shuffle_in <= 0.0:
				_shuffle_len = _idle_rng.randf_range(0.7, 1.2)
				_shuffle_t = _shuffle_len
				_shuffle_side = -1.0 if _idle_rng.randf() < 0.5 else 1.0
				_shuffle_in = _idle_rng.randf_range(5.0, 13.0)
	if _glance_t > 0.0:
		var gp := 1.0 - _glance_t / maxf(_glance_len, 0.01)
		var g := smoothstep(0.0, 0.3, gp) * (1.0 - smoothstep(0.7, 1.0, gp))
		sway += _glance_dir * 0.35 * g
		# Взгляд раньше менял лишь покачивание корпуса, а лицо оставалось неподвижным.
		# На фронтальном ракурсе добавляем небольшой поворот головы в ту же сторону.
		if _view == FolkMotion.View.FRONT:
			idle_glance = _glance_dir * 0.58 * g
	if _shuffle_t > 0.0:
		var sp := 1.0 - _shuffle_t / maxf(_shuffle_len, 0.01)
		var se := sin(sp * PI)
		var step := 1.5 * se * (0.5 + 0.5 * legs_k)
		if _shuffle_side > 0.0:
			lift_r += step
			ang_r += 0.07 * se
		else:
			lift_l += step
			ang_l += 0.07 * se
		sway += -_shuffle_side * 0.9 * se
	# Лицо не гнём сеткой: дыхание и перенос веса остаются на корпусе.
	var face := _last_face
	if pose.has("droop") or mood == "grief" or mood == "despair":
		bend += 0.07
	if face == "angry" or pose.has("fists"):
		bend += 0.04
	elif face == "shocked" or face == "scared":
		bend -= 0.04
	if pose.has("work"):
		var motion := FolkMotion.working_hand(tool, _work)
		var body_work := FolkMotion.working_body(tool, _work)
		_arm_offset = Vector2(motion.x * _work_side, motion.y)
		sway += body_work.x * _work_side
		drop += body_work.y
		bend += body_work.z * _work_side
	elif pose.get("point", false):
		_arm_offset = Vector2(13.0, -10.0)
	else:
		_arm_offset = Vector2(-REAL_ARM_SWING.x * sin(phase), -REAL_ARM_SWING.y * sin(phase * 2.0)) * walking
		if not is_player and _rig_key.begins_with(GAIT_SPRITES):
			# В кадре уже сняты качание рук, ткань и перенос трости.
			_arm_offset = Vector2.ZERO
		_arm_offset += Vector2(5.5 * _work_side, -3.8) * gesture
	if pose.has("shiver"):
		sway += sin(_t * 18.0 + _phase) * 0.35
	# действия от скуки
	if fidget != "":
		var fp := 1.0 - _fidget_t / maxf(_fidget_len, 0.01)
		var env := smoothstep(0.0, 0.2, fp) * (1.0 - smoothstep(0.8, 1.0, fp))
		match fidget:
			"scratch":
				bend += 0.02 * env
			"stretch":
				breath += 1.8 * env
				bend -= 0.06 * env
				drop -= 1.0 * env
			"arms":
				breath += 0.6 * env
				sway += 0.6 * sin(_t * 1.4 + _phase) * env
			"shift":
				sway += 1.7 * sin(fp * TAU) * env
				lift_r += 1.5 * maxf(0.0, sin(fp * TAU * 2.0)) * env * (0.5 + 0.5 * legs_k)
			"warm":
				sway += 0.3 * sin(_t * 5.0 + _phase) * env
	var parcel_reach := 0.0
	if _parcel_lift >= 0.0:
		parcel_reach = smoothstep(0.0, 0.34, _parcel_lift) * (1.0 - smoothstep(0.49, 1.0, _parcel_lift))
		bend += 0.29 * parcel_reach
		drop += _rig_dimensions.y * 0.10 * parcel_reach
	var chest_dist := (float(info.get("hip", 0.55)) - 0.32) * _rig_dimensions.y
	_rig_chest = Vector2(sway + bend * chest_dist, drop - breath * clampf(1.0 - 0.32 / maxf(float(info.get("hip", 0.55)), 0.2), 0.0, 1.0))
	_rig_mat.set_shader_parameter("legs_anim", Vector4(ang_l, ang_r, lift_l, lift_r))
	_rig_mat.set_shader_parameter("foot_travel", Vector4(lstep.x, lstep.y, rstep.x, rstep.y))
	_rig_mat.set_shader_parameter("body_anim", Vector4(drop, sway, breath * 1.0, bend))
	_rig_body_motion = Vector4(drop, sway, breath, bend)
	if parcel_reach > 0.0:
		var floor_grip := _parcel_floor_grip(_rig_dimensions.y, _rig_dimensions.x)
		_arm_offset = (floor_grip - _posed_wrist(false)) * parcel_reach
	var arm_angle := _arm_rotation(_arm_offset)
	_render_arm_angle = lerpf(_render_arm_angle, arm_angle, 1.0 - exp(-18.0 * delta))
	_rig_mat.set_shader_parameter("arm_rotation", _render_arm_angle)
	_rig_mat.set_shader_parameter("shoulder_at", _arm_shoulder())
	var head_turn := clampf(turn + idle_glance, -0.8, 0.8) * _face
	var head_tilt := head_turn * 0.030 if _view != FolkMotion.View.REAR and walking < 0.1 else 0.0
	var head_motion := Vector4(head_tilt + 0.045 * gesture, 0.0, 0.0, 0.0)
	_rig_mat.set_shader_parameter("head_anim", Vector4.ZERO if _knock_t > 0.0 else head_motion)
	if _face != _rig_face:
		_rig_face = _face
		if not door_portrait:
			_place_cast_shadow_rig()


func _select_items(bake_lamp: bool, pose: Dictionary) -> void:
	_work_item.texture = item_texture("tool", tool) if not door_portrait and pose.has("work") and WORK_PROP_HEIGHTS.has(tool) and tool != "oar" else null
	_work_item.visible = _work_item.texture != null
	_grip_overlay.visible = (_work_item.visible or _fishing_rod.visible) and _rig_live and not door_portrait
	var spare_hand := not working or HERO_LANTERN.has(sprite_id)
	_player_lamp.texture = item_texture("lantern", lantern_id) if is_player and not bake_lamp and spare_hand else null
	_player_lamp.visible = _player_lamp.texture != null
	_brooch.texture = item_texture("brooch", brooch_id) if is_player and (_view != FolkMotion.View.REAR or door_portrait) else null
	_brooch.visible = _brooch.texture != null


func _draw_fishing_rod() -> void:
	var hand := _posed_wrist()
	var height := rendered_height()
	var water := body.to_local(get_parent().to_global(fishing_water)) if fishing_water.is_finite() else Vector2(32 * _work_side, 0)
	var cast := water.x - hand.x
	var direction := signf(cast) if absf(cast) > 2 else _work_side
	var fishing := FolkMotion.fishing_pose(_work)
	var rod_angle := 0.88 + 0.57 * fishing.x - 0.58 * fishing.y
	var tip := hand + Vector2(direction * cos(rod_angle), -sin(rod_angle)) * height * 0.82
	var handle := hand - (tip - hand).normalized() * 8.0
	var curve := hand.lerp(tip, 0.60) - Vector2(0, 2.0 + 2.5 * fishing.y)
	_fishing_rod.draw_polyline(PackedVector2Array([handle, hand, curve, tip]), Color("30261c"), 2.4, true)
	_fishing_rod.draw_polyline(PackedVector2Array([handle - Vector2(0, 0.5), hand - Vector2(0, 0.5), curve, tip]), Color("a88553"), 1.0, true)
	if not fishing_water.is_finite():
		return
	var float_top := tip.lerp(water + Vector2(0, -2.0), smoothstep(0.18, 0.43, fishing.y))
	var slack := (tip + float_top) * 0.5 + Vector2(direction * 3.0 * fishing.y, 1.9 * fishing.y)
	_fishing_rod.draw_polyline(PackedVector2Array([tip, slack, float_top]), Color(0.91, 0.86, 0.76, 0.69), 0.8, true)


func _place_items(pose: Dictionary) -> void:
	if _work_item.visible:
		var motion := FolkMotion.working_hand(tool, float(pose.get("work", 0.0)))
		var wrist := _posed_wrist()
		var hip := float(_rig_info_cur.get("hip", 0.53))
		var ramp := float(_rig_info_cur.get("ramp", 0.04))
		var upper := 1.0 - smoothstep(hip - ramp, hip + ramp, _active_wrist_uv.y)
		var angle := motion.z * _work_side + upper * _rig_body_motion.w
		var grip: Vector2 = WORK_PROP_GRIPS[tool]

		_set_item_geometry(_work_item, wrist, float(WORK_PROP_HEIGHTS[tool]), grip, angle)
	if _player_lamp.visible:
		var sway := 0.08 * sin(_walk * TAU) * _walk_weight
		var handle := _lamp_grip + _rig_chest * 0.65
		_set_item_geometry(_player_lamp, handle, CARRIED_LAMP_HEIGHT, CARRIED_LAMP_HANDLE, sway)
		var wick := handle + Vector2(0.0, _lamp_handle_to_wick(_rig_dimensions.y)).rotated(sway)
		lantern_light.position = wick * Vector2(_face, 1.0)
	if _brooch.visible:
		var at := Vector2(-_rig_dimensions.x * 0.13, -_rig_dimensions.y * 0.68) + _rig_chest
		_set_item_geometry(_brooch, at, 0.076, Vector2(0.5, 0.5), 0.0)


## Повторяет преобразование кисти из figure_weather.gdshader в точке крепления реквизита.
## Предмет следует за наклоном корпуса и рабочей рукой, не деформируя собственную текстуру.
func _arm_shoulder() -> Vector2:
	return Vector2(_rig_grip.x * 0.52, minf(-_rig_dimensions.y * 0.70, _rig_grip.y - _rig_dimensions.y * 0.09))


func _arm_rotation(travel: Vector2) -> float:
	var arm := _rig_grip - _arm_shoulder()
	return clampf(arm.angle_to(arm + travel), -0.72, 0.72)


func _posed_wrist(with_arm := true) -> Vector2:
	var p := _rig_grip
	var hip := float(_rig_info_cur.get("hip", 0.53))
	var ramp := float(_rig_info_cur.get("ramp", 0.04))
	var y := _active_wrist_uv.y
	var upper := 1.0 - smoothstep(hip - ramp, hip + ramp, y)
	var waist := Vector2(float(_rig_info_cur.get("cx", 0.0)) * _rig_dimensions.x, (hip - 1.0) * _rig_dimensions.y)
	var relative := p - waist
	p += upper * (relative.rotated(_rig_body_motion.w) - relative)
	var contact := 1.0 - smoothstep(hip, 1.0, y)
	p.x += _rig_body_motion.y * contact
	p.y -= _rig_body_motion.z * clampf(1.0 - y / maxf(hip, 0.01), 0.0, 1.0)
	p.y += _rig_body_motion.x * contact
	if with_arm:
		var arm := _rig_grip - _arm_shoulder()
		p += arm.rotated(_render_arm_angle) - arm
	return p


func _set_item_geometry(sprite: Sprite2D, at: Vector2, height: float, grip: Vector2, angle: float) -> void:
	var size := sprite.texture.get_size()
	sprite.position = at
	sprite.scale = Vector2.ONE * _rig_dimensions.y * height / size.y
	sprite.offset = (Vector2(0.5, 0.5) - grip) * size
	sprite.rotation = angle


func _separate_lamp_hand() -> Vector2:
	return Vector2(0.88, 0.324) if sprite_id == HERO_F else Vector2(0.76, 0.32)


static func _lamp_handle_to_wick(height: float) -> float:
	return height * CARRIED_LAMP_HEIGHT * (CARRIED_LAMP_WICK_Y - CARRIED_LAMP_HANDLE.y)


## Значок на груди героя — маленький, потёртый металл, как всё в посёлке:
## тёмный край, приглушённый цвет, блик сверху. Яркий кружок на рисованной одежде смотрелся наклейкой.
func _draw_brooch(at: Vector2) -> void:
	if brooch_id == "none":
		return
	var k := 0.72            # мельче: значок, а не медаль
	var fill := Color("b08a4a")
	if brooch_id == "bone": fill = Color("bdb7a0")
	if brooch_id == "seal": fill = Color("8c4446")
	var edge := Color(0.1, 0.07, 0.06, 0.85)
	body.draw_circle(at + Vector2(0.4, 0.6) * k, 3.3 * k, Color(0, 0, 0, 0.3))
	body.draw_circle(at, 3.2 * k, edge)
	body.draw_circle(at, 2.5 * k, fill.darkened(0.15))
	body.draw_circle(at + Vector2(-0.3, -0.4) * k, 1.7 * k, fill)
	match brooch_id:
		"sun":
			for i in range(8):
				var d := Vector2.from_angle(TAU * float(i) / 8.0)
				body.draw_line(at + d * 3.3 * k, at + d * 4.3 * k, fill.darkened(0.1), 0.8, true)
		"bone":
			body.draw_line(at + Vector2(-1.3, -1.3) * k, at + Vector2(1.3, 1.3) * k, edge, 0.8, true)
			body.draw_line(at + Vector2(-1.3, 1.3) * k, at + Vector2(1.3, -1.3) * k, edge, 0.8, true)
		_:
			body.draw_circle(at, 0.8 * k, edge)
	body.draw_circle(at + Vector2(-0.9, -1.1) * k, 0.6 * k, Color(1, 0.95, 0.85, 0.55))

## Линии сетки: ровные через 1/steps плюс нужные для суставов. Слишком близкие сливаются.
static func _grid_lines(steps: int, extra: Array) -> PackedFloat32Array:
	var all: Array[float] = []
	for i in range(steps + 1):
		all.append(float(i) / steps)
	for e in extra:
		all.append(clampf(float(e), 0.0, 1.0))
	all.sort()
	var out := PackedFloat32Array()
	for v in all:
		if out.is_empty() or v - out[out.size() - 1] > 0.006:
			out.append(v)
	out[out.size() - 1] = 1.0
	return out


## Сетка фигуры. Строки лежат гуще у пояса и шеи, столбцы у оси ног: там шейдер меняет вес вершин.
func _build_sprite_rig(tex: Texture2D, h: float, w: float) -> void:
	var captured_gait := tex.resource_path.begins_with(GAIT_SPRITES)
	var family := tex.resource_path.get_base_dir().path_join(VIEW_SUFFIX[_view]) if captured_gait else tex.resource_path
	var key := "%s|%.2f|%.2f" % [family, w, h]
	if _rig_key == key and not _door_base.is_empty():
		if captured_gait and _door_rig.texture != tex:
			_door_rig.texture = tex
			_cast_poly.texture = tex
			_grip_overlay.texture = tex
		return
	_rig_key = key
	_rig_dimensions = Vector2(w, h)
	var info := rig_info(directional_tex(sprite_id, _view) if captured_gait else tex)
	_rig_info_cur = info
	var cx := 0.5 + float(info.cx)
	var blend := float(info.blend)
	var hip := float(info.hip)
	var ramp := float(info.ramp)
	var neck := float(info.neck)
	var columns := _grid_lines(14, [cx - blend, cx, cx + blend, cx - 0.1, cx + 0.1])
	var rows := _grid_lines(28, [hip - ramp, hip, hip + ramp, neck - 0.025, neck, neck + 0.02])
	var uv := PackedVector2Array()
	var faces: Array = []
	var grip_faces: Array = []
	_door_base.clear()
	_door_weights.clear()
	_left_wrist_weights.clear()
	var hands := {1: Vector2(0.71, 0.47), 2: Vector2(0.87, 0.48), 3: Vector2(0.76, 0.47),
		4: Vector2(0.9, 0.49), 5: Vector2(0.84, 0.53), 6: Vector2(0.78, 0.5),
		7: Vector2(0.88, 0.51), 8: Vector2(0.91, 0.5), 9: Vector2(0.7, 0.47),
		10: Vector2(0.94, 0.49), 11: Vector2(0.7, 0.48), 12: Vector2(0.74, 0.44),
		13: Vector2(0.9, 0.54), 14: Vector2(0.92, 0.54), 15: Vector2(0.92, 0.54), 16: Vector2(0.9, 0.56)}
	var wrist: Vector2 = hands.get(sprite_id, Vector2(0.88, 0.5))
	var active_wrist := wrist
	var lamp := lantern_rect(tex) if is_player and HERO_LANTERN.has(sprite_id) else Rect2()
	if is_player and HERO_LANTERN.has(sprite_id):
		var front := not captured_gait and not tex.resource_path.ends_with("_side.png") and not tex.resource_path.ends_with("_rear.png")
		var lamp_on_right := not lamp.has_area() or lamp.get_center().x > 0.5
		_work_side = -1.0 if lamp_on_right else 1.0
		if front:
			active_wrist = Vector2(0.13, 0.55) if sprite_id == HERO_M else Vector2(0.49, 0.36)
		else:
			active_wrist = Vector2(0.61, 0.54)
		_lamp_grip = (_separate_lamp_hand() - Vector2(0.5, 1.0)) * _rig_dimensions
	elif not door_portrait and _view == FolkMotion.View.SIDE:
		active_wrist = Vector2(0.67, 0.50)
	if not HERO_LANTERN.has(sprite_id):
		_work_side = 1.0
		_lamp_grip = (active_wrist - Vector2(0.5, 1.0)) * _rig_dimensions
	_rig_grip = (active_wrist - Vector2(0.5, 1.0)) * _rig_dimensions
	_active_wrist_uv = active_wrist
	for yy in rows:
		for xx in columns:
			var x := float(xx)
			var y := float(yy)
			_door_base.append(Vector2((x - 0.5) * w, (y - 1.0) * h))
			uv.append(Vector2(x * tex.get_width(), y * tex.get_height()))
			var distance := Vector2((x - wrist.x) / 0.18, (y - wrist.y) / 0.15)
			_door_weights.append(exp(-distance.length_squared() * 2.0))
			var left_distance := Vector2((x - 0.16) / 0.18, (y - 0.49) / 0.15)
			_left_wrist_weights.append(exp(-left_distance.length_squared() * 2.0))
	var n := columns.size()
	for row in range(rows.size() - 1):
		for column in range(n - 1):
			var corner := row * n + column
			var first := PackedInt32Array([corner, corner + 1, corner + n])
			var second := PackedInt32Array([corner + 1, corner + n + 1, corner + n])
			faces.append(first)
			faces.append(second)
			for triangle: PackedInt32Array in [first, second]:
				var center := Vector2.ZERO
				for vertex_index in triangle:
					center += Vector2(float(columns[vertex_index % n]), float(rows[floori(float(vertex_index) / float(n))]))
				center /= 3.0
				var grip_delta := Vector2((center.x - active_wrist.x) / 0.075, (center.y - active_wrist.y) / 0.065)
				if grip_delta.length_squared() <= 1.35:
					grip_faces.append(triangle)
	for rig: Polygon2D in [_door_rig, _door_shadow, _cast_poly]:
		rig.texture = tex
		rig.polygon = _door_base
		rig.uv = uv
		rig.polygons = faces
	_grip_overlay.texture = tex
	_grip_overlay.polygon = _door_base
	_grip_overlay.uv = uv
	_grip_overlay.polygons = grip_faces
	_grip_overlay.position = Vector2.ZERO
	_grip_overlay.rotation = 0.0
	_grip_overlay.scale = Vector2.ONE
	_rig_pushed = ""


## Шаг привязан к пройденному расстоянию. Ноги и рукава двигаются раздельно;
## корпус и голова сохраняют высоту, при остановке движение мягко затухает.
func _draw_field_rig(tex: Texture2D, h: float, w: float, pose: Dictionary, motion_scale: float = 1.0) -> void:
	_build_sprite_rig(tex, h, w)
	var points := _door_base.duplicate()
	var stride := sin(_walk * TAU) * _walk_weight * motion_scale
	var body_bob := absf(stride) * 0.05
	var work_motion := sin(float(pose.get("work", 0.0)) * TAU) if pose.has("work") else 0.0
	for i in range(points.size()):
		var base := _door_base[i]
		var y := 1.0 + base.y / h
		var x := base.x / w
		var side := tanh(x * 16.0)
		var leg := smoothstep(0.56, 0.94, y)
		var lifted_foot := maxf(0.0, stride * side)
		points[i].x += stride * side * leg * 9.0
		points[i].y -= lifted_foot * leg * 4.5
		var upper_body := 1.0 - smoothstep(0.56, 0.88, y)
		points[i].y -= body_bob * upper_body
		var sleeve := exp(-pow((y - 0.49) / 0.16, 2.0)) * smoothstep(0.12, 0.38, absf(x))
		points[i].x -= stride * side * sleeve * 4.0
		points[i].y += work_motion * sleeve * 1.8
		var arm_len := h * 0.19
		var right_angle := float(pose.get("arm_r", 0.12 - stride * 0.48))
		var left_angle := float(pose.get("arm_l", 0.12 + stride * 0.48))
		var right_shift := Vector2(sin(right_angle) - sin(0.12), cos(right_angle) - cos(0.12)) * arm_len
		var left_shift := Vector2(sin(left_angle) - sin(0.12), cos(left_angle) - cos(0.12)) * arm_len
		points[i] += right_shift * _door_weights[i] + left_shift * _left_wrist_weights[i]
	_door_rig.polygon = points
	_door_rig.position = Vector2.ZERO
	_door_rig.rotation = _render_tilt
	_door_rig.scale = Vector2.ONE
	_door_rig.visible = true
	_door_shadow.visible = false
	_place_cast_shadow(points, 0.0)
	_door_rig.modulate.a = _turn_blend if _turn_from_texture != null else 1.0


## Падающая тень стоит на земле: точка на высоте H уходит на SHADOW_KX*H вправо и SHADOW_KY*H вниз.
## Тело отражается, когда житель смотрит влево, поэтому наклон умножаем на сторону: на экране тень всегда вправо.
func _place_cast_shadow(points: PackedVector2Array, sway: float) -> void:
	var on := cast_alpha > 0.01 and not door_portrait
	_cast_poly.visible = on
	if not on:
		return
	_cast_poly.polygon = points
	_cast_poly.modulate = Color(0, 0, 0, cast_alpha)
	_cast_poly.transform = Transform2D(Vector2(1.0, 0.0), Vector2(-CAST_KX * _face, -CAST_KY), Vector2(sway, 1.0))


## Тень фигуры на шейдерной сетке: многоугольник тот же и гнётся тем же шейдером, меняются только цвет и наклон.
func _place_cast_shadow_rig() -> void:
	var on := cast_alpha > 0.01 and not door_portrait
	_cast_poly.visible = on
	if not on:
		return
	_cast_poly.modulate = Color(0, 0, 0, cast_alpha)
	_cast_poly.transform = Transform2D(Vector2(1.0, 0.0), Vector2(-CAST_KX * _face, -CAST_KY), Vector2(0.0, 1.0))


## Сила падающей тени (день сильнее, ночь и непогода слабее). Включает и гасит копию тела.
func set_cast_shadow(a: float) -> void:
	cast_alpha = a
	if _cast_poly != null:
		if a <= 0.01:
			_cast_poly.visible = false
		elif _rig_live and not door_portrait:
			_place_cast_shadow_rig()


## У двери та же сетка и палитра; отдельно двигаются кисть и тень.
func _draw_door_rig(tex: Texture2D, h: float, w: float, at: Vector2, rot: float, stretch: Vector2, motion: float) -> void:
	_build_sprite_rig(tex, h, w)
	if _is_realistic_sprite(tex):
		# у двери стоящий человек дышит и покачивает головой: то же шейдерное движение, ноги и пояс стоят
		_rig_live = true
		_refresh_fx()
		_push_rig_anatomy(h, w)
	var shoulder := _arm_shoulder()
	var arm := _rig_grip - shoulder
	var points := _door_base.duplicate()
	var shadow_points := _door_base.duplicate()
	var progress := 1.0 - _knock_t / KNOCK_LEN
	var delay := 0.035 if door_tell == &"shadow" else 0.005
	var shadow_motion := FolkMotion.knock_pose(maxf(0.0, progress - delay / KNOCK_LEN)).x if _knock_t > 0.0 else 0.0
	for i in range(points.size()):
		var from_shoulder := _door_base[i] - shoulder
		var along := clampf(from_shoulder.dot(arm) / maxf(arm.length_squared(), 1.0), 0.0, 1.0)
		var across := (from_shoulder - arm * along).length()
		var influence := smoothstep(0.0, 0.27, along) * (1.0 - smoothstep(w * 0.07, w * 0.16, across))
		points[i] = shoulder + from_shoulder.rotated(-0.27 * motion * influence)
		shadow_points[i] = shoulder + from_shoulder.rotated(-0.27 * shadow_motion * influence)
	_door_rig.polygon = points
	_door_shadow.polygon = shadow_points
	_door_rig.position = at
	_door_shadow.position = at + Vector2(4.0, 2.0)
	for rig: Polygon2D in [_door_rig, _door_shadow]:
		rig.rotation = rot
		rig.scale = stretch
		rig.visible = true


## Знак эмоции над плечом. Только симметричные знаки: фигурка отражается, когда смотрит влево.
func _emote_mark(face: String, at: Vector2) -> void:
	var k := Color(0.08, 0.06, 0.1, 0.9)
	match face:
		"shocked", "scared":
			var c := ThemeFactory.BONE if face == "shocked" else Color("9fd8f0")
			body.draw_rect(Rect2(at.x - 3.5, at.y - 22, 7, 14), k)
			body.draw_rect(Rect2(at.x - 2, at.y - 20.5, 4, 11), c)
			body.draw_circle(at + Vector2(0, -3), 3.6, k)
			body.draw_circle(at + Vector2(0, -3), 2.2, c)
		"angry":
			for q: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)]:
				var c2 := at + Vector2(0, -12) + q * 4.0
				body.draw_arc(c2, 3.4, q.angle() + PI * 0.5, q.angle() + PI * 1.5, 6, k, 3.4, true)
				body.draw_arc(c2, 3.4, q.angle() + PI * 0.5, q.angle() + PI * 1.5, 6, ThemeFactory.BLOOD, 2.0, true)
		"suspicious", "confused", "sad", "cold":
			for i in range(3):
				var p := at + Vector2((i - 1) * 6.0, -9)
				body.draw_circle(p, 2.8, k)
				body.draw_circle(p, 1.8, ThemeFactory.BONE)


## Лицо и поза, которыми житель нарисуется сейчас: [лицо, поза].
func pose_now() -> Array:
	var f := current_face()
	var pose := {"lantern": is_player, "turn": turn * _face, "look": Vector2(turn * _face, 0.0),
		"emote": state == State.SCARED or (_emotion_t > 0.0 and emotion != "" and emotion != "sly")}
	if (f == "angry" or emotion == "point") and _point_dir != 0.0 and _emotion_t > 0.0:
		pose["point"] = true
		pose["dir"] = 1.0
	if state == State.RUN or _walk_weight > 0.01:
		pose["walk"] = _walk
		pose["amp"] = _walk_weight
	if working and tool != "":
		pose["tool"] = tool
		pose["work"] = _work
		pose["hop"] = 0.0
	if cold and f == "cold":
		pose["shiver"] = true
	if fidget != "" and state == State.IDLE and not working:
		var ff := _fidget_pose(pose)
		if ff != "" and f == "neutral":
			f = ff
	if _lean != 0.0:
		pose["lean"] = _lean * _face
	if f == "sad":
		pose["lean"] = float(pose.get("lean", 0.0)) + 0.07
		if mood == "grief" or mood == "despair":
			pose["lean"] = float(pose.get("lean", 0.0)) + 0.08     # горе сутулит
			pose["droop"] = 1.0
	if f == "cold" and mood == "fear":
		pose["shiver"] = true
	if f == "angry" and mood == "rage" and not bool(pose.get("emote", false)):
		pose["fists"] = true
	elif f == "happy" or f == "relieved":
		pose["tilt"] = -0.03
	if _knock_t > 0.0:
		var knock := FolkMotion.knock_pose(1.0 - _knock_t / KNOCK_LEN)
		pose["knock"] = knock.x
		pose["lean"] = float(pose.get("lean", 0.0)) + 0.12 * knock.y
		if sprite_id <= 0:
			pose["arm_r"] = lerpf(float(pose.get("arm_r", 0.12)), 1.85, knock.x)
	if is_player:
		pose["lantern_style"] = Cosmetics.lantern(lantern_id)
	return [f, pose]


## Надеть фонарь: стекло, огонь и цвет света вокруг.
func set_lantern(id: String) -> void:
	lantern_id = id
	if lantern_light != null:
		lantern_light.color = Cosmetics.lantern(id).light
	if is_player and HERO_LANTERN.has(sprite_id):
		# Примерка может измениться, пока поле скрыто и отрисовка ещё не вызвана.
		_lantern_tex = _active_texture()
		_refresh_fx()
	body.queue_redraw()


func set_brooch(id: String) -> void:
	brooch_id = id
	body.queue_redraw()


func _ellipse(c: Vector2, r: Vector2, seg: int = 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(seg):
		var a := TAU * i / seg
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	return pts


