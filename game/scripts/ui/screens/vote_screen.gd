class_name VoteScreen
extends Screen

var picked: int = -1
var result_shown := false
var _rows: Array[Button] = []


func screen_id() -> String:
	return "vote"


func field_ratio() -> float:
	return 0.70


func field_height(h: float) -> float:
	# Длинный список жителей прокручивается. Нижняя часть площади остаётся читаемой.
	var minimum := minf(h * 0.31, size.x * 0.46)
	return maxf(field_after_content(h), minimum)


func title() -> String:
	return L.t("vote.title")


func mood() -> Vector2:
	return Vector2(0.35, 0.5)


func build() -> void:
	body.minimum_size_changed.connect(_fit_field_spacer)
	if m.meeting_by >= 0:
		var caller := m.get_villager(m.meeting_by)
		body.add_child(W.label(L.t("vote.bell_you") if caller.is_player else L.t("vote.bell", {"who": caller}), &"Hint"))
	body.add_child(W.label(L.t("vote.ask"), &"Small"))
	if m.trust_on:
		# доверие группы (TASK-030): лицами, без цифры — сколько смотрят на тебя, сколько отвернулись
		var faces := TrustFaces.new()
		faces.trust = m.trust
		body.add_child(faces)
		if m.trust_mute_day == m.day:
			var mute := W.label(L.t("vote.trust_mute"), &"Hint")
			mute.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.add_child(mute)
	var diary := W.button(L.t("day.diary"), &"Quick")
	diary.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	diary.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	diary.pressed.connect(func() -> void: DiarySheet.open(self, m, director))
	body.add_child(diary)
	if m.player().alive and m.player().role == Match.Role.HEADMAN:
		body.add_child(W.label(L.t("vote.headman"), &"Small"))
	var candidates := m.alive_bots()
	if not m.player().alive or candidates.is_empty():
		body.add_child(W.label(L.t("vote.dead" if not m.player().alive else "vote.none"), &"Small"))
		var watch := W.button(L.t("vote.watch"))
		watch.pressed.connect(func() -> void: commit(Intent.VOTE, {"id": -1}))
		footer.add_child(watch)
		return

	var list := GridContainer.new()
	list.columns = 2
	list.add_theme_constant_override("h_separation", 6)
	list.add_theme_constant_override("v_separation", 6)
	for v: Villager in candidates:
		var b := W.wrap(W.button(v.name, &"Row", 48))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.name = "Candidate_%d" % v.id
		var vid := v.id
		b.pressed.connect(func() -> void: _select(vid, b))
		_rows.append(b)
		list.add_child(b)
	body.add_child(list)

	var go := W.button(L.t("vote.select_first"))
	go.add_theme_color_override("font_disabled_color", Color("eee1c9"))
	go.disabled = true
	go.pressed.connect(func() -> void:
		if is_instance_valid(_chapter_strip):
			Save.mark_hint("guide_vote")
			clear_chapter_strip()
		commit(Intent.VOTE, {"id": picked}))
	footer.add_child(go)
	set_meta("go", go)
	_fit_field_spacer.call_deferred()


func start_lesson() -> void:
	if self == Nav.host.current and not _rows.is_empty():
		show_chapter_strip("vote", "guide.ballot.short", _rows)


func _select(vid: int, b: Button) -> void:
	picked = vid
	for r: Button in _rows:
		r.theme_type_variation = &"RowOn" if r == b else &"Row"
	var confirm := get_meta("go") as Button
	confirm.text = L.t("vote.go")
	confirm.disabled = false
	if is_instance_valid(_chapter_strip):
		show_chapter_strip("vote", "guide.ballot.confirm", [confirm])


## Nav вызывает с итогом голосования.
func show_result(tally: Dictionary[int, int], exiled: Villager) -> void:
	if footer.get_parent() != chrome:
		footer.reparent(chrome, false)
	W.clear(body)
	W.clear(footer)
	var head_text := L.t("vote.none")
	if exiled != null:
		head_text = L.t("vote.gone_you") if exiled.is_player else L.t("vote.gone", {"who": exiled})
	var head := W.label(head_text, &"Title")
	head.add_theme_font_size_override("font_size", ThemeFactory.fs(44))
	body.add_child(head)
	Juice.haptic(Juice.Haptic.DEATH)
	Sfx.play(&"exile")
	if exiled != null:
		body.add_child(exile_card(exiled, tally))

	var total := 0
	for k: int in tally:
		total += tally[k]
	# полоса голосов не шире экрана: на узком телефоне 560 единиц распирают всё тело экрана
	var full_w := minf(560.0, maxf(160.0, (scroll.size.x if scroll.size.x > 0.0 else Nav.host.size.x) - 4.0))
	var order: Array[int] = []
	order.assign(tally.keys())
	order.sort_custom(func(a: int, b: int) -> bool: return tally[a] > tally[b])
	for vid: int in order:
		var v := m.get_villager(vid)
		var row := W.vbox(4)
		row.add_child(W.label(L.t("vote.row", {"who": v.name, "n": tally[vid]}), &"Body"))
		var bar := ColorRect.new()
		bar.color = ThemeFactory.BLOOD if v == exiled else ThemeFactory.EDGE
		bar.custom_minimum_size = Vector2(0, 8)
		bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		row.add_child(bar)
		body.add_child(row)
		var target_w := full_w * tally[vid] / maxf(1.0, float(total))
		if Juice.instant:
			bar.custom_minimum_size.x = target_w
		else:
			Juice.tween().tween_property(bar, "custom_minimum_size:x", target_w, 0.5)
		await Juice.wait(0.12)

	body.add_child(people_strip())
	var gone := exiled != null and exiled.is_player
	var next := W.button(L.t("mo.watch") if gone else L.t("vote.night"))
	next.pressed.connect(func() -> void: commit(Intent.CONTINUE))
	footer.add_child(next)
	if gone and m.humans_alive() > 0 and m.upyri_alive() > 0:
		var stop := W.button(L.t("mo.finish"), &"Ghost")
		stop.name = "SkipToEnd"
		stop.pressed.connect(func() -> void: commit(Intent.SKIP_TO_END))
		footer.add_child(stop)
	_locked = false
	result_shown = true


## Изгнание (Task 55): человек уходит в лес. Кем он был — посёлок узнает только в конце.
func exile_card(v: Villager, tally: Dictionary = {}) -> PanelContainer:
	var card := W.panel(&"Sheet")
	var row := W.hbox(14)
	card.add_child(row)
	var box := W.vbox(6)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if v.is_player:
		card.name = "YouExiled"
		row.add_child(W.portrait(v, Vector2(70, 128), Color(0.55, 0.58, 0.66)))
		var t := W.label(L.t("vote.you_exiled"), &"Speaker")
		t.add_theme_color_override("font_color", ThemeFactory.BLOOD)
		box.add_child(t)
		box.add_child(W.label(L.t("vote.you_exiled_text"), &"Small"))
		var reasons := _exile_reasons(v, tally)
		for i in range(reasons.size()):
			var why := W.label(reasons[i], &"Small")
			why.name = "ExileWhy%d" % (i + 1)
			box.add_child(why)
		box.add_child(W.label(L.t("mo.without_you", {"n": m.alive().size(), "u": m.upyri_alive()}), &"Hint"))
	else:
		card.name = "ExileFate"
		row.add_child(W.portrait(v, Vector2(70, 128), Color(0.62, 0.68, 0.78)))
		box.add_child(W.label(v.name, &"Speaker"))
		box.add_child(W.label(L.t("vote.exile_walk", {"who": v}), &"Small"))
		if not v.last_words.is_empty():
			var w := W.label("«%s»" % v.last_words, &"Tale")
			w.name = "LastWords"
			box.add_child(w)
		box.add_child(W.label(L.t("vote.exile_unknown", {"who": v}), &"Hint"))
	row.add_child(box)
	return card


## Почему изгнали игрока (отзыв тестера 0.65: «выгнали, а я не поняла почему»): кто голосовал против
## и что посёлок про него знал. Без улик честно сказано, что голосовали по недоверию.
func _exile_reasons(v: Villager, tally: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	var voters: Array[Villager] = []
	if not m.vote_log.is_empty() and int(m.vote_log[-1].day) == m.day:
		var cast: Dictionary = m.vote_log[-1].votes
		for voter_id: Variant in cast:
			if int(cast[voter_id]) == v.id and int(voter_id) != v.id:
				var voter := m.get_villager(int(voter_id))
				if voter != null:
					voters.append(voter)
	var total := 0
	for k: Variant in tally:
		total += int(tally[k])
	if not voters.is_empty() and total > 0:
		out.append(L.t("vote.you_votes", {"n": int(tally.get(v.id, voters.size())), "total": total, "list": voters}))
	var known := director.evidence_text(v) if director != null else ""
	out.append(L.t("vote.you_why", {"list": known}) if not known.is_empty() else L.t("vote.you_why_none"))
	return out


func ambience() -> StringName:
	return &"amb_day"


func music() -> StringName:
	return &""
