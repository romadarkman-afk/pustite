extends RefCounted
## Быстрый регрессионный прогон: музыка меню и панель дня на профилях телефонов и планшетов.

static func run() -> void:
	var tree := Nav.get_tree()
	var problems: PackedStringArray = []
	var checks := 0
	await _check_menu_music(tree, problems)
	checks += await _check_menu_layout(tree, problems)
	checks += await _check_menu_devices(tree, problems)
	checks += await _check_howto_layout(tree, problems)
	checks += _expect(problems, Nav.host.current is MenuScreen, "перед тестом раскладки открылось не меню")
	Nav.start_match()
	await SelfTest._settle(tree)
	if Nav.host.current is PrologueScreen:
		checks += _check_prologue_layout(Nav.host.current as PrologueScreen, problems)
	if Game.m != null and Game.m.phase == Match.Phase.PROLOGUE:
		Game.proceed()
		await SelfTest._settle(tree)
	checks += _expect(problems, Nav.host.current is DayScreen, "одиночная партия не открыла дневной экран")
	if not (Nav.host.current is DayScreen):
		_report(tree, checks, problems)
		return

	var profiles: Array[Array] = []
	for sz: Vector2i in SelfTest.LAYOUT_SIZES:
		profiles.append([sz, Vector4(-1, -1, -1, -1), SelfTest.csf])
	for cutout: Array in SelfTest.LAYOUT_CUTOUTS:
		profiles.append([cutout[0], cutout[1], SelfTest.csf])
	profiles.append_array(SelfTest.device_profiles())
	for prof: Array in profiles:
		var sz: Vector2i = prof[0]
		var cut: Vector4 = prof[1]
		Nav.frame.debug_insets = cut
		tree.root.size = sz
		tree.root.content_scale_factor = float(prof[2])
		await SelfTest._settle(tree)
		Nav.frame.refresh()
		await SelfTest._settle(tree)
		var tag := "%d×%d" % [sz.x, sz.y]
		if cut.x >= 0.0:
			tag += " вырез %d/%d" % [int(cut.y), int(cut.w)]
		if prof.size() > 3:
			tag = "%s %s" % [String(prof[3]), tag]
		if Nav.host.current is DayScreen:
			var day := Nav.host.current as DayScreen
			checks += _check_day(tag, problems)
			if sz == Vector2i(720, 1280) and cut.x < 0.0 and Save.text_size == 0:
				checks += await _check_compact_day_ui(tree, day, problems)
		else:
			problems.append("%s: после изменения размера сменился экран партии" % tag)
		checks += _check_all_map_bounds(tag, problems)

	tree.root.content_scale_factor = 1.0
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	_report(tree, checks, problems)


static func _check_menu_layout(tree: SceneTree, problems: PackedStringArray) -> int:
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	tree.root.size = Vector2i(720, 1280)
	tree.root.content_scale_factor = 1.0
	await SelfTest._settle(tree)
	var screen := Nav.host.current as MenuScreen
	if screen == null:
		problems.append("720×1280: главное меню не открыто")
		return 1
	var vp := Nav.frame.get_viewport_rect().size
	var modes := screen.find_child("ModeCards", true, false) as GridContainer
	var more := screen.find_child("More", true, false) as Button
	var online := screen.find_child("Online", true, false) as Button
	var solo := screen.find_child("Start", true, false) as Button
	var quit := screen.find_child("Exit", true, false) as Button
	var scroll_max := INF
	if screen.scroll != null:
		var menu_scrollbar := screen.scroll.get_v_scroll_bar()
		scroll_max = maxf(0.0, menu_scrollbar.max_value - menu_scrollbar.page)
	var checks := 0
	checks += _expect(problems, screen.field_ratio() == 0.0 and screen.field_spacer == null,
		"720×1280: главное меню показывает игровое поле вместо заставок")
	var art_a := Nav.ui.find_child("MenuBackdrop0", true, false) as TextureRect
	var art_b := Nav.ui.find_child("MenuBackdrop1", true, false) as TextureRect
	var shade := Nav.ui.find_child("MenuBackdropShade", true, false) as TextureRect
	var title := screen.find_child("MenuTitle", true, false) as Control
	checks += _expect(problems, title != null and title.is_visible_in_tree(),
		"720×1280: заголовок меню не виден")
	if L.code == "ru":
		checks += _expect(problems, title is TextureRect and (title as TextureRect).texture != null,
			"720×1280: логотип меню не загружен")
	checks += _expect(problems, art_a != null and art_a.texture != null and art_a.visible and art_b != null
		and art_a.get_global_rect().size.x >= vp.x - 1.0 and art_a.get_global_rect().size.y >= vp.y - 1.0
		and shade != null and shade.get_global_rect().size.x >= vp.x - 1.0,
		"720×1280: слайд-шоу заставок не заполнило фон экрана")
	var mode_count_ok := modes != null and (modes.get_child_count() == 4 or
		(modes.get_child_count() == 5 and modes.find_child("Continue", true, false) is Button))
	checks += _expect(problems, modes != null and modes.columns == 1 and mode_count_ok,
		"720×1280: режимы меню или дополнительная кнопка продолжения собраны неверно")
	checks += _expect(problems, online != null and online.disabled and online.find_child("TileDetail", true, false) != null,
		"720×1280: онлайн доступен или не обозначен как будущий режим")
	checks += _expect(problems, quit != null and quit.find_child("Plaque", true, false) is TextureRect,
		"720×1280: кнопка выхода без таблички")
	var solo_title := solo.find_child("TileTitle", true, false) as Label if solo != null else null
	checks += _expect(problems, solo_title != null and solo_title.text_overrun_behavior == TextServer.OVERRUN_NO_TRIMMING,
		"720×1280: название одиночной игры обрезается")
	checks += _expect(problems, ThemeFactory.fs(20) <= roundi(18.0 * ThemeFactory.text_scale),
		"720×1280: базовый размер игрового текста снова увеличен")
	checks += _expect(problems, more != null and more.get_global_rect().end.y <= screen.scroll.get_global_rect().end.y + 1.0,
		"720×1280: кнопка «Ещё» уехала из области меню")
	checks += _expect(problems, scroll_max <= 1.0,
		"720×1280: главное меню требует прокрутки (%.1f px)" % scroll_max)
	checks += _expect(problems, screen.footer.get_global_rect().end.y <= vp.y + 1.0,
		"720×1280: нижние кнопки меню вышли за экран")
	for name: String in ["HowToShortcut", "BookShortcut", "Settings"]:
		var shortcut := screen.find_child(name, true, false) as Button
		checks += _expect(problems, shortcut != null and shortcut.is_visible_in_tree() and shortcut.get_global_rect().size.x >= 48.0
			and shortcut.get_global_rect().size.y >= 48.0 and not shortcut.accessibility_name.is_empty(),
			"720×1280: нижняя кнопка %s недоступна или слишком мала" % name)

	return checks


## Меню проверяется на узком телефоне, S25 Ultra и планшете с реальным масштабом интерфейса.
static func _check_menu_devices(tree: SceneTree, problems: PackedStringArray) -> int:
	var checks := 0
	var tested := 0
	for profile: Array in SelfTest.device_profiles():
		var model := String(profile[3])
		if model not in ["Apple iPhone SE (2016)", "Samsung Galaxy S25 Ultra", "Samsung Galaxy Tab S4"]:
			continue
		tree.root.size = profile[0]
		tree.root.content_scale_factor = float(profile[2])
		await SelfTest._settle(tree)
		Nav.frame.refresh()
		await SelfTest._settle(tree)
		var screen := Nav.host.current as MenuScreen
		if screen == null:
			problems.append("%s: меню закрыто" % model)
			continue
		tested += 1
		var visible_area := screen.scroll.get_global_rect()
		for node_name: String in ["Campaign", "Start", "Online", "More"]:
			var button := screen.find_child(node_name, true, false) as Button
			var inside := button != null and visible_area.grow(1.0).encloses(button.get_global_rect())
			checks += _expect(problems, inside, "%s: кнопка %s вышла из видимой области меню" % [model, node_name])
		var footer_end := screen.footer.get_global_rect().end.y
		checks += _expect(problems, footer_end <= Nav.frame.get_viewport_rect().size.y + 1.0,
			"%s: нижние кнопки вышли за край" % model)
	checks += _expect(problems, tested == 3, "не найдены профили устройств для меню: %d из 3" % tested)
	tree.root.size = Vector2i(720, 1280)
	tree.root.content_scale_factor = 1.0
	await SelfTest._settle(tree)
	Nav.frame.refresh()
	return checks


static func _check_prologue_layout(screen: PrologueScreen, problems: PackedStringArray) -> int:
	var vp := Nav.frame.get_viewport_rect().size
	var skip := screen.find_child("SkipIntro", true, false) as Button
	var next := screen.find_child("PrologueNext", true, false) as Button
	var checks := 0
	checks += _expect(problems, screen.field_spacer == null,
		"720×1280: игровая карта отнимает место у вступления")
	checks += _expect(problems, skip != null and skip.is_visible_in_tree() and skip.get_global_rect().size.x >= 96.0,
		"720×1280: кнопка пропуска вступления не видна или слишком узкая")
	checks += _expect(problems, next != null and next.is_visible_in_tree(),
		"720×1280: кнопка продолжения вступления не видна")
	if screen.footer != null:
		checks += _expect(problems, screen.footer.get_global_rect().end.y <= vp.y + 1.0,
			"720×1280: нижняя панель вступления уехала за край экрана")
	return checks


static func _check_compact_day_ui(tree: SceneTree, screen: DayScreen, problems: PackedStringArray) -> int:
	var checks := 0
	var vp := Nav.frame.get_viewport_rect().size
	var actions := screen.find_child("DayActionsRow", true, false) as GridContainer
	var actions_button := screen.find_child("DayActions", true, false) as Button
	var ready_button := screen.find_child("Ready", true, false) as Button
	var hud := screen.find_child("FieldHUD", true, false) as PanelContainer
	checks += _expect(problems, actions != null and actions.columns == 2
		and actions.get_child_count() == 2 and actions_button != null and ready_button != null,
		"720×1280: основные действия дня не собраны в компактную панель")
	checks += _expect(problems, hud != null and hud.is_visible_in_tree()
		and hud.get_global_rect().position.y >= 0.0 and hud.get_global_rect().end.y <= vp.y + 1.0,
		"720×1280: нижняя панель отсутствует или выходит за край экрана")
	checks += _expect(problems, screen.field_spacer.get_global_rect().end.y >= vp.y * 0.94,
		"720×1280: игровое поле не продолжается к нижнему краю экрана")
	checks += _expect(problems, screen.field_spacer.size.y >= vp.y * 0.72,
		"720×1280: игровому полю осталось только %.0f%% высоты" % (100.0 * screen.field_spacer.size.y / maxf(vp.y, 1.0)))

	var diary := DiarySheet.open(screen, Game.m, Game.director)
	await SelfTest._settle(tree)
	var panel := diary.find_child("DiaryPanel", true, false) as Control
	var scroll := diary.find_child("DiaryScroll", true, false) as ScrollContainer
	var close_button := diary.find_child("DiaryClose", true, false) as Button
	if panel != null:
		var rect := panel.get_global_rect()
		checks += _expect(problems, rect.position.y >= -1.0 and rect.end.y <= vp.y + 1.0 and rect.size.y <= vp.y * 0.84,
			"720×1280: дневник занимает %.0f%% экрана или выходит за край" % (100.0 * rect.size.y / maxf(vp.y, 1.0)))
	else:
		checks += _expect(problems, false, "720×1280: панель дневника не найдена")
	checks += _expect(problems, scroll != null and scroll.size.y >= vp.y * 0.28,
		"720×1280: область записей дневника слишком мала")
	checks += _expect(problems, panel != null and close_button != null and panel.get_global_rect().encloses(close_button.get_global_rect()),
		"720×1280: кнопка закрытия дневника уехала за панель")
	diary.close()
	await SelfTest._settle(tree)
	return checks


static func _check_menu_music(tree: SceneTree, problems: PackedStringArray) -> void:
	Nav.show_menu()
	await SelfTest._settle(tree)
	var available: Array[StringName] = []
	var invalid_menu_streams: PackedStringArray = PackedStringArray()
	for k: StringName in Sfx.SONGS:
		if not Sfx.has_sound(k):
			continue
		available.append(k)
		var st := Sfx._streams[k] as AudioStream
		if st.get_length() <= 0.0:
			invalid_menu_streams.append("%s: неверная длительность %.1f с" % [k, st.get_length()])
		var is_loop := st is AudioStreamOggVorbis and (st as AudioStreamOggVorbis).loop
		is_loop = is_loop or (st is AudioStreamWAV and (st as AudioStreamWAV).loop_mode != AudioStreamWAV.LOOP_DISABLED)
		if is_loop:
			invalid_menu_streams.append("%s: поток зациклен" % k)
	var missing_story_loops := PackedStringArray()
	for k: StringName in available:
		var story_stream := Sfx._song_loop_streams.get(k) as AudioStream
		var story_loops := story_stream is AudioStreamOggVorbis and (story_stream as AudioStreamOggVorbis).loop
		story_loops = story_loops or (story_stream is AudioStreamWAV and (story_stream as AudioStreamWAV).loop_mode == AudioStreamWAV.LOOP_FORWARD)
		if not story_loops:
			missing_story_loops.append(String(k))
	_expect(problems, available.size() >= 2, "для смены песни в меню загружено меньше двух треков")
	_expect(problems, missing_story_loops.is_empty(), "песни для финальных сцен потеряли зацикливание: %s" % ", ".join(missing_story_loops))
	_expect(problems, invalid_menu_streams.is_empty(), "ошибка потоков песен меню: %s" % ", ".join(invalid_menu_streams))
	var first := Sfx.menu_music()
	_expect(problems, available.has(first), "меню не выбрало загруженную песню: %s" % first)
	_expect(problems, Sfx.menu_music() == first, "переход между меню и вкладками меняет песню")
	var saved_bag: Array[StringName] = []
	saved_bag.append_array(Sfx._menu_song_bag)
	var saved_last := Sfx._last_menu_song
	Sfx._menu_song_bag.clear()
	Sfx._last_menu_song = &""
	var cycle: Array[StringName] = []
	for i in range(available.size()):
		cycle.append(Sfx._pick_menu_song())
	var unique_songs: Dictionary = {}
	var cycle_names := PackedStringArray()
	for song: StringName in cycle:
		unique_songs[song] = true
		cycle_names.append(String(song))
	Sfx._menu_song_bag.clear()
	Sfx._menu_song_bag.append_array(saved_bag)
	Sfx._last_menu_song = saved_last
	_expect(problems, cycle.size() == available.size() and unique_songs.size() == available.size(),
		"плейлист меню повторяет песню до конца очереди: %s" % ", ".join(cycle_names))
	if available.size() < 2:
		return
	Sfx.set_music(first, 0.0)
	await SelfTest._frames(tree, 3)
	_expect(problems, Sfx.music_name == first and Sfx._music_p.playing and Sfx._music_p.stream == Sfx._streams[first], "меню не запустило полный, незацикленный трек")
	Sfx._music_p.stop()
	Sfx._on_music_finished()
	await SelfTest._frames(tree, 3)
	var next := Sfx.menu_music()
	_expect(problems, next != first and Sfx._music_p.playing and Sfx._music_p.stream == Sfx._streams[next], "после окончания песни не включился другой, незацикленный трек")
	Nav.show_settings()
	await SelfTest._settle(tree)
	_expect(problems, Sfx.music_name == next, "песня прерывается при открытии настроек")
	Nav.show_menu()
	await SelfTest._settle(tree)
	_expect(problems, Sfx.music_name == next, "песня прерывается при возвращении в главное меню")


static func _check_howto_layout(tree: SceneTree, problems: PackedStringArray) -> int:
	var checks := 0
	var tested := 0
	var wanted := ["Apple iPhone SE (2016)", "Samsung Galaxy S25 Ultra", "Samsung Galaxy Tab S4"]
	for profile: Array in SelfTest.device_profiles():
		var model := String(profile[3])
		if model in wanted:
			tested += 1
		if model not in wanted:
			continue
		tree.root.size = profile[0]
		tree.root.content_scale_factor = float(profile[2])
		Nav.frame.debug_insets = profile[1]
		await SelfTest._settle(tree)
		Nav.frame.refresh()
		Nav.show_howto()
		await SelfTest._settle(tree)
		var screen := Nav.host.current as HowToScreen
		if screen == null:
			problems.append("%s: обучение не открылось" % model)
			checks += 1
			continue
		for page_index in [4, 5]:
			screen.page = page_index
			screen.build()
			await SelfTest._settle(tree)
			var art := screen.art
			var art_bounds := Rect2(Vector2.ZERO, art.size)
			for figure: VillagerFigure in art.figures:
				var label := figure.label_rect_local()
				var label_a := figure.position + label.position * figure.scale
				var label_b := figure.position + label.end * figure.scale
				var label_bounds := Rect2(label_a, label_b - label_a).abs()
				if not art_bounds.grow(1.0).encloses(label_bounds):
					problems.append("%s: имя жителя обрезано на карточке обучения %d" % [model, page_index + 1])
					checks += 1
			var vp := Nav.frame.get_viewport_rect()
			var footer := screen.footer.get_global_rect()
			if footer.position.y < -1.0 or footer.end.y > vp.size.y + 1.0:
				problems.append("%s: кнопки обучения вышли за экран на карточке %d" % [model, page_index + 1])
				checks += 1
			for row: Node in screen.body.get_children():
				if row is Control and String(row.name).begins_with("Row_"):
					var row_rect := (row as Control).get_global_rect()
					if row_rect.position.x < -1.0 or row_rect.end.x > vp.size.x + 1.0:
						problems.append("%s: строка значков обрезана на карточке %d" % [model, page_index + 1])
						checks += 1
		# Проверяем все целевые размеры, а не только первый телефон.
	if tested != wanted.size():
		problems.append("Проверены не все профили обучения (%d/%d)" % [tested, wanted.size()])
		checks += 1
	Nav.frame.debug_insets = Vector4(-1, -1, -1, -1)
	tree.root.size = Vector2i(720, 1280)
	tree.root.content_scale_factor = 1.0
	Nav.frame.refresh()
	Nav.show_menu()
	await SelfTest._settle(tree)
	return checks


static func _check_day(tag: String, problems: PackedStringArray) -> int:
	var screen := Nav.host.current as DayScreen
	if screen == null:
		problems.append("%s: дневной экран не открыт" % tag)
		return 1
	var vp := Nav.frame.get_viewport_rect().size
	var footer := screen.footer.get_global_rect()
	if footer.end.y > vp.y + 1.0:
		problems.append("%s: нижняя панель выходит за экран (%d > %d)" % [tag, int(footer.end.y), int(vp.y)])
	var last_button_bottom := 0.0
	for control: Control in SelfTest._controls(screen):
		if control is BaseButton and control.is_visible_in_tree():
			last_button_bottom = maxf(last_button_bottom, control.get_global_rect().end.y)
	if last_button_bottom > vp.y - 12.0:
		problems.append("%s: нижние кнопки слишком близко к краю экрана (%d из %d)" % [tag, int(last_button_bottom), int(vp.y)])
	var field := Nav.village.field_rect_global().grow(-4.0)
	var view := Nav.village
	for figure: VillagerFigure in view.crowd.figures.values():
		if not is_instance_valid(figure) or not figure.is_visible_in_tree() or figure.state == VillagerFigure.State.GONE:
			continue
		var body_screen := figure._global_rect(figure.body_rect_local())
		if not field.grow(40.0).intersects(body_screen):
			continue
		if not field.encloses(figure.label_rect_global()):
			problems.append("%s: подпись жителя выходит за поле: %s label=%s field=%s scale=%.3f camera=%.1f" % [tag, figure.who, figure.label_rect_global(), field, view.scale.x, view.cam_x])
	for i in range(view.open_count):
		var plaque := view.shelter_label_rect_global(i)
		if field.intersects(plaque) and not field.encloses(plaque):
			problems.append("%s: табличка убежища обрезана: %s" % [tag, view._title(i)])
	var bounds := Nav.village._ground_draw_rect()
	var left_edge := Nav.village.position.x + bounds.position.x * Nav.village.scale.x
	var right_edge := Nav.village.position.x + bounds.end.x * Nav.village.scale.x
	var field_width := Nav.village._vp_w
	if left_edge > -1.0 or right_edge < field_width + 1.0:
		problems.append("%s: виден край земли карты (%d…%d из %d; масштаб %.3f, камера %.1f)" % [tag, int(left_edge), int(right_edge), int(field_width), Nav.village.scale.x, Nav.village.cam_x])
	for c: Control in SelfTest._controls(screen):
		if not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		if c is BaseButton:
			if r.position.x < -1.0 or r.end.x > vp.x + 1.0:
				problems.append("%s: кнопка вылезает за экран: %s" % [tag, SelfTest._label_of(c)])
			if r.size.y < SelfTest.MIN_TOUCH - 0.5:
				problems.append("%s: слишком маленькая зона нажатия: %s (%d px)" % [tag, SelfTest._label_of(c), int(r.size.y)])
		if c is Button and not (c as Button).text.is_empty():
			var b := c as Button
			var font := b.get_theme_font("font")
			var font_size := b.get_theme_font_size("font_size")
			var style := b.get_theme_stylebox("normal")
			var pad := style.get_margin(SIDE_LEFT) + style.get_margin(SIDE_RIGHT)
			if b.autowrap_mode == TextServer.AUTOWRAP_OFF:
				var need := font.get_multiline_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + pad
				if r.size.x + 1.0 < need:
					problems.append("%s: подпись обрезана: %s" % [tag, b.text.left(30)])
			else:
				for word: String in b.text.replace("\n", " ").split(" ", false):
					var need := SelfTest._unbreakable_width(word, font, font_size) + pad
					if r.size.x + 1.0 < need:
						problems.append("%s: слово обрезано в кнопке: %s" % [tag, word])
						break
				var text_height := font.get_multiline_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, r.size.x - pad, font_size).y
				if r.size.y + 1.0 < text_height:
					problems.append("%s: подпись не помещается по высоте: %s" % [tag, b.text.left(30)])
	return 1


static func _check_all_map_bounds(tag: String, problems: PackedStringArray) -> int:
	var view: VillageView = Nav.village
	if view == null or view.scale.x <= 0.0:
		problems.append("%s: поле посёлка не готово для проверки границ карты" % tag)
		return 1
	var saved_def := view.def
	var vp_w := view._vp_w
	var half := vp_w / (2.0 * view.scale.x)
	var count := 0
	for map_id: String in Campaign.SOLO_MAP_IDS:
		var def := load(String(Campaign.MAPS[map_id])) as VillageDef
		if def == null:
			problems.append("%s: карта %s не загружена" % [tag, map_id])
			count += 1
			continue
		view.def = def
		var bounds := view._ground_draw_rect()
		var left_camera := view._clamp_cam(-100000.0, view.scale.x)
		var right_camera := view._clamp_cam(100000.0, view.scale.x)
		var camera := view._clamp_cam(view.cam_x, view.scale.x)
		var visible_left := vp_w * 0.5 + (bounds.position.x - camera) * view.scale.x
		var visible_right := vp_w * 0.5 + (bounds.end.x - camera) * view.scale.x
		if visible_left > -1.0 or visible_right < vp_w + 1.0:
			problems.append("%s: край карты %s виден (земля %.1f…%.1f, полуширина %.1f, масштаб %.3f, камера %.1f)" % [tag, map_id, bounds.position.x, bounds.end.x, half, view.scale.x, camera])
			count += 1
		if left_camera - half < bounds.position.x - 1.0:
			problems.append("%s: карта %s открывает левую подложку (камера %.1f, полуширина %.1f, край %.1f)" % [tag, map_id, left_camera, half, bounds.position.x])
			count += 1
		if right_camera + half > bounds.end.x + 1.0:
			problems.append("%s: карта %s открывает правую подложку (камера %.1f, полуширина %.1f, край %.1f)" % [tag, map_id, right_camera, half, bounds.end.x])
			count += 1
	view.def = saved_def
	return count


static func _expect(problems: PackedStringArray, ok: bool, message: String) -> int:
	if ok:
		return 1
	problems.append(message)
	return 0


static func _report(tree: SceneTree, checks: int, problems: PackedStringArray) -> void:
	print("=== быстрая проверка музыки и раскладки: %d проверок на экранах телефонов, вырезах, складных устройств и планшетов ===" % checks)
	if problems.is_empty():
		print("ИТОГ: OK — песни меню не обрываются, карта и кнопки остаются в границах экрана")
		tree.quit(0)
	else:
		for problem: String in problems.slice(0, 40):
			print("  ✗ " + problem)
		print("ИТОГ: ОШИБОК: %d" % problems.size())
		tree.quit(1)
