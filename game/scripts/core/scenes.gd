class_name Scenes
extends RefCounted
## Сцены кампании (TASK-011–014) как данные для ScenePlayer. Тексты — ключи sc.* и scene.* во всех языках,
## сцены утраты — GriefReactions. Сценарий главы «Стук» с раскадровкой: docs/scenes/a1c1.md.
##
## Кадр: {"art": путь, "portrait": житель, "zoom": [от, до], "light": night | dusk | dawn | warm | day,
##        "weather": "" | fog | rain, "lines": [{"who", "text", "pause"}], "sound": [событие, ...]}
##
## Звуковая карта кадра (TASK-083): список событий по возрастанию «at» (задержка от начала кадра, с).
##   {"at": 0.0, "do": "start", "layer": "amb" | "music", "id": имя, "fade": с}   запустить петлю на слое
##   {"at": 0.0, "do": "stop",  "layer": "amb" | "music", "fade": с}              погасить слой плавно
##   {"at": 0.0, "do": "play",  "id": имя, "vol": дБ, "pitch": 1.0}               разовый звук (слой fx)
##   {"at": 0.0, "do": "silence", "fade": с}                                       явная тишина: гаснут фон и музыка
##   {"at": 0.0, "do": "keep"}                                                     в этом кадре звук не меняется
## У каждого кадра главы «Стук» список непустой: тишина и «без изменений» записаны явно, а не пропущены.
## Прежние события {"do": "amb"} и {"do": "music"} работают как start. Проверка: Scenes.sound_problems, тест --soundmaps.

const ART := "res://assets/scenes/%s.jpg"
const STORY_ART := "res://assets/scenes/story_%s.webp"
const SOUND_OPS: PackedStringArray = ["start", "stop", "play", "silence", "keep", "amb", "music"]
const SOUND_LAYERS: PackedStringArray = ["amb", "music"]


static func snd_keep() -> Dictionary:
	return {"at": 0.0, "do": "keep"}


static func snd_silence(at: float = 0.0, fade: float = 0.6) -> Dictionary:
	return {"at": at, "do": "silence", "fade": fade}


static func snd_start(layer: String, id: String, at: float = 0.0, fade: float = 1.2) -> Dictionary:
	return {"at": at, "do": "start", "layer": layer, "id": id, "fade": fade}


static func snd_stop(layer: String, at: float = 0.0, fade: float = 1.0) -> Dictionary:
	return {"at": at, "do": "stop", "layer": layer, "fade": fade}


static func snd_play(id: String, at: float = 0.0, vol: float = -4.0, pitch: float = 1.0) -> Dictionary:
	return {"at": at, "do": "play", "id": id, "vol": vol, "pitch": pitch}


## Кадрам без звуковой карты дописывает «без изменений»: тишина и продолжение фона записаны явно (TASK-084–086).
static func sealed(scene: Dictionary) -> Dictionary:
	for f: Dictionary in scene.get("frames", []):
		if (f.get("sound", []) as Array).is_empty():
			f["sound"] = [snd_keep()]
	return scene


## Что не так в звуковых картах сцены. strict: у каждого кадра должен быть непустой список (глава «Стук»).
static func sound_problems(scene: Dictionary, strict: bool) -> PackedStringArray:
	var out := PackedStringArray()
	var sid := String(scene.get("id", "?"))
	var frames: Array = scene.get("frames", [])
	for fi in range(frames.size()):
		var tag := "%s, кадр %d" % [sid, fi + 1]
		var events: Array = (frames[fi] as Dictionary).get("sound", [])
		if events.is_empty():
			if strict:
				out.append("%s: нет звуковой карты (тишину тоже пишут: silence или keep)" % tag)
			continue
		var last_at := -1.0
		for ev: Dictionary in events:
			var op := String(ev.get("do", "play"))
			var at := float(ev.get("at", 0.0))
			if not SOUND_OPS.has(op):
				out.append("%s: неизвестное действие «%s»" % [tag, op])
				continue
			if at < 0.0 or at < last_at:
				out.append("%s: задержка %.1f идёт раньше предыдущей (%.1f)" % [tag, at, last_at])
			last_at = maxf(last_at, at)
			if float(ev.get("fade", 0.0)) < 0.0:
				out.append("%s: отрицательное плавное время" % tag)
			var layer := String(ev.get("layer", "amb" if op == "amb" else ("music" if op == "music" else "")))
			if (op == "start" or op == "stop") and not SOUND_LAYERS.has(layer):
				out.append("%s: слой «%s» не фон и не музыка" % [tag, layer])
			if op == "start" or op == "amb" or op == "music" or op == "play":
				var id := StringName(ev.get("id", ""))
				if id == &"" or not Sfx.has_sound(id):
					out.append("%s: нет звука «%s»" % [tag, id])
	return out


static func art(name: String) -> String:
	# В сценах используем иллюстрации кампании: старые рисованные кадры остаются запасными.
	var preferred := {
		"river": "res://assets/slides/a1c1_intro/02.webp",
		"door_inside_night": "res://assets/slides/a1c1_intro/05.webp",
		"final_door": STORY_ART % "threshold_night",
		"final_train": STORY_ART % "train_arrival",
		"final_shore": "res://assets/slides/final_shore/01.webp",
	}
	if preferred.has(name) and ResourceLoader.exists(String(preferred[name])):
		return String(preferred[name])
	if Campaign.ORDER.has(name) and Slides.has_deck(name + "_intro"):
		for panel: Variant in Slides.panels(name + "_intro"):
			if panel is Dictionary:
				var chapter_art := Slides.art_path(panel as Dictionary)
				if not chapter_art.is_empty():
					return chapter_art
	var exact := ART % name
	if ResourceLoader.exists(exact):
		return exact
	var missing_art := {
		"a3c1": "res://assets/scenes/a3c1.png",
		"a3c2": "res://assets/scenes/a3c2.png",
		"a3c3": "res://assets/scenes/a3c3.png",
		"a4c1": "res://assets/scenes/a4c1.png",
		"a4c2": "res://assets/scenes/a4c2.png",
		"a4c3": "res://assets/scenes/a4c3.png",
		"final_door": "res://assets/scenes/final_door.png",
		"final_train": "res://assets/scenes/final_train.png",
	}
	if missing_art.has(name):
		return String(missing_art[name])
	# final_shore.png/.jpg ещё не нарисована: пока вместо неё дверь финала (docs/art-needs-pack-3.md)
	if name == "final_shore":
		var png := "res://assets/scenes/final_shore.png"
		return png if ResourceLoader.exists(png) else art("final_door")
	if name.begins_with("grief_"):
		return "res://assets/scenes/end_people.jpg"
	return exact


## Кадр с собственным светом и окружением. При отсутствии файла — тот же житель поверх задника.
static func cast_shot(who: Villager, setting: String, image: String, light: String, lines: Array) -> Dictionary:
	var portrait_path := STORY_ART % image if not image.is_empty() else ""
	var f := {"light": light, "lines": lines}
	if not portrait_path.is_empty() and ResourceLoader.exists(portrait_path):
		f["art"] = portrait_path
		f["zoom"] = [1.0, 1.035]
	else:
		f["art"] = setting if setting.begins_with("res://") else STORY_ART % setting
		if who != null:
			f["portrait"] = who
	return f


## Сцена 1 главы «Стук»: река, зов с того берега, перевозчица гасит фонарь, стук в дверь.
## В конце выбор: отозваться на зов или промолчать. Отозвался — перевозчица это запомнит.
static func river(m: Match) -> Dictionary:
	var ferry := _anchor(m, 0)
	var ferry_name := ferry.name if ferry != null else String(L.names()[0][0])
	var me := Save.player_display_name()
	return {
		"id": "a1c1_river",
		"frames": [
			{"art": STORY_ART % "river_dawn", "zoom": [1.0, 1.045], "light": "dusk", "weather": "fog",
			 "lines": [{"text": L.t("sc.river.1")}],
			 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_river", 0.2, 1.0)]},
			{"art": art("river"), "zoom": [1.018, 1.055], "light": "dusk", "weather": "fog",
			 "lines": [{"who": L.t("sc.river.voice"), "text": L.t("sc.river.2", {"name": me}), "pause": 0.6}],
			 "sound": [snd_play("call_far", 0.8, -6.0)]},
			{"portrait": ferry, "light": "dusk", "weather": "fog",
			 "lines": [{"who": ferry_name, "text": L.t("sc.river.3", {"me": ferry if ferry != null else m.player()})}],
			 "sound": [snd_keep()]},
		],
		"choice": {"prompt": L.t("sc.river.ask"), "options": [
			{"id": "silent", "text": L.t("sc.river.c_silent")}, {"id": "answer", "text": L.t("sc.river.c_answer")}]},
		"restore_sound": false,
	}


static func river_preview(m: Match) -> Dictionary:
	var scene := river(m)
	var frames: Array = scene.frames
	frames.push_front({"art": art("door_inside_night"), "light": "night",
		"lines": [{"text": L.t("sc.v2.river.memory")}],
		"sound": [snd_silence(0.0, 0.4), snd_play("knock", 0.5, -4.0)]})
	frames.insert(2, {"art": art("river"), "light": "dusk",
		"lines": [{"text": L.t("sc.v2.river.letter")}]})
	scene.choice.options.append({"id": "ask", "text": L.t("sc.v2.river.ask")})
	return sealed(scene)


static func ferry_story_preview(m: Match) -> Dictionary:
	var ferry := _anchor(m, 0)
	return sealed({"id": "a1c1_ferry_story", "frames": [
		cast_shot(ferry, "river_dawn", art("river"), "dusk",
			[{"who": ferry.name if ferry != null else L.t("sc.v2.river.ferry"), "text": L.t("sc.v2.river.empty_ferry")}]),
	]})


static func school_preview(m: Match) -> Dictionary:
	var teacher := _anchor(m, 2)
	if teacher == null or not teacher.alive:
		return sealed({"id": "a1c1_school", "frames": [{"art": art("a1c1"), "light": "dusk",
			"lines": [{"text": L.t("sc.v2.school.empty")}]}]})
	return sealed({"id": "a1c1_school", "frames": [
		cast_shot(teacher, "house_lamplight", "", "warm", [{"text": L.t("sc.v2.school.arrival")},
			{"who": teacher.name, "text": L.t("sc.v2.school.lida")}]),
	]})


## Сразу после выбора у реки: темнота и стук. Длинный звук тишины перед первым ударом.
static func first_knock(answered: bool) -> Dictionary:
	var frames: Array = [
		{"art": STORY_ART % "threshold_night", "zoom": [1.0, 1.035], "light": "night",
		 "lines": [{"text": L.t("sc.river.4b" if answered else "sc.river.4")}],
		 "sound": [snd_silence(0.0, 0.5), snd_start("amb", "amb_night", 0.5, 1.2)]},
		{"art": art("door_inside_night"), "zoom": [1.01, 1.04], "light": "night",
		 "lines": [{"text": L.t("sc.river.5"), "hold": 3.3}],
		 "sound": [snd_play("fire_crackle", 0.0, -26.0), snd_play("floorboard", 0.7, -16.0),
			snd_play("knock", 1.4, -2.0)]},
	]
	if answered:
		frames.append({"art": art("door_inside_night"), "light": "night",
			"lines": [{"text": L.t("sc.river.echo")}],
			"sound": [snd_keep(), snd_play("breath_2", 0.6, -16.0)]})
	return {"id": "a1c1_knock", "frames": frames, "compact_subtitles": true, "restore_sound": false}


## Сцена 3 главы «Стук»: первое утро. Три исхода первой ночи — три разных утра (TASK-013).
## admit — впустил человека: союзник; close — впустил того, кто ночью вставал (упырь или человек);
## refuse — не открыл: следы на снегу и тот, кому не открыли.
static func first_morning(m: Match) -> Dictionary:
	var kind := first_night_outcome(m)
	var who := m.get_villager(int(kind.who))
	var frames: Array = []
	match String(kind.kind):
		"admit":
			var greeting := cast_shot(who, "house_lamplight", first_morning_art(who, "admit"), "warm",
				[{"who": who.name, "text": L.t("sc.m1.admit.2", {"me": who})}])
			greeting["sound"] = [snd_keep()]
			frames = [
				{"art": STORY_ART % "house_lamplight", "light": "warm", "zoom": [1.0, 1.02],
				 "lines": [{"text": L.t("sc.m1.admit.1", {"who": who})}],
				 "sound": [snd_start("amb", "amb_dusk", 0.0, 2.0)]},
				greeting,
			]
		"close":
			var watchful := cast_shot(who, "house_lamplight", first_morning_art(who, "close"), "warm",
				[{"who": who.name, "text": L.t("sc.m1.close.3", {"who": who, "me": who})}])
			watchful["sound"] = [snd_start("amb", "amb_dusk", 0.2, 2.0)]
			frames = [
				{"art": art("door_inside_night"), "light": "night", "lines": [{"text": L.t("sc.m1.close.1")}],
				 "sound": [snd_silence(0.0, 0.8), snd_play("floorboard", 0.3, -3.0)]},
				{"art": STORY_ART % "house_lamplight", "light": "night", "lines": [{"text": L.t("sc.m1.close.2")}],
				 "sound": [snd_play("gasp", 0.4, -10.0), snd_play("floorboard", 1.4, -8.0)]},
				watchful,
			]
		_:
			var empty_door := "sc.m1.empty" if who == null else "sc.m1.refuse.1"
			frames = [{"art": STORY_ART % "house_lamplight", "light": "dawn",
				"lines": [{"text": L.t(empty_door)}], "sound": [snd_silence(0.0, 0.8), snd_play("creak", 0.5, -8.0)]}]
			if who != null:
				if who.alive and first_night_returner(m) != who:
					var visitor := cast_shot(who, "river_dawn", first_morning_art(who, "refuse"), "dawn",
						[{"who": who.name, "text": L.t("sc.m1.refuse.2", {"me": who})}])
					visitor["sound"] = [snd_start("amb", "amb_dusk", 0.0, 2.0)]
					frames.append(visitor)
				elif not who.alive:
					frames.append({"art": STORY_ART % "river_dawn", "light": "dawn", "lines": [{"text": L.t("sc.m1.refuse.3", {"who": who})}],
						"sound": [snd_start("amb", "amb_dusk", 0.0, 2.0)]})
	var returner := first_night_returner(m)
	if returner != null:
		var return_shot := cast_shot(returner, "river_dawn", "", "dawn", [
			{"text": L.t("mo.street_ok", {"who": returner})},
			{"who": returner.name, "text": L.t("sc.m1.bridge")},
			{"text": L.t("mo.street_return_clue")}])
		return_shot["sound"] = [snd_start("amb", "amb_river", 0.0, 1.4)]
		frames.append(return_shot)
	if Campaign.story_preview():
		frames.append({"art": art("door_inside_night"), "light": "dawn",
			"lines": [{"text": L.t("sc.v2.morning.traces")}]})
	var result := {"id": "a1c1_morning_" + String(kind.kind), "frames": frames,
		"person_id": who.id if who != null else -1, "target": who.id if who != null else -1, "compact_subtitles": true}
	if who != null and who.alive:
		result["choice"] = {"prompt": L.t("sc.m1.choice"), "options": [
			{"id": "warm", "text": L.t("sc.m1.warm")}, {"id": "wary", "text": L.t("sc.m1.wary")}]}
	return result


static func first_night_returner(m: Match) -> Villager:
	if m.chapter_id != "a1c1":
		return null
	for rec: Dictionary in m.history:
		if int(rec.day) == 1:
			for v: Villager in m.villagers:
				if v.story_id == 2 and v.guest_id.is_empty() and int(rec.where.get(v.id, -2)) == -1 and not rec.dead.has(v.id):
					return v
	return null


static func first_morning_art(who: Villager, outcome: String) -> String:
	if who == null or not who.guest_id.is_empty():
		return ""
	match who.story_id:
		1:
			return "timur_porch" if outcome == "refuse" else "timur_indoors"
		2:
			if outcome != "refuse":
				return "lida_lamplight"
	return ""


## Ответ зависит от первого решения. Реплика держится в том же месте, где был разговор.
static func first_morning_reply(m: Match, sc: Dictionary, choice: String) -> Dictionary:
	if not String(sc.get("id", "")).begins_with("a1c1_morning_") or choice not in ["warm", "wary"]:
		return {}
	var who := m.get_villager(int(sc.get("person_id", -1)))
	if who == null or not who.alive:
		return {}
	var outcome := String(sc.get("id", "")).trim_prefix("a1c1_morning_")
	var outdoors := outcome == "refuse"
	var response := "sc.m1.reply_" + choice + ("_outside" if outdoors else "")
	var lines: Array = [{"who": who.name, "text": L.t(response, {"me": who})}]
	if outdoors and who == first_night_returner(m):
		lines[0]["text"] = L.t("sc.m1.bridge_reply", {"me": who})
	for record: Dictionary in m.door_inspections:
		if int(record.day) == 1 and int(record.villager) == who.id and not bool(record.get("mimic", false)):
			lines.append({"text": L.t("sc.m1.inspected")})
			break
	var f := cast_shot(who, "river_dawn" if outdoors else "house_lamplight",
		first_morning_art(who, outcome), "dawn" if outdoors else "warm", lines)
	f["sound"] = [snd_keep()]
	return {"id": "a1c1_morning_reply", "compact_subtitles": true, "frames": [f]}


## Чем кончилась первая ночь у двери игрока: {"kind": admit | close | refuse, "who": id}.
## close бывает, когда впустили упыря, и изредка с человеком: по одной ночи упыря не узнать.
static func first_night_outcome(m: Match) -> Dictionary:
	var admitted := m.world.last(WorldLog.Kind.ADMIT, 0, -1, 1)
	if admitted != null and not bool(admitted.info.get("mimic", false)):
		var g := m.get_villager(admitted.target)
		if g != null:
			var noise := RandomNumberGenerator.new()
			noise.seed = hash("close:%d:%d" % [g.id, m.case_id])
			var noticed := m.door_inspections.any(func(record: Dictionary) -> bool:
				return int(record.day) == 1 and int(record.villager) == g.id and String(record.tell) != "ordinary")
			var close := noticed or noise.randf() < 0.25
			return {"kind": "close" if close else "admit", "who": g.id}
	var refused := m.world.last(WorldLog.Kind.REFUSE, 0, -1, 1)
	return {"kind": "refuse", "who": refused.target if refused != null else -1}


## Дорога в Горелый Починок. В кадр входят только гости из текущего состава главы.
static func fog_arrivals(m: Match) -> Dictionary:
	var arrivals: Array[Dictionary] = []
	var ferry: Villager
	var guests := {}
	for v: Villager in m.alive_bots():
		if v.guest_id in ["soldier", "widow"]:
			guests[v.guest_id] = v
		elif v.guest_id.is_empty() and v.story_id == 0:
			ferry = v
	for shot: Array in [["soldier", "gordey_road", "fog.teach"], ["widow", "agafya_cart", "fog.widow"]]:
		var guest: Villager = guests.get(shot[0])
		if guest != null:
			arrivals.append(cast_shot(guest, art("a1c2"), shot[1], "dawn",
				[{"who": guest.name, "text": L.t(shot[2], {"me": guest})}]))
	if arrivals.is_empty():
		return {}
	var frames: Array = [
		{"art": art("a1c2"), "light": "dawn", "weather": "fog", "zoom": [1.0, 1.045],
		 "lines": [{"text": L.t("sc.fog.road")}],
		 "sound": [snd_start("amb", "amb_dusk", 0.0, 1.2)]},
	]
	frames.append_array(arrivals)
	var choice := Campaign.river_choice()
	if ferry != null and choice in ["answer", "silent"]:
		var reaction := cast_shot(ferry, "river_dawn", "marina_bank", "dusk",
			[{"who": ferry.name, "text": L.t("sc.river.carry_" + choice)}])
		reaction["weather"] = "fog"
		reaction["sound"] = [snd_start("amb", "amb_river", 0.0, 1.8)]
		frames.append(reaction)
	return sealed({"id": "a1c2_arrivals", "frames": frames, "compact_subtitles": true, "show_skip": true})


## «Имя на доске» (TASK-019): глава «Прощание», утро второго дня. Рассказчик — Лида, без неё Рита,
## без обеих игрок находит доску сам. В конце три ответа: признаться, отрицать, промолчать.
static func board(m: Match) -> Dictionary:
	var present: Array = []
	for v: Villager in m.alive_bots():
		if v.guest_id.is_empty():
			present.append(v.story_id)
	var src := Revelations.source("board_name", present)
	var teller := _anchor(m, int(src.who)) if int(src.who) >= 0 else null
	var lines: Array = []
	if int(src.lost) >= 0:
		lines.append({"text": L.t("rev.instead", {"lost": Revelations._person(int(src.lost), null)})})
	var name := Save.player_name
	var carved := L.t("sc.board.2", {"name": name}) if not name.is_empty() else L.t("sc.board.2_noname")
	var frames: Array = []
	if teller != null:
		lines.append({"who": teller.name, "text": L.t("sc.board.1", {"me": teller})})
		frames.append({"portrait": teller, "light": "dawn", "lines": lines, "sound": [{"at": 0.0, "do": "silence"}]})
		frames.append({"art": art("a1c3"), "light": "dawn", "lines": [{"text": carved}], "sound": [{"at": 0.4, "do": "play", "id": "creak", "vol": -6.0}]})
		frames.append({"portrait": teller, "light": "night", "lines": [{"who": teller.name, "text": L.t("sc.board.3", {"me": teller})}]})
	else:
		lines.append({"text": L.t("sc.board.alone")})
		frames.append({"art": art("a1c3"), "light": "dawn", "lines": lines})
		frames.append({"art": art("a1c3"), "light": "dawn", "lines": [{"text": carved}], "sound": [{"at": 0.4, "do": "play", "id": "creak", "vol": -6.0}]})
	var options: Array = [{"id": "confess", "text": L.t("sc.board.c_confess")},
		{"id": "deny", "text": L.t("sc.board.c_deny")}, {"id": "silent", "text": L.t("sc.board.c_silent")}]
	if Campaign.story_preview():
		frames.append({"art": art("a1c3"), "light": "dawn", "lines": [{"text": L.t("sc.v2.ferry.board_age")}]})
		options = [ActOne.option("confess", "ferry.tell_all")]
		if teller != null:
			options.append(ActOne.option("private", "ferry.tell_one"))
		options.append(ActOne.option("silent", "ferry.hide_name"))
	return sealed({"id": "a1c3_board", "teller": teller.id if teller != null else -1, "frames": frames,
		"choice": {"prompt": L.t("sc.board.ask"), "options": options}})


## Пролог акта II–IV (TASK-084–086): три кадра, когда деревня приходит на новое место. Погоду и сезон даёт глава.
## Акты I и V прологом не нуждаются: акт I открывает сцена у реки.
const ACT_FIRST_CHAPTER := {2: "a2c1", 3: "a3c1", 4: "a4c1"}


static func act_prologue(act: int, m: Match) -> Dictionary:
	var a := art("a%dc1" % act)
	match act:
		2:
			return {"id": "act2_prologue", "restore_sound": true, "frames": [
				{"art": a, "zoom": [1.0, 1.08], "light": "dusk", "lines": [{"text": L.t("sc.act2.1")}],
				 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_rain", 0.2, 1.2)]},
				{"art": a, "zoom": [1.06, 1.14], "light": "dusk", "lines": [{"text": L.t("sc.act2.2")}],
				 "sound": [snd_start("amb", "mill_wheel", 0.0, 1.5)]},
				{"art": a, "zoom": [1.12, 1.2], "light": "night", "lines": [{"text": L.t("sc.act2.3")}],
				 "sound": [snd_play("creak", 1.0, -14.0)]}]}
		3:
			return {"id": "act3_prologue", "restore_sound": true, "frames": [
				{"art": a, "zoom": [1.0, 1.08], "light": "dusk", "lines": [{"text": L.t("sc.act3.1")}],
				 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_wind", 0.3, 1.5)]},
				{"art": a, "zoom": [1.06, 1.14], "light": "night", "lines": [{"text": L.t("sc.act3.2")}],
				 "sound": [snd_play("latch", 1.0, -10.0)]},
				{"art": a, "zoom": [1.12, 1.2], "light": "night", "lines": [{"text": L.t("sc.act3.3")}],
				 "sound": [snd_stop("amb", 0.0, 2.5)]}]}
		4:
			return {"id": "act4_prologue", "restore_sound": true, "frames": [
				{"art": a, "zoom": [1.0, 1.08], "light": "dawn", "lines": [{"text": L.t("sc.act4.1")}],
				 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_dusk", 0.3, 1.5)]},
				{"art": a, "zoom": [1.06, 1.14], "light": "dawn", "weather": "fog", "lines": [{"text": L.t("sc.act4.2")}],
				 "sound": [snd_play("whistle", 0.8, -24.0)]},
				{"art": a, "zoom": [1.12, 1.2], "light": "dawn", "weather": "fog", "lines": [{"text": L.t("sc.act4.3")}],
				 "sound": [snd_keep()]}]}
	return {}


## Конец акта II и III: колесо останавливается, книга закрывается, затем общий итог акта по тому, сколько людей осталось.
static func act_end(act: int, m: Match) -> Dictionary:
	if act != 2 and act != 3:
		return {}
	var a := art("a%dc3" % act)
	var frames: Array = [
		{"art": a, "zoom": [1.0, 1.06], "light": "dawn", "lines": [{"text": L.t("sc.act%d.end" % act)}],
		 "sound": [snd_silence(0.0, 1.0), snd_play("latch" if act == 3 else "creak", 0.5, -10.0)]}]
	var ending := Campaign.act_ending(act)
	if not ending.is_empty():
		frames.append({"art": a, "zoom": [1.04, 1.1], "light": "dawn", "lines": [{"text": ending}],
			"sound": [snd_start("amb", "amb_river" if act == 2 else "amb_wind", 0.4, 2.0)]})
	return {"id": "act%d_end" % act, "restore_sound": true, "frames": frames}


## Фары на станции (TASK-086): первое утро главы «Тропа к вагону».
static func headlights(m: Match) -> Dictionary:
	var lights := STORY_ART % "station_lights"
	var empty_rails := art("a4c2")
	var keeper := npc_frame("keeper", L.t("sc.lights.3"))
	keeper["sound"] = [snd_stop("amb", 0.0, 3.0)]
	return {"id": "a4c2_lights", "frames": [
		{"art": lights, "zoom": [1.0, 1.06], "light": "dawn", "weather": "fog", "lines": [{"text": L.t("sc.lights.1")}],
		 "sound": [snd_silence(0.0, 0.6), snd_start("amb", "amb_dusk", 0.3, 1.5)]},
		{"art": empty_rails, "zoom": [1.02, 1.065], "light": "dawn", "weather": "fog", "lines": [{"text": L.t("sc.lights.2")}],
		 "sound": [snd_keep()]},
		keeper]}


## Финал, если игрок остался ждать поезд: сцена перед карточкой концовки.
static func final_train() -> Dictionary:
	return {"id": "final_train", "restore_sound": false, "frames": [
		{"art": art("final_door"), "zoom": [1.0, 1.06], "light": "night", "lines": [{"text": L.t("sc.train.1")}],
		 "sound": [snd_silence(0.0, 1.0)]},
		{"art": art("final_train"), "zoom": [1.0, 1.08], "light": "dawn", "lines": [{"text": L.t("sc.train.2")}],
		 "sound": [snd_play("train", 0.2, -8.0), snd_play("door_open", 2.0, -6.0)]}]}


## Финал, если игрок открыл дверь тому, кто звал с того берега.
static func final_shore() -> Dictionary:
	return {"id": "final_shore", "restore_sound": false, "frames": [
		{"art": art("final_door"), "zoom": [1.0, 1.04], "light": "night", "lines": [{"text": L.t("sc.shore.1")}],
		 "sound": [snd_silence(0.0, 0.6), snd_play("latch", 0.6, -4.0)]},
		{"art": art("final_shore"), "zoom": [1.0, 1.08], "light": "dawn", "weather": "fog", "lines": [{"text": L.t("sc.shore.2")}],
		 "sound": [snd_play("door_open", 0.3, -6.0), snd_start("amb", "amb_river", 0.5, 2.5)]}]}


## Хозяин места в сцене. Местоположение Игната зависит от эпизода.
const NPC_SHOTS := {"miller": "savely_mill", "anfisa": "anfisa_archive", "keeper": "keeper_platform"}


static func npc_frame(id: String, text: String, light: String = "dawn") -> Dictionary:
	var key := String(NPC_SHOTS.get(id, ""))
	if id == "ignat":
		key = "ignat_hearing" if light == "warm" else "ignat_crypt"
	var portrait := STORY_ART % key
	var frame := {"light": light, "lines": [{"who": Npc.display_name(id), "text": text}]}
	if not key.is_empty() and ResourceLoader.exists(portrait):
		frame["art"] = portrait
		frame["zoom"] = [1.0, 1.038]
	else:
		frame["portrait"] = Npc.sprite_path(id)
	return frame


## Припасы открывают книгу мельника. Доверенное лицо выбирается из постоянных жителей.
static func mill_ledger(m: Match, d: Director) -> Dictionary:
	var material := Campaign.ledger_material(m)
	if material < 0:
		return {}
	var keeper: Villager = null
	var nearest := INF
	for v: Villager in m.alive_bots():
		if v.story_id < 0 or not v.guest_id.is_empty():
			continue
		var relation := d.view(v, m.player()) if d != null else float(v.story_id)
		var order := relation + (0.0 if v.story_id < 3 else 100.0)
		if order < nearest or (is_equal_approx(order, nearest) and keeper != null and v.story_id < keeper.story_id):
			keeper = v
			nearest = order
	var frames: Array = [
		{"art": STORY_ART % "mill_accounts", "light": "warm", "zoom": [1.0, 1.035],
			"lines": [{"text": L.t("sc.ledger.material_" + m.resource_kind_key(material))}], "sound": [snd_play("page", 0.45, -12.0)]},
		npc_frame("miller", L.t("sc.ledger.receipt"), "warm"),
	]
	var options: Array = [{"id": "copy", "text": L.t("sc.ledger.copy")}]
	if keeper != null:
		frames.append(cast_shot(keeper, "house_lamplight", "", "warm", [{"who": keeper.name, "text": L.t("sc.ledger.request")}]))
		options.append({"id": "entrust", "text": L.t("sc.ledger.entrust", {"who": keeper})})
	return sealed({"id": "a2c1_ledger", "target": keeper.id if keeper != null else -1,
		"compact_subtitles": true, "frames": frames, "choice": {"prompt": L.t("sc.ledger.ask"), "options": options}})


static func _ledger_after_grave(m: Match, frames: Array) -> Dictionary:
	var rec := Campaign.ledger_record("a2c1")
	var kind := String(rec.get("kind", ""))
	if kind.is_empty():
		return {}
	if kind == "ledger_copy":
		frames.append({"art": STORY_ART % "mill_copy", "light": "dawn", "lines": [{"text": L.t("sc.ledger.copy_survived")}]})
		return {}
	var keeper := _anchor(m, int(rec.get("who", -1)))
	frames.append({"art": STORY_ART % "mill_copy", "light": "dawn", "lines": [
		{"text": L.t("sc.ledger.altered" if keeper != null and keeper.alive else "sc.ledger.absent")}],
		"sound": [snd_play("page", 0.45, -13.0)]})
	if keeper == null or not keeper.alive:
		return {}
	frames.append(cast_shot(keeper, "fog_trace", "", "dawn", [{"who": keeper.name, "text": L.t("sc.ledger.admission", {"me": keeper})}]))
	return {"id": "a2c2_ledger", "target": keeper.id, "choice": {"prompt": L.t("sc.ledger.ask_betray"),
		"options": [{"id": "expose", "text": L.t("sc.ledger.expose")}, {"id": "silence", "text": L.t("sc.ledger.silence")}]}}


## «Чужаки» (TASK-023): утро после первой ночи. Свежую могилу находит Тимур, без него Миша, без обоих
## любой местный. В могиле нож охотницы, если она в составе (по деревне ходит то, что заняло её место),
## иначе чужой путник. Деревня сразу винит гостей.
static func grave(m: Match) -> Dictionary:
	var finder: Villager = null
	for idx: int in [1, 8]:
		var v := _anchor(m, idx)
		if v != null and v.alive:
			finder = v
			break
	if finder == null:
		for v: Villager in m.alive_bots():
			if v.guest_id.is_empty():
				finder = v
				break
	var hunter := _anchor(m, 9)
	var frames: Array = []
	var first := "sc.grave.1" if finder != null and finder.story_id == 1 else "sc.grave.1_other"
	if finder != null:
		frames.append({"portrait": finder, "light": "dawn", "weather": "rain",
			"lines": [{"who": finder.name, "text": L.t(first, {"me": finder})}],
			"sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_rain", 0.2, 1.2), snd_play("hammer", 0.5, -10.0)]})
	var found := L.t("sc.grave.knife", {"who": hunter}) if hunter != null and hunter.alive else L.t("sc.grave.stranger")
	frames.append({"art": art("a2c2"), "light": "dawn", "weather": "rain", "lines": [{"text": found}]})
	var plot := _ledger_after_grave(m, frames)
	var result := {"id": "a2c2_grave", "finder": finder.id if finder != null else -1,
		"hunter": hunter.id if hunter != null and hunter.alive else -1, "frames": frames}
	result.merge(plot, true)
	return sealed(result)


## «Половодье» (TASK-024): утро после первой ночи. Мельник: вода к вечеру будет у порога, лодка одна.
## Игрок выбирает, какой из низких домов она спасёт; другой заливает до конца главы.
static func flood(m: Match) -> Dictionary:
	var opts: Array = []
	for h: int in m.low_houses():
		opts.append({"id": "h%d" % h, "text": L.t("sc.flood.c_house", {"house": m.house_name(h)})})
	var frames: Array = [
		{"art": art("a2c3"), "light": "dawn", "weather": "rain", "lines": [{"text": L.t("sc.flood.1")}],
		 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_river", 0.2, 1.2)]},
		npc_frame("miller", L.t("sc.flood.2")),
	]
	if m.flood_spare_ward:
		frames.append({"art": STORY_ART % "mill_flood_ward", "light": "dawn", "weather": "rain",
			"lines": [{"text": L.t("sc.ledger.ward_offer")}], "sound": [snd_play("latch", 0.55, -16.0)]})
	return sealed({"id": "a2c3_flood", "frames": frames, "choice": {"prompt": L.t("sc.flood.ask"), "options": opts}})


## Тайна мельника (TASK-022): глава «Половодье», утро после второй ночи. Нашёл достаточно — спрашиваешь сам,
## нет — мельник рассказывает сам. Решение: рассказать беженцам или промолчать за его помощь.
static func miller_secret(m: Match) -> Dictionary:
	var known := Campaign.miller_clues() + Campaign.miller_records(m).size() >= Campaign.MILLER_KNOWN
	var miller := npc_frame("miller", L.t("sc.miller.2"), "warm")
	(miller.lines as Array).append({"who": Npc.display_name("miller"), "text": L.t("sc.miller.3")})
	var frames: Array = [
		{"art": art("a2c3"), "light": "night", "lines": [{"text": L.t("sc.miller.1_known" if known else "sc.miller.1")}],
		 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "mill_wheel", 0.2, 1.5), snd_play("latch", 0.6, -6.0)]},
		miller,
	]
	return sealed({"id": "a2c3_miller", "frames": frames, "choice": {"prompt": L.t("sc.miller.ask"), "options": [
		{"id": "tell", "text": L.t("sc.miller.c_tell")}, {"id": "keep", "text": L.t("sc.miller.c_keep")}]}})


## «Колокол» (TASK-028): утро после первой ночи. Анфиса показывает вторую книгу — зачёркнутые имена.
## Среди них дочь мельника и имя игрока: лодка, мельник и доска — одна история. Если загадки актов I–II
## не разгаданы, Анфиса договаривает ответ сама.
static func crossed_book(m: Match) -> Dictionary:
	var name := Save.player_name
	var frames: Array = [
		npc_frame("anfisa", L.t("sc.crossed.1"), "night"),
		{"art": STORY_ART % "archive_ledger", "light": "night", "lines": [{"text": L.t("sc.crossed.2", {"name": name}) if not name.is_empty() else L.t("sc.crossed.2_noname")}],
		 "sound": [snd_silence(0.0, 0.4), snd_play("creak", 0.5, -8.0)]},
		npc_frame("anfisa", L.t("sc.crossed.3"), "night"),
	]
	var told: Array = []
	if Campaign.boat_clues() < Campaign.BOAT_SOLVED:
		told.append({"who": Npc.display_name("anfisa"), "text": L.t("sc.crossed.boat")})
	if Campaign.miller_choice().is_empty():
		told.append({"who": Npc.display_name("anfisa"), "text": L.t("sc.crossed.miller")})
	if Campaign.board_choice().is_empty():
		told.append({"who": Npc.display_name("anfisa"), "text": L.t("sc.crossed.board")})
	if not told.is_empty():
		(frames[2].lines as Array).append_array(told)
	frames[0]["sound"] = [snd_silence(0.0, 0.4), snd_start("amb", "amb_wind", 0.3, 1.5)]
	return sealed({"id": "a3c2_crossed", "told": told.size(), "frames": frames})


## «Крипта» (TASK-029): утро после первой ночи. Ответ на главный вопрос: упыри приходят к тем,
## кто их помнит и оплакивает, и просятся их голосом. Игрока звали с того берега — его тоже оплакивали.
static func crypt(m: Match) -> Dictionary:
	return sealed({"id": "a3c3_crypt", "frames": [
		{"art": STORY_ART % "crypt_niches", "light": "night", "lines": [
			{"text": L.t("sc.crypt.1")}, {"text": L.t("sc.crypt.2")}, {"text": L.t("sc.crypt.3")}],
		 "sound": [snd_silence(0.0, 0.6), snd_play("breath", 0.8, -12.0)]},
		npc_frame("ignat", L.t("sc.crypt.ignat"), "night"),
	]})


## Суд Игната (TASK-029): утро после второй ночи. Исход только по журналу кампании и главы:
## кто помнит добро игрока, защищает, кто помнит зло — обвиняет. Пришедших слышно голосом, остальных — через других.
const TRIAL_SHOWN := 2


static func trial(m: Match, preview: bool = false) -> Dictionary:
	var t := Campaign.trial(m)
	var open := npc_frame("ignat", L.t("sc.trial.open"), "warm")
	open["sound"] = [snd_silence(0.0, 0.5), snd_play("bell", 0.4, -16.0)]
	var frames: Array = [open]
	if preview:
		var vote := Campaign.door_testimony(m, false)
		frames.append_array(_door_testimony_frames(vote, "hearing_room"))
		if vote.defense.is_empty() and vote.accusation.is_empty():
			frames.append(cast_shot(null, "hearing_room", "", "warm", [{"text": L.t("sc.trial.nobody")}]))
		var decision := npc_frame("ignat", L.t("sc.trial.acquit" if bool(vote.opens) else "sc.trial.convict"), "warm")
		decision["sound"] = [snd_play("door_open" if bool(vote.opens) else "latch", 0.8, -10.0)]
		frames.append(decision)
		return sealed({"id": "a3c3_trial", "acquit": bool(vote.opens), "defenders": vote.defense.size(),
			"accusers": vote.accusation.size(), "frames": frames})
	for side: String in ["def", "acc"]:
		var shown := 0
		for rec: Dictionary in t[side]:
			if shown >= TRIAL_SHOWN:
				break
			var v := _anchor(m, int(rec.who))
			var key := "trial.%s.%s" % [side, String(rec.kind)]
			if v != null and v.alive:
				frames.append(cast_shot(v, "hearing_room", "", "warm", [{"who": v.name, "text": L.t(key, {"me": v})}]))
			else:
				var p := Revelations._person(int(rec.who), m)
				frames.append(cast_shot(null, "hearing_room", "", "warm",
					[{"text": L.t("sc.trial.relay", {"who": p, "text": L.t(key, {"me": p})})}]))
			shown += 1
	if t.def.is_empty() and t.acc.is_empty():
		frames.append(cast_shot(null, "hearing_room", "", "warm", [{"text": L.t("sc.trial.nobody")}]))
	var verdict := npc_frame("ignat", L.t("sc.trial.acquit" if bool(t.acquit) else "sc.trial.convict"), "warm")
	verdict["sound"] = [snd_play("door_open" if bool(t.acquit) else "latch", 0.8, -10.0)]
	frames.append(verdict)
	return sealed({"id": "a3c3_trial", "acquit": bool(t.acquit), "defenders": t.def.size(), "accusers": t.acc.size(), "frames": frames})


## «Последний поезд» (TASK-034): утро после второй ночи. Смотритель показывает список: одна подпись — рука союзника.
## Человек вписал упыря из страха, упырь вписал себя: весь акт он только играл друга. Выдать или прикрыть.
## Короткие эпизоды и ответы к личным выборам. Реплика после решения звучит на поле.
const CHAPTER_BEATS := {
	"a1c1": ["У порога остались мокрые следы. Их две цепочки, хотя стук был один.", "Если услышу твой стук, постараюсь узнать голос до того, как подниму засов.", "Тогда ночью назови себя дважды. Может, этого хватит, чтобы узнать тебя."],
	"a1c2": ["В тумане у воды нашли оборванный край платка. На нём свежая сажа.", "Расскажу, что увидел, когда вернусь. Если не вернусь, начните с того платка.", "Там следы к воде и обратно. Чьи они, я не знаю."],
	"a1c3": ["У переправы прибило пустую лодку. На внутренней стороне кто-то выцарапал имена.", "Я возьму весло. А ты не дай мне вернуться к дому, если снова услышу зов.", "Хорошо. Пойду рядом, пока наши дороги совпадают."],
	"a2c1": ["Мельничное колесо остановлено, но мука на жерновах ещё тёплая.", "Спасибо. Сначала спросим Савелия, зачем он считает людей после каждого удара колеса.", "Справедливо. Только не отдавай меня ему, пока не услышишь меня."],
	"a2c2": ["На свежей могиле нет имени. Верёвка у креста привязана тем же узлом, что и на лодке.", "Посмотрим на узел вместе. Обвинение подождёт, пока мы не найдём хозяина верёвки.", "Спроси у чужаков про узел. Я постою рядом, чтобы разговор не закончился дракой."],
	"a2c3": ["Вода смывает метки на мостках. К одной доске прибита чужая детская варежка.", "На развилке остановлюсь и дождусь остальных. Один в воде ничего не сделаю.", "Понимаю. Если услышишь три удара по доске, значит я ещё на мостках."],
	"a3c1": ["На полях монастырской книги проступили старые имена, хотя чернила давно вымыты.", "Покажу тебе страницу, когда Игнат отвернётся. Только не называй имён вслух.", "Я расскажу про книгу. Но сперва проверь, не стоит ли кто-нибудь за дверью."],
	"a3c2": ["Колокол ударил ночью, хотя верёвка утром оказалась сухой под свежим снегом.", "Проверю верёвку ещё раз. Если ошибаюсь, скажу сам, прежде чем кого-то обвинят.", "Тогда скажи всем и про сухую верёвку. Пусть знают, что это только догадка."],
	"a3c3": ["На скамье для свидетеля лежит лист с именами. Последняя строка оставлена пустой.", "Спасибо. Я тоже скажу суду, что видел, даже если правда тебе не понравится.", "Так будет справедливо. Но попроси лист целиком, а не только последнюю строку."],
	"a4c1": ["У путей лежит билет без даты. На обороте продавлены буквы из старой книги.", "Если найду ещё билет, покажу тебе. Одному его всё равно нечем обменять на место.", "Выясним. Я останусь у перрона и пересчитаю вагоны."],
	"a4c2": ["Из окна станции видны два огня. Они стоят неподвижно, но звук приближается.", "Спасибо. Если в списке моя фамилия, сначала спросим, кто держал перо.", "Проверь и оборот листа. Там отпечаток ещё одной подписи."],
	"a4c3": ["У двери вагона кто-то положил платок с сажей. Такой же был у реки.", "Я скажу тебе, кто принёс платок. После этого решай, садиться ли рядом со мной.", "Я расскажу, что знаю. Ты вправе проверить мои слова у остальных."]
}


static func crossroads_response(chapter_id: String, choice: String) -> String:
	if not CHAPTER_BEATS.has(chapter_id) or choice not in ["trust", "refuse"]:
		return ""
	if chapter_id in ["a1c1", "a1c2"]:
		return L.t("sc.cross.%s.reply_%s" % [chapter_id, choice])
	if L.code != "ru":
		return ""
	var beat: Array = CHAPTER_BEATS[chapter_id]
	return String(beat[1 if choice == "trust" else 2])


## Личный выбор главы. Герой выбирается из живых спутников, сохраняя его игровой образ.
static func chapter_crossroads(m: Match, chapter_id: String, director: Director) -> Dictionary:
	var early := chapter_id in ["a1c1", "a1c2"]
	if director == null or (L.code != "ru" and not early):
		return {}
	var prompts := {
		"a1c1": ["За дверью тесно, и мест на всех не хватит. Если ночью я приду, ты оставишь мне место?", "Я постараюсь помочь.", "Не могу обещать место."],
		"a1c2": ["У реки я заметил следы. Хочу вернуться, пока их не скрыл туман. Скажешь остальным, куда я пошёл?", "Скажу. Тебя будут искать.", "Сначала расскажи, что видел."],
		"a1c3": ["Все собирают вещи, а я всё думаю о доме. Если решусь идти к мельнице, не бросишь меня в дороге?", "Пойдём вместе.", "Каждый отвечает за себя."],
		"a2c1": ["Савелий считал нас у ворот дважды. Он остановил взгляд на мне. Если начнёт спрашивать, заступишься?", "Попробую защитить тебя.", "Сначала выслушаю мельника."],
		"a2c2": ["У могилы нашли следы, и уже шепчут о чужаках. Можно сначала выяснить, кто там был?", "Сначала найдём доказательства.", "Скрываться им тоже нельзя."],
		"a2c3": ["Вода поднимается. На узких мостках будет страшно, я могу не успеть. Поможешь, если останусь позади?", "Помогу, если смогу.", "Не знаю, получится ли."],
		"a3c1": ["Игнат записывает имена. Моё уже было в похожей книге, давно. Если спросит, поручишься за меня?", "Поручусь за тебя.", "Сначала объясни про книгу."],
		"a3c2": ["Ночью звонил колокол. Я кое-что слышал, но не уверен. Не рассказывай другим, пока я не проверю.", "Подожду, пока проверишь.", "Остальные должны знать."],
		"a3c3": ["На суде захотят знать, кто был рядом со мной. Скажи, что сначала спросишь меня, прежде чем обвинять.", "Сначала выслушаю тебя.", "Суду скажу только то, что знаю."],
		"a4c1": ["Смотритель обещает поезд, но мест может не хватить. Если появится шанс, вспомни обо мне.", "Не забуду о тебе.", "Сначала узнаем, сколько мест."],
		"a4c2": ["У смотрителя список. Я не знаю, кто вписал моё имя. Не вычёркивай меня, пока не поговорим.", "Сначала поговорим.", "Я проверю список сам."],
		"a4c3": ["Сегодня могут уехать только те, кто доживёт до рассвета. Если все отвернутся от меня, ты выслушаешь?", "Выслушаю, что бы ни случилось.", "Решу по тому, что узнаю."]
	}
	if not prompts.has(chapter_id):
		return {}
	var candidates: Array[Villager] = []
	for v: Villager in m.alive_bots():
		if v.guest_id.is_empty() and v.story_id >= 0:
			candidates.append(v)
	if candidates.is_empty():
		return {}
	# Чередуем трёх наиболее близких, чтобы личные сцены не принадлежали
	# одному и тому же герою во всех главах. Равные оценки имеют стабильный порядок.
	candidates.sort_custom(func(a: Villager, b: Villager) -> bool:
		var av := director.view(a, m.player())
		var bv := director.view(b, m.player())
		if is_equal_approx(av, bv):
			return a.story_id < b.story_id
		return av < bv)
	var chapter_index := maxi(0, Campaign.ORDER.find(chapter_id))
	var chosen: Villager = candidates[chapter_index % mini(3, candidates.size())]
	var lines: Array = []
	var current_index := Campaign.ORDER.find(chapter_id)
	for i in range(Save.campaign_memory.size() - 1, -1, -1):
		var rec: Dictionary = Save.campaign_memory[i]
		var previous := Campaign.ORDER.find(String(rec.get("ch", "")))
		if previous < 0 or previous >= current_index or int(rec.get("who", -1)) != chosen.story_id:
			continue
		var kind := String(rec.get("kind", ""))
		if kind == "crossroads_trust":
			lines.append({"who": chosen.name, "text": L.t("sc.cross.remember_trust")})
			break
		if kind == "crossroads_refuse":
			lines.append({"who": chosen.name, "text": L.t("sc.cross.remember_refuse")})
			break
	if early:
		return early_crossroads(m, chapter_id, chosen, lines)
	var options: Array = prompts[chapter_id]
	lines.append({"who": chosen.name, "text": String(options[0])})
	var beat: Array = CHAPTER_BEATS[chapter_id]
	return sealed({"id": "chapter_crossroads", "target": chosen.id, "frames": [
		{"art": art(chapter_id), "light": "dawn", "lines": [{"text": String(beat[0])}]},
		{"portrait": chosen, "light": "dawn", "lines": lines}
	], "choice": {"prompt": "Что ответить?", "options": [
		{"id": "trust", "text": String(options[1])},
		{"id": "refuse", "text": String(options[2])}
	]}})


static func early_crossroads(m: Match, chapter_id: String, who: Villager, lines: Array) -> Dictionary:
	var prefix := "sc.cross.%s." % chapter_id
	var in_fog := chapter_id == "a1c2"
	var detail := L.t(prefix + "detail")
	if not in_fog and int(first_night_outcome(m).who) < 0:
		detail = L.t("sc.m1.empty")
	lines.append({"who": who.name, "text": L.t(prefix + "offer", {"me": who})})
	var place := STORY_ART % ("fog_trace" if in_fog else "house_lamplight")
	var image := ""
	if in_fog:
		if who.story_id == 9:
			image = "nina_dawn"
		elif who.story_id == 0:
			image = "marina_bank"
	else:
		image = first_morning_art(who, "admit")
	return sealed({"id": "chapter_crossroads", "target": who.id, "compact_subtitles": true, "frames": [
		{"art": place, "light": "dawn", "weather": "fog" if in_fog else "", "lines": [{"text": detail}],
		 "sound": [snd_start("amb", "amb_river" if in_fog else "amb_dusk", 0.0, 1.2)]},
		cast_shot(who, "river_dawn" if in_fog else "house_lamplight", image, "dawn" if in_fog else "warm", lines)
	], "choice": {"prompt": L.t("sc.cross.prompt"), "options": [
		{"id": "trust", "text": L.t(prefix + "trust")},
		{"id": "refuse", "text": L.t(prefix + "refuse")}
	]}})


## Последствие ночного обещания, нарушенного перед игроком.
## Показывается только по событию журнала: отказ видели оба участника.
static func broken_promise_scene(m: Match) -> Dictionary:
	if L.code != "ru" or m == null or not m.player().alive:
		return {}
	var event: WorldLog.Event = null
	for i in range(m.world.events.size() - 1, -1, -1):
		var candidate: WorldLog.Event = m.world.events[i]
		if candidate.kind == WorldLog.Kind.PROMISE_BROKEN and candidate.day == m.day and candidate.target == m.player().id and String(candidate.info.get("promise", "")) == "open":
			event = candidate
			break
	if event == null:
		return {}
	var resident := m.get_villager(event.actor)
	if resident == null or not resident.alive or resident.is_player or not resident.guest_id.is_empty():
		return {}
	var explanation := "Твой стук до сих пор слышится мне. Я помню обещание открыть. Ночью страх оказался сильнее."
	match String(Game.chapter.get("id", "")).left(2):
		"a1":
			explanation = "У твоего стука было эхо. Мне показалось, что за тобой стоит кто-то ещё. Я испугался и не поднял засов." if not resident.female else "У твоего стука было эхо. Мне показалось, что за тобой стоит кто-то ещё. Я испугалась и не подняла засов."
		"a2":
			explanation = "Шум за дверью заглушал голос. Я видел только тень за дверью и не узнал тебя." if not resident.female else "Шум за дверью заглушал голос. Я видела только тень за дверью и не узнала тебя."
		"a3":
			explanation = "За дверью сначала говорили твоим голосом, потом стало тихо. Я не знал, кто там." if not resident.female else "За дверью сначала говорили твоим голосом, потом стало тихо. Я не знала, кто там."
		"a4":
			explanation = "Я слышал твой стук. Подумал: если впущу не того, до поезда никто из нас не дойдёт." if not resident.female else "Я слышала твой стук. Подумала: если впущу не того, до поезда никто из нас не дойдёт."
	return sealed({"id": "promise_reckoning", "target": resident.id, "frames": [
		{"portrait": resident, "light": "dawn", "lines": [
			{"who": resident.name, "text": explanation},
			{"text": "Обещание нарушено. Теперь решать тебе, можно ли доверять этому человеку дальше."}
		]}
	], "choice": {"prompt": "Что сказать?", "options": [
		{"id": "confront", "text": "Ты оставил меня снаружи. Больше я тебе не верю."},
		{"id": "forgive", "text": "Я пережил эту ночь. Объясни, почему не открыл."}
	]}})


## Спутник сдержал обещание у двери. Только подтверждённое событие даёт сцену.
static func kept_promise_scene(m: Match) -> Dictionary:
	if L.code != "ru" or m == null or not m.player().alive:
		return {}
	var event: WorldLog.Event = null
	for i in range(m.world.events.size() - 1, -1, -1):
		var candidate: WorldLog.Event = m.world.events[i]
		if candidate.kind == WorldLog.Kind.PROMISE_KEPT and candidate.day == m.day and candidate.target == m.player().id and String(candidate.info.get("promise", "")) == "open":
			event = candidate
			break
	if event == null:
		return {}
	var resident := m.get_villager(event.actor)
	if resident == null or not resident.alive or resident.is_player or not resident.guest_id.is_empty():
		return {}
	return sealed({"id": "promise_kept_response", "target": resident.id, "frames": [
		{"portrait": resident, "light": "dawn", "lines": [
			{"who": resident.name, "text": "Дверь тогда открылась, как я и обещала. Ночью тоже было страшно, но я узнала твой голос." if resident.female else "Дверь тогда открылась, как я и обещал. Ночью тоже было страшно, но я узнал твой голос."}
		]}
	], "choice": {"prompt": "Что ответить?", "options": [
		{"id": "thank", "text": "Спасибо. Я запомню твою помощь."},
		{"id": "doubt", "text": "Спасибо. Но мне нужно время, чтобы доверять."}
	]}})


static func betrayal(m: Match, ally: Villager) -> Dictionary:
	var frames: Array = [
		{"art": art("a4c3"), "light": "dawn", "weather": "fog", "lines": [{"text": L.t("sc.betray.1")}],
		 "sound": [snd_silence(0.0, 0.4), snd_start("amb", "amb_dusk", 0.2, 1.5), snd_play("typewriter", 0.4, -8.0)]},
		npc_frame("keeper", L.t("sc.betray.2", {"who": ally}), "dawn"),
	]
	var key := "sc.betray.upyr" if ally.is_upyr else ("sc.betray.clerk" if ally.guest_id == "clerk" else "sc.betray.human")
	frames.append({"portrait": ally, "light": "dawn", "weather": "fog", "lines": [{"who": ally.name, "text": L.t(key, {"me": ally})}],
		"sound": [snd_play("whistle", 1.0, -14.0)]})
	return sealed({"id": "a4c3_betray", "ally": ally.id, "frames": frames, "choice": {"prompt": L.t("sc.betray.ask", {"who": ally}),
		"options": [{"id": "expose", "text": L.t("sc.betray.c_expose")}, {"id": "cover", "text": L.t("sc.betray.c_cover")}]}})


## Финал кампании (TASK-035): последняя ночь. Зовут с того берега голосом того, кого игрок потерял раньше всех.
## Никого не потерял — своим собственным голосом, как на доске у часовни. Открыть и уйти или сесть на поезд.
static func final_door() -> Dictionary:
	var lost := Campaign.first_lost()
	var voice := Revelations._person(lost, null).name if lost >= 0 else ""
	var call := L.t("sc.final.voice", {"who": Revelations._person(lost, null), "me": Revelations._person(lost, null)}) if lost >= 0 else L.t("sc.final.voice_self")
	return sealed({"id": "final_door", "voice": voice, "frames": [
		{"art": art("final_door"), "light": "night", "weather": "fog", "lines": [{"text": L.t("sc.final.1")}],
		 "sound": [{"at": 0.0, "do": "silence", "fade": 1.0}, {"at": 1.5, "do": "play", "id": "knock", "vol": -4.0}]},
		{"art": art("final_door"), "light": "night", "lines": [{"who": voice if not voice.is_empty() else L.t("sc.river.voice"), "text": call}]},
		{"art": art("final_train"), "light": "dawn", "lines": [{"text": L.t("sc.final.2")}],
		 "sound": [{"at": 0.2, "do": "play", "id": "train", "vol": -8.0}]},
	], "choice": {"prompt": L.t("sc.final.ask"), "options": [
		{"id": "open", "text": L.t("sc.final.c_open")}, {"id": "train", "text": L.t("sc.final.c_train")}]}, "restore_sound": false})


## Утро после утраты (TASK-014): кадры по предмету из истории того, кто остался, затем реплика реакции днём.
static func train_door_preview() -> Dictionary:
	return sealed({"id": "a4c3_wagon_knock", "frames": [
		{"art": art("final_train"), "light": "dawn", "lines": [{"text": L.t("sc.v2.train.platform")}]},
	], "choice": {"prompt": L.t("sc.v2.train.knock_question"), "options": [
		{"id": "knock", "text": L.t("sc.v2.train.knock")},
	]}})


static func train_verdict_preview(vote: Dictionary) -> Dictionary:
	var frames: Array = [{"art": art("final_train"), "light": "dawn",
		"lines": [{"text": L.t("sc.v2.train.ask_name")},
			{"who": Save.player_display_name(), "text": L.t("sc.v2.train.let_in", {"name": Save.player_display_name()})}],
		"sound": [snd_play("knock", 0.2, -4.0)]}]
	frames.append_array(_door_testimony_frames(vote, "train_arrival"))
	var opens := bool(vote.opens)
	frames.append({"art": art("final_train"), "light": "dawn",
		"lines": [{"text": L.t("sc.v2.train.open" if opens else "sc.v2.train.closed")}],
		"sound": [snd_play("door_open" if opens else "latch", 0.5, -9.0)]})
	return sealed({"id": "a4c3_wagon_verdict", "frames": frames})


static func _door_testimony_frames(vote: Dictionary, setting: String) -> Array:
	var frames: Array = []
	for side: String in ["defense", "accusation"]:
		var reasons: Array = vote[side]
		for reason: Dictionary in reasons.slice(0, TRIAL_SHOWN):
			var witness: Villager = reason.who
			var record: Dictionary = reason.record
			var key := "sc.v2.witness." + String(record.outcome)
			var source_key := "sc.v2.witness." + ("heard" if reason.source.how == WorldLog.TOLD else "saw")
			frames.append(cast_shot(witness, setting, "", "warm", [{"who": witness.name,
				"text": L.t(source_key) + " " + L.t(key)}]))
	return frames


static func grief(kin: Villager, lost: Villager) -> Dictionary:
	var g := GriefReactions.scene_frames(kin, lost)
	var fr: PackedStringArray = g.frames
	var out: Array = []
	for i in range(fr.size()):
		var f := cast_shot(kin, "house_lamplight", "", "dawn" if i == 0 else "night", [{"text": fr[i]}])
		if i == 0:
			f["sound"] = [{"at": 0.0, "do": "silence", "fade": 0.5}]
		else:
			f["sound"] = [{"at": 0.8, "do": "play", "id": String(g.sound), "vol": -4.0}]
		out.append(f)
	return sealed({"id": "grief_%d" % kin.story_id, "frames": out})


static func _anchor(m: Match, idx: int) -> Villager:
	for v: Villager in m.villagers:
		if v.story_id == idx and not v.is_player and v.guest_id.is_empty():
			return v
	return null
