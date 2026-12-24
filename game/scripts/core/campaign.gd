class_name Campaign
extends RefCounted
## Кампания «Посёлок за лесом» (Task 58–59, 63). Глава — одна партия с заданными условиями:
## состав, событие, цель и две дополнительные цели (звёзды). Погибшие и изгнанные в пройденной
## главе в следующие главы не приходят: их место занимают новые лица.
## Жители кампании хранятся номерами в списке имён языка (L.names), поэтому смена языка их не путает.
## Тексты глав: ключи camp.<id>.* во всех языках.

const ACTS := [
	{"id": 1, "chapters": ["a1c1", "a1c2", "a1c3"]},
	{"id": 2, "chapters": ["a2c1", "a2c2", "a2c3"]},   ## «Мельница у реки»: своя карта (config/village_mill.tres)
	{"id": 3, "chapters": ["a3c1", "a3c2", "a3c3"]},   ## «Монастырь»: config/village_monastery.tres
	{"id": 4, "chapters": ["a4c1", "a4c2", "a4c3"]},   ## «Станция», финал сезона: config/village_station.tres
]

## Условия глав. cold_open — глава начинается сразу со стука в дверь (первые 3 минуты новичка).
const CHAPTER_CATALOG_PATH := "res://config/campaign_chapters.json"
static var _chapter_catalog_cache: Dictionary = {}
static var _chapter_catalog_loaded := false
const ORDER: PackedStringArray = ["a1c1", "a1c2", "a1c3", "a2c1", "a2c2", "a2c3", "a3c1", "a3c2", "a3c3", "a4c1", "a4c2", "a4c3"]
const MAPS := {"default": "res://config/village_default.tres", "lower_posad": "res://config/village_lower_posad.tres", "ferry": "res://config/village_ferry.tres", "flooded": "res://config/village_flooded.tres", "rotten_causeway": "res://config/village_rotten_causeway.tres", "outer_skete": "res://config/village_outer_skete.tres", "mill": "res://config/village_mill.tres",
	"monastery": "res://config/village_monastery.tres", "infirmary_yard": "res://config/village_infirmary_yard.tres", "station": "res://config/village_station.tres"}
const SOLO_MAP_IDS: PackedStringArray = ["mill", "monastery", "station", "default"]
const SOLO_SCENERY := {"mill": "a2c1", "monastery": "a3c3", "station": "a4c3"}
## Сдвиги домов между главами одной карты. Малые: дом не должен залезать на воду, на соседа и на забор
## (проверяет самотест --village по всем 12 главам). Большие сдвиги ставили дома как попало.
const SHELTER_OFFSETS := [
	[Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO],
	[Vector2(-8, 6), Vector2(8, -6), Vector2(6, -8), Vector2(-8, 4), Vector2(8, 6)],
	[Vector2(8, -4), Vector2(-8, 6), Vector2(-6, 8), Vector2(-6, 6), Vector2(8, -6)],
]
const DECOR_OFFSETS := [
	[Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO],
	[Vector2(-6, 6), Vector2(6, -6), Vector2(-6, -6), Vector2(6, 6)],
	[Vector2(6, 6), Vector2(-6, 4), Vector2(6, 6), Vector2(-6, 4)],
]
const CHAPTER_LANDMARKS := {
	"a1c2": {"id": "prop_stump_axe", "pos": Vector2(286, 542), "w": 52.0},
	"a2c2": {"id": "prop_crates", "pos": Vector2(292, 542), "w": 72.0},
	"a2c3": {"id": "prop_stump_axe", "pos": Vector2(468, 544), "w": 56.0},
	"a3c1": {"id": "prop_graves", "pos": Vector2(80, 570), "w": 60.0},
	"a3c3": {"id": "prop_crates", "pos": Vector2(470, 538), "w": 72.0},
	"a4c2": {"id": "prop_crates", "pos": Vector2(278, 542), "w": 72.0},
	"a4c3": {"id": "prop_cart", "pos": Vector2(326, 546), "w": 82.0},
}
const ENDING_ACTS := 4        ## у скольких актов есть концовка; концовка акта IV — финал сезона
const MIN_PLAYERS := 5
const ART := "res://assets/scenes/%s.jpg"     ## картинка главы, если есть: a1c1.jpg …


## Особые условия главы для партии, до Match.start (TASK-021–024).
static func setup_match(m: Match, ch: Dictionary) -> void:
	m.chapter_id = String(ch.get("id", ""))
	m.npc_id = String(ch.get("npc", ""))
	m.force_upyr_story = int(ch.get("force_upyr", -1))
	m.flood_day = int(ch.get("flood", -1))
	m.flood_spare_ward = m.chapter_id == "a2c3" and ledger_flood_aid()
	# тайна мельника (TASK-022): промолчал — мельник помог с оберегами в монастыре
	m.talisman_whole = int(ch.get("act", 0)) == 3 and miller_choice() == "keep"
	# акт III (TASK-026–030)
	m.extra_npcs = PackedStringArray(ch.get("npcs", []))
	m.vouch_on = bool(ch.get("vouch", false))
	m.bell_on = bool(ch.get("bell", false))
	m.trust_on = int(ch.get("act", 0)) == 3
	m.train_on = bool(ch.get("train", false))
	m.trust = trust_start(String(ch.get("id", "")))


## Финал кампании (TASK-035). Кого игрок потерял раньше всех: первый номер в списке погибших насовсем, -1 — никого.
static func first_lost() -> int:
	return Save.campaign_dead[0] if not Save.campaign_dead.is_empty() else -1


const FINAL_ENDINGS: PackedStringArray = ["final_shore", "final_upyr", "final_many", "final_few"]


static func story_preview() -> bool:
	return story_demo() or (OS.is_debug_build() and OS.get_cmdline_user_args().has("--story-v2-preview"))


static func story_demo() -> bool:
	return OS.has_feature("story_v2_demo")


static func door_testimony(m: Match, passengers_only: bool) -> Dictionary:
	var chapters := Save.campaign_door_memory.duplicate()
	var witnesses: Array[Villager] = []
	if m != null:
		if not Save.campaign_stars.has(m.chapter_id):
			chapters[m.chapter_id] = CampaignDoorMemory.capture(m)
		for v: Villager in m.villagers:
			if not v.is_player and (not passengers_only or m.on_train(v.id)):
				witnesses.append(v)
	return CampaignDoorMemory.testimony(chapters, witnesses)


## Концовка из четырёх актов: открыл дверь — ушёл на тот берег; сел в поезд — с упырём в вагоне,
## если тот остался в списке, иначе по тому, сколько людей дожило за всю кампанию.
static func final_ending(choice: String, m: Match) -> String:
	if choice == "open":
		return "final_shore"
	if m != null and not m.train_upyrs().is_empty():
		return "final_upyr"
	return "final_many" if Save.campaign_dead.size() <= 4 else "final_few"


## Эпилог: по строке на каждого жителя кампании — кто сел в поезд, кто остался на станции, кого не стало.
static func epilogue_lines(m: Match, ending: String) -> PackedStringArray:
	var out := PackedStringArray()
	var names := L.names()
	for i in range(names.size()):
		var p := Revelations._person(i, m)
		if Save.campaign_dead.has(i):
			out.append(L.t("fin.epi.dead", {"who": p}))
			continue
		var v: Villager = null
		if m != null:
			for x: Villager in m.villagers:
				if x.story_id == i and x.guest_id.is_empty() and not x.is_player:
					v = x
		if v != null and not v.alive:
			out.append(L.t("fin.epi.dead", {"who": p}))
		elif ending == "final_shore":
			out.append(L.t("fin.epi.left_behind", {"who": p}))
		elif v != null and m.on_train(v.id):
			out.append(L.t("fin.epi.upyr_car" if v.is_upyr else "fin.epi.train", {"who": p}))
		else:
			out.append(L.t("fin.epi.station", {"who": p}))
	return out


## Припасы завершённой главы оставляют след в следующей: настроение людей меняется по сохранённой оценке.
static func provision_before(chapter_id: String) -> String:
	var current_index := ORDER.find(chapter_id)
	if current_index <= 0:
		return ""
	var best_index := -1
	var grade := ""
	for rec: Dictionary in Save.campaign_memory:
		var kind := String(rec.get("kind", ""))
		if not kind.begins_with("provisions_"):
			continue
		var previous_index := ORDER.find(String(rec.get("ch", "")))
		if previous_index < 0 or previous_index >= current_index or previous_index < best_index:
			continue
		best_index = previous_index
		grade = kind.substr("provisions_".length())
	return grade


static func apply_provision_legacy(m: Match) -> void:
	if m == null:
		return
	match m.provision_legacy:
		"steady":
			for v: Villager in m.alive():
				if v.is_upyr:
					continue
				m.feelings.add(v.id, Feelings.F.HOPE, 0.12)
				m.feelings.add(v.id, Feelings.F.TRUST, 0.07)
				m.feelings.add(v.id, Feelings.F.DESPAIR, -0.10)
		"mixed":
			for v: Villager in m.alive():
				if not v.is_upyr:
					m.feelings.add(v.id, Feelings.F.HOPE, 0.04)
		"scarce":
			for v: Villager in m.alive():
				if v.is_upyr:
					continue
				m.feelings.add(v.id, Feelings.F.HOPE, -0.06)
				m.feelings.add(v.id, Feelings.F.DESPAIR, 0.14)


## Из «Прощания» учитываем реальные завершённые порции. На старом сохранении
## можно подготовить припасы уже у мельницы, в первый день новой главы.
static func ledger_material(m: Match) -> int:
	var prepared := m.resource_readiness()
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.get("ch", "")) == "a1c3" and String(rec.get("kind", "")).begins_with("provisions_"):
			prepared |= int(rec.get("ready", 0))
	for kind: int in [JobDef.Kind.LAMP, JobDef.Kind.WOOD, JobDef.Kind.FISH, JobDef.Kind.WATER]:
		if prepared & Match.provision_bit(kind):
			return kind
	return -1


static func ledger_record(chapter_id: String) -> Dictionary:
	var kinds := ["ledger_copy", "ledger_entrust"] if chapter_id == "a2c1" else ["ledger_expose", "ledger_silence"]
	for i in range(Save.campaign_memory.size() - 1, -1, -1):
		var rec: Dictionary = Save.campaign_memory[i]
		if String(rec.get("ch", "")) == chapter_id and kinds.has(String(rec.get("kind", ""))):
			return rec
	return {}


static func ledger_flood_aid() -> bool:
	var first := String(ledger_record("a2c1").get("kind", ""))
	return first == "ledger_copy" or (first == "ledger_entrust" and String(ledger_record("a2c2").get("kind", "")) == "ledger_expose")


## Доверие группы переходит из главы в главу акта III (TASK-030): последняя запись "trust" в памяти.
static func trust_start(id: String) -> int:
	if id == "a3c1":
		return Match.TRUST_START
	var out := Match.TRUST_START
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.kind) == "trust" and String(rec.ch).begins_with("a3") and String(rec.ch) != id:
			out = clampi(int(rec.day), 0, Match.TRUST_MAX)
	return out


## Суд в «Крипте» (TASK-029): исход только по журналу. Кто помнит добро — защищает, кто помнит зло — обвиняет.
## {"acquit": bool, "def": [{"who": номер, "kind"}], "acc": [...]}
const TRIAL_DEF: PackedStringArray = ["admitted", "kept", "listened", "react_defend", "refused_you", "broke_you"]
const TRIAL_ACC: PackedStringArray = ["refused_died", "refused", "broken", "exiled_by_you", "react_accuse", "react_revenge"]


static func trial(m: Match) -> Dictionary:
	var recs: Array[Dictionary] = []
	recs.append_array(Save.campaign_memory)
	if m != null:
		for r: Dictionary in m.world.campaign_records(m, 60):
			recs.append(r)
	var dfn: Array[Dictionary] = []
	var acc: Array[Dictionary] = []
	for r: Dictionary in recs:
		var k := String(r.kind)
		if int(r.who) < 0:
			continue
		if TRIAL_DEF.has(k):
			dfn.append({"who": int(r.who), "kind": k})
		elif TRIAL_ACC.has(k):
			acc.append({"who": int(r.who), "kind": k})
	return {"acquit": dfn.size() >= acc.size(), "def": dfn, "acc": acc}


static func chapter(id: String) -> Dictionary:
	var d: Dictionary = _chapter_catalog().get(id, {}).duplicate(true)
	if not d.is_empty():
		d["id"] = id
	return d


## Карта следующей одиночной партии отличается от предыдущей, если есть выбор.
static func solo_map(previous_id: String = "") -> String:
	return SOLO_MAP_IDS[(SOLO_MAP_IDS.find(previous_id) + 1) % SOLO_MAP_IDS.size()]


## Те же постройки и расстановка, что в главе, для свободной партии.
static func village_for_solo(map_id: String) -> VillageDef:
	var scenery := String(SOLO_SCENERY.get(map_id, ""))
	if scenery.is_empty():
		return null
	var village := village_for_chapter(scenery)
	if village != null:
		village.solo_scenery = scenery
	return village


## Поле кампании: копируем базовую карту и применяем расстановку главы.
## Исходные .tres остаются нетронутыми для одиночной игры и повторных партий.
static func village_for_chapter(id: String) -> VillageDef:
	var ch := chapter(id)
	if ch.is_empty():
		push_error("Не найдена глава для карты: %s" % id)
		return null
	var world: Dictionary = ch.get("world", {})
	var map_id := String(ch.get("map", world.get("base_map", "default")))
	var path := String(MAPS.get(map_id, ""))
	if path.is_empty():
		push_error("Неизвестная карта главы %s: %s" % [id, map_id])
		return null
	var base := load(path) as VillageDef
	if base == null:
		push_error("Не удалось загрузить карту главы %s: %s" % [id, path])
		return null
	var out := base.duplicate() as VillageDef
	if out == null:
		push_error("Не удалось скопировать карту главы %s" % id)
		return null
	out.shelters = []
	for house: HouseDef in base.shelters:
		out.shelters.append(house.duplicate() as HouseDef)
	out.decor = []
	for house: HouseDef in base.decor:
		out.decor.append(house.duplicate() as HouseDef)
	var variant: int = 0 if map_id in ["lower_posad", "ferry", "flooded", "rotten_causeway", "outer_skete", "infirmary_yard"] else ORDER.find(id) % SHELTER_OFFSETS.size()
	for i in range(out.shelters.size()):
		out.shelters[i].pos += SHELTER_OFFSETS[variant][i]
	var structures: Array = world.get("structures", [])
	for i in range(mini(out.shelters.size(), structures.size())):
		var structure: Variant = structures[i]
		if not structure is Dictionary:
			continue
		var art_id := String(structure.get("art", ""))
		if art_id.is_empty():
			continue
		var art_path := "res://assets/village/realistic/maps/%s_day.png" % art_id
		if not ResourceLoader.exists(art_path):
			push_warning("Глава %s ссылается на отсутствующее здание: %s" % [id, art_path])
			continue
		out.shelters[i].art = art_id
		out.shelters[i].art_w = float(structure.get("art_w", 1.4))
		if String(structure.get("kind", "")) == "shed":
			out.shelters[i].kind = HouseDef.Kind.SHED
		var localized_name := String(structure.get("name_" + L.code, structure.get("name_en", structure.get("name_ru", ""))))
		if not localized_name.is_empty():
			out.shelters[i].title = localized_name
		var door: Variant = structure.get("art_door", [])
		if door is Array and door.size() == 4:
			out.shelters[i].art_door = Rect2(Vector2(float(door[0]), float(door[1])), Vector2(float(door[2]), float(door[3])))
	for i in range(out.decor.size()):
		out.decor[i].pos += DECOR_OFFSETS[variant][i]
	out.props = base.props.duplicate(true)
	var landmark: Dictionary = CHAPTER_LANDMARKS.get(id, {})
	if not landmark.is_empty():
		out.props.append(landmark.duplicate(true))
	if id == "a3c3":
		for prop: Dictionary in out.props:
			if String(prop.id) == "prop_bench":
				prop.pos = Vector2(310, 580)
	out.presentation_id = String(world.get("location_id", id))
	if id == "a1c2":
		_layout_pochinok(out)
	elif map_id == "station":
		_layout_rail_yard(out, id)
	out.lamp_color = Color.from_string(String(world.get("light_color_warm", "#FFBD69")), base.lamp_color)
	return out


const RAIL_YARDS := {
	"a4c1": {
		"doors": [Vector2(176, 304), Vector2(581, 280), Vector2(373, 220), Vector2(147, 522), Vector2(625, 492)],
		"well": Vector2(156, 419), "water": Vector2(197, 445), "wood": Vector2(580, 536), "lamp": Vector2(553, 353),
		"tracks": 601.0, "spawn": Vector2(357, 504), "prop": "prop_rail_switch", "prop_at": Vector2(654, 577), "prop_width": 32.0,
	},
	"a4c2": {
		"doors": [Vector2(552, 241), Vector2(176, 274), Vector2(378, 215), Vector2(148, 466), Vector2(593, 529)],
		"well": Vector2(553, 324), "water": Vector2(523, 356), "wood": Vector2(215, 511), "lamp": Vector2(571, 400),
		"tracks": 570.0, "spawn": Vector2(355, 494), "prop": "prop_rail_crates", "prop_at": Vector2(479, 515), "prop_width": 49.0,
	},
	"a4c3": {
		"doors": [Vector2(365, 210), Vector2(133, 273), Vector2(625, 308), Vector2(153, 465), Vector2(585, 469)],
		"well": Vector2(604, 373), "water": Vector2(580, 386), "wood": Vector2(215, 480), "lamp": Vector2(288, 290),
		"tracks": 515.0, "spawn": Vector2(346, 474), "prop": "prop_rail_bench", "prop_at": Vector2(457, 503), "prop_width": 49.0,
	},
}


static func _layout_rail_yard(yard: VillageDef, id: String) -> void:
	var plan: Dictionary = RAIL_YARDS.get(id, {})
	if plan.is_empty():
		return
	yard.ground_rect = Rect2(-100, 25, 920, 690)
	yard.camera_band = Rect2(0, 25, 720, float(plan.tracks) + 32.0)
	yard.walk_bounds = Rect2(24, 178, 672, float(plan.tracks) - 184.0)
	yard.rails_y = float(plan.tracks)
	yard.rails_in_ground = true
	yard.river = false
	yard.uses_water_mask = false
	yard.decor.clear()
	yard.fences.clear()
	for i in yard.shelters.size():
		yard.shelters[i].pos = plan.doors[i]
	yard.well = plan.well
	var lamp: Vector2 = plan.lamp
	var spawn: Vector2 = plan.spawn
	yard.lamps = PackedVector2Array([lamp - Vector2(12, 0), Vector2(425, 336), spawn + Vector2(47, 21)])
	yard.square_center = spawn - Vector2(0, 75)
	yard.square_radii = Vector2(233, 85)
	yard.gathering_spots = PackedVector2Array([spawn, spawn + Vector2(-96, -60), spawn + Vector2(104, -66),
		spawn + Vector2(49, -128), spawn + Vector2(-68, -162), spawn + Vector2(-154, -94),
		spawn + Vector2(143, -43), spawn + Vector2(-157, 8), spawn + Vector2(213, -106),
		spawn + Vector2(209, -158), spawn + Vector2(-189, -158)])
	yard.box_spots = PackedVector2Array([spawn + Vector2(-114, 7), spawn + Vector2(139, -14), spawn + Vector2(51, -64)])
	yard.props = [{"id": String(plan.prop), "pos": plan.prop_at, "w": float(plan.prop_width)}]
	yard.puddle_spots = PackedVector3Array([Vector3(507, 437, 85), Vector3(249, 392, 110)])
	var jobs: Array[JobDef] = []
	var points := {JobDef.Kind.WATER: plan.water, JobDef.Kind.WOOD: plan.wood, JobDef.Kind.LAMP: plan.lamp}
	for source_job: JobDef in yard.jobs:
		if not points.has(source_job.kind):
			continue
		var job := source_job.duplicate() as JobDef
		job.pos = points[job.kind]
		if job.kind == JobDef.Kind.WOOD or job.kind == JobDef.Kind.LAMP:
			job.portions += 1
		jobs.append(job)
	yard.jobs = jobs


static func boat_bank(chapter_id: String) -> Vector2:
	if chapter_id == "a1c2":
		return Vector2(53, 448)
	if chapter_id == "a1c3":
		return Vector2(75, 265)
	return Vector2.INF


static func _layout_pochinok(yard: VillageDef) -> void:
	yard.ground_rect = Rect2(-44, -15, 840, 980)
	yard.camera_band = Rect2(0, 54, 720, 704)
	yard.walk_bounds = Rect2(22, 217, 678, 534)
	yard.square_center = Vector2(360, 488)
	yard.square_radii = Vector2(274, 152)
	yard.decor.clear()
	# Слева пасека, справа смолокурня. Овин стоит в глубине за развилкой.
	var doors := [Vector2(242, 352), Vector2(513, 333), Vector2(412, 192),
		Vector2(227, 727), Vector2(555, 721)]
	for i in yard.shelters.size():
		var house := yard.shelters[i]
		house.pos = doors[i]
		# У всех пяти листов соотношение сторон 3:2, вход нарисован справа.
		var aperture := 92.0 if i != 2 else 88.0
		house.art_w = aperture * 1.5 / (house.art_door.size.y * house.size.x)
	yard.well = Vector2(285, 468)
	yard.lamps = PackedVector2Array([Vector2(271, 383), Vector2(540, 418), Vector2(481, 685)])
	yard.fences = PackedVector2Array([Vector2(212, 755), Vector2(547, 761)])
	yard.props = [{"id": "prop_bench", "pos": Vector2(82, 398), "w": 68.0},
		{"id": "prop_boat", "pos": Vector2(9, 447), "w": 57.0}]
	yard.box_spots = PackedVector2Array([Vector2(115, 498), Vector2(430, 578), Vector2(640, 456)])
	yard.gathering_spots = PackedVector2Array([Vector2(355, 633), Vector2(426, 398),
		Vector2(182, 483), Vector2(467, 562), Vector2(345, 342), Vector2(235, 555),
		Vector2(501, 463), Vector2(385, 497)])
	var jobs: Array[JobDef] = []
	var points := {JobDef.Kind.WATER: Vector2(316, 496), JobDef.Kind.WOOD: Vector2(576, 548),
		JobDef.Kind.LAMP: Vector2(559, 439), JobDef.Kind.FISH: Vector2(53, 460)}
	for source in yard.jobs:
		var job := source.duplicate() as JobDef
		job.pos = points.get(job.kind, source.pos)
		jobs.append(job)
	yard.jobs = jobs


static func _chapter_catalog() -> Dictionary:
	if _chapter_catalog_loaded:
		return _chapter_catalog_cache
	_chapter_catalog_loaded = true
	var file := FileAccess.open(CHAPTER_CATALOG_PATH, FileAccess.READ)
	if file == null:
		push_error("Не удалось открыть каталог глав: %s" % CHAPTER_CATALOG_PATH)
		return _chapter_catalog_cache
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if not (parsed is Dictionary) or not (parsed.get("chapters", {}) is Dictionary):
		push_error("Каталог глав имеет неверную структуру: %s" % CHAPTER_CATALOG_PATH)
		return _chapter_catalog_cache
	_chapter_catalog_cache = parsed["chapters"]
	return _chapter_catalog_cache


## Партия главы: сложность игрока как основа, состав и длина — из главы. Игрок в кампании всегда человек.
static func config(id: String) -> GameConfig:
	var ch := chapter(id)
	var c := (Save.config.duplicate() as GameConfig)
	if ch.is_empty():
		return c
	# погибшие насовсем в главу не приходят: если живых местных меньше, чем мест в главе, жителей меньше
	c.players = mini(int(ch.players), maxi(MIN_PLAYERS, cast(id).size() + 1))
	c.monsters = mini(int(ch.monsters), maxi(1, (c.players - 1) / 3))   # поредевшая деревня: не больше одного упыря на троих (TASK-091)
	c.shelters = int(ch.shelters)
	c.capacity = int(ch.capacity)
	c.nights = int(ch.nights)
	c.player_always_human = true
	return c.sanitized()


## Кто живёт в посёлке в этой главе: номера имён. Первые трое — постоянные жители, остальные
## в порядке, который задаётся один раз на всю кампанию. Погибшие пропускаются.
static func cast(id: String, extra: int = 0) -> Array[int]:
	var n := int(chapter(id).get("players", 5)) - 1 + extra     # extra: только для подбора баланса в sim_chapters
	var names := L.names().size()
	var order: Array[int] = []
	for i in range(mini(3, names)):
		order.append(i)
	if story_preview() and id in ["a1c2", "a1c3"] and names > 3:
		order.append(3)  # Костя участвует в истории о пропавшей сестре.
	var rest: Array[int] = []
	for i in range(3, names):
		if not order.has(i):
			rest.append(i)
	var rng := RandomNumberGenerator.new()
	rng.seed = maxi(1, Save.campaign_seed)
	for i in range(rest.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var t := rest[i]
		rest[i] = rest[j]
		rest[j] = t
	order.append_array(rest)
	var out: Array[int] = []
	var dead := lost_before(id).get("n", Save.campaign_dead) as Array
	var ferry := ferry_arrivals(id)
	if not ferry.is_empty():
		var arrived: Array = ferry.boat + ferry.road
		order.sort_custom(func(a: int, b: int) -> bool:
			return arrived.has("resident:%d" % a) and not arrived.has("resident:%d" % b))
	for idx: int in order:
		if dead.has(idx) or _same_as_player(idx) or ferry.get("delayed", []).has("resident:%d" % idx):
			continue
		out.append(idx)
		if out.size() >= n:
			break
	return out


static func _same_as_player(idx: int) -> bool:
	var names := L.names()
	return not Save.player_name.is_empty() and idx < names.size() and String(names[idx][0]).to_lower() == Save.player_name.to_lower()


## Гости главы: кто приехал и ещё жив по ходу кампании.
static func guests(id: String) -> PackedStringArray:
	var out := PackedStringArray()
	var dead := lost_before(id).get("g", Save.campaign_dead_guests) as PackedStringArray
	var delayed: Array = ferry_arrivals(id).get("delayed", [])
	for g: String in chapter(id).get("guests", []):
		if not dead.has(g) and not delayed.has("guest:" + g):
			out.append(g)
	return out


static func ferry_arrivals(id: String) -> Dictionary:
	if story_preview() and id == "a2c1":
		return Save.campaign_cargo.get("a1c3", {}).get("ferry", {})
	return {}


## Пройдена ли глава: её можно переиграть.
static func is_replay(id: String) -> bool:
	return Save.campaign_stars.has(id)


## Кто погиб насовсем до этой главы: {"n": номера имён, "g": гости}. Первое прохождение: все погибшие.
## Повтор: только погибшие в главах перед ней, чтобы посёлок был таким, как при первом заходе.
## Старое сохранение без записи, кто в какой главе погиб, даёт пустой словарь: берутся все погибшие.
static func lost_before(id: String) -> Dictionary:
	if not is_replay(id):
		return {}
	var names: Array[int] = []
	var guests := PackedStringArray()
	for prev: String in ORDER:
		if prev == id:
			break
		if not Save.campaign_lost_in.has(prev):
			if Save.campaign_stars.has(prev):
				return {}
			continue
		var parts := String(Save.campaign_lost_in[prev]).split("|")
		for s: String in parts[0].split(",", false):
			names.append(int(s))
		if parts.size() > 1:
			guests.append_array(parts[1].split(",", false))
	return {"n": names, "g": guests}


## Личные истории до начала главы. Старые записи «выслушал» дают осторожную оценку.
static func story_before(chapter_id: String, story_id: int) -> int:
	var chapter_index := ORDER.find(chapter_id)
	if chapter_index < 0 or story_id < 0:
		return 0
	var step := 0
	var old_listens := 0
	var has_explicit := false
	for rec: Dictionary in Save.campaign_memory:
		var prev := ORDER.find(String(rec.get("ch", "")))
		if prev < 0 or prev >= chapter_index or int(rec.get("who", -1)) != story_id:
			continue
		var kind := String(rec.get("kind", ""))
		if kind in ["story_1", "story_2"]:
			has_explicit = true
			step = maxi(step, int(kind.substr(6)))
		elif kind == "listened":
			old_listens += 1
	return step if has_explicit else mini(old_listens, 2)


## Открыта ли глава: первая — всегда, остальные — после прохождения предыдущей.
static func unlocked(id: String) -> bool:
	var i := ORDER.find(id)
	if story_demo() and i >= 2:
		return false
	return i == 0 or (i > 0 and Save.campaign_stars.has(ORDER[i - 1]))


## Глава, с которой продолжать: первая непройденная, иначе последняя.
static func current() -> String:
	for id: String in ORDER:
		if story_demo() and id == "a1c3":
			return "a1c2"
		if not Save.campaign_stars.has(id):
			return id
	return ORDER[ORDER.size() - 1]


## Акт на карте кампании (TASK-087): done (все главы пройдены), current (в нём следующая глава),
## open (открыт, главы можно переиграть), locked. Сезон акта берётся из его первой главы.
static func act_state(act: int) -> Dictionary:
	var chapters: Array = []
	for a: Dictionary in ACTS:
		if int(a.id) == act:
			chapters = a.chapters
	var done := 0
	for id: String in chapters:
		if Save.campaign_stars.has(id):
			done += 1
	var state := "locked"
	if not chapters.is_empty():
		if done == chapters.size():
			state = "done"
		elif int(chapter(current()).get("act", 0)) == act:
			state = "current"
		elif unlocked(String(chapters[0])):
			state = "open"
	var season := "summer"
	if not chapters.is_empty():
		season = String((chapter(String(chapters[0])).get("world", {}) as Dictionary).get("season", "summer"))
	return {"state": state, "done": done, "total": chapters.size(), "season": season}


static func next_of(id: String) -> String:
	var i := ORDER.find(id)
	if story_demo() and i >= 1:
		return ""
	return ORDER[i + 1] if i >= 0 and i + 1 < ORDER.size() else ""


static func is_new() -> bool:
	return Save.campaign_stars.is_empty()


## Цели главы: [основная, доп. 1, доп. 2] — ключ и выполнена ли.
static func goals(m: Match, ch: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var main := String(ch.get("goal", "people_win"))
	if story_preview() and String(ch.get("id", "")) == "a3c3" and court_exiled(m):
		main = "leave_after_trial"
	var keys: Array = [main]
	keys.append_array(ch.get("extra", []))
	for k: String in keys:
		out.append({"key": k, "done": goal_done(m, k)})
	return out


static func goal_done(m: Match, key: String) -> bool:
	match key:
		"leave_after_trial":
			return court_exiled(m)
		"people_win":
			return m.winner == Match.Team.PEOPLE
		"survive":
			return m.player().alive
		"exile_upyr_by_3":
			for rec: Dictionary in m.vote_log:
				var ex: Villager = rec.get("exiled")
				if ex != null and ex.is_upyr and int(rec.day) <= 3:
					return true
			return false
		"no_wrong_exile":
			for rec: Dictionary in m.vote_log:
				var ex: Villager = rec.get("exiled")
				if ex != null and not ex.is_upyr:
					return false
			return m.winner != Match.Team.NONE
		"admit_night1":
			for rec: Dictionary in m.player_admits:
				if int(rec.day) == 1:
					return true
			return false
		"inspect":
			return not m.door_inspections.is_empty()
		"guest_secret":
			if m.day < Guests.REVEAL_DAY:
				return false
			for v: Villager in m.villagers:
				if not v.guest_id.is_empty():
					return true
			return false
		"keep_couple":
			for v: Villager in m.villagers:
				var p := m.get_villager(v.partner_id)
				if p != null and v.alive and p.alive:
					return true
			return false
	return false


## Итог главы: пройдена ли (основная цель), сколько звёзд, кто погиб насовсем.
static func finish(m: Match, ch: Dictionary, d: Director = null) -> Dictionary:
	var g := goals(m, ch)
	var passed := bool(g[0].done)
	var stars := 0
	for x: Dictionary in g:
		if bool(x.done):
			stars += 1
	var lost: Array[int] = []
	var lost_guests := PackedStringArray()
	for v: Villager in m.villagers:
		if v.is_player or v.alive or v.departed:      # уплывший за реку жив и придёт в следующих главах
			continue
		if not v.guest_id.is_empty():
			lost_guests.append(v.guest_id)
		elif v.story_id >= 0:
			lost.append(v.story_id)
	var replay := is_replay(String(ch.id))
	if passed and replay:
		Save.raise_stars(String(ch.id), stars)      # повтор: в историю посёлка ничего не пишется
	elif passed:
		var boats := boat_records(m)
		var millers := miller_records(m)
		var reserved_memory := 1 + boats.size() + millers.size() + (1 if m.trust_on else 0)
		var mem := m.world.campaign_records(m, Save.MEMORY_PER_CHAPTER - reserved_memory)
		mem.append_array(boats)
		mem.append_array(millers)
		if m.trust_on:
			mem.append({"kind": "trust", "who": -1, "day": m.trust, "knew": []})   # доверие группы — в следующую главу акта
		var provision_average := m.resource_average()
		mem.append({"kind": "provisions_" + m.resource_grade(), "who": -1,
			"day": roundi(provision_average * 100.0), "knew": [], "ready": m.resource_readiness()})
		if story_preview():
			Save.campaign_cargo[String(ch.id)] = ActOne.chapter_state(m)
		Save.record_chapter(String(ch.id), stars, lost, lost_guests, mem,
			d.campaign_bonds() if d != null else {}, CampaignDoorMemory.capture(m))
	return {"passed": passed, "stars": stars, "goals": g, "lost": lost, "lost_guests": lost_guests, "id": String(ch.id),
		"replay": replay, "best": int(Save.campaign_stars.get(String(ch.id), 0))}


## Проигран ли суд в крипте (акт III): у акта тогда своя концовка и свой комикс.
static func court_exiled(m: Match) -> bool:
	if not m.player().exiled:
		return false
	for event: WorldLog.Event in m.world.of(WorldLog.Kind.CHOICE):
		if event.info.get("scene") == "a3c3_trial" and event.info.get("choice") == "lost":
			return true
	return false


static func trial_lost() -> bool:
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.kind) == "trial_lost":
			return true
	return false


## Концовка акта: сколько из первых жителей деревни дожили до конца акта.
static func act_ending(act: int) -> String:
	var id := act_ending_id(act)
	var text := L.t("camp.act%d.end_%s" % [act, id.get_slice("_", 1)]) if not id.is_empty() else ""
	if act == 1 and not text.is_empty():
		# акт I помнит загадки (TASK-018, 019): разгадана ли лодка и что игрок ответил у доски
		text += " " + L.t("camp.act1.boat" if boat_clues() >= BOAT_SOLVED else "camp.act1.boat_open")
		var board := board_choice()
		if board in ["confess", "deny", "silent"]:
			text += " " + L.t("camp.act1.board_" + board)
	if act == 2 and not text.is_empty():
		# акт II считается по двум актам (TASK-025): тайна мельника и сколько людей потеряно за оба
		var mc := miller_choice()
		if not mc.is_empty():
			text += " " + L.t("camp.act2.miller_" + mc)
		var lost := Save.campaign_dead.size()
		text += " " + L.t("camp.act2.sum_few" if lost <= 2 else ("camp.act2.sum_some" if lost <= 5 else "camp.act2.sum_many"), {"n": lost})
	if act == 3:
		# суд в крипте (TASK-029): проигранный суд — своя концовка акта
		for rec: Dictionary in Save.campaign_memory:
			if String(rec.kind) == "trial_lost":
				return L.t("camp.act3.end_trial")
		if not text.is_empty() and Save.campaign_memory.any(func(r: Dictionary) -> bool: return String(r.kind) == "trial_won"):
			text += " " + L.t("camp.act3.trial_won")
	return text


## Что глава добавила к «Пустой лодке» (TASK-018): находка у реки и спрошенное при всех противоречие.
## Находка есть в каждой из двух глав, вопрос — только если игрок сам сравнил записи. Разгадка — от трёх.
static func boat_records(m: Match) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in m.clues.entries:
		if String(e.mystery) == "boat" and int(e.who) < 0:
			out.append({"kind": "clue_boat", "who": -1, "day": int(e.day), "knew": []})
	for key: String in m.clues.asked:
		for id: String in key.split("|"):
			if String(m.clues.get_entry(id).get("mystery", "")) == "boat":
				out.append({"kind": "clue_boat", "who": -1, "day": m.day, "knew": []})
				break
	return out.slice(0, 2)


const BOAT_SOLVED := 3
const MILLER_KNOWN := 2       ## столько находок о мельнике — и игрок спрашивает его сам, а не слушает исповедь


## Находки тайны мельника в главе (TASK-022): одна на главу акта II.
static func miller_records(m: Match) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for e: Dictionary in m.clues.entries:
		if String(e.mystery) == "miller" and int(e.who) < 0:
			out.append({"kind": "clue_miller", "who": -1, "day": int(e.day), "knew": []})
	return out.slice(0, 1)


static func miller_clues() -> int:
	var n := 0
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.kind) == "clue_miller":
			n += 1
	return n


## Что игрок решил о мельнике: tell (рассказал беженцам), keep (промолчал) или "".
static func miller_choice() -> String:
	var out := ""
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.kind).begins_with("miller_"):
			out = String(rec.kind).substr(7)
	return out


## Кто из жителей акта I жив и что он помнит об игроке (TASK-025): [{"who": номер, "kind": запись}].
## Самая важная запись на каждого, не больше limit.
static func act_one_memory(limit: int = 3) -> Array[Dictionary]:
	var best: Dictionary = {}
	for rec: Dictionary in Save.campaign_memory:
		var who := int(rec.who)
		if who < 0 or Save.campaign_dead.has(who) or not String(rec.ch).begins_with("a1") or String(rec.kind).begins_with("story_"):
			continue
		var rank := WorldLog.RANK.find(String(rec.kind))
		if rank < 0:
			continue
		if not best.has(who) or rank < WorldLog.RANK.find(String(best[who].kind)):
			best[who] = rec
	var out: Array[Dictionary] = []
	for who: int in best:
		out.append({"who": who, "kind": String(best[who].kind)})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return WorldLog.RANK.find(String(a.kind)) < WorldLog.RANK.find(String(b.kind)))
	return out.slice(0, limit)


## Сколько находок «Пустой лодки» собрано за кампанию.
static func boat_clues() -> int:
	var n := 0
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.kind) == "clue_boat":
			n += 1
	return n


## Ответ у реки хранится в памяти первой пройденной главы; старые сохранения могут его не содержать.
static func river_choice() -> String:
	var out := ""
	for rec: Dictionary in Save.campaign_memory:
		var kind := String(rec.get("kind", ""))
		if String(rec.get("ch", "")) == "a1c1" and kind in ["river_answer", "river_silent"]:
			out = kind.substr(6)
	return out


## Что игрок ответил у доски с именем: confess, deny, silent или "" — ещё не был там.
static func board_choice() -> String:
	var out := ""
	for rec: Dictionary in Save.campaign_memory:
		if String(rec.kind).begins_with("board_"):
			out = String(rec.kind).substr(6)
	return out


## Какая концовка акта вышла: act1_all, act1_some или act1_none (и так же для следующих актов).
static func act_ending_id(act: int) -> String:
	if act < 1 or act > ENDING_ACTS:
		return ""
	var first := 0
	var alive := 0
	for i in range(mini(3, L.names().size())):
		first += 1
		if not Save.campaign_dead.has(i):
			alive += 1
	var pre := "act%d_" % act
	if alive >= first:
		return pre + "all"
	return pre + ("some" if alive > 0 else "none")


## Последняя ли это глава своего акта.
static func last_of_act(id: String) -> bool:
	var act := int(chapter(id).get("act", 0))
	var nxt := next_of(id)
	return nxt.is_empty() or int(chapter(nxt).get("act", 0)) != act


static func stars_text(n: int) -> String:
	return "★".repeat(n) + "☆".repeat(maxi(0, 3 - n))


## Имена погибших в кампании — для строки памяти.
static func fallen() -> Array:
	var out: Array = []
	var names := L.names()
	for idx: int in Save.campaign_dead:
		if idx < names.size():
			out.append({"nom": String(names[idx][0]), "f": bool(names[idx][1])})
	for g: String in Save.campaign_dead_guests:
		if Guests.LIST.has(g):
			out.append({"nom": Guests.name_of(g), "f": bool(Guests.LIST[g].f)})
	return out


## Кто из жителей ещё не простил гибель близкого у двери игрока (TASK-010): обвинял или мстил,
## и с тех пор игрок не впустил его и не сдержал данного ему слова.
static func active_grudges() -> Array[int]:
	return _latest_state(["react_accuse", "react_revenge"], ["admitted", "kept", "react_defend", "react_withdraw"])


## Кто заступился за игрока в прошлых главах и с тех пор не обиделся.
static func defenders() -> Array[int]:
	return _latest_state(["react_defend"], ["react_accuse", "react_revenge", "broken", "refused_died"])


static func _latest_state(on: Array, off: Array) -> Array[int]:
	var out: Array[int] = []
	for idx in range(L.names().size()):
		var state := false
		for rec: Dictionary in Save.memory_of(idx):
			if on.has(String(rec.kind)):
				state = true
			elif off.has(String(rec.kind)):
				state = false
		if state:
			out.append(idx)
	return out


## Строки памяти о жителе с номером idx (TASK-002): «Глава 2: Костя стучал к тебе, дверь осталась закрытой».
## Новые сверху. Не больше limit строк.
static func memory_lines(idx: int, limit: int = 3) -> PackedStringArray:
	var out := PackedStringArray()
	var names := L.names()
	if idx < 0 or idx >= names.size():
		return out
	var who := Villager.new(100 + idx, String(names[idx][0]), false)
	who.female = bool(names[idx][1])
	var recs := Save.memory_of(idx)
	recs.reverse()
	for rec: Dictionary in recs:
		var key := "book.mem_" + String(rec.kind)
		if not L.has(key):
			continue
		out.append(L.t(key, {"who": who, "n": ORDER.find(String(rec.ch)) + 1}))
		if out.size() >= limit:
			break
	return out


static func art(id: String) -> Texture2D:
	var p := Scenes.art(id)
	return load(p) as Texture2D if ResourceLoader.exists(p) else null
