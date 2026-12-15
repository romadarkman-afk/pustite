class_name DiarySheet
extends Control
## Дневник улик (задача 34): всё, что посёлок знает о каждом жителе, в одном месте.
## Где ночевал каждую ночь и что говорил днём, улики, кто кем назвался, что показали рисунки
## старожила (если старожил — ты). Открывается кнопкой «Дневник» днём и на голосовании.

var list: VBoxContainer
var _scroll: TouchScroll
var cards: Dictionary[int, Control] = {}     ## для самотестов: карточка жителя по id
var _closed := false
var _hold_key: StringName
var _pending_signature := ""
var _read_complete := false


static func open(parent: Control, m: Match, d: Director) -> DiarySheet:
	var s := DiarySheet.new()
	parent.add_child(s)
	s._build(m, d)
	return s


## Только вступления уже достигнутых глав. Будущие главы не раскрываются.
static func story_lines(m: Match) -> PackedStringArray:
	var out := PackedStringArray()
	var current := Campaign.ORDER.find(m.chapter_id)
	if current < 0:
		return out
	_append_seen_deck(out, "prologue")
	for i in range(current + 1):
		var id := Campaign.ORDER[i]
		if i != current and not Save.campaign_stars.has(id):
			continue
		if id.ends_with("c1"):
			_append_seen_deck(out, "act%d_intro" % int(id.substr(1, 1)))
		out.append(L.t("camp.%s.title" % id))
		out.append(L.t("camp.%s.beat1" % id))
		out.append(L.t("camp.%s.beat2" % id))
		_append_seen_deck(out, id + "_intro")
		if i < current:
			_append_seen_deck(out, id + "_win")
	return out


static func _append_seen_deck(out: PackedStringArray, id: String) -> void:
	if not Slides.seen(id):
		return
	for panel: Dictionary in Slides.panels(id):
		for line: Dictionary in panel.get("lines", []):
			var text := Slides.text(String(line.get("key", "")))
			if not text.is_empty():
				out.append(text)


## Сравниваем только информацию, доступную игроку, не скрытые роли.
static func signature(m: Match, d: Director) -> String:
	var parts := story_lines(m)
	for v: Villager in m.villagers:
		if not v.is_player:
			parts.append(v.name)
			parts.append_array(facts(m, d, v))
	for clue in m.clues.shown():
		parts.append(str(clue))
	return "\n".join(parts)


static func story_heading() -> String:
	var titles := {"ru": "История кампании", "en": "Campaign story", "de": "Geschichte der Kampagne",
		"fr": "Histoire de la campagne", "es": "Historia de la campaña", "pt": "História da campanha",
		"tr": "Seferin hikâyesi", "hi": "अभियान की कहानी", "vi": "Câu chuyện chiến dịch", "zh": "战役故事"}
	return String(titles.get(L.code, titles.en))


static func purpose_text() -> String:
	var copy := {
		"ru": "История кампании и сводка того, что известно о жителях. Улики можно сравнить в отдельной тетради.",
		"en": "Campaign story and a summary of what is known about residents. Compare clues in the separate cluebook.",
		"de": "Geschichte der Kampagne und bekannte Informationen über die Bewohner. Hinweise kannst du im separaten Buch vergleichen.",
		"fr": "Histoire de la campagne et résumé des faits connus sur les habitants. Les indices se comparent dans le carnet séparé.",
		"es": "Historia de la campaña y resumen de lo que se sabe de los habitantes. Compara pistas en el cuaderno aparte.",
		"pt": "História da campanha e resumo do que se sabe sobre os moradores. Compare pistas no caderno separado.",
		"tr": "Seferin hikâyesi ve köylüler hakkında bilinenlerin özeti. İpuçlarını ayrı kanıt defterinde karşılaştır.",
		"hi": "अभियान की कहानी और ग्रामीणों के बारे में ज्ञात बातों का सार। सुरागों की तुलना अलग सुराग-पुस्तिका में करें।",
		"vi": "Câu chuyện chiến dịch và tóm tắt thông tin về dân làng. So sánh manh mối trong sổ riêng.",
		"zh": "战役故事与村民已知信息摘要。线索可在独立的线索册中对照。"
	}
	return String(copy.get(L.code, copy.en))


## Новые решения переводим в понятные записи для русской версии.
static func campaign_decision_text(kind: String, v: Villager, chapter_number: int) -> String:
	if L.code != "ru":
		return ""
	var texts := {
		"crossroads_trust": "Глава {n}: дана поддержка {who.dat}.",
		"crossroads_refuse": "Глава {n}: поддержка {who.dat} не обещана.",
		"reckoning_confront": "Глава {n}: после ночного отказа доверие к {who.dat} утрачено.",
		"reckoning_forgive": "Глава {n}: после ночного отказа решено выслушать {who.acc}.",
		"kept_response_thank": "Глава {n}: {who} {who:открыл|открыла|открыли} дверь, в ответ прозвучала благодарность.",
		"kept_response_doubt": "Глава {n}: {who} {who:открыл|открыла|открыли} дверь, но доверие осталось под вопросом."
	}
	if not texts.has(kind):
		return ""
	return L.fill(String(texts[kind]), {"who": v, "n": chapter_number})


## Строки о жителе — чистые данные, их проверяет самотест.
static func facts(m: Match, d: Director, v: Villager) -> PackedStringArray:
	var out := PackedStringArray()
	if not v.is_player and v.story_id >= 0:
		out.append(SocialContent.person_title(v))
		out.append(SocialContent.story(v.story_id, v))
		var current_chapter := Campaign.ORDER.find(m.chapter_id)
		if current_chapter >= 0:
			var count := 0
			var memories := Save.memory_of(v.story_id)
			memories.reverse()
			for rec: Dictionary in memories:
				var rec_chapter := Campaign.ORDER.find(String(rec.get("ch", "")))
				var key := "book.mem_" + String(rec.get("kind", ""))
				if rec_chapter >= 0 and rec_chapter < current_chapter:
					var decision := campaign_decision_text(String(rec.get("kind", "")), v, rec_chapter + 1)
					if not decision.is_empty():
						out.append(decision)
					elif L.has(key):
						out.append(L.t(key, {"who": v, "n": rec_chapter + 1}))
					else:
						continue
					count += 1
					if count >= 3:
						break
		for step in range(1, v.story_step + 1):
			out.append(SocialContent.personal_chapter(v, step))
		var bond := SocialContent.bond_text(v, m)
		if not bond.is_empty():
			out.append(bond)
	if not v.alive:
		if v.exiled:
			out.append(L.t("diary.exiled", {"who": v, "n": v.exiled_day}))
		else:
			for rec: Dictionary in m.history:
				if (rec.dead as Array).has(v.id):
					out.append(L.t("diary.died", {"who": v, "n": int(rec.day)}))
	var nights := PackedStringArray()
	for rec: Dictionary in m.history:
		var where: Dictionary = rec.where
		if not where.has(v.id):
			continue
		var h: int = where[v.id]
		var said: int = (rec.said as Dictionary).get(v.id, -1)
		var t := L.t("diary.night", {"n": int(rec.day), "where": L.t("diary.street") if h < 0 else m.house_name(h)})
		if h < 0 and not (rec.dead as Array).has(v.id):
			t += " " + L.t("diary.street_return_note")
		if said >= 0 and said != h:
			t += L.t("diary.said", {"who": v, "house": m.house_name(said)})
		nights.append(t)
	if not nights.is_empty():
		out.append(L.t("diary.nights", {"list": L.t("ev.sep").join(nights)}))
	for inspection: Dictionary in m.door_inspections:
		if int(inspection.get("villager", -1)) == v.id or String(inspection.get("name", "")) == v.name:
			out.append(SocialContent.door_record(int(inspection.get("day", 0)), StringName(inspection.get("tell", "ordinary"))))
	if v.alive and v.announced_house >= 0:
		out.append(L.t("diary.today", {"house": m.house_name(v.announced_house)}))
	var ev := d.evidence_text(v) if d != null else ""
	if not ev.is_empty():
		out.append(L.t("diary.evidence", {"ev": ev}))
	if m.claims.has(v.id):
		out.append(L.t("diary.own_claim", {"text": L.gram().cap(m.claims[v.id])}))
	# что сказали про него другие: «Захар назвал себя старожилом: Тимур — упырь»
	for vid: int in m.claims:
		var who := m.get_villager(vid)
		if who != v and m.claim_elder.has(vid) and m.claim_about.get(vid, -1) == v.id:
			out.append(L.t("diary.claim", {"who": who, "text": m.claims[vid]}))
	# обещания (TASK-004): кто кому что обещал и чем кончилось
	for p: Dictionary in m.promises:
		if int(p.by) != v.id and int(p.to) != v.id:
			continue
		var other := m.get_villager(int(p.to) if int(p.by) == v.id else int(p.by))
		var state := String(p.state) if String(p.state) != "" else "open"
		out.append(L.t("diary.promise_%s_%s" % ["by" if int(p.by) == v.id else "to", String(p.kind)],
			{"who": other, "me": v, "n": int(p.day)}) + " " + L.t("diary.promise_state_" + state))
	if m.player_seen.has(v.id):
		out.append(L.t("diary.seen_upyr" if m.player_seen[v.id] == 1 else "diary.seen_human"))
	if out.is_empty():
		out.append(L.t("diary.nothing"))
	return out


func _build(m: Match, d: Director) -> void:
	Diag.step("дневник: открыт")
	_pending_signature = signature(m, d)
	_hold_key = StringName("diary_%d" % get_instance_id())
	Game.hold(_hold_key)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	add_child(dim)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.offset_left = -3000
	dim.offset_top = -3000
	dim.offset_right = 3000
	dim.offset_bottom = 3000
	dim.gui_input.connect(func(e: InputEvent) -> void:
		if (e is InputEventMouseButton and e.pressed) or (e is InputEventScreenTouch and e.pressed):
			close())
	var host := get_parent() as Control
	var sheet := W.panel(&"Sheet")
	sheet.name = "DiaryPanel"
	sheet.custom_minimum_size.y = host.size.y * 0.72
	add_child(sheet)
	sheet.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	sheet.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var box := W.vbox(10)
	sheet.add_child(box)
	box.add_child(W.label(L.t("diary.head"), &"Hint"))
	box.add_child(W.label(purpose_text(), &"Small"))
	if not Save.hint_seen("diary_clues"):
		box.add_child(W.label(L.t("clue.hint"), &"Small"))
		Save.mark_hint("diary_clues")
	# тетрадь улик (TASK-017): записи и противоречия
	var clues_b := W.button(L.t("clue.btn", {"n": m.clues.shown().size()}), &"Ghost")
	clues_b.name = "Clues"
	clues_b.pressed.connect(func() -> void:
		var parent := get_parent() as Control
		close()
		ClueBook.open(parent, m, parent as Screen))
	box.add_child(clues_b)
	box.add_child(W.label(SocialContent.case_title(m.case_id), &"Body"))
	_scroll = TouchScroll.new()
	_scroll.name = "DiaryScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.custom_minimum_size = Vector2(0, maxf(160.0, host.size.y * 0.32))
	list = W.vbox(10)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(list)
	box.add_child(_scroll)
	if m.chapter_id == "a1c2" and d != null and m.player().alive:
		var fog_card := W.panel(&"Page")
		fog_card.name = "FogContacts"
		var notes := W.vbox(6)
		fog_card.add_child(notes)
		notes.add_child(W.label(L.t("camp.a1c2.title"), &"Hint"))
		var contacts := d.fog_contacts()
		if not contacts.is_empty():
			notes.add_child(W.label(L.t("fog.witnesses") + " · " + L.t("list.sep").join(contacts), &"Body"))
		notes.add_child(W.label(L.t("fog.teach"), &"Small"))
		list.add_child(fog_card)
	var story := story_lines(m)
	if not story.is_empty():
		var history_card := W.panel(&"Page")
		history_card.name = "CampaignStory"
		var history_box := W.vbox(5)
		history_box.add_child(W.label(story_heading(), &"Speaker"))
		for line: String in story:
			history_box.add_child(W.label(line, &"Small"))
		history_card.add_child(history_box)
		list.add_child(history_card)
	# сначала живые (подозрительные выше), потом ушедшие
	var people: Array[Villager] = []
	for v: Villager in m.villagers:
		if not v.is_player:
			people.append(v)
	people.sort_custom(func(a: Villager, b: Villager) -> bool:
		if a.alive != b.alive:
			return a.alive
		return (d.susp(a.id) if d != null else 0.0) > (d.susp(b.id) if d != null else 0.0))
	for v: Villager in people:
		var card := W.panel(&"Card")
		var col := W.vbox(4)
		var head := W.label(v.name if v.alive else L.t("diary.gone", {"who": v}), &"Body")
		if not v.alive:
			head.modulate.a = 0.6
		col.add_child(head)
		for f: String in facts(m, d, v):
			col.add_child(W.label(f, &"Small"))
		card.add_child(col)
		list.add_child(card)
		cards[v.id] = card
	var close_b := W.button(L.t("ui.close"), &"Ghost")
	close_b.name = "DiaryClose"
	close_b.pressed.connect(close)
	box.add_child(close_b)
	call_deferred("_watch_diary_scroll")


func _watch_diary_scroll() -> void:
	if not is_instance_valid(_scroll):
		return
	var bar := _scroll.get_v_scroll_bar()
	if not bar.value_changed.is_connected(_check_read_complete):
		bar.value_changed.connect(_check_read_complete)
	_check_read_complete()


func _check_read_complete(_value: float = -1.0) -> void:
	if _read_complete or not is_instance_valid(_scroll):
		return
	var bar := _scroll.get_v_scroll_bar()
	var bottom := maxf(0.0, bar.max_value - bar.page)
	if bar.max_value <= bar.page + 1.0 or float(_scroll.scroll_vertical) >= bottom - 2.0:
		_read_complete = true
		set_process(false)
		Game.diary_seen_signature = _pending_signature
		if Save.diary_seen_signature != _pending_signature:
			Save.diary_seen_signature = _pending_signature
			Save.flush()
		var parent := get_parent()
		if parent is DayScreen:
			(parent as DayScreen)._refresh_diary_badge()


func close() -> void:
	if _closed:
		return
	_check_read_complete()
	_closed = true
	Game.release(_hold_key)
	Diag.step("дневник: закрыт")
	queue_free()


func _exit_tree() -> void:
	if not _closed and _hold_key != &"":
		_closed = true
		Game.release(_hold_key)
