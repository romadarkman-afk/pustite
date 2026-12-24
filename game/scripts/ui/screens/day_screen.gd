class_name DayScreen
extends Screen
## День. Посёлок занимает большую часть экрана, разговор идёт пузырями
## над головами, жители выбираются тапом по полю. Журнал свёрнут в одну строку
## и раскрывается по касанию — чтобы перечитать, кто что говорил.

var journal_button: Button
var diary_button: Button
var _diary_shortcut: Button
var _diary_dot: Panel
var _announced_events: Dictionary[String, bool] = {}
var _diary_badge_ready := false
var _journal_row: Control
var _compact_field_hud := false
var supplies: SuppliesBadge
var supply_info_button: Button
var _supply_row: HBoxContainer
var _question_prompt_open := false
var _pending_question: ChatLine
var _pending_questions: Array[ChatLine] = []
var _question_button: Button
var _contact_hint: Label
var _guide_contact: Control
var _guide_target: VillagerFigure
var _guide_contact_copy: Label
var _guide_work_job := -1
var _ready_button: Button
var _fog_warning_sent := false
var _fog_contact: Button
var _boat_action: Button

const ACTION_HEIGHT := ThemeFactory.TOUCH


func screen_id() -> String:
	return "day"


func field_ratio() -> float:
	return 1.0


## Под полем остаётся только строка журнала.
func min_content_ratio() -> float:
	return 0.04


## Карта продолжается за компактной панелью управления у нижнего края.
func field_height(h: float) -> float:
	var sep := float(chrome.get_theme_constant("separation")) if chrome != null else 18.0
	var bar := 0.0
	if chrome != null and chrome.get_child_count() > 0 and title() != "":
		bar = (chrome.get_child(0) as Control).get_combined_minimum_size().y
	var supplies_h := _supply_row.get_combined_minimum_size().y if is_instance_valid(_supply_row) else 0.0
	var gaps := sep * (2.0 if supplies_h > 0.0 else 1.0)
	return maxf(1.0, h - bar - supplies_h - gaps - 8.0)


func field_overlays_controls() -> bool:
	return true


func field_camera_inset() -> float:
	if not is_instance_valid(field_hud_panel):
		return 0.0
	return maxf(field_hud_panel.size.y, field_hud_panel.get_combined_minimum_size().y) + 24.0


func title() -> String:
	return L.t("when.day", {"n": m.day})


func mood() -> Vector2:
	return Vector2(0.12, 0.25)


func build() -> void:
	Diag.step("день-экран: сборка")
	var host_size := Nav.host.size
	var portrait_ratio := host_size.x / maxf(host_size.y, 1.0)
	_compact_field_hud = host_size.y < 900.0 or portrait_ratio < 0.60
	footer.add_theme_constant_override("separation", 4)
	body.add_theme_constant_override("separation", 8)
	if _title_label != null:
		_title_label.add_theme_font_size_override("font_size", ThemeFactory.fs(18))
	if _clock != null:
		_clock.add_theme_font_size_override("font_size", ThemeFactory.fs(19))
	var back := find_child("BackToMenu", true, false) as Button
	if back != null:
		back.custom_minimum_size.y = ACTION_HEIGHT
		back.add_theme_font_size_override("font_size", ThemeFactory.fs(16))
		back.custom_minimum_size.x = maxf(back.custom_minimum_size.x, W.button_need(back))
	enable_field_taps()
	if field_spacer != null:
		_supply_row = W.hbox(4)
		_supply_row.name = "SupplyRow"
		chrome.add_child(_supply_row)
		chrome.move_child(_supply_row, field_spacer.get_index())
		_supply_row.minimum_size_changed.connect(_fit_field_spacer)
		supplies = SuppliesBadge.new()
		_supply_row.add_child(supplies)
		supply_info_button = W.icon_button("info", L.t("supply.info.title"))
		supply_info_button.name = "SupplyInfo"
		supply_info_button.pressed.connect(func() -> void: InfoSheet.open(self, _supply_info()))
		_supply_row.add_child(supply_info_button)
		var labels_button := W.icon_button("map", L.t("day.map_labels"))
		labels_button.name = "MapLabels"
		labels_button.tooltip_text = L.t("day.map_labels")
		labels_button.accessibility_name = labels_button.tooltip_text
		labels_button.toggle_mode = true
		labels_button.set_pressed_no_signal(Nav.village.show_all_markers)
		var labels_icon := labels_button.find_child("ButtonIcon", true, false) as Control
		labels_button.toggled.connect(func(selected: bool) -> void:
			Nav.village.set_map_markers(selected)
			if labels_icon != null:
				labels_icon.modulate = ThemeFactory.LAMP if selected else Color.WHITE)
		if labels_icon != null:
			labels_icon.modulate = ThemeFactory.LAMP if labels_button.button_pressed else Color.WHITE
		_supply_row.add_child(labels_button)
		if _compact_field_hud:
			_diary_shortcut = W.icon_button("book", L.t("day.diary"))
			_diary_shortcut.name = "FieldDiary"
			_diary_shortcut.pressed.connect(open_diary)
			_diary_dot = Panel.new()
			_diary_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
			_diary_dot.set_anchors_preset(Control.PRESET_TOP_RIGHT)
			_diary_dot.offset_left = -17
			_diary_dot.offset_right = -7
			_diary_dot.offset_top = 7
			_diary_dot.offset_bottom = 17
			var dot := StyleBoxFlat.new()
			dot.bg_color = ThemeFactory.LAMP
			dot.set_corner_radius_all(5)
			_diary_dot.add_theme_stylebox_override("panel", dot)
			_diary_shortcut.add_child(_diary_dot)
			_supply_row.add_child(_diary_shortcut)
		update_supplies()
	var jr := W.hbox(10)
	journal_button = W.button(L.t("day.journal"), &"Compact", ACTION_HEIGHT)
	journal_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	journal_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	journal_button.pressed.connect(open_journal)
	jr.add_child(journal_button)
	diary_button = W.button(L.t("day.diary"), &"Compact", ACTION_HEIGHT)
	diary_button.name = "DiaryButton"
	diary_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diary_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	diary_button.pressed.connect(open_diary)
	jr.add_child(diary_button)
	var diary_timer := Timer.new()
	diary_timer.wait_time = 1.0
	diary_timer.autostart = true
	diary_timer.timeout.connect(_refresh_diary_badge)
	add_child(diary_timer)
	_refresh_diary_badge()
	var legend := W.icon_button("info", L.t("legend.btn"))
	legend.name = "MarksLegend"
	legend.tooltip_text = L.t("legend.btn")
	legend.accessibility_name = L.t("legend.btn")
	legend.custom_minimum_size = Vector2(ACTION_HEIGHT, ACTION_HEIGHT)
	legend.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	legend.pressed.connect(marks_legend)
	jr.add_child(legend)
	_journal_row = jr
	body.add_child(jr)
	if _compact_field_hud and m.player().alive:
		_journal_row.hide()
	_update_journal()
	if m.chapter_id != "a1c2" and not Nav.chapter_guides() and Save.stats.get("games", 0) == 0 and m.day == 1 and not Game.first_contact:
		_contact_hint = W.label(SocialContent.narrative_ui("first_goal"), &"Hint")
		body.add_child(_contact_hint)

	if not m.player().alive:
		body.add_child(W.label(L.t("day.dead"), &"Small"))
		var skip := W.button(L.t("day.skip"), &"Ghost")
		skip.pressed.connect(func() -> void: commit(Intent.END_DAY))
		footer.add_child(skip)
		return
	if Campaign.story_preview() and m.chapter_id == "a1c3":
		var ferry_plan := W.button(L.t("sc.v2.ferry.plan"), &"Row")
		ferry_plan.name = "FerryPlan"
		ferry_plan.pressed.connect(_edit_ferry_plan)
		body.add_child(ferry_plan)
	_question_button = W.wrap(W.button("", &"RowOn", ACTION_HEIGHT))
	_question_button.name = "AnswerResident"
	_question_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_question_button.hide()
	_question_button.pressed.connect(_open_resident_question)
	_restore_pending_questions()
	if field_hud_stack != null and not _compact_field_hud:
		add_field_hud_priority(_question_button)
	else:
		body.add_child(_question_button)

	Diag.step("день-экран: чат готов, кнопки")
	var rb: Array[Button] = []
	var more := W.button(L.t("day.actions"), &"Compact", ACTION_HEIGHT)
	more.name = "DayActions"
	more.pressed.connect(_open_day_actions)
	rb.append(more)
	_ready_button = W.button(L.t("day.ready"), &"RowOn", ACTION_HEIGHT)
	_ready_button.name = "Ready"
	_ready_button.pressed.connect(_ready_flow)
	rb.append(_ready_button)
	footer.add_child(_action_grid(rb, 2, "DayActionsRow"))
	if m.chapter_id == "a1c2" and director != null:
		_offer_fog_contact()
	if m.can_examine_boat():
		_boat_action = W.wrap(W.button(L.t("clue.inspect_boat"), &"Compact", ACTION_HEIGHT))
		_boat_action.name = "InspectBoat"
		_boat_action.pressed.connect(inspect_boat)
		body.add_child(_boat_action)


func inspect_boat() -> void:
	if is_locked() or not m.can_examine_boat():
		return
	var view := Nav.village
	var player := view.crowd.figures.get(0) as VillagerFigure
	var bank := Campaign.boat_bank(m.chapter_id)
	if player == null or not bank.is_finite():
		return
	var stand := view.crowd.navigation().nearest_ground(bank, 0.0, 29.0)
	if not stand.is_finite():
		Nav.toast(L.t("toast.job_unreachable"), 2.4, 2)
		return
	var found := func() -> void:
		if not is_inside_tree() or self != Nav.host.current or player.position.distance_to(stand) > 4.0:
			return
		var text := m.examine_boat()
		if text.is_empty():
			return
		if is_instance_valid(_boat_action):
			_boat_action.hide()
			_fit_field_spacer.call_deferred()
		Sfx.play(&"page", 0.9, -4.0, &"UI")
		_refresh_diary_badge()
		var go: int = await ActionSheet.ask(self, text, PackedStringArray([L.t("day.diary")]))
		if go == 0 and is_inside_tree() and self == Nav.host.current:
			open_diary()
	if player.position.distance_to(stand) <= 4.0:
		found.call()
	elif not Nav.walk_player(view.to_global(stand), found):
		Nav.toast(L.t("toast.job_unreachable"), 2.4, 2)


func _offer_fog_contact() -> void:
	if m.day != 1 or is_instance_valid(_fog_contact):
		return
	for visitor: Villager in m.alive_bots():
		if visitor.guest_id not in ["soldier", "widow"] or visitor.personal_day == m.day:
			continue
		_fog_contact = W.wrap(W.button(L.t("guide.talk", {"name": visitor.name}), &"RowOn", ACTION_HEIGHT))
		_fog_contact.name = "FogWitness"
		_fog_contact.text += "\n" + L.t("fog.listen")
		_fog_contact.add_theme_font_size_override("font_size", ThemeFactory.fs(17))
		_fog_contact.pressed.connect(_approach_witness.bind(visitor))
		body.add_child(_fog_contact)
		_fit_field_spacer.call_deferred()
		return


func _approach_witness(visitor: Villager) -> void:
	if not visitor.alive or is_locked():
		return
	_guide_target = Nav.village.crowd.figures.get(visitor.id)
	if is_instance_valid(_guide_target):
		_guide_target.set_highlight(true)
		Nav.village.focus_map_marker(-1, visitor.id)
	_meet_guide(visitor)


func set_clock(seconds: int) -> void:
	super.set_clock(seconds)
	if _fog_warning_sent or seconds > 20 or seconds <= 0 or m == null or m.day < 2:
		return
	if m.chapter_id == "a1c2" and m.player().alive and m.phase == Match.Phase.DAY and m.force_event == Match.Event.FOG:
		_fog_warning_sent = true
		Sfx.play(&"wind_gust", 0.9, -9.0)
		Nav.toast(L.t("fog.warning"), 5.0)


func _open_day_actions() -> void:
	var actions := PackedStringArray([L.t("day.say"), L.t("day.invite"), L.t("day.accuse"), L.t("day.defend")])
	var action_ids := PackedStringArray(["say", "invite", "accuse", "defend"])
	if m.can_meeting(m.player()):
		actions.append(L.t("day.bell"))
		action_ids.append("meeting")
	if _compact_field_hud:
		actions.append(L.t("day.journal"))
		action_ids.append("journal")
		actions.append(L.t("day.diary"))
		action_ids.append("diary")
		actions.append(L.t("legend.btn"))
		action_ids.append("legend")
	var selected: int = await ActionSheet.ask(self, L.t("day.actions"), actions)
	if not is_inside_tree() or selected < 0 or selected >= action_ids.size():
		return
	match action_ids[selected]:
		"say": _write_flow()
		"invite": _invite_flow()
		"accuse": _accuse_flow()
		"defend": _defend()
		"meeting": _meeting_flow()
		"journal": open_journal()
		"diary": open_diary()
		"legend": marks_legend()


func _other_actions() -> void:
	var actions := PackedStringArray([L.t("day.defend")])
	if m.can_meeting(m.player()):
		actions.append(L.t("day.bell"))
	var selected: int = await ActionSheet.ask(self, L.t("day.actions"), actions)
	if not is_inside_tree():
		return
	if selected == 0:
		_defend()
	elif selected == 1:
		_meeting_flow()


func _action_grid(buttons: Array[Button], columns: int, node_name: String) -> GridContainer:
	var grid := GridContainer.new()
	grid.name = node_name
	grid.columns = columns
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 6)
	for button: Button in buttons:
		button.custom_minimum_size = Vector2(0, ACTION_HEIGHT)
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", ThemeFactory.fs(18))
		button.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		button.tooltip_text = button.text
		grid.add_child(button)
	return grid


func _ready_flow() -> void:
	if m.chapter_id != "a1c2" and Save.stats.get("games", 0) == 0 and m.day == 1 and not Game.first_contact and not Save.hint_seen("guide_skip"):
		var residents := m.alive_bots()
		if not residents.is_empty():
			_personal_talk(residents[0])
			return
	if Nav.chapter_guides() and Save.hint_seen("guide_journal"):
		Save.mark_hint("guide_ready")
	commit(Intent.END_DAY)


func contact_done(resident: Villager = null) -> void:
	if is_instance_valid(_fog_contact) and resident != null and resident.guest_id in ["soldier", "widow"]:
		_fog_contact.hide()
		_fog_contact.queue_free()
		_fog_contact = null
		_clear_contact_guide()
		if not director.shared_memory(resident).is_empty():
			Nav.toast(L.t("fog.teach"), 4.5)
		_offer_fog_contact()
		_fit_field_spacer.call_deferred()
	if is_instance_valid(_contact_hint):
		_contact_hint.text = SocialContent.narrative_ui("bonus_earned")
	if not Nav.chapter_guides() or Save.hint_seen("guide_contact"):
		return
	Save.mark_hint("guide_contact")
	_clear_contact_guide()
	_show_work_lesson()


func setup_first_contact() -> void:
	if not is_inside_tree() or self != Nav.host.current or not Nav.chapter_guides() or not m.player().alive:
		return
	hide_hint()
	if Save.hint_seen("guide_contact") or Game.first_contact:
		_show_work_lesson()
		return
	_show_contact_task()


func _show_work_lesson() -> void:
	if not Nav.chapter_guides():
		return
	var index := _available_lesson_job()
	if Save.hint_seen("guide_supplies") or index < 0:
		_show_diary_lesson()
		return
	var kind: JobDef.Kind = m.jobs[index].kind
	var work := W.wrap(W.button(L.t("job.%s.title" % JobLayer.key_for(kind)), &"RowOn",
		ThemeFactory.COMPACT_TOUCH))
	work.name = "GuideWork"
	work.pressed.connect(func() -> void:
		if not m.job_available(index):
			_show_work_lesson()
			return
		Nav.village.resume_follow()
		Nav.village.focus_map_marker(-1, -1)
		Nav.village.jobs_layer.focus_job(index)
		emit_intent(Intent.WORK, {"ji": index}))
	show_chapter_strip("supplies",
		"guide.lamp.short" if kind == JobDef.Kind.LAMP else "guide.work.short", [supply_info_button], work)
	_guide_work_job = index
	Nav.village.jobs_layer.suggested_job = index
	Nav.village.jobs_layer.invalidate_markers()


func _available_lesson_job() -> int:
	var lamps := m.job_index(&"lamp")
	if m.job_available(lamps):
		return lamps
	for i in m.jobs.size():
		if m.job_available(i) and not m.resource_kind_key(m.jobs[i].kind).is_empty():
			return i
	return -1


func clear_chapter_strip() -> void:
	super.clear_chapter_strip()
	if _guide_work_job >= 0:
		_guide_work_job = -1
		Nav.village.jobs_layer.suggested_job = -1
		Nav.village.jobs_layer.invalidate_markers()


func _show_diary_lesson() -> void:
	if Save.hint_seen("guide_journal"):
		show_chapter_strip("ready", "guide.shelter.short", [_ready_button])
		return
	if _compact_field_hud:
		var direct := W.button(L.t("day.diary"), &"RowOn", ACTION_HEIGHT)
		direct.name = "GuideDiary"
		direct.pressed.connect(open_diary)
		show_chapter_strip("journal", "guide.journal.short", [], direct)
	else:
		show_chapter_strip("journal", "guide.journal.short", [diary_button])


func work_lesson_done() -> void:
	if Nav.chapter_guides() and Save.hint_seen("guide_contact") and not Save.hint_seen("guide_supplies"):
		Save.mark_hint("guide_supplies")
		_show_diary_lesson()


func _show_contact_task() -> void:
	if self != Nav.host.current or is_instance_valid(_guide_contact) or not Nav.chapter_guides():
		return
	var residents := m.alive_bots()
	if residents.is_empty():
		return
	var resident := residents[0]
	for candidate: Villager in residents:
		if candidate.anchor_id == 0:
			resident = candidate
			break
	_guide_target = Nav.village.crowd.figures.get(resident.id)
	if is_instance_valid(_guide_target):
		_guide_target.set_highlight(true)
		Nav.village.focus_map_marker(-1, resident.id)
	var speak := W.wrap(W.button(L.t("guide.talk", {"name": resident.name}), &"RowOn", ACTION_HEIGHT))
	speak.name = "GuideContact"
	speak.pressed.connect(func() -> void: _meet_guide(resident))
	var skip := W.wrap(W.button(L.t("guide.skip"), &"Ghost", ACTION_HEIGHT))
	skip.pressed.connect(func() -> void:
		Save.mark_hint("guide_skip")
		_clear_contact_guide())
	var brief := W.vbox(6)
	_guide_contact_copy = W.label(_contact_copy(), &"Small")
	brief.add_child(_guide_contact_copy)
	brief.add_child(W.fit_row([speak, skip], 6))
	_guide_contact = brief
	body.add_child(_guide_contact)
	_fit_field_spacer.call_deferred()


func _contact_copy() -> String:
	return L.t("guide.contact.short" if Save.hint_seen("guide_move") else "guide.move.short")


func movement_lesson_done() -> void:
	if is_instance_valid(_guide_contact_copy) and not Save.hint_seen("guide_move"):
		Save.mark_hint("guide_move")
		_guide_contact_copy.text = _contact_copy()


func _meet_guide(resident: Villager) -> void:
	var player: VillagerFigure = Nav.village.crowd.figures.get(0)
	if not is_instance_valid(_guide_target) or not is_instance_valid(player) or player.position.distance_to(_guide_target.position) < 58.0:
		_personal_talk(resident)
		return
	var target := _guide_target.position.move_toward(player.position, 32.0)
	if not Nav.walk_player(Nav.village.to_global(target), _personal_talk.bind(resident)):
		_personal_talk(resident)


func _clear_contact_guide() -> void:
	if is_instance_valid(_guide_target):
		_guide_target.set_highlight(false)
	if is_instance_valid(_guide_contact):
		_guide_contact.hide()
		_guide_contact.queue_free()
		_fit_field_spacer.call_deferred()


func _exit_tree() -> void:
	if _question_prompt_open:
		Game.release(&"dialog")
	for question: ChatLine in _pending_questions:
		_set_question_speaker_focus(question, false)
	_pending_questions.clear()
	_pending_question = null
	if is_instance_valid(_guide_target):
		_guide_target.set_highlight(false)



## Днём камера следует за игроком, сохраняя обзор поселения на узком экране.
func field_zoom() -> float:
	return 1.0


func update_supplies() -> void:
	if is_instance_valid(supplies) and m != null:
		supplies.set_value(m.resource_completed(), m.resource_available())
	if _guide_work_job >= 0 and not m.job_available(_guide_work_job):
		_show_work_lesson()


func _supply_info() -> Array:
	var out: Array = [["", L.t("supply.info.title")], ["info", L.t("supply.info.campaign")]]
	if m != null:
		out.append_array(m.resource_info_lines())
		if Campaign.story_preview() and not m.chapter_id.is_empty():
			out.append(["info", CampaignSupplies.summary(m.campaign_stock_at_departure())])
			if m.chapter_id == "a1c3":
				out.append(["info", L.t("sc.v2.ferry.extra_price")])
		# Текущий эффект равен нулю до первой работы. Показываем пользу следующей
		# порции отдельно, чтобы игрок видел смысл сбора до нажатия на дело.
		for kind: int in [JobDef.Kind.WATER, JobDef.Kind.WOOD, JobDef.Kind.LAMP, JobDef.Kind.FISH]:
			if m.resource_kind_total(kind) <= 0:
				continue
			out.append([m.resource_kind_key(kind), m.resource_task_tip(kind)])
	return out


func _edit_ferry_plan() -> void:
	var plan := {}
	for step: Dictionary in [
		{"key": "rower", "scene": ActOne.choose_person(m, "ferry_rower", "ferry.rower")},
		{"key": "passenger", "scene": ActOne.choose_person(m, "ferry_passenger", "ferry.passenger")},
		{"key": "cargo", "scene": ActOne.scene("ferry_cargo", "a1c3", [
			{"text": L.t("sc.v2.ferry.cargo_explain")}], null,
			[ActOne.option("keep", "ferry.keep_cargo"), ActOne.option("light", "ferry.light_cargo")])},
		{"key": "route", "scene": ActOne.plan_scene(m)},
	]:
		var answer := await ScenePlayer.play(self, step.scene, m)
		if answer.is_empty() or answer == ScenePlayer.CANCELLED or is_locked():
			return
		plan[step.key] = answer
	m.act_one_choices.merge(plan, true)
	Game.save_campaign_day()
	Nav.toast(L.t("sc.v2.ferry.plan_saved"), 2.0)


func hint_id() -> String:
	return "day"


func hint_text() -> String:
	return L.t("guide.move.short")


func hint_target() -> Rect2:
	var f := field_rect_local()
	var target_y := f.end.y - 30.0
	if is_instance_valid(field_hud_panel) and field_hud_panel.is_visible_in_tree():
		target_y = minf(target_y, field_hud_panel.position.y - 24.0)
	return Rect2(Vector2(f.get_center().x, target_y), Vector2.ZERO)


func hint_bounds() -> Rect2:
	var f := field_rect_local()
	return f.grow(-8.0) if f.size.x > 16.0 and f.size.y > 16.0 else Rect2(Vector2.ZERO, size)


func hint_below() -> bool:
	return false


func on_clock_expired() -> void:
	commit(Intent.END_DAY)


## Nav вызывает при каждой новой реплике.
func append_line(line: ChatLine) -> void:
	_update_journal()
	if line.asks_player and not line.question_answered and line.speaker != null and is_instance_valid(_question_button):
		if not _pending_questions.has(line):
			_pending_questions.append(line)
			if _pending_question == null:
				_show_next_resident_question()
			else:
				_refresh_question_notice()


func _restore_pending_questions() -> void:
	if m == null or not is_instance_valid(_question_button):
		return
	for line: ChatLine in m.unanswered_player_questions():
		if not _pending_questions.has(line):
			_pending_questions.append(line)
	if _pending_question == null and not _pending_questions.is_empty():
		_show_next_resident_question()


func _open_resident_question() -> void:
	if _pending_question == null or _question_prompt_open:
		return
	var current := _pending_question
	var answered: bool = await _answer_npc_question(current)
	if answered and _pending_question == current:
		_set_question_speaker_focus(current, false)
		_pending_questions.erase(current)
		_pending_question = null
		_show_next_resident_question()


func _show_next_resident_question() -> void:
	if _pending_questions.is_empty():
		_pending_question = null
		_question_button.hide()
		return
	_pending_question = _pending_questions[0]
	_set_question_speaker_focus(_pending_question, true)
	_refresh_question_notice()
	if body.size.x > 0.0:
		_question_button.size.x = body.size.x
	_question_button.show()


func _refresh_question_notice() -> void:
	if _pending_question == null or not is_instance_valid(_question_button):
		return
	_question_button.text = SocialContent.question_title(_pending_question.speaker.name) if _compact_field_hud else _question_button_text(_pending_question)
	if _pending_questions.size() > 1 and not _compact_field_hud:
		_question_button.text += "\n" + L.t("day.questions_waiting", {"n": _pending_questions.size() - 1})
	if _compact_field_hud:
		_question_button.custom_minimum_size.y = ACTION_HEIGHT
	_question_button.accessibility_name = _question_button.text
	_question_button.tooltip_text = _question_button.text


func _question_button_text(line: ChatLine) -> String:
	var excerpt := line.text.strip_edges().replace("\n", " ")
	if excerpt.length() > 92:
		excerpt = excerpt.substr(0, 89).strip_edges() + "…"
	return SocialContent.question_title(line.speaker.name) + "\n«" + excerpt + "»"


func _set_question_speaker_focus(line: ChatLine, focused: bool) -> void:
	if line == null or line.speaker == null or not is_instance_valid(line.speaker) or not is_instance_valid(Nav.village):
		return
	var figure: VillagerFigure = Nav.village.crowd.figures.get(line.speaker.id)
	if is_instance_valid(figure):
		figure.set_highlight(focused)


func _answer_npc_question(line: ChatLine) -> bool:
	if not is_inside_tree() or m == null or line.speaker == null or m.phase != Match.Phase.DAY:
		return false
	_question_prompt_open = true
	Game.hold(&"dialog")
	# после утраты — свои ответы: оправдаться, извиниться, промолчать (TASK-010)
	var quick := L.arr("react.answers") if line.question_kind == "grief" else SocialContent.question_answers(line.question_kind)
	var prompt := SocialContent.question_title(line.speaker.name) + "\n" + line.text
	var answer := await TextSheet.ask(self, prompt, quick)
	Game.release(&"dialog")
	_question_prompt_open = false
	if answer.is_empty() or not is_inside_tree() or m == null or m.phase != Match.Phase.DAY:
		return false
	line.question_answered = true
	var answer_kind := quick.find(answer)
	emit_intent(Intent.QUESTION_REPLY, {"id": line.speaker.id, "kind": line.question_kind,
		"answer": answer, "answer_kind": answer_kind})
	return true


func _refresh_diary_badge() -> void:
	if not is_instance_valid(diary_button) or m == null:
		return
	var timeline := DiarySheet.events(m)
	var pending := timeline.filter(func(row: Dictionary) -> bool: return not Save.diary_read_events.has(String(row.id)))
	var unread := not pending.is_empty() if not timeline.is_empty() else DiarySheet.signature(m, director) != Save.diary_seen_signature
	diary_button.text = L.t("day.diary") + (" •" if unread else "")
	if is_instance_valid(_diary_dot):
		_diary_dot.visible = unread
	var announcement := ""
	for entry: Dictionary in pending:
		var id := String(entry.id)
		if _announced_events.has(id):
			continue
		_announced_events[id] = true
		if _diary_badge_ready and int(entry.day) == m.day and announcement.is_empty():
			announcement = String(entry.caption)
	_diary_badge_ready = true
	if not announcement.is_empty() and m.player().alive and self == Nav.host.current:
		Nav.toast(L.t("diary.updates") + " · " + announcement, 3.2, 1)


func open_journal() -> void:
	Sfx.play(&"page", 1.0, -4.0, &"UI")
	JournalSheet.open(self, m.chat)


func open_diary() -> DiarySheet:
	_reading_lesson_done()
	Sfx.play(&"page", 0.94, -4.0, &"UI")
	var sheet := DiarySheet.open(self, m, director)
	_refresh_diary_badge()
	return sheet


func _reading_lesson_done() -> void:
	if not Nav.chapter_guides() or Save.hint_seen("guide_journal") or not Save.hint_seen("guide_contact"):
		return
	Save.mark_hint("guide_journal")
	if Save.hint_seen("guide_supplies") or _available_lesson_job() < 0:
		_show_diary_lesson()


## Экстренный сбор: удар в колокол днём. Спросить, точно ли — он один на партию.
func _meeting_flow() -> void:
	var i: int = await ActionSheet.ask(self, L.t("day.bell_ask"),
		PackedStringArray([L.t("day.bell_do")]))
	if i == 0:
		emit_intent(Intent.MEETING)


func _update_journal() -> void:
	if not is_instance_valid(journal_button):
		return
	journal_button.text = L.t("day.journal_n", {"n": m.chat.size()})


func _write_flow() -> void:
	var t: String = await TextSheet.ask(self, L.t("day.say_aloud"), Phrases.quick_for(m))
	if not t.is_empty():
		emit_intent(Intent.SAY, {"text": t})


func _defend() -> void:
	emit_intent(Intent.DEFEND)


## Хозяин места (TASK-021): один вопрос в день. Ответ — в чат, его видят все.
func npc_actions(id: String = "") -> void:
	if id.is_empty():
		id = m.npc_id
	if id.is_empty() or director == null:
		return
	var topics := Npc.topics(id)
	var opts := PackedStringArray()
	for t: String in topics:
		opts.append(L.t("npc.%s.q_%s" % [id, t]))
	var i: int = await ActionSheet.ask(self, Npc.display_name(id), opts)
	if i < 0 or i >= topics.size() or not is_instance_valid(self):
		return
	if topics[i] == "book":
		VouchSheet.open(self, m, director)      # книга у ворот: смотреть можно всегда, вопрос не тратится
		return
	if topics[i] == "list" and m.train_on:
		TrainSheet.open(self, m, director)      # список на поезд (TASK-033)
		return
	if int(m.npc_asked.get(id, 0)) == m.day:
		Nav.toast(L.t("npc.busy", {"name": Npc.display_name(id)}))
		return
	var answer := director.npc_answer(topics[i], id)
	if not answer.is_empty():
		m.post(ChatLine.say(m.player(), opts[i]))
		m.post(Director.npc_line(id, answer))


func person_actions(v: Villager) -> void:
	var ev := director.evidence_text(v) if director != null else ""
	var head := v.name
	head += "\n" + SocialContent.person_title(v)
	var crowd := Nav.village.crowd
	var job := int(crowd.at_job.get(v.id, -1))
	var figure := crowd.figures.get(v.id) as VillagerFigure
	if job >= 0 and job < m.jobs.size() and figure != null:
		var status := "job.npc_working" if figure.working else "job.npc_heading"
		head += "\n" + L.t(status, {"job": m.jobs[job].title})
	var state := m.feelings.status_text(v)     # что с человеком сейчас: словами, без цифр (TASK-009)
	if not state.is_empty():
		head += "\n" + state
	if not ev.is_empty():
		head += "\n" + ev
	var opts := PackedStringArray([
		L.t("day.p_accuse", {"who": v}),
		L.t("day.p_invite"),
		L.t("day.p_ask"),
	])
	var me := m.player()
	var elder := me.role == Match.Role.ELDER and not me.role_used
	if elder:
		opts.append(L.t("day.p_elder", {"who": v}))
	var promise_index := opts.size()
	opts.append(L.t("day.p_promise"))
	var comfort_index := -1
	if v.grief_days > 0 and not v.grief_comforted and m.get_villager(v.grief_for) != null:
		comfort_index = opts.size()
		opts.append(SocialContent.mourning_action())
	var send_index := -1
	if m.plant_chapter == "a1c3" and not m.send_used:       # «Прощание»: лодка за реку, одна за главу (TASK-020)
		send_index = opts.size()
		opts.append(L.t("day.p_send"))
	var train_index := -1
	if m.train_on:                                            # «Последний поезд»: список (TASK-033)
		train_index = opts.size()
		opts.append(L.t("day.p_list_strike" if m.on_train(v.id) else "day.p_list_write"))
	var vouch_index := -1
	if m.vouch_on and m.vouch_day != m.day:                  # «Ворота»: вписать имя в книгу (TASK-026)
		vouch_index = opts.size()
		opts.append(L.t("day.p_vouch"))
	var personal_index := -1
	if v.story_step < 2:
		personal_index = opts.size()
		opts.append(SocialContent.narrative_ui("personal"))
	var legend_index := opts.size()
	opts.append(L.t("legend.btn"))
	opts.append(L.t("day.p_gesture"))        # то же, что долгое нажатие на жителя
	var i: int = await ActionSheet.ask(self, head, opts)
	if i == opts.size() - 1:
		gesture_actions(v)
		return
	if i == legend_index:
		marks_legend()
		return
	if personal_index >= 0 and i == personal_index:
		_personal_talk(v)
		return
	if i == comfort_index and comfort_index >= 0:
		_mourning_actions(v)
		return
	if i == promise_index:
		promise_actions(v)
		return
	if i == train_index and train_index >= 0:
		if not TrainSheet.apply(m, director, "strike" if m.on_train(v.id) else "write", v):
			Nav.toast(L.t("list.cant"))
		return
	if i == vouch_index and vouch_index >= 0:
		VouchSheet.confirm(self, m, director, v)
		return
	if i == send_index and send_index >= 0:
		var yes: int = await ActionSheet.ask(self, L.t("day.send_ask", {"who": v}), PackedStringArray([L.t("day.send_yes")]))
		if yes == 0:
			emit_intent(Intent.SEND_AWAY, {"id": v.id})
		return
	match i:
		0: emit_intent(Intent.ACCUSE, {"id": v.id})
		1: _pick_house_for(v)
		2: emit_intent(Intent.ASK, {"id": v.id})
		3: emit_intent(Intent.ELDER, {"id": v.id})


func _mourning_actions(v: Villager) -> void:
	var lost := m.get_villager(v.grief_for)
	if lost == null or v.grief_comforted:
		return
	var options := SocialContent.mourning_options(v, lost)
	var choice: int = await ActionSheet.ask(self, SocialContent.mourning_title(v), options)
	if choice >= 0 and is_inside_tree() and m != null and m.phase == Match.Phase.DAY:
		emit_intent(Intent.COMFORT_MOURNER, {"id": v.id, "choice": choice})


func _personal_talk(v: Villager) -> void:
	if self != Nav.host.current or not v.alive:
		return
	if is_instance_valid(_fog_contact) and is_instance_valid(_guide_target):
		_guide_target.set_highlight(false)
	var text := v.name + "\n" + SocialContent.person_title(v) + "\n\n"
	if v.personal_day == m.day:
		text += SocialContent.narrative_ui("later")
		await ActionSheet.ask(self, text, PackedStringArray())
		return
	text += SocialContent.personal_chapter(v, mini(v.story_step + 1, 2))
	var testimony := Guests.fog_testimony(m.chapter_id, v)
	if not testimony.is_empty():
		text += "\n\n" + testimony
	var bond := SocialContent.bond_text(v, m)
	if not bond.is_empty():
		text += "\n\n" + bond
	var choice: int = await ActionSheet.ask(self, text, PackedStringArray([SocialContent.narrative_ui("listen"), SocialContent.narrative_ui("doubt")]))
	if choice >= 0:
		emit_intent(Intent.PERSONAL_TALK, {"id": v.id, "choice": choice})


## Обещание жителю (TASK-004): из карточки, отдельной кнопки на экране нет.
func promise_actions(v: Villager) -> void:
	var kinds := ["open", "come"]
	var opts := PackedStringArray()
	for k: String in kinds:
		opts.append(L.t("day.promise_" + k, {"who": v}))
	var i: int = await ActionSheet.ask(self, L.t("day.promise_title", {"who": v}), opts)
	if i >= 0:
		emit_intent(Intent.PROMISE, {"id": v.id, "kind": kinds[i]})


## Долгое нажатие на жителя: жест без слов — показать пальцем, «верю», «не верю».
func gesture_actions(v: Villager) -> void:
	var kinds := ["point", "trust", "distrust"]
	var opts := PackedStringArray()
	for k: String in kinds:
		opts.append(L.t("gest." + k))
	var i: int = await ActionSheet.ask(self, L.t("gest.title", {"who": v}), opts)
	if i >= 0:
		emit_intent(Intent.GESTURE, {"kind": kinds[i], "id": v.id})


## Игрок-упырь у дела, где сегодня уже работали: поработать по-настоящему или испортить сделанное.
func job_actions(ji: int) -> void:
	var j: JobDef = m.jobs[ji]
	var opts := PackedStringArray([L.t("day.work", {"job": j.title})])
	opts.append(L.t("day.spoil", {"place": j.place}))
	var i: int = await ActionSheet.ask(self, j.title, opts)
	if i >= 0:
		emit_intent(Intent.WORK, {"ji": ji, "sab": i == 1})


func _accuse_flow() -> void:
	var v := await _pick_person(L.t("day.who_accuse"))
	if v != null:
		emit_intent(Intent.ACCUSE, {"id": v.id})


func _invite_flow() -> void:
	var v := await _pick_person(L.t("day.who_invite"))
	if v != null:
		_pick_house_for(v)


func _pick_house_for(v: Villager) -> void:
	var h: int = await ActionSheet.ask(self, L.t("day.where_with", {"who": v}), m.houses)
	if h >= 0:
		emit_intent(Intent.INVITE, {"id": v.id, "house": h})


func _pick_person(question: String) -> Villager:
	var list := m.alive_bots()
	var names := PackedStringArray()
	for v: Villager in list:
		names.append(v.name)
	var i: int = await ActionSheet.ask(self, question, names)
	return list[i] if i >= 0 else null


func ambience() -> StringName:
	return &"amb_day"


## Днём играет светлая тема; на голосовании тишина, ночью тревожная.
func music() -> StringName:
	return Sfx.stage_music(&"day")


## Что значат значки над жителями. Сверху — что посёлок знает про тебя самого.
func marks_legend() -> void:
	var me := m.player()
	var ev := director.evidence_text(me) if director != null else ""
	var lines: Array = []
	lines.append(["info", L.t("legend.mine", {"list": ev}) if not ev.is_empty() else L.t("legend.none")])
	lines.append(["mark_eye", L.t("legend.eye")])
	for b: String in ["street", "liar", "death", "fake", "sabotage", "tunnel"]:
		lines.append(["mark_" + b, L.t("legend." + b)])
	lines.append(["mark_pact", L.t("legend.pact")])
	InfoSheet.open(self, lines)
