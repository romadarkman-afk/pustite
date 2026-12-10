class_name HowToArt
extends Control
## Картинка для «Как играть»: те же фигурки, дома, обереги и значки, что в игре.
## kind: day, night, door, talisman, marks, jobs, events, roles, campaign.

const CHARMS: PackedStringArray = ["talisman", "talisman_cracked", "talisman_broken"]

var kind: String = "day"
var figures: Array[VillagerFigure] = []
var _glyphs: Array[Glyph] = []
var _font: Font
var _book: LookBook
var _t := 0.0
var _ground: Texture2D
var _seasonal_ground := false
var _building: Texture2D


func setup(k: String) -> void:
	kind = k
	_font = ThemeFactory.font_bold()
	_book = L.looks()
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	resized.connect(_layout)


func _ready() -> void:
	var key := "ground"
	match kind:
		"jobs": key = "ground_mill"
		"roles", "campaign": key = "ground_station"
		"talisman", "events": key = "ground_monastery"
	var photo := VillageView.ground_photo_path(key)
	# Для монастыря и станции справка должна брать сезонный фон игрового поля.
	# Старый статичный jpg оставляем только запасным вариантом.
	var seasonal := "res://assets/village/realistic/%s_%s.png" % [key, "night" if _is_night() else "day"]
	if ResourceLoader.exists(seasonal):
		photo = seasonal
		_seasonal_ground = true
	if photo.is_empty() or not ResourceLoader.exists(photo):
		photo = "res://assets/village/realistic/%s_day.jpg" % key
	if not ResourceLoader.exists(photo):
		photo = "res://assets/village/realistic/photo/%s.webp" % key
	if not ResourceLoader.exists(photo):
		photo = "res://assets/village/realistic/photo/ground.webp"
	_ground = load(photo) as Texture2D
	match kind:
		# Справка должна показывать тот же взрослый масштаб двери, что и поле.
		# Старые house_day/house_night заметно уменьшали проём рядом с жителями.
		"day":
			var day_path := "res://assets/village/realistic/proportions/house_scaled_day.png"
			_building = load(day_path if ResourceLoader.exists(day_path) else "res://assets/village/realistic/house_day.png") as Texture2D
		"night", "talisman":
			var night_path := "res://assets/village/realistic/proportions/house_scaled_night.png"
			_building = load(night_path if ResourceLoader.exists(night_path) else "res://assets/village/realistic/house_night.png") as Texture2D
		"door": _building = load("res://assets/ui/door_closed.png") as Texture2D
	_build()
	_layout()


func _is_night() -> bool:
	return kind in ["night", "door", "talisman", "events"]


func _build() -> void:
	# кто стоит на картинке: номера жителей из L.names(), -1 — игрок с фонарём
	var idx: Array = []
	match kind:
		"day": idx = [9, 1, -1, 0, 8]
		"night": idx = [-1, 2, 5, 11, 10]
		"door": idx = [3, 7]
		"talisman": idx = [-1, 4]
		"marks": idx = [0, 1, 3, 5, 8]
		"jobs": idx = [2, 6, -1]
		"events": idx = [-1, 7]
		"roles": idx = [7, 10, 4]
		"campaign": idx = [0, 5, -1]
	var all := L.names()
	var names: Array = []
	for i: int in idx:
		names.append([L.t("you_name"), true] if i < 0 else [String(all[i % all.size()][0]), false])
	var used := {}
	for n: Array in names:
		var f := VillagerFigure.new()
		f.setup(n[0], _book.for_name(n[0], n[1]), n[1])
		if not bool(n[1]):
			var sprite := VillagerFigure.pick_sprite(f.look, used)
			used[sprite] = true
			f.set_sprite(sprite)
		add_child(f)
		if _is_night():
			f.set_night(0.86)
		figures.append(f)
	match kind:
		"day":
			figures[2].set_highlight(true)
			figures[3].set_marks(3, PackedStringArray(["street"]), false)
		"marks":
			figures[0].set_marks(1, PackedStringArray(["street"]), false)
			figures[1].set_marks(2, PackedStringArray(["liar"]), false)
			figures[2].set_marks(3, PackedStringArray(["death", "fake"]), false)
			figures[3].set_marks(4, PackedStringArray(["sabotage", "tunnel"]), false)
			figures[4].set_marks(0, PackedStringArray(), true)
		"events":
			for g: String in ["fog", "moon", "quiet", "rain"]:
				_add_glyph(g)
		"roles":
			_add_glyph("mark_eye")
			_add_glyph("heal")
			_add_glyph("people")


func _add_glyph(g: String) -> void:
	var gl := Glyph.make(g, 56.0, Glyph.tint(g))
	add_child(gl)
	_glyphs.append(gl)


func _layout() -> void:
	if figures.is_empty():
		return
	var w := size.x
	var h := size.y
	# Учитываем и силуэт, и табличку: в низких карточках голова иначе
	# срезается сверху clip_contents, даже если имя уже помещается снизу.
	var sc := clampf(minf(h / 220.0, w / 420.0), 0.68, 1.12)
	var max_visual_w := 1.0
	var max_visual_h := 1.0
	for f: VillagerFigure in figures:
		var visual := f.body_rect_local().merge(f.label_rect_local())
		max_visual_w = maxf(max_visual_w, visual.size.x)
		max_visual_h = maxf(max_visual_h, visual.size.y)
	# Нижняя граница 0.42 могла превышать доступный размер на узких карточках,
	# из-за чего клиппер обрезал фигуру или подпись. Геометрические границы важнее
	# минимального масштаба: если карточка мала, уменьшаем фигуры до фактического вписывания.
	var fit_w := maxf(0.05, (w - 16.0) / max_visual_w)
	var fit_h := maxf(0.05, (h - 16.0) / max_visual_h)
	sc = minf(sc, minf(fit_w, fit_h))
	for f: VillagerFigure in figures:
		f.scale = Vector2(sc, sc)
	match kind:
		"day":
			for i in range(figures.size()):
				figures[i].position = Vector2(w * (0.14 + 0.18 * i), h * 0.69)
		"night":
			for i in range(figures.size()):
				figures[i].position = Vector2(w * (0.12 + 0.19 * i), h * 0.69)
		"door":
			figures[0].position = Vector2(w * 0.30, h * 0.69)
			figures[1].position = Vector2(w * 0.70, h * 0.69)
		"talisman":
			figures[0].position = Vector2(w * 0.18, h * 0.69)
			figures[1].position = Vector2(w * 0.82, h * 0.69)
		"marks":
			for i in range(figures.size()):
				figures[i].position = Vector2(w * (0.12 + 0.19 * i), h * 0.59)
		"jobs":
			for i in range(figures.size()):
				figures[i].scale = Vector2.ONE * sc * 0.77
				figures[i].position = Vector2(w * (0.17 + 0.33 * i), h * 0.77)
		"events":
			figures[0].position = Vector2(w * 0.20, h * 0.69)
			figures[1].position = Vector2(w * 0.80, h * 0.69)
			for i in range(_glyphs.size()):
				_glyphs[i].size = Vector2(56, 56)
				_glyphs[i].position = Vector2(w * (0.14 + 0.24 * i) - 28.0, h * 0.14)
		"roles":
			for i in range(figures.size()):
				figures[i].position = Vector2(w * (0.20 + 0.30 * i), h * 0.69)
			for i in range(_glyphs.size()):
				_glyphs[i].size = Vector2(44, 44)
				_glyphs[i].position = Vector2(w * (0.20 + 0.30 * i) - 22.0, h * 0.12)
		"campaign":
			for i in range(figures.size()):
				figures[i].position = Vector2(w * (0.20 + 0.30 * i), h * 0.69)
	# Подпись и тело двигаются вместе. В рамке остаётся весь силуэт, не только имя.
	for f: VillagerFigure in figures:
		var visual := f.body_rect_local().merge(f.label_rect_local())
		var visual_start := f.position + visual.position * f.scale
		var visual_end := f.position + visual.end * f.scale
		if visual_start.x < 8.0:
			f.position.x += 8.0 - visual_start.x
		if visual_end.x > w - 8.0:
			f.position.x -= visual_end.x - (w - 8.0)
		if visual_start.y < 8.0:
			f.position.y += 8.0 - visual_start.y
		if visual_end.y > h - 8.0:
			f.position.y -= visual_end.y - (h - 8.0)
	queue_redraw()


func _process(delta: float) -> void:
	_t += delta
	if kind == "door":
		queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	var night := _is_night()
	# Та же карта, что в партии: кадрирование без растягивания.
	if _ground == null:
		draw_rect(Rect2(Vector2.ZERO, size), Color("20252b"))
	else:
		var source := Rect2(Vector2.ZERO, _ground.get_size())
		var target_ratio := w / maxf(h, 1.0)
		var source_ratio := source.size.x / maxf(source.size.y, 1.0)
		if source_ratio > target_ratio:
			var cropped_width := source.size.y * target_ratio
			source.position.x = (source.size.x - cropped_width) * 0.5
			source.size.x = cropped_width
		else:
			var cropped_height := source.size.x / target_ratio
			source.position.y = (source.size.y - cropped_height) * 0.5
			source.size.y = cropped_height
		var grade := Color.WHITE if _seasonal_ground else (Color(0.52, 0.63, 0.83) if night else Color(0.86, 0.87, 0.86))
		draw_texture_rect_region(_ground, Rect2(Vector2.ZERO, size), source, grade)
	var corner := StyleBoxFlat.new()
	corner.bg_color = Color(0, 0, 0, 0)
	corner.border_color = ThemeFactory.EDGE
	corner.set_border_width_all(1)
	corner.set_corner_radius_all(12)
	match kind:
		"day":
			_house(Rect2(w * 0.08, h * 0.30, w * 0.22, h * 0.30))
			_house(Rect2(w * 0.70, h * 0.30, w * 0.22, h * 0.30))
			_speech(Vector2(w * 0.14, maxf(35.0, h * 0.20)), L.t("howto.art_accuse"))
		"night":
			_house(Rect2(w * 0.10, h * 0.28, w * 0.28, h * 0.34))
			_house(Rect2(w * 0.62, h * 0.28, w * 0.28, h * 0.34))
			_draw_night_location()
		"door":
			var door_size := _building.get_size()
			door_size *= minf(w * 0.27 / door_size.x, h * 0.53 / door_size.y)
			draw_texture_rect(_building, Rect2(Vector2((w - door_size.x) * 0.5, h * 0.75 - door_size.y), door_size), false)
			_door_caption(Vector2(w * 0.27, h * 0.20), L.t("howto.art_guest"))
			_door_caption(Vector2(w * 0.73, h * 0.20), L.t("howto.art_host"))
			_speech(Vector2(w * 0.5, h * 0.42), L.t("howto.art_door"))

		"talisman":
			# те же обереги, что у двери в игре: целый, треснувший, расколотый
			_house(Rect2(w * 0.30, h * 0.43, w * 0.40, h * 0.48))
			var charm_size := clampf(h * 0.25, 36.0, 62.0)
			for i in range(3):
				var c := Vector2(w * (0.22 + 0.28 * i), h * 0.24)
				PhotoArt.draw_icon(self, CHARMS[i], c, charm_size)
		"jobs":
			_draw_job_examples()
		"campaign":
			_draw_campaign_track()
	draw_style_box(corner, Rect2(Vector2.ZERO, size))


## Кампания показана по её реальной структуре: сезоны, четыре акта и три главы в каждом.
func _draw_campaign_track() -> void:
	var w := size.x
	var title := "%d глав · %d акта" % [Campaign.ORDER.size(), Campaign.ACTS.size()]
	draw_string(_font, Vector2(0, 18), title, HORIZONTAL_ALIGNMENT_CENTER, w, 14, ThemeFactory.BONE)
	var gap := 5.0
	var card_width := (w - 24.0 - gap * 3.0) / 4.0
	for i in range(Campaign.ACTS.size()):
		var act: Dictionary = Campaign.ACTS[i]
		var chapters: Array = act.get("chapters", [])
		var chapter := Campaign.chapter(String(chapters[0])) if not chapters.is_empty() else {}
		var world: Dictionary = chapter.get("world", {})
		var season := String(world.get("season", "summer"))
		var r := Rect2(12.0 + i * (card_width + gap), 24.0, card_width, 42.0)
		PhotoArt.panel(self, r, &"leather", Color(1.08, 0.93, 0.78))
		var label := L.t("camp.season." + season)
		var label_size := 11
		while label_size > 8 and _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, label_size).x > r.size.x - 6.0:
			label_size -= 1
		draw_string(_font, Vector2(r.position.x, r.position.y + 13.0), label,
			HORIZONTAL_ALIGNMENT_CENTER, r.size.x, label_size, ThemeFactory.BONE)
		var center_y := r.end.y - 8.0
		var span := r.size.x * 0.52
		for chapter_i in range(chapters.size()):
			var x := r.get_center().x + (float(chapter_i) - float(chapters.size() - 1) * 0.5) * span
			draw_circle(Vector2(x, center_y + 1.0), 3.5, Color(0.04, 0.035, 0.03, 0.72))
			draw_circle(Vector2(x, center_y), 2.6, ThemeFactory.LAMP_D)


## Статус вынесен в свободный промежуток над жителями, чтобы не закрывать их силуэты.
func _draw_night_location() -> void:
	var label := L.t("howto.art_street").to_upper()
	var text_w := _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var label_y := maxf(4.0, size.y * 0.28 - 26.0)
	var r := Rect2(size.x * 0.5 - (text_w + 18.0) * 0.5, label_y, text_w + 18.0, 24.0)
	PhotoArt.panel(self, r, &"leather", Color(1.22, 0.88, 0.82))
	draw_string(_font, Vector2(r.position.x + 9.0, r.position.y + 16.0), label,
		HORIZONTAL_ALIGNMENT_LEFT, r.size.x - 18.0, 13, ThemeFactory.BLOOD)


## Образцы тех же указателей, которые появляются на карте.
func _draw_job_examples() -> void:
	var kinds: Array[JobDef.Kind] = [JobDef.Kind.WATER, JobDef.Kind.WOOD, JobDef.Kind.LAMP,
		JobDef.Kind.FISH, JobDef.Kind.TALISMAN, JobDef.Kind.BOX]
	var keys: Array[String] = ["water", "wood", "lamp", "fish", "talisman", "box"]
	var width := minf(154.0, size.x * 0.31)
	for i in range(kinds.size()):
		var center := Vector2(size.x * (float(i % 3) + 0.5) / 3.0, size.y * (0.15 if i < 3 else 0.36))
		var r := Rect2(center - Vector2(width * 0.5, 14.0), Vector2(width, 28.0))
		PhotoArt.panel(self, r, &"wood", Color(1.26, 1.12, 0.98))
		JobLayer.draw_job_icon(self, kinds[i], Vector2(r.position.x + 13.0, center.y))
		var label := L.t("job." + keys[i] + ".title")
		var font_size := 12
		while font_size > 9 and _font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width - 27.0:
			font_size -= 1
		draw_string(_font, Vector2(r.position.x + 25.0, center.y + 4.0), label,
			HORIZONTAL_ALIGNMENT_LEFT, width - 27.0, font_size, ThemeFactory.BONE)


func _house(r: Rect2) -> void:
	var dimensions := _building.get_size()
	dimensions *= minf(r.size.x / dimensions.x, r.size.y * 1.45 / dimensions.y)
	var image_rect := Rect2(Vector2(r.get_center().x - dimensions.x * 0.5, r.end.y - dimensions.y), dimensions)
	draw_texture_rect(_building, image_rect, false)


func _speech(anchor: Vector2, text: String) -> void:
	var tw := minf(size.x - 32.0, _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
	var r := Rect2(clampf(anchor.x - tw * 0.5 - 9.0, 6.0, size.x - tw - 24.0), maxf(5.0, anchor.y - 30.0), tw + 18.0, 24.0)
	var tail_x := clampf(anchor.x, r.position.x + 8.0, r.end.x - 8.0)
	PhotoArt.panel(self, r, &"leather")
	draw_colored_polygon(PackedVector2Array([Vector2(tail_x - 5, r.end.y - 1), Vector2(tail_x + 5, r.end.y - 1), Vector2(tail_x, r.end.y + 6)]), ThemeFactory.PANEL_2)
	draw_string(_font, Vector2(r.position.x + 9, r.position.y + 16), text, HORIZONTAL_ALIGNMENT_LEFT, tw, 13, ThemeFactory.BONE)


func _door_caption(center: Vector2, text: String) -> void:
	var width := minf(154.0, size.x * 0.34)
	var rect := Rect2(center.x - width * 0.5, center.y, width, 24.0)
	PhotoArt.panel(self, rect, &"wood", Color(1.05, 0.94, 0.80))
	var font_size := 11
	while font_size > 8 and _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width - 12.0:
		font_size -= 1
	draw_string(_font, Vector2(rect.position.x + 6.0, rect.position.y + 16.0), text,
		HORIZONTAL_ALIGNMENT_CENTER, width - 12.0, font_size, ThemeFactory.BONE)
