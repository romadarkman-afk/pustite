class_name CampaignScreen
extends Screen
## Кампания «Посёлок за лесом»: акты и главы, звёзды, кто погиб насовсем, концовка акта.
## Закрытые акты видны с названием: что будет дальше.


var _map: CampaignMap
var _map_caption: Label
var _selected_act := 0


func screen_id() -> String:
	return "campaign"


func title() -> String:
	return L.t("camp.title")


func show_navigation() -> bool:
	return false


func handle_back() -> bool:
	if super.handle_back():
		return true
	if _selected_act == 0:
		return false
	_select_act(0)
	return true


func mood() -> Vector2:
	return Vector2(0.85, 0.9)


func build() -> void:
	if footer.get_parent() != chrome:
		footer.reparent(chrome, false)
	W.clear(body)
	W.clear(footer)
	if Campaign.story_demo():
		var demo := W.label(L.t("sc.v2.demo.campaign"), &"Small")
		demo.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body.add_child(demo)
	_map = CampaignMap.new()
	_map.build()
	_map.act_picked.connect(_select_act)
	_map.visible = _selected_act == 0
	body.add_child(_map)
	_map_caption = W.label(L.t("camp.pick_place"), &"Hint")
	_map_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_map_caption.visible = _map.visible
	body.add_child(_map_caption)
	_map_caption.minimum_size_changed.connect(_fit_map)
	var cur := Campaign.current()
	if _selected_act == 0:
		var summary := W.vbox(5)
		summary.name = "CurrentChapter"
		var title_line := W.label(L.t("camp.%s.title" % cur), &"Speaker")
		title_line.add_theme_font_size_override("font_size", ThemeFactory.fs(23))
		summary.add_child(title_line)
		summary.add_child(W.label(L.t("camp.%s.desc" % cur), &"Small"))
		body.add_child(summary)
	for act: Dictionary in Campaign.ACTS:
		var aid := int(act.id)
		var first := body.get_child_count()
		var head := W.label(L.t("camp.act%d" % aid), &"Speaker")
		head.name = "ActHead_%d" % aid
		body.add_child(head)
		var chapters: Array = act.chapters
		head.visible = aid == _selected_act
		if chapters.is_empty():
			var soon := W.icon_line("lock", L.t("camp.act%d.hook" % aid) + " " + L.t("camp.soon"), &"Small")
			soon.name = "Soon_%d" % aid
			soon.visible = aid == _selected_act
			body.add_child(soon)
			continue
		var n := 0
		for id: String in chapters:
			n += 1
			body.add_child(_chapter_row(id, n))
		if Save.campaign_stars.has(String(chapters[chapters.size() - 1])):
			var end := W.panel(&"Page")
			end.name = "ActEnd_%d" % aid
			end.add_child(W.label(Campaign.act_ending(aid), &"Tale"))
			body.add_child(end)
		for i in range(first, body.get_child_count()):
			(body.get_child(i) as Control).visible = aid == _selected_act
	var fallen := Campaign.fallen()
	if not fallen.is_empty():
		var mem := W.icon_line("skull", L.t("camp.fallen", {"list": fallen}), &"Hint")
		mem.name = "Fallen"
		mem.visible = _selected_act != 0
		body.add_child(mem)
	if not Campaign.is_new():
		var reset := W.wrap(W.button(L.t("camp.reset"), &"Ghost"))
		reset.name = "Reset"
		reset.visible = _selected_act != 0
		reset.pressed.connect(_ask_reset)
		body.add_child(reset)

	var go := W.wrap(W.button(L.t("camp.continue", {"title": L.t("camp.%s.title" % cur)}) if not Campaign.is_new() else L.t("camp.start"), &"Primary", 82))
	go.add_theme_font_size_override("font_size", ThemeFactory.fs(24))
	go.name = "Continue"
	go.pressed.connect(func() -> void: _play(cur))
	go.visible = _selected_act == 0
	footer.add_child(go)
	var back := W.wrap(W.button(L.t("ui.back"), &"Secondary", 68))
	back.add_theme_font_size_override("font_size", ThemeFactory.fs(20))
	back.pressed.connect(func() -> void:
		if not handle_back():
			emit_intent(Intent.BACK))
	footer.add_child(back)
	_fit_map.call_deferred()
	if not scroll.resized.is_connected(_fit_map):
		scroll.resized.connect(_fit_map)


func _select_act(act: int) -> void:
	_selected_act = act
	build()
	scroll.scroll_vertical = 0
	var opening := body.find_child("ActHead_%d" % act, false, false) as Control
	if opening != null:
		Juice.pop_in(opening)


func _fit_map() -> void:
	if is_instance_valid(_map) and _map.visible and scroll.size.y > 0:
		_map.height_limit = maxf(210.0, scroll.size.y - _map_caption.get_combined_minimum_size().y
			- float(body.get_theme_constant("separation")) - 4.0)
		_map.fit_height()


func _chapter_row(id: String, n: int) -> Control:
	var open := Campaign.unlocked(id)
	var stars := int(Save.campaign_stars.get(id, 0))
	var text := L.t("camp.chapter", {"n": n, "title": L.t("camp.%s.title" % id)})
	if stars > 0:
		text += "  " + Campaign.stars_text(stars)
	var box := W.panel(&"Sheet")
	box.name = "ChapterCard_" + id
	var row := W.vbox(8)
	var chapter_texture: Texture2D
	if open:
		chapter_texture = Campaign.art(id)
	elif _selected_act == int(Campaign.chapter(id).act):
		# До открытия показываем только местность, без кадров сюжетных сцен.
		chapter_texture = CampaignMap.approach(id)
	if chapter_texture != null:
		var vista := Control.new()
		vista.custom_minimum_size = Vector2(0, 210 if open else 143)
		vista.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vista.clip_contents = true
		row.add_child(vista)
		var art := TextureRect.new()
		art.name = ("ChapterArt_" if open else "Landscape_") + id
		art.texture = chapter_texture
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vista.add_child(art)
		if not open:
			art.modulate = Color(0.86, 0.89, 0.96)
		else:
			var play := Button.new()
			play.accessibility_name = text
			play.flat = true
			play.focus_mode = Control.FOCUS_NONE
			for state: String in ["normal", "hover", "pressed"]:
				play.add_theme_stylebox_override(state, StyleBoxEmpty.new())
			play.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			play.pressed.connect(func() -> void: _play(id))
			vista.add_child(play)
	var copy := W.vbox(5)
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b := W.wrap(W.button(text, &"RowOn" if open and stars == 0 else &"Row"))
	b.name = "Chapter_" + id
	b.add_theme_font_size_override("font_size", ThemeFactory.fs(21))
	if not open:
		b.icon = PhotoArt.icon("lock")
		b.add_theme_constant_override("icon_max_width", 32)
		b.add_theme_color_override("icon_disabled_color", Color("efd6ab"))
		b.add_theme_color_override("font_disabled_color", Color("d2c4ac"))
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.disabled = not open
	b.pressed.connect(func() -> void: _play(id))
	copy.add_child(b)
	# описание — подписью под кнопкой: длинная строка на любом языке переносится как обычный текст
	var caption := W.label(L.t("camp.%s.desc" % id) if open else L.t("camp.locked"), &"Small")
	caption.add_theme_font_size_override("font_size", ThemeFactory.fs(18))
	copy.add_child(caption)
	if stars > 0:
		var again := W.wrap(W.button(L.t("camp.replay"), &"Ghost"))
		again.name = "Replay_" + id
		again.pressed.connect(func() -> void: _play(id))
		copy.add_child(again)
	row.add_child(copy)
	box.add_child(row)
	return box


## Новая глава начинается сразу. Пройденную сначала объясняют: звёзды растут, историю посёлка повтор не меняет.
func _play(id: String) -> void:
	if not Campaign.is_replay(id):
		emit_intent(Intent.PLAY_CHAPTER, {"id": id})
		return
	var i: int = await ActionSheet.ask(self, L.t("camp.replay_ask", {"title": L.t("camp.%s.title" % id)}),
		PackedStringArray([L.t("camp.replay_yes"), L.t("ui.back")]))
	if i == 0:
		emit_intent(Intent.PLAY_CHAPTER, {"id": id})


func _ask_reset() -> void:
	var i: int = await ActionSheet.ask(self, L.t("camp.reset_ask"), PackedStringArray([L.t("camp.reset_yes"), L.t("ui.back")]))
	if i == 0:
		Save.campaign_reset()
		build()


func music() -> StringName:
	return Sfx.menu_music()
