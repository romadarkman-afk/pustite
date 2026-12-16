class_name NightScreen
extends Screen
## Колокол: пока звенит, надо выбрать дом и добежать. Тап по дому на поле — фигурка
## бежит к его двери, боты бегут к своим. Кто первым у двери, тот внутри и решает.
## Список ниже — запасной, там видно, кто куда собирался и цел ли оберег.

var picked: int = -1
var _rows: Array[Button] = []
var _status: Label
var heal_button: Button       ## у знахаря: взять травы на эту ночь


func screen_id() -> String:
	return "night"


func field_ratio() -> float:
	return 0.66


func field_height(h: float) -> float:
	return field_after_content(h)


func min_content_ratio() -> float:
	return 0.20


## Сумерки длинные: окна загораются по одному, в конце в лесу появляются глаза.
func mood_duration() -> float:
	return 3.2


func title() -> String:
	return L.t("when.night", {"n": m.day})


func mood() -> Vector2:
	return Vector2(1.0, 0.7)


func build() -> void:
	body.minimum_size_changed.connect(_fit_field_spacer)
	Juice.haptic(Juice.Haptic.NIGHT)
	Sfx.play(&"bell")
	enable_field_taps()
	if not m.player().alive:
		body.add_child(W.label(L.t("night.dusk"), &"Tale"))
		_event_label()
		_forest_label()
		body.add_child(W.label(L.t("night.dead"), &"Small"))
		var go_dead := W.button(L.t("ui.next"))
		go_dead.pressed.connect(func() -> void: commit(Intent.CHOOSE_HOUSE, {"house": -1}))
		footer.add_child(go_dead)
		return

	var head := W.icon_line("bell", L.t("night.bell"), &"Body", 36)
	_status = head.get_child(1)
	head.add_child(W.more(self, _info))
	body.add_child(head)
	if not m.player().is_upyr and not m.opening_night_protects(m.player()):
		var danger := W.label(L.t("recap.street_p", {"p": roundi(m.outside_death_chance() * 100)}), &"Hint")
		danger.name = "StreetRisk"
		body.add_child(danger)
	_event_label()
	_forest_label()
	Dread.run(self)
	var me := m.player()
	var list := W.vbox(6)
	for i in range(m.houses.size()):
		var who := PackedStringArray()
		var pact: Villager = null
		for v: Villager in m.alive_bots():
			if v.announced_house == i:
				who.append(v.name)
				if director.brains[v.id].pact_id == me.id:
					pact = v
		var text := ("%d. " % (i + 1) if m.bell_on else "") + m.houses[i]     # «Колокол»: номер дома = число ударов
		if not who.is_empty():
			text += "\n" + L.t("night.going", {"list": L.t("list.sep").join(who)})
		if pact != null:
			text += "\n" + L.t("night.pact", {"who": pact})
		if m.tunnel_to(i) >= 0:
			text += "\n" + L.t("night.tunnel", {"house": m.house_name(m.tunnel_to(i))})
		if i < m.talisman.size() and m.talisman[i] < Match.TALISMAN_MAX:
			text += "\n" + L.t("night.tal_broken" if m.talisman[i] <= 0 else "night.tal_cracked")
		if i == m.flooded_house:
			text += "\n" + L.t("night.flooded")        # половодье (TASK-024): дом залит, туда не бегут
		var b := W.wrap(W.button(text, &"Compact", ThemeFactory.COMPACT_TOUCH))
		b.add_theme_font_size_override("font_size", ThemeFactory.fs(16))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.disabled = i == m.flooded_house
		var idx := i
		b.pressed.connect(func() -> void: select_house(idx))
		_rows.append(b)
		list.add_child(b)
	body.add_child(list)
	if me.role == Match.Role.HEALER and not me.role_used:
		heal_button = W.wrap(W.button(L.t("night.heal"), &"Compact", ThemeFactory.COMPACT_TOUCH))
		heal_button.add_theme_font_size_override("font_size", ThemeFactory.fs(16))
		heal_button.pressed.connect(func() -> void: emit_intent(Intent.HEAL))
		body.add_child(heal_button)


func start_lesson() -> void:
	if self != Nav.host.current or not Nav.chapter_guides() or _rows.is_empty() or Save.hint_seen("guide_night"):
		return
	show_chapter_strip("night", "guide.shelter.short", _rows)
	Game.hold(&"hint")


## Событие ночи — значком и названием; что оно делает, написано в «Подробнее».
func _event_label() -> void:
	if m.night_event != Match.Event.NONE:
		var l := W.icon_line(MorningScreen.event_glyph(m.night_event), Match.event_title(m.night_event), &"Hint")
		l.name = "Event"
		body.add_child(l)
		var help_id := "night_event_%d" % int(m.night_event)
		if not Save.hint_seen(help_id):
			var guide := W.label(Match.event_text(m.night_event), &"Small")
			guide.name = "EventGuide"
			body.add_child(guide)
			Save.mark_hint(help_id)
		if m.night_event == Match.Event.FOG:
			body.add_child(W.label(L.t("night.fog_run", {"n": m.run_seconds()}), &"Small"))


## После изгнания из леса зовут тебя по имени. Изгнанный человек зовёт почти всегда, упырь — иногда.
func _forest_label() -> void:
	if m.forest_call_day != m.day or m.last_exiled == null:
		return
	var l := W.icon_line("street", L.t("night.forest_call", {"who": m.last_exiled, "name": m.player().name}), &"Hint")
	l.name = "ForestCall"
	body.add_child(l)
	_call_later()


func _call_later() -> void:
	await Juice.wait(1.4)
	if is_instance_valid(self) and is_inside_tree():
		Sfx.play(&"call_far", 1.0, -6.0)


func _info() -> Array:
	var out: Array = [["bell", L.t("night.rule")]]
	if m.night_event != Match.Event.NONE:
		out.append([MorningScreen.event_glyph(m.night_event), Match.event_text(m.night_event)])
	out.append_array(m.resource_info_lines())
	return out


func hint_id() -> String:
	return "night" if m.player().alive else ""


func hint_text() -> String:
	return L.t("night.hint")


func hint_target() -> Rect2:
	if _rows.is_empty():
		return super.hint_target()
	var r := _rows[0].get_global_rect()
	r.position -= get_global_rect().position
	return r


func hint_below() -> bool:
	return false


## Выбор дома — с поля или из списка. Наверх уходит SELECT_HOUSE: Nav обводит дом
## на поле, Game считает, когда ты добежишь, и фигурка бежит к двери.
func select_house(i: int) -> void:
	if i < 0 or i >= _rows.size():
		return
	if i == m.flooded_house:
		Nav.toast(L.t("night.flooded"))
		return
	emit_intent(Intent.SELECT_HOUSE, {"house": i})


## Nav: травы взяты.
func show_healed() -> void:
	if is_instance_valid(heal_button):
		heal_button.text = L.t("night.heal_on")
		heal_button.disabled = true


## Сколько жителей собирается в каждый дом — для табличек на поле.
func going_counts() -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(m.houses.size())
	for v: Villager in m.alive_bots():
		if v.announced_house >= 0 and v.announced_house < out.size():
			out[v.announced_house] += 1
	return out


func _select(i: int, b: Button) -> void:
	picked = i
	for r: Button in _rows:
		r.theme_type_variation = &"RowOn" if r == b else &"Row"


## Nav сообщает, куда бежит игрок и кто добежит раньше (колокол отзвонил — дом выбран за него).
func show_run(house: int, ahead: PackedStringArray = PackedStringArray()) -> void:
	if house < 0 or house >= _rows.size() or _status == null:
		return
	if picked != house:
		_select(house, _rows[house])
		if is_instance_valid(_chapter_strip):
			Save.mark_hint("guide_night")
			clear_chapter_strip()
	var who := L.t("night.first") if ahead.is_empty() \
		else L.t("night.ahead", {"list": L.t("list.sep").join(ahead), "who": ahead[0]})
	_status.text = L.t("night.run", {"house": m.houses[house], "rest": who})
	if ahead.size() >= m.config.capacity:
		_status.text += "\n" + L.t("night.capacity_warning", {"n": m.config.capacity})
	if house < m.talisman.size() and m.talisman[house] < Match.TALISMAN_MAX:
		_status.text += "\n" + L.t("night.tal_warning" if m.talisman[house] <= 0 else "night.tal_warning_cracked")


func ambience() -> StringName:
	return &"amb_night"


func music() -> StringName:
	return Sfx.stage_music(&"night")
