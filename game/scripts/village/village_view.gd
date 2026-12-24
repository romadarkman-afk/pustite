class_name VillageView
extends Node2D
## Игровое поле: посёлок. Земля с площадью, рекой и лесом — картинка (днём и ночью своя);
## дома, колодец, фонари и реквизит дел — отдельные картинки из assets/village, жители — из assets/folk.
## Статика (небо, дома, площадь) перерисовывается только при смене дня и ночи.
## Живое — туман, пыль, мерцание фонарей — частицы и свечение, без перерисовки.

const LOGICAL := Vector2(720, 600)
const BAND := Rect2(0, 120, 720, 400)    ## полоса с домами — её кадрирует камера
## Сколько ширины посёлка обязано войти в кадр. По краям только фоновые дома и река —
## их можно подрезать, а фигурки от этого крупнее.
const SIDE_VISIBLE := 1.08
const SKY_SHARE := 0.18                ## меньше пустого неба над игровым полем на высоких экранах
const BUBBLE_HEADROOM := 48.0
const SAFE_X := Vector2(84, 624)          ## куда можно ставить жителей: слева половина имени, справа колонка отметок
const GROUND_BLEED := 4.0                 ## картинка земли выступает за край кадра и не открывает подложку
const SELECTED_OCCLUSION_ALPHA := 0.72    ## фасад остаётся видимым, когда за ним стоит выбранный житель
const OCCLUSION_ALPHA := 0.80             ## непрозрачность обычного фасада с жителем за ним
static var _shadow_outline_cache: Dictionary = {}
static var _water_cache: Dictionary = {}   ## земля -> Image маски воды или null

signal night_changed(value: float)

var def: VillageDef
var open_count: int = 2
var titles: PackedStringArray = []
var night: float = 1.0: set = set_night
var draws: int = 0                         ## счётчик перерисовок — для самотеста
var draw_usec_total: int = 0               ## суммарное время рисования, мкс — для самотеста
var crowd: Crowd
var eyes: Eyes
var selected_house: int = -1               ## ночью: дом, который выбрал игрок
var show_going: bool = false               ## ночью: на табличках число тех, кто туда идёт
var show_all_markers := false
var focused_house := -1
var focused_resident := -1
var _marker_left := 0.0
var house_going: PackedInt32Array = PackedInt32Array()
var _q: float = -1.0                       ## ночь, с которой посёлок нарисован (ступеньками по 0.025)
var _light_th: Dictionary = {}             ## дом -> порог, с которого загораются его окна
var _lamp_th: PackedFloat32Array = PackedFloat32Array()

var _font: Font
var _fog: CPUParticles2D
var _dust: CPUParticles2D
var _lamp_glows: Array[LightHalo] = []
var _house_glows: Array[LightHalo] = []
var _lamp_lights: Array[PointLight2D] = []
var _tex: Dictionary = {}                  ## имя картинки -> Texture2D
var _realistic: Dictionary = {}             ## новые спрайты уже содержат мягкую контактную тень
var _ground_is_composite := false          ## старые картинки земли уже содержат небо и лес
var water_mask_path := ""
var _art_chapter := ""
var _photo_ground := false
var _ground_cover_scale := 1.0             ## минимальный масштаб текущего перехода кадра, чтобы край земли не открыл фон
var _props: Array[VillageProp] = []        ## дома, колодец, фонари и реквизит — в слое толпы
var _house_props: Dictionary[HouseDef, VillageProp] = {}
var _revealed_houses: Dictionary[HouseDef, float] = {}
var _threshold_lights: Dictionary[int, float] = {}
var _delivery_props: Dictionary[int, VillageProp] = {}
var _threshold_tweens: Dictionary[int, Tween] = {}
var _labels: Node2D                        ## таблички убежищ — над толпой
var _shelter_label_layout_cache: Array[Rect2] = []
var _shelter_label_layout_frame := -1
var _occluders: Array[LightOccluder2D] = []
var _backdrop: Backdrop                    ## небо за посёлком: сдвигается медленнее камеры
var _forest: Backdrop                      ## дальний лес перед небом
var _surface: GroundSurface
## Скорости слоёв относительно камеры (TASK-089): дом и земля 1,0. Лес чуть отстаёт, туман и ветки чуть обгоняют.
const SPEED_SKY := 0.65
const SPEED_FOREST := 0.9
const SPEED_FOG := 1.05
const SPEED_BRANCHES := 1.15
const FOG_X := 360.0                       ## где стоят полосы тумана без сдвига камеры
const FOG_BAND_DEPTHS: Array[float] = [0.24, 0.43, 0.63, 0.82]
const FOG_BAND_SCALES: Array[float] = [0.38, 0.45, 0.53, 0.62]
const FOG_BAND_ALPHA: Array[float] = [0.10, 0.14, 0.12, 0.08]
## false на ночном экране и вне дня: слои стоят на местах, как без камеры
var parallax := true:
	set(v):
		if v != parallax:
			parallax = v
			_apply_parallax()
var _branches: Branches                    ## ветки по верхним углам поля — поверх посёлка
var _fog_bands: Array[Sprite2D] = []       ## полосы тумана над землёй, ползут вбок
var _fog_depth_clock := 0.0
var _smoke: Node2D                         ## дым из труб
var _vegetation: VillageVegetation
var far_weather: Node2D
var _field := Rect2()                      ## где поле на экране (для веток)
var blood_spots := PackedVector2Array()    ## утром: где ночью погибли (до следующей ночи)
var trail_doors := PackedVector2Array()    ## утром: к каким дверям из леса ведут следы
var loss_houses: Dictionary = {}            ## дом -> 1 память о погибшем, 2 изгнание
var _empty_loss: Dictionary = {}           ## то же, но только дома, где никто не живёт: они пустеют (TASK-079)
var _creak_in := 4.0                       ## через сколько секунд хлопнет дверь изгнанного
var _gust := 0.0                           ## порыв ветра: 1 в момент скрипа, затухает за 1,7 с
var _ajar_acc := 0.0
var rain := false                          ## лужи после дождливой ночи

## Камера. Днём приближена и следует за игроком по горизонтали; в остальных фазах
## показывает посёлок целиком. Двигается только узел: посёлок от этого не перерисовывается.
var follow: Node2D                         ## за кем следит камера; null — стоит на месте
var cam_x: float = 360.0                   ## какая точка посёлка по горизонтали в центре кадра
var _vp_w: float = 720.0
var _framing := false                      ## идёт переход кадра — камера не дёргается
var browsing := false                      ## игрок тянет карту пальцем: камера не бежит за героем (отзыв тестера 0.65)
var _browse_idle := 0.0                    ## сколько секунд после последнего сдвига пальцем
const BROWSE_RETURN_SEC := 10.0            ## через столько секунд без касаний камера возвращается к герою
var lamps_fueled: int = 99                 ## сколько фонарей заправлено на эту ночь
var talismans: PackedInt32Array = PackedInt32Array()   ## состояние оберегов открытых убежищ: 2 целый … 0 расколот
var jobs_layer: JobLayer
var _tw_frame: Tween
var _tw_night: Tween
var _t: float = 0.0
var _contact_shadow_texture: Texture2D
var simplified_graphics := false
var weather: WeatherLayer                  ## осадки и сезонные частицы (TASK-061)
var ground_fx: GroundFx                    ## снег, лужи и трава на земле: шейдеры и MultiMesh
var _river_life: RiverLife                 ## редкие всплески рыбы в точках реальной маски реки
var sky_fx: GroundFx                       ## тени облаков поверх толпы
var weather_state: Dictionary = Weather.EMPTY.duplicate()
var snow_cover := 0.0                      ## 0..1: сколько снега лежит на земле


func setup(village: VillageDef, open: int, names: PackedStringArray) -> void:
	def = village
	titles = names
	_font = ThemeFactory.font_bold()
	_load_art()
	_backdrop = Backdrop.new()
	_backdrop.view = self
	_backdrop.part = "sky"
	_backdrop.speed = SPEED_SKY
	add_child(_backdrop)
	_backdrop.visible = not def.full_forest_backdrop
	_forest = Backdrop.new()
	_forest.view = self
	_forest.part = "forest"
	_forest.speed = SPEED_FOREST
	_forest.name = "Forest"
	add_child(_forest)
	_forest.visible = not _ground_is_composite
	_surface = GroundSurface.new()
	_surface.view = self
	_surface.name = "GroundSurface"
	add_child(_surface)
	ground_fx = GroundFx.new()
	add_child(ground_fx)
	ground_fx.setup(self, "ground")
	_river_life = RiverLife.new()
	_river_life.name = "RiverLife"
	add_child(_river_life)
	_river_life.setup(self)
	_vegetation = VillageVegetation.new()
	add_child(_vegetation)
	_vegetation.rebuild(self)
	_build_particles()
	far_weather = Node2D.new()
	far_weather.name = "FarWeather"
	add_child(far_weather)
	_build_thresholds()
	_build_lights()
	eyes = Eyes.new()
	add_child(eyes)
	crowd = Crowd.new()
	crowd.view = self
	crowd.book = L.looks()
	add_child(crowd)
	crowd.set_color_grade(def.color_grade)
	_build_props()
	_build_fog_bands()
	sky_fx = GroundFx.new()
	add_child(sky_fx)
	sky_fx.setup(self, "sky")
	_smoke = Node2D.new()
	_smoke.name = "Smoke"
	add_child(_smoke)
	_labels = Node2D.new()
	_labels.name = "Plaques"
	_labels.draw.connect(_draw_plaques)
	add_child(_labels)
	_branches = Branches.new()
	_branches.view = self
	_branches.visible = false # верхние ветки перекрывали небо; дальний лес остаётся на горизонте
	add_child(_branches)
	jobs_layer = JobLayer.new()
	jobs_layer.view = self
	jobs_layer.visible = false
	add_child(jobs_layer)
	weather = WeatherLayer.new()
	weather.view = self
	add_child(weather)
	set_open_count(open, true)
	_update_environment_grade()


## Другая карта (акт II — мельница): земля, дома, фонари, тени и предметы строятся заново.
func set_village(village: VillageDef, open: int, names: PackedStringArray) -> void:
	titles = names
	if village == def and _art_chapter == String(Game.chapter.get("id", "")):
		set_open_count(open)
		return
	def = village
	if crowd != null:
		crowd.set_color_grade(def.color_grade)
	loss_houses.clear()
	_load_art()
	for l: PointLight2D in _lamp_lights:
		l.queue_free()
	_lamp_lights.clear()
	for o: LightOccluder2D in _occluders:
		o.queue_free()
	_occluders.clear()
	_build_thresholds()
	_build_lights()
	set_simplified_graphics(simplified_graphics)
	_build_props()
	_vegetation.rebuild(self)
	_place_fog_bands()
	if ground_fx != null:
		ground_fx.refresh()
	if _river_life != null:
		_river_life.refresh()
	if sky_fx != null:
		sky_fx.refresh()
	set_open_count(open, true)
	if weather != null:
		weather.refresh_geometry()
	_apply_weather_grade()
	set_night(night)
	_update_environment_grade()


func set_open_count(n: int, rebuild: bool = false) -> void:
	var next := clampi(n, 1, def.shelters.size())
	if not rebuild and next == open_count:
		_labels.queue_redraw()
		return
	open_count = next
	_invalidate_shelter_label_layout()
	_build_glows()
	_build_smoke()
	_refresh()


func open_shelters() -> int:
	return open_count


func boarded_shelters() -> int:
	return def.shelters.size() - open_count


func set_night(v: float) -> void:
	night = clampf(v, 0.0, 1.0)
	night_changed.emit(night)
	var thick := 1.0 + 1.0 * _fog_k()
	if _fog != null:
		_fog.modulate.a = clampf((0.35 + 0.65 * night) * thick, 0.0, 1.0)
		_dust.modulate.a = 0.12 + 0.88 * (1.0 - night)
	for i in range(_fog_bands.size()):
		_fog_bands[i].modulate = Color(0.8, 0.86, 0.9).lerp(Color(0.62, 0.7, 0.86), night)
		var weather_density := 0.28 + 0.72 * _fog_k()
		var alpha := FOG_BAND_ALPHA[i] * weather_density * (0.85 + 0.15 * night)
		if simplified_graphics:
			alpha *= 0.78
		_fog_bands[i].modulate.a = clampf(alpha, 0.0, 0.36)
	if _smoke != null:
		_smoke.modulate = Color(0.86, 0.88, 0.88, 0.84).lerp(Color(0.62, 0.7, 0.84, 0.54), night)
	if _branches != null:
		_branches.modulate = Color(0.85, 0.9, 0.9).lerp(Color(0.42, 0.46, 0.62), night)
	if crowd != null:
		crowd.set_night(night)
	if eyes != null:
		eyes.night = night
	_apply_fog_amount()
	# статика перерисовывается ступеньками: сумерки плавные, а кадры не проседают
	var q := snappedf(night, 0.025)
	if q != _q:
		_q = q
		_update_environment_grade()
		_refresh()


func set_mood(v: float, dur: float) -> void:
	if _tw_night != null:
		_tw_night.kill()
	if dur <= 0.0:
		set_night(v)
		return
	_tw_night = create_tween().set_trans(Tween.TRANS_SINE)
	_tw_night.tween_property(self, "night", v, dur)


## На главном экране оставляем открытое небо; еловая рамка нужна только игровым сценам.
func set_branches_visible(v: bool) -> void:
	if _branches == null:
		return
	_branches.visible = v
	_branches.queue_redraw()


func set_loss_houses(houses: Dictionary) -> void:
	var empty := _empty_losses(houses)
	if loss_houses == houses and _empty_loss == empty:
		return
	loss_houses = houses.duplicate()
	_empty_loss = empty
	_creak_in = minf(_creak_in, 2.5)
	_refresh()


## Из домов с потерей оставляем те, где никто не живёт: у них гаснут окна, а у погибшего ещё и заколочена дверь.
func _empty_losses(houses: Dictionary) -> Dictionary:
	var out := {}
	for key: Variant in houses:
		var lived := false
		if Game.m != null:
			for resident: Villager in Game.m.villagers:
				if resident.alive and not resident.departed and resident.night_house == int(key):
					lived = true
					break
		if not lived:
			out[int(key)] = int(houses[key])
	return out


## Пустой дом погибшего: тёмные окна, доски крестом, у двери никто не стоит.
func dead_house(i: int) -> bool:
	return int(_empty_loss.get(i, 0)) == 1


## Пустой дом изгнанного: дверь оставлена открытой.
func ajar_house(i: int) -> bool:
	return int(_empty_loss.get(i, 0)) == 2


func ajar_houses() -> Array[int]:
	var out: Array[int] = []
	for key: Variant in _empty_loss:
		if int(_empty_loss[key]) == 2:
			out.append(int(key))
	return out


## Зона перед дверью пустого дома погибшего: сюда не ставят и не водят жителей.
func dead_zone(i: int) -> Rect2:
	var h: HouseDef = def.shelters[i]
	var door := door_rect(h)
	var half := maxf(door.size.x * 0.5 + 18.0, 30.0)
	return Rect2(door.get_center().x - half, h.pos.y - 4.0, half * 2.0, 34.0)


## Освещённость окон убежища: в доме погибшего огня нет.
func house_lit(i: int, n: float) -> float:
	if dead_house(i):
		return 0.0
	return _lit(def.shelters[i], n)


## Вписать полосу с домами в прямоугольник поля. vp_w — ширина экрана.
## Кадрировать поле в прямоугольник экрана rect. zoom > 1 — приблизить посёлок
## (по высоте он всё равно поместится в поле), камера встаёт на focus_x.
func frame_to(rect: Rect2, vp_w: float, dur: float, zoom: float = 1.0, focus_x: float = -1.0, reserve_speech_space: bool = false, covered_bottom: float = 0.0) -> void:
	_field = rect
	browsing = false
	if _branches != null:
		_branches.queue_redraw()
	var camera_rect := rect
	camera_rect.size.y = maxf(1.0, rect.size.y - maxf(0.0, covered_bottom))
	var band := def.camera_band if def != null else BAND
	var fit_scale := maxf(0.01, camera_rect.size.y / band.size.y)
	var scale_floor := minf(0.5, fit_scale)
	var base := minf(vp_w / (LOGICAL.x * SIDE_VISIBLE), fit_scale)
	var s := clampf(base * zoom, scale_floor, fit_scale)
	if reserve_speech_space:
		var day_scale := minf(vp_w / 530.0, camera_rect.size.y / 680.0)
		s = minf(fit_scale, maxf(s, day_scale))
	var sky_share := 0.34 if reserve_speech_space else SKY_SHARE
	if reserve_speech_space and is_instance_valid(follow):
		var height: float = follow.look.height if follow.look != null else 1.0
		var head := follow.position.y - VillagerFigure.FIG_TOP * height
		var extra_y := camera_rect.size.y - band.size.y * s
		if extra_y > 0.0:
			var share_for_head := (BUBBLE_HEADROOM - (head - band.position.y) * s) / extra_y
			sky_share = clampf(share_for_head, sky_share, 0.43)
	if zoom > 1.0:
		# приближенная камера не показывает пустоту за краями посёлка: посёлок (с запасом 18 ед. с каждой стороны) не уже экрана
		s = maxf(s, minf(camera_rect.size.y / band.size.y, vp_w / (LOGICAL.x + 36.0)))
	if def != null and def.camera_min_width > 0.0:
		s = minf(s, vp_w / def.camera_min_width)
	_vp_w = vp_w
	_ground_cover_scale = minf(scale.x if scale.x > 0.01 else s, s)
	_surface.queue_redraw()
	queue_redraw()
	var camera_is_framed := focus_x >= 0.0 or zoom > 1.0
	if focus_x >= 0.0:
		cam_x = focus_x
	elif zoom <= 1.0:
		cam_x = LOGICAL.x * 0.5
	if camera_is_framed:
		cam_x = _clamp_cam(cam_x, s)
	else:
		# При полном обзоре центрируем логическую полосу по экрану. Границы разных карт
		# имеют разные смещения и не должны сдвигать посёлок в сторону.
		cam_x = LOGICAL.x * 0.5
	_apply_parallax()
	# Полоса с домами остаётся в поле, лишняя высота делится между небом и передним планом.
	var extra := maxf(0.0, camera_rect.size.y - band.size.y * s)
	var target := Vector2(vp_w * 0.5 - cam_x * s, camera_rect.position.y + extra * sky_share - band.position.y * s)
	if _tw_frame != null:
		_tw_frame.kill()
	if dur <= 0.0:
		position = target
		scale = Vector2(s, s)
		_ground_cover_scale = s
		_surface.queue_redraw()
		_framing = false
		queue_redraw()
		return
	_framing = true
	_tw_frame = create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tw_frame.tween_property(self, "position", target, dur)
	_tw_frame.tween_property(self, "scale", Vector2(s, s), dur)
	_tw_frame.chain().tween_callback(func() -> void:
		_framing = false
		_ground_cover_scale = scale.x
		_surface.queue_redraw()
		queue_redraw()
	)


## Слои стоят там, куда их двигает камера: слой со скоростью k смещается относительно посёлка на (1 - k) от ухода камеры.
## Ветки экранные: по экрану они уезжают не дальше, чем выступают за край поля, поэтому щель не открывается.
func _apply_parallax() -> void:
	var d := (cam_x - LOGICAL.x * 0.5) if parallax else 0.0
	if _backdrop != null:
		_backdrop.position.x = d * (1.0 - SPEED_SKY)
	if _forest != null:
		_forest.position.x = d * (1.0 - SPEED_FOREST)
	for b: Sprite2D in _fog_bands:
		b.position.x = FOG_X + d * (1.0 - SPEED_FOG)
	if _branches != null:
		var hang := _branches.hang()
		_branches.position.x = clampf(-(SPEED_BRANCHES - 1.0) * d * scale.x, -hang, hang)


## Фоновые картинки закрывают окно с небольшим запасом, даже если их исходная ширина короче кадра.
## Добавляется только недостающая ширина, симметрично с обоих краёв.
func _ground_draw_rect() -> Rect2:
	var bounds: Rect2 = def.ground_rect if def != null else GROUND_RECT
	if _vp_w <= 0.0 or _ground_cover_scale <= 0.01:
		return bounds
	var needed := _vp_w / _ground_cover_scale + GROUND_BLEED * 2.0 + 2.0
	if needed > bounds.size.x:
		var extra := needed - bounds.size.x
		bounds.position.x -= extra * 0.5
		bounds.size.x += extra
	return bounds


## Координата низа кадра остаётся доступна для экранных проверок.
func ground_draw_bottom_local() -> float:
	if def == null:
		return 0.0
	return maxf(def.ground_rect.end.y, to_local(Vector2(0.0, get_viewport_rect().end.y)).y)




## Центр кадра не уводит камеру за края посёлка.
func _clamp_cam(x: float, s: float) -> float:
	var bounds: Rect2 = def.ground_rect if def != null else GROUND_RECT
	# Ограничиваем сдвиг по ширине самого игрового поля. Полная ширина окна
	# включает боковые отступы интерфейса и не должна сужать доступный обзор.
	var visible_width := _field.size.x if _field.size.x > 0.0 else _vp_w
	var half := visible_width / (2.0 * s)
	# Карты шире логической сцены и у разных регионов разный центр. Камеру ограничивают
	# реальные границы фоновой земли, иначе на широком окне открывается соседний фон.
	var lo := bounds.position.x + GROUND_BLEED + half
	var hi := bounds.end.x - GROUND_BLEED - half
	if lo >= hi:
		return bounds.get_center().x
	return clampf(x, lo, hi)


## Сдвиг камеры пальцем: dx в единицах посёлка, плюс вправо. Герой при этом стоит на месте.
func pan_by(dx: float) -> void:
	if _framing:
		return
	browsing = true
	_browse_idle = 0.0
	cam_x = _clamp_cam(cam_x + dx, scale.x)
	position.x = _vp_w * 0.5 - cam_x * scale.x
	_apply_parallax()


## Камера снова идёт за героем: игрок отправил его в путь или перешёл на другой экран.
func resume_follow() -> void:
	browsing = false


## Камера мягко догоняет того, за кем следит.
func _follow_step(delta: float) -> void:
	if follow == null or not is_instance_valid(follow) or _framing:
		return
	if browsing:
		_browse_idle += delta
		if _browse_idle < BROWSE_RETURN_SEC:
			return
		browsing = false
	var want := _clamp_cam(follow.position.x, scale.x)
	if absf(want - cam_x) < 0.05:
		return
	cam_x = want if Juice.instant else lerpf(cam_x, want, 1.0 - exp(-5.0 * delta))
	position.x = _vp_w * 0.5 - cam_x * scale.x
	_apply_parallax()


var tunnel: Vector2i = Vector2i(-1, -1)   ## туннель между двумя убежищами: у обоих домов люк


func set_tunnel(t: Vector2i) -> void:
	if t != tunnel:
		tunnel = t
		_refresh()


## Где люк туннеля у дома i — справа от двери.
func hatch_pos(i: int) -> Vector2:
	var h: HouseDef = def.shelters[i]
	return h.pos + Vector2(h.size.x * 0.5 + 6.0, 16.0)


## Следы ночи на земле: кровь там, где погибли, и следы когтистых ног к дверям, куда входил упырь.
func set_traces(blood: PackedVector2Array, trails: PackedVector2Array) -> void:
	if blood != blood_spots or trails != trail_doors:
		blood_spots = blood
		trail_doors = trails
		_refresh()


## Станция (TASK-031): перрон из досок, шпалы и два рельса поверх новой текстуры земли, под людьми и домами.
func _draw_rails(mod: Color) -> void:
	var y := def.rails_y
	var x0 := def.ground_rect.position.x - 40.0
	var x1 := def.ground_rect.end.x + 40.0
	var plank := Color(0.42, 0.33, 0.24).lerp(mod, 0.25)
	draw_rect(Rect2(x0, y - 34.0, x1 - x0, 20.0), Color(plank, 0.95))
	for i in range(int((x1 - x0) / 26.0)):
		draw_line(Vector2(x0 + i * 26.0, y - 34.0), Vector2(x0 + i * 26.0, y - 14.0), Color(0, 0, 0, 0.25), 1.2)
	draw_rect(Rect2(x0, y - 15.0, x1 - x0, 3.0), Color(0.25, 0.2, 0.15, 0.9))
	var sleeper := Color(0.3, 0.22, 0.16).lerp(mod, 0.2)
	var x := x0
	while x < x1:
		draw_rect(Rect2(x, y - 4.0, 9.0, 22.0), sleeper)
		x += 19.0
	var steel := Color(0.62, 0.62, 0.66).lerp(mod, 0.3)
	for ry: float in [y, y + 12.0]:
		draw_line(Vector2(x0, ry), Vector2(x1, ry), Color(0.15, 0.15, 0.17), 3.6)
		draw_line(Vector2(x0, ry - 1.0), Vector2(x1, ry - 1.0), steel, 1.6)


## Залитый дом (TASK-024): вода у стен, -1 — сухо.
var flooded := -1


func set_flood(h: int) -> void:
	if h != flooded:
		flooded = h
		_refresh()


func set_rain(on: bool) -> void:
	if on != rain:
		rain = on
		_refresh()


## Погода поля (TASK-061): осадки, туман, снег на земле и сезонная тонировка.
func set_weather(state: Dictionary) -> void:
	weather_state = state
	snow_cover = float(state.get("cover", 0.0)) if bool(state.get("active", false)) else 0.0
	if weather != null:
		weather.apply(state)
	_apply_weather_grade()
	set_night(night)
	_update_environment_grade()
	_update_smoke_wind()
	_apply_fog_amount()
	_refresh()


func _fog_k() -> float:
	return float(weather_state.get("fog", 0.0)) if bool(weather_state.get("active", false)) else 0.0


func fog_tint() -> Color:
	return Color("b8c2c6").lerp(Color("53647c"), night)


func fog_depth_strength(at_y: float) -> float:
	if def == null or _fog_k() <= 0.0:
		return 0.0
	var far: float = clampf((def.ground_rect.end.y - at_y) / maxf(def.ground_rect.size.y, 1.0), 0.0, 1.0)
	var amount := _fog_k() * (0.04 + 0.61 * pow(far, 1.25))
	if simplified_graphics:
		amount *= 0.86
	return clampf(amount, 0.0, 0.7)


func actor_fog_strength(at_y: float) -> float:
	return fog_depth_strength(at_y) * 0.42


## Сезонный цвет. На упрощённой графике цветокоррекции нет.
func season_mod() -> Color:
	if simplified_graphics or not bool(weather_state.get("active", false)):
		return Color.WHITE
	return Weather.tint(int(weather_state.get("season", Weather.Season.SUMMER)))


func _apply_weather_grade() -> void:
	if crowd != null and def != null:
		crowd.set_color_grade(def.color_grade * season_mod())
		var fx := figure_fx()
		crowd.set_weather_fx(fx.x, fx.y)


func _update_environment_grade() -> void:
	if _vegetation != null:
		_vegetation.apply_state()
	for fx: GroundFx in [ground_fx, sky_fx]:
		if fx != null:
			fx.update_state(weather_state, night)


## Иней и влага на фигурах: x — иней, y — влага. На упрощённой графике шейдера фигур нет.
func figure_fx() -> Vector2:
	if simplified_graphics or not bool(weather_state.get("active", false)):
		return Vector2.ZERO
	var cover := float(weather_state.get("cover", 0.0))
	var power := float(weather_state.get("power", 0.0))
	var season := int(weather_state.get("season", Weather.Season.SUMMER))
	var frost := 0.0
	var wet := 0.0
	match int(weather_state.get("precip", Weather.Precip.NONE)):
		Weather.Precip.SNOW:
			frost = clampf(cover * 0.6 + power * 0.6, 0.0, 1.0)
		Weather.Precip.RAIN:
			wet = clampf(power * 1.3, 0.0, 1.0)
	if season == Weather.Season.WINTER:
		frost = maxf(frost, cover * 0.7)
	elif season == Weather.Season.SPRING:
		wet = maxf(wet, 0.3 + float(weather_state.get("fog", 0.0)) * 0.3)
		frost = maxf(frost, cover * 0.5)
	return Vector2(frost, wet)


func _apply_fog_amount() -> void:
	if _fog != null:
		var base := 7 if simplified_graphics else 14
		_fog.amount = clampi(roundi(base * (1.0 + _fog_k())), base, 36)
	if _surface != null:
		_surface.set_depth_fog(_fog_k(), fog_tint())
	if ground_fx != null:
		ground_fx.set_depth_fog(_fog_k(), fog_tint())
	if _vegetation != null:
		_vegetation.apply_state()
	_apply_depth_fog()


func _apply_depth_fog() -> void:
	if crowd == null:
		return
	var tint := fog_tint()
	for item: Node in crowd.get_children():
		var amount := fog_depth_strength((item as Node2D).position.y) if item is Node2D else 0.0
		if item is VillagerFigure:
			# Туман остаётся в фоне и на зданиях, но не должен выбеливать лица и одежду.
			(item as VillagerFigure).set_fog_strength(actor_fog_strength((item as Node2D).position.y), tint)
		elif item is Npc:
			(item as Npc).set_fog_strength(actor_fog_strength((item as Node2D).position.y), tint)
		elif item is VillageProp:
			(item as VillageProp).set_fog_strength(amount, tint)


func set_simplified_graphics(on: bool) -> void:
	simplified_graphics = on
	_apply_fog_amount()
	if _dust != null:
		_dust.amount = 12 if on else 24
	for light: PointLight2D in _lamp_lights:
		light.shadow_enabled = not on
	if weather != null:
		weather.set_simplified(on)
	_apply_weather_grade()
	_update_environment_grade()
	_update_smoke_wind()
	_refresh()


## Порог дома: туда ведут следы и там остаётся кровь.
func door_point(i: int) -> Vector2:
	return def.shelters[i].pos + Vector2(0, 12) if i >= 0 and i < def.shelters.size() else def.square_center


## Где на улице лежит погибший: на краю площади, своё место у каждого.
func street_point(id: int) -> Vector2:
	var a := 0.6 + float(id) * 2.399
	return def.square_center + Vector2(cos(a) * def.square_radii.x * 0.8, sin(a) * def.square_radii.y * 0.8 + 18.0)


func set_talismans(t: PackedInt32Array) -> void:
	if t != talismans:
		talismans = t.duplicate()
		_refresh()


## Ночью горит столько фонарей, сколько заправили днём.
func set_lamps_fueled(n: int) -> void:
	if n != lamps_fueled:
		lamps_fueled = n
		_refresh()


func _lamp_fuel(i: int) -> float:
	return 1.0 if i < lamps_fueled else 0.0


func set_selected_house(i: int) -> void:
	selected_house = i
	_invalidate_shelter_label_layout()
	_refresh()


func set_house_going(counts: PackedInt32Array, on: bool) -> void:
	house_going = counts
	show_going = on
	_invalidate_shelter_label_layout()
	_refresh()


## Дом под пальцем: открытое убежище, в чью зону касания попала точка. -1 — мимо.
func set_map_markers(all: bool) -> void:
	show_all_markers = all
	_invalidate_shelter_label_layout()
	crowd._layout_name_plaques()
	jobs_layer.invalidate_markers()
	_labels.queue_redraw()


func focus_map_marker(house: int, resident: int) -> void:
	focused_house = house
	focused_resident = resident
	_invalidate_shelter_label_layout()
	_marker_left = 4.0 if house >= 0 or resident >= 0 else 0.0
	_labels.queue_redraw()
	crowd._layout_name_plaques()


func show_shelter_marker(i: int) -> bool:
	if not _wants_shelter_marker(i):
		return false
	if Nav.bubbles != null:
		var plaque := shelter_label_rect_global(i)
		for bubble: Bubbles.Bubble in Nav.bubbles.alive():
			if plaque.intersects(bubble.rect):
				return false
	return true


func _wants_shelter_marker(i: int) -> bool:
	return show_all_markers or show_going or i == selected_house or i == focused_house


## _field уже записан в экранных координатах. Его нельзя пропускать через
## трансформ карты: тот меняет масштаб сцены и сдвиг камеры, а не рамку экрана.
func field_rect_global() -> Rect2:
	if _field.size.x <= 0.0 or _field.size.y <= 0.0:
		return Rect2()
	return _field


func house_at(global_pos: Vector2) -> int:
	var best := -1
	var best_d := INF
	for i in range(open_count):
		var r := house_hit_rect_global(i)
		if r.has_point(global_pos):
			var d := r.get_center().distance_to(global_pos)
			if d < best_d:
				best_d = d
				best = i
	return best


## Зона касания дома в координатах экрана: картинка дома с крышей, не меньше 84×84 px.
func house_hit_rect_global(i: int) -> Rect2:
	var lr := house_rect(def.shelters[i]).grow_individual(-8.0, -6.0, -8.0, 0.0)
	var g := Rect2(to_global(lr.position), lr.size * scale)
	var grow := Vector2(maxf(0.0, (84.0 - g.size.x) * 0.5), maxf(0.0, (84.0 - g.size.y) * 0.5))
	return g.grow_individual(grow.x, grow.y, grow.x, grow.y)


## Сколько окон уже горит (дома с огнём не меньше половины) — для самотеста сумерек.
func lit_count() -> int:
	var n := 0
	for h: HouseDef in _light_th:
		if _lit(h, night) >= 0.5:
			n += 1
	return n


func lights_total() -> int:
	return _light_th.size()


func band_global_rect() -> Rect2:
	var band := def.camera_band if def != null else BAND
	return Rect2(to_global(band.position), band.size * scale)


func _process(delta: float) -> void:
	_follow_step(delta)
	_t += delta
	_fog_depth_clock -= delta
	if _fog_depth_clock <= 0.0:
		_fog_depth_clock = 0.12
		_apply_depth_fog()
	if _marker_left > 0.0:
		_marker_left -= delta
		if _marker_left <= 0.0:
			focus_map_marker(-1, -1)
	var wind := float(weather_state.get("wind", 0.17))
	for i in range(_fog_bands.size()):
		var b := _fog_bands[i]
		var speed := 4.0 + float(i) * 1.15 + wind * (13.0 + float(i) * 3.2)
		var region := b.region_rect
		region.position.x = fposmod(region.position.x + delta * speed / b.scale.x, b.texture.get_width() * 2.0)
		b.region_rect = region
	for i in range(_lamp_lights.size()):
		var on_l := _lamp_on(i, night) * _lamp_fuel(i)
		var flicker := 1.0
		if i < _lamp_glows.size():
			_lamp_glows[i].set_intensity(on_l * 0.72)
			flicker = _lamp_glows[i].flicker_factor()
		_lamp_lights[i].visible = on_l > 0.01
		_lamp_lights[i].energy = 0.46 * on_l * flicker
	_ajar_step(delta)
	for i in range(_house_glows.size()):
		var house_index := int(i / 2)
		var lit := house_lit(house_index, night) if house_index < def.shelters.size() else night
		_house_glows[i].set_intensity(lit * (0.62 if house_index != selected_house else 0.82))


# =============================================================
# Рисование
# =============================================================
const SHELTER_PALS := [
	{"wall": Color("f2b880"), "wall_d": Color("d8955e"), "roof": Color("c9573f")},
	{"wall": Color("d9674f"), "wall_d": Color("b54d38"), "roof": Color("7a3b2e")},
	{"wall": Color("f6dfa4"), "wall_d": Color("dcbf7c"), "roof": Color("8e5a9e")},
	{"wall": Color("7fae68"), "wall_d": Color("5f8c4c"), "roof": Color("5f8c4c")},
	{"wall": Color("9fd0c7"), "wall_d": Color("78ada3"), "roof": Color("5b6fb3")},
]
const DECOR_PALS := [
	{"wall": Color("c7b4e0"), "wall_d": Color("a58fc4"), "roof": Color("5b6fb3")},
	{"wall": Color("f2d0a9"), "wall_d": Color("d6ad80"), "roof": Color("b8574a")},
	{"wall": Color("b9dfb0"), "wall_d": Color("93c088"), "roof": Color("6b8e5a")},
	{"wall": Color("f5c4b8"), "wall_d": Color("dba293"), "roof": Color("8a5a9e")},
]


func _draw() -> void:
	if def == null:
		return
	draws += 1
	var t0 := Time.get_ticks_usec()
	var n := _q if _q >= 0.0 else night
	var k := Art.ink(n)
	var gr := def.ground_rect
	# Широкая дымка растворяет горизонт в фоне, не оставляя резкой полосы над землёй.
	var mist := Color8(118, 128, 140).lerp(Color8(44, 54, 76), n)
	var horizon_haze := 0.08 + _fog_k() * 0.38
	Art.vgrad(self, Rect2(-2000, gr.position.y - 52.0, 4720, 64.0), Color(mist, 0.0), Color(mist, horizon_haze))
	Art.vgrad(self, Rect2(-2000, gr.position.y + 12.0, 4720, 104.0), Color(mist, horizon_haze), Color(mist, 0.0))

	# дома, колодец, фонари, поленница и бочка — предметы в слое толпы (VillageProp):
	# кто стоит за домом, того дом закрывает. Здесь только то, что лежит на земле.
	_draw_traces(n)
	_draw_hatches(n, k)
	draw_usec_total += Time.get_ticks_usec() - t0


## Перерисовать посёлок вместе с предметами и табличками.
func _refresh() -> void:
	queue_redraw()
	if _surface != null:
		_surface.queue_redraw()
	if _backdrop != null:
		_backdrop.queue_redraw()
	if _forest != null:
		_forest.queue_redraw()
	for p: VillageProp in _props:
		p.queue_redraw()
	if _labels != null:
		_labels.queue_redraw()


func _nq() -> float:
	return _q if _q >= 0.0 else night


func _build_props() -> void:
	for p: VillageProp in _props:
		p.get_parent().remove_child(p)
		p.queue_free()
	_props.clear()
	_house_props.clear()
	_revealed_houses.clear()
	for pulse: Tween in _threshold_tweens.values():
		pulse.kill()
	_threshold_tweens.clear()
	_threshold_lights.clear()
	for delivery: VillageProp in _delivery_props.values():
		delivery.queue_free()
	_delivery_props.clear()
	for i in range(def.shelters.size()):
		var idx := i
		var h := def.shelters[i]
		_add_prop(Vector2(h.pos.x, house_depth_y(h)), func(ci: CanvasItem) -> void: _paint_shelter(ci, idx))
		_house_props[h] = _props.back()
	for hd: HouseDef in def.decor:
		var h := hd
		# Фоновые постройки не участвуют в игре: заколачиваем вход и не зажигаем окна.
		_add_prop(Vector2(h.pos.x, house_depth_y(h)), func(ci: CanvasItem) -> void: _draw_house(ci, h, 2, _nq(), 0.0, 2))
		_house_props[h] = _props.back()
	if def.well_sprite:
		_add_prop(def.well, func(ci: CanvasItem) -> void: _draw_well(ci, _nq()))
	for li in range(def.lamps.size()):
		var lidx := li
		_add_prop(def.lamps[li], func(ci: CanvasItem) -> void:
			_draw_lamp_post(ci, def.lamps[lidx], _nq(), _lamp_on(lidx, _nq()) * _lamp_fuel(lidx)))
		_props.back().set_meta("street_lamp", true)
	for pr: Dictionary in def.props:
		var id := String(pr.id)
		if not _tex.has(id):
			var realistic_prop := REALISTIC_ART_DIR + id + ".png"
			var has_realistic := ResourceLoader.exists(realistic_prop)
			_realistic[id] = has_realistic
			var prop_path := realistic_prop if has_realistic else ART_DIR + id + ".png"
			_tex[id] = load(prop_path) as Texture2D
		var at: Vector2 = pr.pos
		var pw := float(pr.get("w", 60.0))
		var fl := bool(pr.get("flip", false))
		_add_prop(at, func(ci: CanvasItem) -> void: _decor_prop(ci, id, at, pw, fl, _nq()))
	for row: Vector2 in def.fences:
		var fence_row := row
		_add_prop(fence_row, func(ci: CanvasItem) -> void: _paint_fence(ci, fence_row))
func _add_prop(at: Vector2, paint: Callable, depth: int = 0) -> void:
	var p := VillageProp.new()
	p.position = at
	p.z_index = depth
	p.paint = paint
	crowd.add_child(p)
	_props.append(p)


## Просветляются постройки, закрывающие видимых жителей. Положение и сортировка домов не меняются.
func focus_around_actor(actor: VillagerFigure) -> void:
	var next_revealed: Dictionary[HouseDef, float] = {}
	if is_instance_valid(actor) and actor.visible:
		for selected_cover: HouseDef in _covering_houses(actor):
			# Оставляем читаемым человека и сохраняем фактуру фасада.
			next_revealed[selected_cover] = SELECTED_OCCLUSION_ALPHA
	if is_instance_valid(crowd):
		for resident: VillagerFigure in crowd.figures.values():
			if resident == actor or not is_instance_valid(resident) or not resident.visible \
				or resident.state in [VillagerFigure.State.DEAD, VillagerFigure.State.GONE] \
				or resident.shelter_position == VillagerFigure.ShelterPosition.INSIDE \
				or not field_rect_global().grow(7.0).intersects(resident.body_rect_global()):
				continue
			for cover: HouseDef in _covering_houses(resident):
				var resident_opacity := OCCLUSION_ALPHA
				next_revealed[cover] = minf(float(next_revealed.get(cover, 1.0)), resident_opacity)
	for previous: HouseDef in _revealed_houses:
		if not next_revealed.has(previous) and _house_props.has(previous):
			_fade_house(_house_props[previous], 1.0)
	for cover: HouseDef in next_revealed:
		var opacity := float(next_revealed[cover])
		if not _revealed_houses.has(cover) or not is_equal_approx(float(_revealed_houses[cover]), opacity):
			if _house_props.has(cover):
				_fade_house(_house_props[cover], opacity)
	_revealed_houses = next_revealed


func _covering_house(actor: VillagerFigure) -> HouseDef:
	var covers := _covering_houses(actor)
	return covers[0] if not covers.is_empty() else null


func _covering_houses(actor: VillagerFigure) -> Array[HouseDef]:
	var covers: Array[HouseDef] = []
	var cover_depths: Array[float] = []
	var at := to_local(actor.global_position)
	var height := actor.rendered_height()
	var silhouette := Rect2(at + Vector2(-24.0, -height), Vector2(48.0, height))
	for house: HouseDef in _house_props:
		var depth := house_depth_y(house)
		if depth <= at.y + 2.0 or not house_occlusion_rect(house).intersects(silhouette):
			continue
		var insert_at := covers.size()
		for i in covers.size():
			if depth < cover_depths[i]:
				insert_at = i
				break
		covers.insert(insert_at, house)
		cover_depths.insert(insert_at, depth)
	return covers


func actor_cover_revealed(actor: VillagerFigure) -> bool:
	if not is_instance_valid(actor) or not actor.visible:
		return false
	for cover: HouseDef in _covering_houses(actor):
		if _revealed_houses.has(cover):
			return true
	return false


func _fade_house(prop: VillageProp, opacity: float) -> void:
	if Juice.instant:
		prop.modulate.a = opacity
		return
	if prop.has_meta("coverage"):
		var previous := prop.get_meta("coverage") as Tween
		if previous != null:
			previous.kill()
	var tween := prop.create_tween()
	tween.tween_property(prop, "modulate:a", opacity, 0.22).set_trans(Tween.TRANS_SINE)
	prop.set_meta("coverage", tween)


func threshold_handle(i: int) -> Vector2:
	var house := def.shelters[i]
	var door := door_rect(house)
	return door.position + door.size * Vector2(0.26 if not _flip(house) else 0.74, 0.58)


func threshold_inside(i: int, entry: Vector2) -> Vector2:
	if not entry.is_finite():
		return entry
	var door := door_rect(def.shelters[i])
	var step := Vector2(door.get_center().x, door.end.y - 7.0) - entry
	return entry + step.limit_length(34.0)


func place_delivery(house: int, kind: JobDef.Kind, at: Vector2, facing: float, height: float) -> void:
	var tex := VillagerFigure.parcel_texture(kind)
	if tex == null:
		return
	var previous := _delivery_props.get(house) as VillageProp
	if is_instance_valid(previous):
		previous.queue_free()
	var layout := FieldWorkRig.parcel_layout(kind)
	var size := tex.get_size() * height * layout.z / tex.get_height()
	var foot := at + Vector2(facing * FieldWorkRig.PARCEL_FOOT_X * height, 0.0)
	var anchor := layout.x if facing > 0 else 1.0 - layout.x
	var rect := Rect2(foot - Vector2(size.x * anchor, size.y), size)
	var prop := VillageProp.new()
	prop.position = foot + Vector2(0, 1)
	prop.paint = func(ci: CanvasItem) -> void: _blit(ci, tex, rect, facing < 0, _night_mod(_nq()))
	crowd.add_child(prop)
	_delivery_props[house] = prop
	var fade := prop.create_tween()
	fade.tween_interval(3.2)
	fade.tween_property(prop, "modulate:a", 0.0, 0.35)
	fade.tween_callback(func() -> void:
		if _delivery_props.get(house) == prop:
			_delivery_props.erase(house)
		prop.queue_free())


func pulse_threshold(i: int) -> void:
	if Juice.instant or i < 0 or i >= open_count or not _house_props.has(def.shelters[i]):
		return
	if _threshold_tweens.has(i):
		_threshold_tweens[i].kill()
	var sprite: VillageProp = _house_props[def.shelters[i]]
	var amount := func(value: float) -> void:
		_threshold_lights[i] = value
		sprite.queue_redraw()
	var tween := create_tween()
	_threshold_tweens[i] = tween
	tween.tween_method(amount, float(_threshold_lights.get(i, 0.0)), 1.0, 0.12)
	tween.tween_interval(0.24)
	tween.tween_method(amount, 1.0, 0.0, 0.28)
	tween.tween_callback(func() -> void:
		_threshold_tweens.erase(i)
		_threshold_lights.erase(i))


func _paint_open_threshold(ci: CanvasItem, h: HouseDef, amount: float, n: float) -> void:
	var door := door_rect(h)
	var mirrored := _flip(h)
	var hinge := door.position.x if mirrored else door.end.x
	var direction := 1.0 if mirrored else -1.0
	var edge := hinge + direction * door.size.x * (1.0 - 0.71 * amount)
	var top := door.position.y
	var foot := door.end.y
	ci.draw_rect(door.grow(-1.0), Color(0.07, 0.042, 0.029, 0.97 * smoothstep(0.0, 0.23, amount)))
	var texture: Texture2D = _tex.get(String(_art(h)[0]) + "_day")
	var uv: Rect2 = _art(h)[2]
	if texture != null:
		var hinge_u := uv.end.x
		var edge_u := uv.position.x
		var points := PackedVector2Array([
			Vector2(hinge, top), Vector2(edge, top + door.size.y * 0.12 * amount),
			Vector2(edge, foot - door.size.y * 0.19 * amount), Vector2(hinge, foot),
		])
		var sample := PackedVector2Array([
			Vector2(hinge_u, uv.position.y), Vector2(edge_u, uv.position.y),
			Vector2(edge_u, uv.end.y), Vector2(hinge_u, uv.end.y),
		])
		ci.draw_polygon(points, PackedColorArray([_night_mod(n).darkened(0.15 * amount)]), sample, texture)
	var mid := Vector2(lerpf(door.get_center().x, edge, 0.25), foot - 1.0)
	ci.draw_colored_polygon(PackedVector2Array([
		mid + Vector2(-5, 0), mid + Vector2(5, 0), mid + Vector2(11, 10), mid + Vector2(-11, 10),
	]), Color(0.94, 0.61, 0.24, amount * n * 0.43))


## Убежище с оберегом. Выбранный ночью вход отмечен у порога.
func _paint_shelter(ci: CanvasItem, i: int) -> void:
	var h: HouseDef = def.shelters[i]
	var n := _nq()
	var dead := dead_house(i)
	# дом погибшего пуст: доски крестом, окна тёмные, оберега нет
	_draw_house(ci, h, 2 if dead else (1 if i < open_count else 2), n, house_lit(i, n), talismans[i] if i < talismans.size() else 2)
	if _threshold_lights.has(i):
		var glow := _threshold_lights[i]
		_paint_open_threshold(ci, h, glow, n)
	var loss := int(loss_houses.get(i, 0))
	if loss > 0:
		var empty := _empty_loss.has(i)
		if empty and not dead:
			var art := _art(h)
			_blit(ci, _tex[art[0] + "_day"], house_rect(h), _flip(h), Color(0.07, 0.09, 0.13, 0.56))
		var door := door_rect(h)
		if loss == 1:
			if not dead:
				# Траурная лента видна в занятом доме; в пустом вместо неё доски.
				ci.draw_line(door.position + Vector2(-3, 1), door.position + Vector2(6, 17), Color("16161c"), 5.0)
				ci.draw_line(door.position + Vector2(6, 1), door.position + Vector2(-3, 17), Color("292833"), 4.0)
		else:
			_draw_ajar(ci, door, _flip(h), n)
	if i == selected_house and i < open_count and not dead:
		var door := door_rect(h)
		var mark := _ellipse(Vector2(door.get_center().x, door.end.y + 9.0),
			Vector2(clampf(door.size.x * 0.53, 12.0, 38.0), 8.0), 24)
		ci.draw_colored_polygon(mark, Color(ThemeFactory.LAMP, 0.22))
		mark.append(mark[0])
		ci.draw_polyline(mark, ThemeFactory.LAMP, 2.3, true)


## Где житель спрятался бы за предметом: от верха картинки дома (колодца) до точки, где тот стоит.
## Толпа не ставит туда людей: из-за дома не было бы видно ни фигуры, ни имени.
func hidden_zones() -> Array[Rect2]:
	var out: Array[Rect2] = []
	for h: HouseDef in def.shelters + def.decor:
		out.append(house_occlusion_rect(h))
	out.append(Rect2(def.well.x - 30.0, def.well.y - 70.0, 60.0, 70.0))
	for pr: Dictionary in def.props:
		var w := float(pr.get("w", 60.0))
		var at: Vector2 = pr.pos
		out.append(Rect2(at.x - w * 0.4, at.y - w * 0.8, w * 0.8, w * 0.8 + 4.0))
	return out


## Полные видимые области предметов для брызг и ряби. Не меняет зоны движения жителей.
func rain_blocked_zones() -> Array[Rect2]:
	var out: Array[Rect2] = []
	if def == null:
		return out
	for house: HouseDef in def.shelters + def.decor:
		out.append(house_rect(house))
	var well_at := def.well + Vector2(0, 8)
	out.append(_rain_prop_rect(well_at, 80.0, _tex.get("well")))
	for at: Vector2 in def.lamps:
		var lamp: Texture2D = _tex.get("lamp_day")
		if lamp != null:
			var w := LAMP_H * lamp.get_width() / lamp.get_height()
			out.append(Rect2(at.x - LAMP_BASE_X * w, at.y - LAMP_H * 0.98, w, LAMP_H))
	for prop: Dictionary in def.props:
		var at: Vector2 = prop.pos
		var tex: Texture2D = _tex.get(String(prop.id))
		out.append(_rain_prop_rect(at, float(prop.get("w", 60.0)), tex))
	for row: Vector2 in def.fences:
		out.append(fence_rect(row))
	return out


func _rain_prop_rect(at: Vector2, width: float, tex: Texture2D) -> Rect2:
	var height := width
	if tex != null and tex.get_width() > 0:
		height = width * tex.get_height() / tex.get_width()
	return Rect2(at.x - width * 0.5, at.y - height, width, height)


## Таблички убежищ — тёмная доска с кованым контуром и знаком домика.
func _draw_plaques() -> void:
	var font_size := plaque_size()
	for i in range(open_count):
		if not show_shelter_marker(i):
			continue
		var r := shelter_label_rect_local(i)
		var sel := i == selected_house
		var title := _title(i)
		var going := _going_text(i)
		var shown := title + going
		var size := font_size
		var available := maxf(8.0, r.size.x - 31.0)
		while size > 9 and _font.get_string_size(shown, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > available:
			size -= 1
		PhotoArt.panel(_labels, r, &"wood", Color(1.42, 1.24, 1.02) if sel else Color(1.12, 1.04, 0.95))
		PhotoArt.draw_icon(_labels, "door", Vector2(r.position.x + 12.0, r.get_center().y), 20.0, Color(1.24, 1.18, 1.10))
		var title_x := r.position.x + 23.0
		var baseline := Vector2(title_x, r.end.y - 3.0)
		var title_w := _font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		_labels.draw_string_outline(_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color(Art.INK, 0.95))
		_labels.draw_string(_font, baseline, title, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ThemeFactory.BONE)
		if going != "":
			_labels.draw_string_outline(_font, Vector2(title_x + title_w, baseline.y), going, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color(Art.INK, 0.95))
			_labels.draw_string(_font, Vector2(title_x + title_w, baseline.y), going, HORIZONTAL_ALIGNMENT_LEFT, -1, size, ThemeFactory.LAMP)



func plaque_size() -> int:
	return maxi(10, roundi(12.0 * ThemeFactory.text_scale))
const ART_DIR := "res://assets/village/"
const REALISTIC_ART_DIR := "res://assets/village/realistic/"
const BAKED_SNOW_HOUSES := [
	"outer_pilgrim_house", "outer_gate_tower", "outer_bakery", "outer_candle_shed", "outer_wood_belfry",
	"infirmary_hut", "monks_refectory", "winter_bathhouse", "snow_bell_tower", "crypt_entry_winter",
]
## Вид дома -> [картинка, ширина на поле в долях h.size.x, дверь на картинке в долях].
## Картинка ставится так, чтобы низ двери пришёлся в h.pos: туда же встаёт очередь.
const HOUSE_ART := {
	# Новый вариант дома согласован с ростом жителя: порог совпадает с землёй,
	# высота проёма почти равна FIG_TOP, чтобы взрослый не выглядел великаном.
	HouseDef.Kind.HOME: ["proportions/house_scaled", 1.4, Rect2(0.18, 0.44, 0.21, 0.50)],
	HouseDef.Kind.BARN: ["barn", 1.45, Rect2(0.19, 0.55, 0.26, 0.40)],
	HouseDef.Kind.CHURCH: ["proportions/church_adult", 2.30, Rect2(0.27, 0.63, 0.14, 0.34)],
	HouseDef.Kind.CELLAR: ["cellar", 1.4, Rect2(0.23, 0.14, 0.30, 0.65)],
	HouseDef.Kind.GARAGE: ["garage", 1.25, Rect2(0.10, 0.48, 0.25, 0.40)],
	HouseDef.Kind.SHED: ["shed", 1.4, Rect2(0.17, 0.40, 0.18, 0.45)],
}
## Контуры верхних скатов для слоя снега. Координаты внутри PNG, 0..1.
## Плоские стены и окна в маски не попадают; отдельные профили нужны для арта станции.
const ROOF_SNOW_PROFILES := {
	"proportions/house_scaled": [
		[Vector2(0.04, 0.54), Vector2(0.28, 0.14), Vector2(0.54, 0.60), Vector2(0.48, 0.66)],
		[Vector2(0.28, 0.14), Vector2(0.72, 0.08), Vector2(0.98, 0.46), Vector2(0.56, 0.63)],
	],
	"house": [
		[Vector2(0.04, 0.54), Vector2(0.28, 0.14), Vector2(0.54, 0.60), Vector2(0.48, 0.66)],
		[Vector2(0.28, 0.14), Vector2(0.72, 0.08), Vector2(0.98, 0.46), Vector2(0.56, 0.63)],
	],
	"barn": [
		[Vector2(0.04, 0.55), Vector2(0.29, 0.08), Vector2(0.56, 0.61), Vector2(0.50, 0.68)],
		[Vector2(0.29, 0.08), Vector2(0.79, 0.02), Vector2(0.99, 0.45), Vector2(0.56, 0.63)],
	],
	"church": [
		[Vector2(0.02, 0.52), Vector2(0.29, 0.32), Vector2(0.55, 0.57), Vector2(0.49, 0.63)],
		[Vector2(0.29, 0.32), Vector2(0.76, 0.28), Vector2(0.98, 0.48), Vector2(0.55, 0.60)],
	],
	"proportions/church_adult": [
		[Vector2(0.02, 0.52), Vector2(0.29, 0.32), Vector2(0.55, 0.57), Vector2(0.49, 0.63)],
		[Vector2(0.29, 0.32), Vector2(0.76, 0.28), Vector2(0.98, 0.48), Vector2(0.55, 0.60)],
	],
	"cellar": [[Vector2(0.12, 0.39), Vector2(0.50, 0.08), Vector2(0.90, 0.35), Vector2(0.81, 0.55), Vector2(0.48, 0.64), Vector2(0.18, 0.55)]],
	"garage": [
		[Vector2(0.04, 0.55), Vector2(0.30, 0.15), Vector2(0.56, 0.60), Vector2(0.49, 0.67)],
		[Vector2(0.30, 0.15), Vector2(0.75, 0.09), Vector2(0.98, 0.47), Vector2(0.56, 0.63)],
	],
	"shed": [[Vector2(0.08, 0.52), Vector2(0.48, 0.20), Vector2(0.92, 0.49), Vector2(0.52, 0.62)]],
	"station_house": [
		[Vector2(0.31, 0.18), Vector2(0.83, 0.17), Vector2(0.98, 0.47), Vector2(0.61, 0.59)],
		[Vector2(0.02, 0.53), Vector2(0.31, 0.18), Vector2(0.59, 0.58), Vector2(0.53, 0.64)],
		[Vector2(0.02, 0.53), Vector2(0.34, 0.54), Vector2(0.31, 0.62), Vector2(0.06, 0.60)],
	],
	"station_house_tall": [
		[Vector2(0.31, 0.18), Vector2(0.83, 0.17), Vector2(0.98, 0.47), Vector2(0.61, 0.59)],
		[Vector2(0.02, 0.53), Vector2(0.31, 0.18), Vector2(0.59, 0.58), Vector2(0.53, 0.64)],
		[Vector2(0.02, 0.53), Vector2(0.34, 0.54), Vector2(0.31, 0.62), Vector2(0.06, 0.60)],
	],
	"station_house_adult": [
		[Vector2(0.49, 0.23), Vector2(0.83, 0.18), Vector2(0.99, 0.40), Vector2(0.99, 0.48), Vector2(0.53, 0.61)],
		[Vector2(0.03, 0.45), Vector2(0.42, 0.16), Vector2(0.55, 0.40), Vector2(0.51, 0.57)],
	],
	"station_hut": [
		[Vector2(0.12, 0.29), Vector2(0.35, 0.16), Vector2(0.85, 0.17), Vector2(0.98, 0.31), Vector2(0.62, 0.47), Vector2(0.33, 0.42)],
	],
	"station_hut_tall": [
		[Vector2(0.12, 0.29), Vector2(0.35, 0.16), Vector2(0.85, 0.17), Vector2(0.98, 0.31), Vector2(0.62, 0.47), Vector2(0.33, 0.42)],
	],
	"station_warehouse": [
		[Vector2(0.02, 0.43), Vector2(0.27, 0.17), Vector2(0.50, 0.50), Vector2(0.44, 0.56)],
		[Vector2(0.27, 0.17), Vector2(0.97, 0.02), Vector2(0.99, 0.31), Vector2(0.50, 0.51)],
	],
	"station_warehouse_adult": [
		[Vector2(0.02, 0.43), Vector2(0.27, 0.17), Vector2(0.50, 0.50), Vector2(0.44, 0.56)],
		[Vector2(0.27, 0.17), Vector2(0.97, 0.02), Vector2(0.99, 0.31), Vector2(0.50, 0.51)],
	],
	"station_wagon": [[Vector2(0.02, 0.27), Vector2(0.14, 0.17), Vector2(0.84, 0.16), Vector2(0.99, 0.27), Vector2(0.95, 0.35), Vector2(0.06, 0.36)]],
	"station_water": [[Vector2(0.10, 0.28), Vector2(0.50, 0.11), Vector2(0.90, 0.28), Vector2(0.86, 0.39), Vector2(0.50, 0.52), Vector2(0.13, 0.39)]],
	"station_water_adult": [[Vector2(0.10, 0.28), Vector2(0.50, 0.11), Vector2(0.90, 0.28), Vector2(0.86, 0.39), Vector2(0.50, 0.52), Vector2(0.13, 0.39)]],
	"cells": [[Vector2(0.03, 0.42), Vector2(0.32, 0.15), Vector2(0.95, 0.29), Vector2(0.61, 0.56)]],
	"cathedral": [
		[Vector2(0.02, 0.48), Vector2(0.27, 0.28), Vector2(0.55, 0.55), Vector2(0.49, 0.62)],
		[Vector2(0.27, 0.28), Vector2(0.90, 0.20), Vector2(0.99, 0.39), Vector2(0.55, 0.57)],
	],
	"crypt": [[Vector2(0.10, 0.36), Vector2(0.51, 0.08), Vector2(0.91, 0.35), Vector2(0.80, 0.51), Vector2(0.48, 0.58), Vector2(0.17, 0.51)]],
	"belltower": [
		[Vector2(0.31, 0.14), Vector2(0.52, 0.07), Vector2(0.76, 0.20), Vector2(0.53, 0.31)],
		[Vector2(0.12, 0.47), Vector2(0.48, 0.34), Vector2(0.93, 0.49), Vector2(0.56, 0.65)],
	],
	"refectory": [
		[Vector2(0.02, 0.53), Vector2(0.28, 0.17), Vector2(0.54, 0.59), Vector2(0.48, 0.66)],
		[Vector2(0.28, 0.17), Vector2(0.76, 0.14), Vector2(0.99, 0.47), Vector2(0.55, 0.61)],
	],
	"dugout": [[Vector2(0.10, 0.34), Vector2(0.50, 0.08), Vector2(0.91, 0.34), Vector2(0.82, 0.50), Vector2(0.48, 0.57), Vector2(0.18, 0.50)]],
	"hermitage": [
		[Vector2(0.04, 0.53), Vector2(0.30, 0.27), Vector2(0.55, 0.57), Vector2(0.49, 0.64)],
		[Vector2(0.30, 0.27), Vector2(0.80, 0.20), Vector2(0.98, 0.48), Vector2(0.55, 0.59)],
	],
	"mill": [
		[Vector2(0.15, 0.35), Vector2(0.39, 0.12), Vector2(0.59, 0.53), Vector2(0.53, 0.60)],
		[Vector2(0.39, 0.12), Vector2(0.91, 0.06), Vector2(0.98, 0.39), Vector2(0.59, 0.54)],
	],
	"mill_adult": [
		[Vector2(0.15, 0.35), Vector2(0.39, 0.12), Vector2(0.59, 0.53), Vector2(0.53, 0.60)],
		[Vector2(0.39, 0.12), Vector2(0.91, 0.06), Vector2(0.98, 0.39), Vector2(0.59, 0.54)],
	],
	"miller": [
		[Vector2(0.02, 0.53), Vector2(0.31, 0.14), Vector2(0.57, 0.57), Vector2(0.51, 0.65)],
		[Vector2(0.31, 0.14), Vector2(0.80, 0.07), Vector2(0.98, 0.44), Vector2(0.57, 0.59)],
	],
	"miller_tall": [
		[Vector2(0.02, 0.53), Vector2(0.31, 0.14), Vector2(0.57, 0.57), Vector2(0.51, 0.65)],
		[Vector2(0.31, 0.14), Vector2(0.80, 0.07), Vector2(0.98, 0.44), Vector2(0.57, 0.59)],
	],
	"miller_tall_adult": [
		[Vector2(0.02, 0.53), Vector2(0.31, 0.14), Vector2(0.57, 0.57), Vector2(0.51, 0.65)],
		[Vector2(0.31, 0.14), Vector2(0.80, 0.07), Vector2(0.98, 0.44), Vector2(0.57, 0.59)],
	],
	"smithy": [
		[Vector2(0.02, 0.53), Vector2(0.30, 0.18), Vector2(0.55, 0.59), Vector2(0.49, 0.66)],
		[Vector2(0.30, 0.18), Vector2(0.78, 0.13), Vector2(0.98, 0.45), Vector2(0.56, 0.60)],
	],
}
const SNOW_ROOF_TEXTURE := "res://assets/weather/snow_ground.jpg"
static var _snow_roof_texture: Texture2D
## Земля посёлка — одна картинка днём и одна ночью (Nano Banana, 2400×1792, уменьшены).
## Площадь на картинке (центр 1320×1060 px, полуоси 660×340) совпадает с площадью посёлка.
const GROUND_FILES: PackedStringArray = ["ground_day", "ground_night"]
const GROUND_RECT := Rect2(-88.8, 31.6, 816.0, 609.3)   ## деревня; у другой карты — VillageDef.ground_rect
const ART_FILES: PackedStringArray = ["lamp_day", "lamp_night",
	"well", "woodpile", "barrel", "talisman", "talisman_cracked", "talisman_broken", "boards", "hatch"]
## Небо, дальний лес, ветки, туман и дым — общие для всех карт и стран.
const MAP_FILES: PackedStringArray = ["sky_day.jpg", "sky_dusk.jpg", "sky_night.jpg", "treeline_day.png", "treeline_night.png",
	"branches.png", "fog.png", "smoke.png", "puddles.png", "footprints.png", "blood_mud.png"]
## Где у дома труба на картинке (доли ширины и высоты, дом не отражён). Нет в списке — дом без трубы.
const CHIMNEY := {HouseDef.Kind.HOME: Vector2(0.62, 0.05), HouseDef.Kind.CHURCH: Vector2(0.76, 0.39), HouseDef.Kind.GARAGE: Vector2(0.72, 0.04)}


## Фоны и графика общие для всех языков. Локаль меняет только текст.
func _load_art() -> void:
	_tex.clear()
	_realistic.clear()
	_art_chapter = String(Game.chapter.get("id", ""))
	var chapter_world: Dictionary = Game.chapter.get("world", {})
	if Game.chapter.is_empty() and not def.solo_scenery.is_empty():
		chapter_world = Campaign.chapter(def.solo_scenery).get("world", {})
	var chapter_visuals: Dictionary = chapter_world.get("visuals", {})
	for f: String in ART_FILES:
		var realistic_path := REALISTIC_ART_DIR + f + ".png"
		var has_realistic := ResourceLoader.exists(realistic_path)
		_realistic[f] = has_realistic
		var source_path := realistic_path if has_realistic else ART_DIR + f + ".png"
		_tex[f] = load(source_path) as Texture2D
	var fence_path := REALISTIC_ART_DIR + "fence.png"
	_realistic["fence"] = ResourceLoader.exists(fence_path)
	_tex["fence"] = load(fence_path) as Texture2D if _realistic["fence"] else null
	_tex["door_ajar"] = null
	for ajar_dir: String in [REALISTIC_ART_DIR, ART_DIR]:
		if _tex["door_ajar"] == null and ResourceLoader.exists(ajar_dir + "door_ajar.png"):
			_tex["door_ajar"] = load(ajar_dir + "door_ajar.png") as Texture2D
	var photo_path := ground_photo_path(def.ground)
	var explicit_ground := bool(chapter_world.get("ground_override", false))
	var explicit_ground_day := String(chapter_visuals.get("ground_day", "")) if explicit_ground else ""
	var explicit_ground_night := String(chapter_visuals.get("ground_night", "")) if explicit_ground else ""
	var has_explicit_ground := not explicit_ground_day.is_empty() and ResourceLoader.exists(explicit_ground_day)
	_photo_ground = has_explicit_ground or ResourceLoader.exists(photo_path)
	_ground_is_composite = _photo_ground
	if has_explicit_ground:
		var day_ground := load(explicit_ground_day) as Texture2D
		var night_ground := load(explicit_ground_night) as Texture2D if ResourceLoader.exists(explicit_ground_night) else day_ground
		_tex["ground_day"] = day_ground
		_tex["ground_night"] = night_ground
	elif _photo_ground:
		var photo := load(photo_path) as Texture2D
		_tex["ground_day"] = photo
		_tex["ground_night"] = photo
	else:
		for g: String in GROUND_FILES:
			var ground_name := g.replace("ground", def.ground)
			var realistic_ground := REALISTIC_ART_DIR + ground_name + ".png"
			if not ResourceLoader.exists(realistic_ground):
				realistic_ground = REALISTIC_ART_DIR + ground_name + ".jpg"
			var chapter_path := String(chapter_visuals.get(g, ""))
			var ground_path := ART_DIR + ground_name + ".jpg"
			if ResourceLoader.exists(realistic_ground):
				ground_path = realistic_ground
			if not chapter_path.is_empty() and ResourceLoader.exists(chapter_path):
				ground_path = chapter_path
			_ground_is_composite = _ground_is_composite or not ground_path.begins_with(REALISTIC_ART_DIR)
			_tex[g] = load(ground_path) as Texture2D
	var mask_base := ART_DIR + "water_" + def.ground
	var suffix := "_photo.png" if _photo_ground else ("_painted.png" if _ground_is_composite else "_real.png")
	var mask_path := mask_base + suffix
	if def.ground == "ground_winter_yard":
		mask_path = mask_base + "_photo.svg"
	water_mask_path = mask_path if ResourceLoader.exists(mask_path) else (mask_base + ".png" if ResourceLoader.exists(mask_base + ".png") else "")
	var chapter_water_mask := String(chapter_visuals.get("water_mask", ""))
	if not chapter_water_mask.is_empty() and ResourceLoader.exists(chapter_water_mask):
		water_mask_path = chapter_water_mask
	if not def.uses_water_mask:
		water_mask_path = ""
	if is_instance_valid(_backdrop):
		_backdrop.visible = not def.full_forest_backdrop
	if is_instance_valid(_forest):
		_forest.visible = not _ground_is_composite
	var real_sky := true                         # настоящее небо есть: старое не грузим, это 18 МиБ видеопамяти зря (TASK-095)
	for f: String in ["sky_day", "sky_dusk", "sky_night"]:
		real_sky = real_sky and ResourceLoader.exists(REALISTIC_ART_DIR + f + ".jpg")
	for f: String in MAP_FILES:
		var map_key := f.get_basename()
		if real_sky and map_key.begins_with("sky_"):
			_tex.erase(map_key)
			continue
		var chapter_path := String(chapter_visuals.get(map_key, ""))
		var map_path := ART_DIR + f
		if not chapter_path.is_empty() and ResourceLoader.exists(chapter_path):
			map_path = chapter_path
		_tex[map_key] = load(map_path) as Texture2D
	for f: String in ["sky_day", "sky_dusk", "sky_night"]:
		var realistic_sky := REALISTIC_ART_DIR + f + ".jpg"
		if ResourceLoader.exists(realistic_sky):
			_tex["real_" + f] = load(realistic_sky) as Texture2D
	if is_instance_valid(_backdrop):
		_backdrop.refresh_wind_sky()


static func ground_photo_path(ground: String) -> String:
	if ground == "ground_winter_yard":
		return ART_DIR + "ground_winter_yard.png"
	if ground == "ground_monastery" and ResourceLoader.exists(REALISTIC_ART_DIR + "ground_monastery_day.png") and ResourceLoader.exists(REALISTIC_ART_DIR + "ground_monastery_night.png"):
		return ""
	if ground == "ground_station" and ResourceLoader.exists(REALISTIC_ART_DIR + "ground_station_day.png") and ResourceLoader.exists(REALISTIC_ART_DIR + "ground_station_night.png"):
		return ""
	return REALISTIC_ART_DIR + "photo/" + ground + ".webp"


## Дома слева от площади смотрят дверью вправо, к площади: картинку отражаем.
## Гараж тоже отражён: так он уходит влево от двери и не закрывает поленницу.
func _flip(h: HouseDef) -> bool:
	if h.art.begins_with("a1c2_"):
		return h.pos.x > def.square_center.x + 80.0
	if h.art.begins_with("posad_"):
		return false
	if h.art == "mill_yard_miller_house":
		return true
	if h.art.begins_with("rail_"):
		return h.art == "rail_goods_shed" or h.art == "rail_workshop" or h.art == "rail_lineman"
	return h.pos.x < def.square_center.x - 20.0 or h.kind == HouseDef.Kind.GARAGE


func _art(h: HouseDef) -> Array:
	var art: Array = HOUSE_ART.get(h.kind, HOUSE_ART[HouseDef.Kind.HOME])
	if not h.art.is_empty():
		art = ["maps/" + h.art, h.art_w, h.art_door]
	var key: String = art[0]
	if not _tex.has(key + "_day"):
		var realistic_day := REALISTIC_ART_DIR + key + "_day.png"
		var has_realistic := ResourceLoader.exists(realistic_day)
		var day_path := realistic_day if has_realistic else ART_DIR + key + "_day.png"
		_tex[key + "_day"] = load(day_path) as Texture2D
		_realistic[key] = has_realistic
		_realistic[key + "_day"] = has_realistic
		var night_path := (REALISTIC_ART_DIR if has_realistic else ART_DIR) + key + "_night.png"
		_tex[key + "_night"] = load(night_path) as Texture2D if ResourceLoader.exists(night_path) else null
	return art


## Где на поле картинка дома (в координатах посёлка).
func ground_texture() -> Texture2D:
	return _tex.get("ground_day")


## Картинка земли для поиска травянистых мест. Пустая, если текстуры нет.
func ground_image() -> Image:
	var t: Texture2D = _tex.get("ground_day")
	if t == null:
		return null
	return t.get_image()


## Вода на земле: белое в маске assets/village/<земля>.png с приставкой water_. Нет файла: воды нет.
## Дома и дела на воду не ставим, самотест это проверяет.
func water_image() -> Image:
	if water_mask_path.is_empty():
		return null
	if not _water_cache.has(water_mask_path):
		var texture := load(water_mask_path) as Texture2D
		_water_cache[water_mask_path] = texture.get_image() if texture != null else null
	return _water_cache[water_mask_path]


func water_at(p: Vector2) -> bool:
	var img := water_image()
	if img == null:
		return false
	var gr := def.ground_rect
	var u := int((p.x - gr.position.x) / gr.size.x * img.get_width())
	var v := int((p.y - gr.position.y) / gr.size.y * img.get_height())
	if u < 0 or v < 0 or u >= img.get_width() or v >= img.get_height():
		return false
	return img.get_pixel(u, v).r > 0.5


## Какая доля прямоугольника стоит на воде.
func water_share(r: Rect2) -> float:
	var hit := 0
	var total := 0
	var y := r.position.y
	while y <= r.end.y:
		var x := r.position.x
		while x <= r.end.x:
			total += 1
			if water_at(Vector2(x, y)):
				hit += 1
			x += 6.0
		y += 6.0
	return float(hit) / maxf(total, 1)


func house_rect(h: HouseDef) -> Rect2:
	var a := _art(h)
	var tex: Texture2D = _tex[a[0] + "_day"]
	var w: float = h.size.x * a[1]
	var hh := w * tex.get_height() / tex.get_width()
	var door: Rect2 = a[2]
	var ax := door.get_center().x
	if _flip(h):
		ax = 1.0 - ax
	return Rect2(h.pos.x - ax * w, h.pos.y - door.end.y * hh, w, hh)


## Пивот глубины совпадает с видимым основанием картинки, включая нижний напуск под порогом.
func house_depth_y(h: HouseDef) -> float:
	var r := house_rect(h)
	return maxf(h.pos.y, lerpf(h.pos.y, r.end.y, 0.82))


## Персонажи обходят всю видимую ширину крыши, а не только центр фасада.
func house_occlusion_rect(h: HouseDef) -> Rect2:
	var r := house_rect(h)
	return Rect2(r.position.x + r.size.x * 0.08, r.position.y, r.size.x * 0.84, maxf(0.0, h.pos.y - r.position.y))


## Дверь дома на поле: доски у заколоченных, оберег рядом.
func door_rect(h: HouseDef) -> Rect2:
	var r := house_rect(h)
	var d: Rect2 = _art(h)[2]
	var x := d.position.x if not _flip(h) else 1.0 - d.end.x
	return Rect2(r.position.x + x * r.size.x, r.position.y + d.position.y * r.size.y, d.size.x * r.size.x, d.size.y * r.size.y)


func _night_mod(n: float) -> Color:
	return (Color.WHITE.lerp(def.color_grade, 0.12) * season_mod()).lerp(Art.NIGHT_TINT, n)


## Картинка в прямоугольник; flip — зеркально по горизонтали.
func _blit(ci: CanvasItem, tex: Texture2D, r: Rect2, flip: bool, mod: Color = Color(1, 1, 1)) -> void:
	var off := Vector2.ZERO if ci == self else -(ci as Node2D).position
	if flip:
		ci.draw_set_transform(Vector2(r.end.x, r.position.y) + off, 0.0, Vector2(-1, 1))
		ci.draw_texture_rect(tex, Rect2(Vector2.ZERO, r.size), false, mod)
		ci.draw_set_transform(off)
	else:
		ci.draw_texture_rect(tex, r, false, mod)


## Реквизит для вида (телега, стог, пугало…): низ по центру в точке p, ширина w.
func _decor_prop(ci: CanvasItem, id: String, p: Vector2, w: float, flip: bool, n: float) -> void:
	var tex: Texture2D = _tex.get(id)
	if tex == null:
		return
	var h := w * tex.get_height() / tex.get_width()
	_draw_contact_shadow(ci, p + Vector2(0, -3), w * 0.72, 18.0, 0.18)
	_cast_shadow(ci, tex, Rect2(p.x - w * 0.5, p.y - h, w, h), flip, p, n)
	_blit(ci, tex, Rect2(p.x - w * 0.5, p.y - h, w, h), flip, _night_mod(n).darkened(0.06))


## Реквизит: низ по центру в точке p, ширина w.
func _prop(ci: CanvasItem, tex: Texture2D, p: Vector2, w: float, n: float, baked_shadow: bool = false) -> void:
	var h := w * tex.get_height() / tex.get_width()
	if not baked_shadow:
		_draw_contact_shadow(ci, p + Vector2(0, -3), w * 0.72, 18.0, 0.18)
		_cast_shadow(ci, tex, Rect2(p.x - w * 0.5, p.y - h, w, h), false, p, n)
	_blit(ci, tex, Rect2(p.x - w * 0.5, p.y - h, w, h), false, _night_mod(n))


const SHADOW_KX := 0.4                    ## на сколько вправо уходит точка предмета на единицу её высоты
const SHADOW_KY := 0.17                   ## и вниз: тень ложится на землю косо и плоско


## Сила тени: днём заметная, ночью слабая лунная, под облаками и в тумане мягче. На упрощённой графике тени нет.
func shadow_alpha(n: float) -> float:
	if simplified_graphics:
		return 0.0
	var a := lerpf(0.3, 0.08, clampf(n, 0.0, 1.0))
	if bool(weather_state.get("active", false)):
		var gloom := float(weather_state.get("power", 0.0)) * 0.6 + float(weather_state.get("fog", 0.0)) * 0.5
		a *= 1.0 - 0.6 * clampf(gloom, 0.0, 0.85)
	return a


## Падающая тень: та же картинка, перевёрнутая вокруг линии основания и сдвинутая вправо и вниз,
## чёрная с прозрачностью. Три копии с разным наклоном дают мягкий край. Рисует движок, без полигонов.
## base — точка на земле у основания предмета, reach — длина тени относительно обычной.
func _cast_shadow(ci: CanvasItem, tex: Texture2D, r: Rect2, flip: bool, base: Vector2, n: float, reach: float = 1.0) -> void:
	var alpha := shadow_alpha(n)
	if alpha <= 0.01 or tex == null:
		return
	var off := Vector2.ZERO if ci == self else -(ci as Node2D).position
	var local := Transform2D(Vector2(-1.0 if flip else 1.0, 0.0), Vector2(0.0, 1.0),
		Vector2(r.end.x if flip else r.position.x, r.position.y))
	var to_base := Transform2D(Vector2.RIGHT, Vector2.DOWN, base)
	var from_base := Transform2D(Vector2.RIGHT, Vector2.DOWN, -base)
	var shift := Transform2D(Vector2.RIGHT, Vector2.DOWN, off)
	for spread: float in [0.86, 1.0, 1.16]:
		var proj := Transform2D(Vector2(1.0, 0.0), Vector2(-SHADOW_KX * reach * spread, -SHADOW_KY * reach), Vector2.ZERO)
		ci.draw_set_transform_matrix(shift * to_base * proj * from_base * local)
		ci.draw_texture_rect(tex, Rect2(Vector2.ZERO, r.size), false, Color(0.02, 0.02, 0.03, alpha * 0.4))
	ci.draw_set_transform(off)


func _draw_contact_shadow(ci: CanvasItem, p: Vector2, w: float, h: float, alpha: float) -> void:
	if _contact_shadow_texture == null:
		_contact_shadow_texture = _soft_texture()
	var offset := Vector2.ZERO if ci == self else -(ci as Node2D).position
	ci.draw_texture_rect(_contact_shadow_texture, Rect2(p.x - w * 0.5 + offset.x,
		p.y - h * 0.5 + offset.y, w, h), false, Color(0.025, 0.02, 0.03, alpha))


## Дом: дневная картинка, к ночи темнеет; когда в доме загорается свет, поверх ложится
## ночная картинка с горящими окнами. state: 0 — фон, 1 — открытое убежище, 2 — заколоченное.
func _draw_house(ci: CanvasItem, h: HouseDef, state: int, n: float, lit: float, tal: int) -> void:
	var a := _art(h)
	var r := house_rect(h)
	var flip := _flip(h)
	# Опора в центре основания картинки, а не в точке двери у её края.
	var foundation := Vector2(r.get_center().x, lerpf(h.pos.y, r.end.y, 0.45))
	_draw_contact_shadow(ci, foundation, r.size.x * 0.88, clampf(r.size.y * 0.16, 18.0, 30.0),
		lerpf(0.22, 0.28, n))
	var mod := _night_mod(n)
	if state == 2:
		mod = mod.darkened(0.32)
	elif state == 0:
		mod = mod.darkened(0.08)
	var night_tex: Texture2D = _tex.get(a[0] + "_night")
	if night_tex == null and state != 2:
		# у картинки нет ночной пары: жилой дом ночью теплеет, будто внутри горит свет
		mod = mod.lerp(Color(1.0, 0.82, 0.6), 0.42 * lit)
	_cast_shadow(ci, _tex[a[0] + "_day"], r, flip, foundation, n)
	_blit(ci, _tex[a[0] + "_day"], r, flip, mod)
	if state != 2 and lit > 0.0 and night_tex != null:
		_blit(ci, night_tex, r, flip, Color(1, 1, 1, lit * (1.0 if state == 1 else 0.85)))
	var baked_snow := h.art in BAKED_SNOW_HOUSES or h.art.begins_with("winter_yard_") or String(a[0]).ends_with("_snow")
	if snow_cover > 0.02 and not baked_snow:
		_draw_roof_snow(ci, r, flip, String(a[0]), n)
	if h.kind == HouseDef.Kind.BARN and not h.art.begins_with("rail_") and not baked_snow:
		_draw_barn_shutter(ci, r, flip, n)
	var dr := door_rect(h)
	if state == 1:
		_draw_talisman(ci, dr, flip, n, tal)
	elif state == 2:
		_draw_boards(ci, dr, flip, n)


## Текстурированное снежное покрытие лежит только на верхних скатах спрайта.
## Текстура земли даёт естественную зернистость, а прозрачность зависит от накопления снега.
func _draw_roof_snow(ci: CanvasItem, r: Rect2, flip: bool, art_key: String, n: float) -> void:
	var profile: Array = ROOF_SNOW_PROFILES.get(art_key.trim_prefix("maps/"), [])
	if profile.is_empty():
		return
	if _snow_roof_texture == null:
		_snow_roof_texture = load(SNOW_ROOF_TEXTURE) as Texture2D
	if _snow_roof_texture == null:
		return
	(ci as VillageProp).snow_pass(_snow_roof_texture)
	var amount := clampf(snow_cover, 0.0, 0.92)
	var snow_tint := Color(0.94, 0.97, 1.0, amount).lerp(Color(0.68, 0.77, 0.94, amount), n * 0.45)
	for surface: Array in profile:
		if surface.size() < 3:
			continue
		var points := PackedVector2Array()
		var uvs := PackedVector2Array()
		for uv: Vector2 in surface:
			var mirrored_x := 1.0 - uv.x if flip else uv.x
			# VillageProp уже сдвигает свой холст через draw_set_transform(-position).
			# Оставляем мировые координаты дома, как в _blit и остальных слоях.
			points.append(r.position + Vector2(mirrored_x * r.size.x, uv.y * r.size.y))
			uvs.append(uv + Vector2(2, 0))
		ci.draw_polygon(points, PackedColorArray([snow_tint]), uvs, _tex[art_key + "_day"])


## Дверь, оставленная открытой после изгнания: створка покачивается, от порыва ветра распахивается шире.
## Положен файл door_ajar.png (realistic/ или village/) — рисуем его, иначе тёмный проём и кромка створки.
func _draw_ajar(ci: CanvasItem, door: Rect2, flip: bool, n: float) -> void:
	var k := ajar_open()
	var tex: Texture2D = _tex.get("door_ajar")
	if tex != null:
		var grow := 0.88 + 0.24 * k
		var w := door.size.x * grow
		var x := door.position.x if not flip else door.end.x - w
		_blit(ci, tex, Rect2(x, door.position.y, w, door.size.y), flip, _night_mod(n))
		return
	var edge := door.position.x if not flip else door.end.x
	var dir := 1.0 if not flip else -1.0
	var leaf := edge + dir * door.size.x * k
	var back := edge + dir * door.size.x * (k - 0.1)
	var dark := PackedVector2Array([Vector2(edge, door.position.y), Vector2(leaf, door.position.y + 3.0), Vector2(back, door.end.y), Vector2(edge, door.end.y)])
	if flip:
		dark.reverse()
	ci.draw_colored_polygon(dark, Color("100e13"))
	ci.draw_line(Vector2(leaf, door.position.y + 3.0), Vector2(back, door.end.y), Color("856849") * _night_mod(n), 2.0)


## Насколько открыта дверь изгнанного (доля ширины двери, 0,2–0,85): ветер качает, порыв распахивает.
func ajar_open() -> float:
	return clampf(0.46 + 0.07 * sin(_t * 0.8) + 0.05 * sin(_t * 1.9 + 1.3) + 0.28 * _gust * sin(_t * 6.0), 0.2, 0.85)


## Раз в 6–11 с порыв: дверь скрипит и распахивается. Дверь перерисовывается ~15 раз в секунду.
func _ajar_step(delta: float) -> void:
	_gust = maxf(0.0, _gust - delta * 0.6)
	var ajar := ajar_houses()
	if ajar.is_empty():
		return
	_creak_in -= delta
	if _creak_in <= 0.0:
		creak_now()
	_ajar_acc += delta
	if _ajar_acc >= 0.066:
		_ajar_acc = 0.0
		for i in ajar:
			if i < _props.size():
				_props[i].queue_redraw()


func creak_now() -> void:
	_creak_in = randf_range(6.0, 11.0)
	_gust = 1.0
	if modulate.a > 0.3 and is_visible_in_tree() and Sfx.has_sound(&"creak"):
		Sfx.play(&"creak", randf_range(0.8, 0.95), -24.0)


## Закрытая створка на чердаке сарая: убирает чёрный проём, похожий на пропавшую текстуру.
const BARN_SHUTTER_PATH := "res://assets/village/realistic/barn_shutter.png"
static var _barn_shutter: Texture2D


func _draw_barn_shutter(ci: CanvasItem, house: Rect2, flip: bool, n: float) -> void:
	if _barn_shutter == null and ResourceLoader.exists(BARN_SHUTTER_PATH):
		_barn_shutter = load(BARN_SHUTTER_PATH) as Texture2D
	if _barn_shutter == null:
		return
	var nx0 := 0.29 if not flip else 0.52
	var nx1 := 0.48 if not flip else 0.71
	var panel := Rect2(house.position.x + house.size.x * nx0, house.position.y + house.size.y * 0.29,
		house.size.x * (nx1 - nx0), house.size.y * 0.20)
	_blit(ci, _barn_shutter, panel, flip, _night_mod(n).darkened(0.14))


## Заколоченная дверь: две доски крест-накрест поверх двери.
func _draw_boards(ci: CanvasItem, dr: Rect2, flip: bool, n: float) -> void:
	var w := clampf(maxf(dr.size.x * 1.35, dr.size.y * 0.85), 22.0, 60.0)
	var hh: float = w * _tex.boards.get_height() / _tex.boards.get_width()
	var c := dr.get_center()
	_blit(ci, _tex.boards, Rect2(c.x - w * 0.5, c.y - hh * 0.5, w, hh), flip, _night_mod(n).darkened(0.1))


## Оберег на стене у двери, со стороны от площади. tal: 2 целый, 1 треснул, 0 расколот.
func _draw_talisman(ci: CanvasItem, dr: Rect2, flip: bool, n: float, tal: int) -> void:
	var w := clampf(dr.size.x * 0.75, 20.0, 26.0)
	var hh: float = w * _tex.talisman.get_height() / _tex.talisman.get_width()
	var cx := dr.position.x - w * 0.62 if not flip else dr.end.x + w * 0.62
	var r := Rect2(cx - w * 0.5, dr.position.y + dr.size.y * 0.05, w, hh)
	var tex: Texture2D = _tex.talisman if tal >= 2 else (_tex.talisman_cracked if tal == 1 else _tex.talisman_broken)
	_blit(ci, tex, r, false, _night_mod(n * 0.6))


func _title(i: int) -> String:
	return def.shelter_title(i, titles[i] if i < titles.size() else "")


## Ночью на табличке: сколько жителей туда собирается.
func _going_text(i: int) -> String:
	if not show_going or i >= house_going.size():
		return ""
	return " · %d" % house_going[i]


## Табличка с названием убежища в координатах посёлка: над дверью, но не шире картинки дома.
func shelter_label_rect_local(i: int) -> Rect2:
	if i < 0 or i >= open_count:
		return Rect2()
	var layout := _shelter_label_layout()
	return layout[i]


func _invalidate_shelter_label_layout() -> void:
	_shelter_label_layout_frame = -1
	_shelter_label_layout_cache.clear()


func _shelter_label_layout() -> Array[Rect2]:
	var frame := Engine.get_process_frames()
	if _shelter_label_layout_frame == frame and _shelter_label_layout_cache.size() == open_count:
		return _shelter_label_layout_cache
	_shelter_label_layout_frame = frame
	_shelter_label_layout_cache.clear()
	var transform := get_global_transform_with_canvas()
	var field_global := field_rect_global()
	var safe := field_global.grow(-8.0)
	var placed_screen: Array[Rect2] = []
	if Nav.bubbles != null:
		for bubble: Bubbles.Bubble in Nav.bubbles.alive():
			if field_global.intersects(bubble.rect):
				placed_screen.append(bubble.rect.grow(4.0))
	for i in open_count:
		var rect := _shelter_label_base_rect_local(i)
		if safe.size.x > 0.0 and safe.size.y > 0.0:
			rect.position += _shelter_plaque_avoid_actor_shift(rect, safe, transform, placed_screen)
		_shelter_label_layout_cache.append(rect)
		if _wants_shelter_marker(i):
			var a := transform * rect.position
			var b := transform * rect.end
			var screen_rect := Rect2(a, b - a).abs()
			if field_global.intersects(screen_rect):
				placed_screen.append(screen_rect.grow(2.0))
	return _shelter_label_layout_cache


func _shelter_label_base_rect_local(i: int) -> Rect2:
	var h: HouseDef = def.shelters[i]
	var font_size := plaque_size()
	var w := _font.get_string_size(_title(i) + _going_text(i), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 31.0
	# Табличка держится над коньком. Смещение вверх сохраняет её читаемой,
	# когда житель подходит к двери и занимает передний план у фасада.
	var top := h.pos.y - h.size.y - 40.0
	var hr := house_rect(h)
	var x := clampf(h.pos.x - w * 0.5, hr.position.x + 4.0, maxf(hr.position.x + 4.0, hr.end.x - w - 4.0))
	var rect := Rect2(x, top, w, 17.0)
	if _field.size.x <= 0.0 or _field.size.y <= 0.0:
		return rect
	var transform := get_global_transform_with_canvas()
	var house_a := transform * hr.position
	var house_b := transform * hr.end
	var field_global := field_rect_global()
	var safe := field_global.grow(-8.0)
	if safe.size.x <= 0.0 or safe.size.y <= 0.0:
		return rect
	var a := transform * rect.position
	var b := transform * rect.end
	var screen_rect := Rect2(a, b - a).abs()
	if not field_global.grow(80.0).intersects(screen_rect):
		return rect
	var shift := Vector2.ZERO
	if screen_rect.size.x > safe.size.x:
		shift.x = safe.get_center().x - screen_rect.get_center().x
	elif screen_rect.position.x < safe.position.x:
		shift.x = safe.position.x - screen_rect.position.x
	elif screen_rect.end.x > safe.end.x:
		shift.x = safe.end.x - screen_rect.end.x
	if screen_rect.position.y < safe.position.y:
		shift.y = safe.position.y - screen_rect.position.y
	elif screen_rect.end.y > safe.end.y:
		shift.y = safe.end.y - screen_rect.end.y
	if shift != Vector2.ZERO:
		rect.position += transform.affine_inverse().basis_xform(shift)
	return rect


## Табличка остаётся в пределах изображения дома и выбирает свободное место вокруг
## фигур, чтобы название убежища не перекрывало стоящего у фасада жителя.
func _shelter_plaque_avoid_actor_shift(base: Rect2, safe: Rect2, transform: Transform2D, occupied_labels: Array[Rect2] = []) -> Vector2:
	if crowd == null or not is_instance_valid(crowd):
		return Vector2.ZERO
	var a := transform * base.position
	var b := transform * base.end
	var screen_base := Rect2(a, b - a).abs()
	var best_screen_shift := Vector2.ZERO
	var best_cost := INF
	# Геометрия жителей не меняется во время подбора одной таблички. Считаем
	# прямоугольники один раз, а не для каждой точки поисковой сетки.
	var actor_bodies: Array[Rect2] = []
	var actor_names: Array[Rect2] = []
	for actor: VillagerFigure in crowd.figures.values():
		if not is_instance_valid(actor) or not actor.visible or actor.state == VillagerFigure.State.GONE:
			continue
		actor_bodies.append(actor.body_rect_global().grow(16.0))
		if actor.map_show_name:
			actor_names.append(actor.label_rect_global().grow(6.0))
	# У крайнего дома может понадобиться сдвиг дальше обычного радиуса, чтобы
	# табличка целиком вошла в видимую часть карты.
	# Подпись не должна искать свободную площадку через всё поселение: это
	# визуально отрывало название от дома. Если рядом тесно, оставляем ближайший
	# вариант с наименьшим перекрытием вместо переноса на другой конец поля.
	var radius := 96.0
	var step := 12.0
	var cells := ceili(radius / step)
	for ring in range(cells + 1):
		for gy in range(-ring, ring + 1):
			for gx in range(-ring, ring + 1):
				if maxi(absi(gx), absi(gy)) != ring:
					continue
				var screen_shift := Vector2(gx, gy) * step
				if screen_shift.length_squared() > radius * radius:
					continue
				var screen_candidate := Rect2(screen_base.position + screen_shift, screen_base.size)
				if not safe.encloses(screen_candidate):
					continue
				var cost := screen_shift.length() * 0.25
				for occupied: Rect2 in occupied_labels:
					if screen_candidate.intersects(occupied):
						cost += 100000.0 + screen_candidate.intersection(occupied).get_area() * 100.0
				for body: Rect2 in actor_bodies:
					if screen_candidate.intersects(body):
						cost += 100000.0 + screen_candidate.intersection(body).get_area() * 100.0
				for name_rect: Rect2 in actor_names:
					if screen_candidate.intersects(name_rect):
						cost += 100000.0 + screen_candidate.intersection(name_rect).get_area() * 100.0
				if cost < best_cost:
					best_cost = cost
					best_screen_shift = screen_shift
				if cost < 0.01:
					return transform.affine_inverse().basis_xform(screen_shift)
	return transform.affine_inverse().basis_xform(best_screen_shift)


func shelter_label_rect_global(i: int) -> Rect2:
	var r := shelter_label_rect_local(i)
	var transform := get_global_transform_with_canvas()
	var a := transform * r.position
	var b := transform * r.end
	return Rect2(a, b - a).abs()


## Лужи, кровь и следы — плоские картинки на земле, под людьми.
func _draw_traces(n: float) -> void:
	var mod := _night_mod(n)
	if rain:
		var pt: Texture2D = _tex.puddles
		for i in range(def.puddle_spots.size()):
			var sp := def.puddle_spots[i]
			var h := sp.z * pt.get_height() / pt.get_width()
			_blit(self, pt, Rect2(sp.x - sp.z * 0.5, sp.y - h * 0.5, sp.z, h), i % 2 == 1, Color(mod, 0.92))
	if def.rails_y >= 0.0 and not def.rails_in_ground:
		_draw_rails(mod)
	if flooded >= 0 and flooded < def.shelters.size():
		# вода у залитого дома: тёмное пятно с отблеском, поверх земли и под людьми
		var hd: HouseDef = def.shelters[flooded]
		var c := hd.pos + Vector2(0, 16)
		var rx := hd.size.x * 1.05
		var ry := hd.size.y * 0.5
		for k in range(3):
			var pts := PackedVector2Array()
			for i in range(28):
				var a := TAU * i / 28.0
				pts.append(c + Vector2(cos(a) * rx * (1.0 - k * 0.18), sin(a) * ry * (1.0 - k * 0.18)))
			draw_colored_polygon(pts, Color(Color(0.22, 0.36, 0.5).lerp(mod, 0.15), 0.5 + k * 0.14))
		for w in range(3):
			var y := c.y - ry * 0.35 + w * ry * 0.3
			var x0 := c.x - rx * (0.55 - w * 0.12)
			draw_line(Vector2(x0, y), Vector2(x0 + rx * (0.5 + w * 0.1), y - 2.0), Color(0.86, 0.93, 1.0, 0.45), 2.0)
	var ft: Texture2D = _tex.footprints
	for d: Vector2 in trail_doors:
		var from_left := d.x < def.square_center.x
		var w := 118.0
		var h := w * ft.get_height() / ft.get_width()
		# цепочка подходит к порогу сбоку, с края посёлка
		var c := d + Vector2(-w * 0.55 if from_left else w * 0.55, 6.0)
		draw_set_transform(c, 0.0, Vector2(1 if from_left else -1, 1))
		draw_texture_rect(ft, Rect2(-w * 0.5, -h * 0.5, w, h), false, mod.lightened(0.15))
		draw_set_transform(Vector2.ZERO)
	var bt: Texture2D = _tex.blood_mud
	for b: Vector2 in blood_spots:
		var w := 78.0
		var h := w * bt.get_height() / bt.get_width()
		draw_texture_rect(bt, Rect2(b.x - w * 0.5, b.y - h * 0.5, w, h), false, mod.lightened(0.1))


## Реквизит дел: поленница и мостки с ведром у реки. Остальные дела — у колодца,
## фонаря и оберега, которые и так стоят на карте.
func _draw_hatches(n: float, _k: Color) -> void:
	var tex: Texture2D = _tex.get("hatch")
	if tex == null:
		return
	for i: int in [tunnel.x, tunnel.y]:
		if i < 0 or i >= open_count or i >= def.shelters.size():
			continue
		var c := hatch_pos(i)
		var w := 62.0
		var h := w * tex.get_height() / tex.get_width()
		_blit(self, tex, Rect2(c.x - w * 0.5, c.y - h * 0.5, w, h), false, _night_mod(n))


func _draw_well(ci: CanvasItem, n: float) -> void:
	_prop(ci, _tex.well, def.well + Vector2(0, 8), 80.0, n)


## Фонарный столб: фонарь справа на кронштейне, ночью горит, если его заправили днём.
const LAMP_H := 84.0
const LAMP_BASE_X := 0.42                  ## где столб на отражённой картинке, доля ширины


func _draw_lamp_post(ci: CanvasItem, p: Vector2, n: float, on: float = -1.0) -> void:
	if on < 0.0:
		on = n
	var w: float = LAMP_H * _tex.lamp_day.get_width() / _tex.lamp_day.get_height()
	var r := Rect2(p.x - LAMP_BASE_X * w, p.y - LAMP_H * 0.98, w, LAMP_H)
	_draw_contact_shadow(ci, p + Vector2(0, 1), 24.0, 12.0, 0.22)
	_cast_shadow(ci, _tex.lamp_day, r, true, p, n, 0.7)
	_blit(ci, _tex.lamp_day, r, true, _night_mod(n))
	if on > 0.0:
		_blit(ci, _tex.lamp_night, r, true, Color(1, 1, 1, on))


const FENCE_W := 112.0                    ## ширина секции забора, единиц посёлка


## Где забор на поле: секция стоит у края и смотрит внутрь посёлка.
func fence_rect(row: Vector2) -> Rect2:
	var tex: Texture2D = _tex.get("fence")
	var h := FENCE_W * (float(tex.get_height()) / float(tex.get_width()) if tex != null else 0.667)
	var x := row.x - 8.0 if row.x < def.square_center.x else row.x - FENCE_W + 8.0
	return Rect2(x, row.y - h, FENCE_W, h)


## Забор стоит в слое предметов: кто дальше от зрителя, тот за ним, а дом позади не «прорастает» сквозь доски.
func _paint_fence(ci: CanvasItem, row: Vector2) -> void:
	var tex: Texture2D = _tex.get("fence")
	if tex == null:
		return
	var r := fence_rect(row)
	var n := _nq()
	var flip := row.x >= def.square_center.x
	_cast_shadow(ci, tex, r, flip, Vector2(row.x, row.y - r.size.y * 0.1), n, 0.8)
	_blit(ci, tex, r, flip, _night_mod(n))
	if snow_cover > 0.02:
		if _snow_roof_texture == null:
			_snow_roof_texture = load(SNOW_ROOF_TEXTURE) as Texture2D
		(ci as VillageProp).snow_pass(_snow_roof_texture)
		var left := 5.0 if flip else 4.0
		var right := 4.0 if flip else 5.0
		var tint := Color(_night_mod(n), snow_cover)
		ci.draw_polygon(PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]),
			PackedColorArray([tint]), PackedVector2Array([Vector2(left, 0), Vector2(right, 0), Vector2(right, 1), Vector2(left, 1)]), tex)


## Окна загораются по одному: у каждого дома свой порог «ночи». Убежища — раньше.
func _build_thresholds() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_light_th.clear()
	for h: HouseDef in def.shelters:
		_light_th[h] = rng.randf_range(0.32, 0.62)
	for h: HouseDef in def.decor:
		_light_th[h] = rng.randf_range(0.45, 0.85)
	_lamp_th = PackedFloat32Array()
	for i in range(def.lamps.size()):
		_lamp_th.append(rng.randf_range(0.40, 0.70))


## Ночью фонари — настоящие источники света: дома отбрасывают от них тени.
## Днём источники выключены и ничего не стоят. Работает, потому что посёлок
## живёт в своём слое и свет не задевает интерфейс.
func _build_lights() -> void:
	var tex := LightHalo.point_light_texture()
	for i in range(def.lamps.size()):
		var l := PointLight2D.new()
		l.texture = tex
		l.position = def.lamps[i] + Vector2(12, -61)
		l.texture_scale = 1.2
		l.color = def.lamp_color
		l.energy = 0.0
		l.visible = false
		l.shadow_enabled = true
		l.shadow_color = Color(0.01, 0.012, 0.02, 0.3)
		l.shadow_filter = Light2D.SHADOW_FILTER_PCF5
		l.shadow_filter_smooth = 1.5
		add_child(l)
		_lamp_lights.append(l)
	for h: HouseDef in def.shelters + def.decor:
		var occ := LightOccluder2D.new()
		var poly := OccluderPolygon2D.new()
		var hr := house_rect(h)
		var art := _art(h)
		var building: Texture2D = _tex[art[0] + "_day"]
		var outline := _house_shadow_outline(art[0], building)
		if outline.size() >= 3:
			var sx := hr.size.x / building.get_width()
			var sy := hr.size.y / building.get_height()
			var points := PackedVector2Array()
			for point: Vector2 in outline:
				var px := building.get_width() - point.x if _flip(h) else point.x
				points.append(Vector2(px * sx, point.y * sy))
			poly.polygon = points
			occ.position = hr.position
		else:
			var body := hr.grow_individual(-0.15 * hr.size.x, -0.3 * hr.size.y, -0.15 * hr.size.x, 0.0)
			poly.polygon = PackedVector2Array([body.position, Vector2(body.end.x, body.position.y),
				Vector2(body.end.x, h.pos.y - 2), Vector2(body.position.x, h.pos.y - 2)])
		occ.occluder = poly
		add_child(occ)
		_occluders.append(occ)


func _house_shadow_outline(art_id: String, tex: Texture2D) -> PackedVector2Array:
	if _shadow_outline_cache.has(art_id):
		return _shadow_outline_cache[art_id]
	var result := PackedVector2Array()
	if tex == null:
		_shadow_outline_cache[art_id] = result
		return result
	var bitmap := BitMap.new()
	bitmap.create_from_image_alpha(tex.get_image(), 0.75)
	var bounds := Rect2i(0, 0, tex.get_width(), tex.get_height())
	var contours := bitmap.opaque_to_polygons(bounds, 8.0)
	var largest_area := 0.0
	for contour: PackedVector2Array in contours:
		if contour.size() < 3:
			continue
		var area := 0.0
		for i in range(contour.size()):
			area += contour[i].cross(contour[(i + 1) % contour.size()])
		area = absf(area) * 0.5
		if area > largest_area:
			largest_area = area
			result = contour
	_shadow_outline_cache[art_id] = result
	return result




func _lit(h: HouseDef, n: float) -> float:
	var th: float = _light_th.get(h, 0.5)
	return clampf((n - th) / 0.12, 0.0, 1.0)


func _lamp_on(i: int, n: float) -> float:
	var th: float = _lamp_th[i] if i < _lamp_th.size() else 0.5
	return clampf((n - th) / 0.08, 0.0, 1.0)


func _soft_texture() -> GradientTexture2D:
	# Мягкая альфа-маска для теней и частиц (силу задаёт цвет частицы или тени); PointLight2D использует отдельную серую текстуру.
	# Точки задаются массивами: set_color(1, …) после add_point() попадал в точку 0.3, а конец градиента
	# оставался белым и непрозрачным, из-за чего тени и пылинки рисовались светлыми квадратами.
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.3, 0.65, 1.0])
	g.colors = PackedColorArray([Color(1, 1, 1, 1.0), Color(1, 1, 1, 0.62), Color(1, 1, 1, 0.17), Color(1, 1, 1, 0.0)])
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(0.5, 0.0)
	t.width = 128
	t.height = 128
	return t


func _build_glows() -> void:
	for g in _lamp_glows + _house_glows:
		remove_child(g)
		g.queue_free()
	_lamp_glows.clear()
	_house_glows.clear()
	for p: Vector2 in def.lamps:
		_lamp_glows.append(_add_halo(p + Vector2(12, -61), 34.0, def.lamp_color))
	for i in range(open_count):
		var h: HouseDef = def.shelters[i]
		var hr := house_rect(h)
		var y := hr.position.y + hr.size.y * 0.53
		var window_color := def.lamp_color.lerp(Color("e5af71"), 0.44)
		_house_glows.append(_add_halo(Vector2(hr.position.x + hr.size.x * 0.24, y), 20.0, window_color, 0.1))
		_house_glows.append(_add_halo(Vector2(hr.position.x + hr.size.x * 0.76, y), 20.0, window_color, 0.1))


func _add_halo(at: Vector2, radius: float, tint: Color, flicker := 0.2) -> LightHalo:
	var halo := LightHalo.new()
	halo.position = at
	halo.radius = radius
	halo.color = tint
	halo.intensity = 0.0
	halo.flicker = flicker
	halo.z_index = 0
	add_child(halo)
	move_child(halo, crowd.get_index())
	return halo


## Полосы стоят в y-sort толпы: по глубине они проходят за одними объектами и перед другими.
func _build_fog_bands() -> void:
	var tex: Texture2D = _tex.fog
	var half := tex.get_height() * 0.5
	for i in range(FOG_BAND_DEPTHS.size()):
		var b := Sprite2D.new()
		b.name = "FogBand%d" % i
		b.texture = tex
		b.texture_repeat = CanvasItem.TEXTURE_REPEAT_MIRROR
		b.region_enabled = true
		var sc := FOG_BAND_SCALES[i]
		b.scale = Vector2(sc, sc)
		b.region_rect = Rect2(i * 510.0, (i % 2) * half, 3600.0 / sc, half)
		crowd.add_child(b)
		_fog_bands.append(b)
	set_night(night)
	_place_fog_bands()


func _place_fog_bands() -> void:
	for i in range(_fog_bands.size()):
		_fog_bands[i].position = Vector2(FOG_X, def.ground_rect.position.y + def.ground_rect.size.y * FOG_BAND_DEPTHS[i])
	_apply_parallax()


## Дым из труб: из жилых домов, у заколоченных убежищ печь не топят.
func _build_smoke() -> void:
	if _smoke == null:
		return
	for c in _smoke.get_children():
		_smoke.remove_child(c)
		c.queue_free()
	var homes: Array[HouseDef] = []
	for i in range(mini(open_count, def.shelters.size())):
		homes.append(def.shelters[i])
	# Дым идёт только из реально открытых убежищ, не из пустых фоновых домов.
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0.0))
	ramp.add_point(0.15, Color(1, 1, 1, 0.75))
	ramp.add_point(0.6, Color(1, 1, 1, 0.4))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0.0))
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.35))
	grow.add_point(Vector2(1, 1.0))
	var k := 0
	for h: HouseDef in homes:
		var f: Vector2 = h.art_chimney if not h.art.is_empty() else CHIMNEY.get(h.kind, Vector2(-1, -1))
		if f.x < 0.0:
			continue
		var r := house_rect(h)
		var p := CPUParticles2D.new()
		p.texture = _tex.smoke
		p.position = Vector2(r.position.x + r.size.x * (1.0 - f.x if _flip(h) else f.x), r.position.y + r.size.y * f.y - 6.0)
		p.amount = 4 if simplified_graphics else 7
		p.lifetime = 6.0 + (k % 4) * 0.65
		p.preprocess = p.lifetime
		p.randomness = 0.56
		p.spread = 12.0
		p.initial_velocity_min = 5.0
		p.initial_velocity_max = 10.0
		p.angle_min = -12.0
		p.angle_max = 12.0
		p.scale_amount_min = 0.17
		p.scale_amount_max = 0.32
		p.scale_amount_curve = grow
		p.color_ramp = ramp
		p.seed = 31 + k
		p.use_fixed_seed = true
		_smoke.add_child(p)
		k += 1
	_update_smoke_wind()


func _update_smoke_wind() -> void:
	if _smoke == null:
		return
	var wind := float(weather_state.get("wind", 0.17))
	var amount := 4 if simplified_graphics else 7
	for p: CPUParticles2D in _smoke.get_children():
		p.direction = Vector2(wind * 0.6, -1.0)
		p.gravity = Vector2(wind * 9.5, -0.42)
		if p.amount != amount:
			p.amount = amount


func smoke_count() -> int:
	return _smoke.get_child_count() if _smoke != null else 0


func _build_particles() -> void:
	var tex := _soft_texture()
	_fog = CPUParticles2D.new()
	_fog.texture = tex
	_fog.amount = 14
	_fog.lifetime = 22.0
	_fog.preprocess = 22.0
	_fog.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_fog.emission_rect_extents = Vector2(520, 90)
	_fog.position = Vector2(360, 420)
	_fog.direction = Vector2(1, 0)
	_fog.spread = 8.0
	_fog.gravity = Vector2.ZERO
	_fog.initial_velocity_min = 5.0
	_fog.initial_velocity_max = 13.0
	_fog.scale_amount_min = 3.2
	_fog.scale_amount_max = 5.8
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.78, 0.86, 0.90, 0.0))
	ramp.add_point(0.3, Color(0.78, 0.86, 0.90, 0.09))
	ramp.add_point(0.7, Color(0.78, 0.86, 0.90, 0.09))
	ramp.set_color(ramp.get_point_count() - 1, Color(0.78, 0.86, 0.90, 0.0))
	_fog.color_ramp = ramp
	add_child(_fog)

	_dust = CPUParticles2D.new()
	_dust.texture = tex
	_dust.amount = 24
	_dust.lifetime = 9.0
	_dust.preprocess = 9.0
	_dust.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	_dust.emission_rect_extents = Vector2(330, 120)
	_dust.position = Vector2(360, 360)
	_dust.direction = Vector2(0, -1)
	_dust.spread = 70.0
	_dust.gravity = Vector2(0, -3)
	_dust.initial_velocity_min = 2.0
	_dust.initial_velocity_max = 7.0
	_dust.scale_amount_min = 0.04
	_dust.scale_amount_max = 0.09
	var dr := Gradient.new()
	dr.set_color(0, Color(1.0, 0.92, 0.75, 0.0))
	dr.add_point(0.5, Color(1.0, 0.92, 0.75, 0.55))
	dr.set_color(dr.get_point_count() - 1, Color(1.0, 0.92, 0.75, 0.0))
	_dust.color_ramp = dr
	add_child(_dust)
	set_night(night)


func fog() -> CPUParticles2D:
	return _fog


func dust() -> CPUParticles2D:
	return _dust




func _ellipse(c: Vector2, r: Vector2, seg: int = 40) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(seg):
		var a := TAU * i / seg
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y))
	return pts





## Редкий взгляд из-за деревьев. Проверяется один раз за ночь, виден только в партии.
class Eyes extends Node2D:
	const SPOTS := [Vector2(160, 158), Vector2(300, 176), Vector2(432, 178), Vector2(640, 162)]
	const CHANCE := 0.30
	var night: float = 0.0: set = set_night
	var enabled := false
	var _rng := RandomNumberGenerator.new()
	var _rolled := false
	var _remaining := 0.0
	var _duration := 0.0
	var _elapsed := 0.0
	var _active_spots := PackedInt32Array()
	var night_rolls := 0

	func _ready() -> void:
		_rng.randomize()

	func alpha() -> float:
		if not enabled or night < 0.75 or _duration <= 0.0:
			return 0.0
		return clampf(minf(_elapsed / 0.35, _remaining / 0.45), 0.0, 1.0)

	## Чистая функция для самотеста и воспроизводимого баланса частоты.
	static func roll_night(rng: RandomNumberGenerator) -> Dictionary:
		if rng.randf() >= CHANCE:
			return {}
		var locations: Array[int] = []
		for i in range(SPOTS.size()):
			locations.append(i)
		for i in range(locations.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var swap := locations[i]
			locations[i] = locations[j]
			locations[j] = swap
		var count := rng.randi_range(1, 2)
		var chosen := PackedInt32Array()
		for i in range(count):
			chosen.append(locations[i])
		return {"spots": chosen, "duration": rng.randf_range(2.0, 4.0)}

	func set_enabled(value: bool) -> void:
		enabled = value
		if not enabled:
			_remaining = 0.0
			_duration = 0.0
			_active_spots.clear()
			night = 0.0
			queue_redraw()

	func set_night(value: float) -> void:
		var previous := night
		night = clampf(value, 0.0, 1.0)
		if night <= 0.15:
			_rolled = false
			_remaining = 0.0
			_duration = 0.0
			_active_spots.clear()
		elif enabled and previous < 0.75 and night >= 0.75 and not _rolled:
			_rolled = true
			night_rolls += 1
			var result := roll_night(_rng)
			_active_spots = result.get("spots", PackedInt32Array())
			_duration = float(result.get("duration", 0.0))
			_remaining = _duration
			_elapsed = 0.0
			if _duration > 0.0 and Sfx.has_sound(&"creak"):
				Sfx.play(&"creak", _rng.randf_range(0.88, 0.96), -28.0)
		queue_redraw()

	## Сколько пар сейчас видны — для самотеста.
	func visible_pairs() -> int:
		return _active_spots.size() if alpha() >= 0.5 else 0

	func _process(delta: float) -> void:
		if _remaining <= 0.0:
			return
		_elapsed += delta
		_remaining = maxf(0.0, _remaining - delta)
		queue_redraw()

	func _draw() -> void:
		var a := alpha()
		if a <= 0.0:
			return
		for i: int in _active_spots:
			var p: Vector2 = SPOTS[i]
			for dx in [-3.2, 3.2]:
				draw_circle(p + Vector2(dx, 0), 5.2, Color(1.0, 0.18, 0.12, 0.13 * a))
				draw_circle(p + Vector2(dx, 0), 1.8, Color(1.0, 0.28, 0.18, 0.86 * a))



## Небо и дальний лес за посёлком: три неба (день, сумерки, ночь) и две полосы леса.
## Каждая текстура заполняет видимую ширину одним кадром, без повторных картинок по краям.
## Два слоя: part "sky" (три неба) и part "forest" (две полосы леса). У каждого своя скорость относительно камеры,
## так лес и небо выглядят дальше домов. Полоса всегда шире кадра на запас, чтобы край не открылся при самом дальнем уходе камеры.
class GroundSurface extends Node2D:
	var view: VillageView
	var _shader := ShaderMaterial.new()

	func _ready() -> void:
		show_behind_parent = true
		_shader.shader = preload("res://shaders/ground_surface.gdshader")
		material = _shader

	func _draw() -> void:
		var n := view._nq()
		var bounds := view.def.ground_rect
		var cover := view._ground_draw_rect()
		var grade: Color = Color.WHITE.lerp(view.def.color_grade, 0.2) * view.season_mod()
		var wind := float(view.weather_state.get("wind", 0.18))
		# Дальний силуэт занимает почти всю ширину поля. Даже небольшая деформация UV
		# становится заметной на экране, поэтому амплитуда здесь ниже ближних крон.
		var strength := 0.00035 + absf(wind) * 0.0005 if view._ground_is_composite else 0.0
		_shader.set_shader_parameter("wind", wind)
		_shader.set_shader_parameter("forest_strength", strength * (0.43 if view.simplified_graphics else 1.0))
		_shader.set_shader_parameter("edge_depth", 0.038 if view._ground_is_composite else 0.028)
		_shader.set_shader_parameter("full_forest_backdrop", view.def.full_forest_backdrop)
		_shader.set_shader_parameter("moonlight", n if view._photo_ground else 0.0)
		_shader.set_shader_parameter("fog_amount", view._fog_k())
		_shader.set_shader_parameter("fog_tint", view.fog_tint())
		draw_rect(Rect2(-2000, bounds.end.y - 1.0, 4720, 3000), Color("393b30").lerp(Color("1b2128"), n))
		var draw_bottom := view.ground_draw_bottom_local()
		_draw_surface(view._tex.ground_day, bounds, cover, grade, draw_bottom)
		if n > 0.0 and not view._photo_ground:
			grade.a = n
			_draw_surface(view._tex.ground_night, bounds, cover, grade, draw_bottom)


	func set_depth_fog(amount: float, tint: Color) -> void:
		_shader.set_shader_parameter("fog_amount", amount)
		_shader.set_shader_parameter("fog_tint", tint)

	func _draw_surface(tex: Texture2D, bounds: Rect2, cover: Rect2, grade: Color, draw_bottom: float) -> void:
		# Единые UV по всей поверхности сохраняют привязку берега к маске.
		var left := minf(cover.position.x, bounds.position.x - 32.0)
		var right := maxf(cover.end.x, bounds.end.x + 32.0)
		var bottom := maxf(draw_bottom, bounds.end.y) + 32.0
		var top := bounds.position.y
		if view.def.full_forest_backdrop:
			top = minf(top, view.to_local(Vector2.ZERO).y - 180.0)
		var quad := PackedVector2Array([Vector2(left, top), Vector2(right, top),
			Vector2(right, bottom), Vector2(left, bottom)])
		var uv := PackedVector2Array()
		for p in quad:
			uv.append((p - bounds.position) / bounds.size)
		draw_polygon(quad, PackedColorArray([grade]), uv, tex)

class Backdrop extends Node2D:
	const ZOOM_LIMIT := 2.5
	const SKY_W := 1150.0
	const TREE_W := 780.0
	const SKY_TOP := {"sky_day": Color8(84, 95, 90), "sky_dusk": Color8(53, 60, 83), "sky_night": Color8(16, 23, 41)}
	const FOREST_DAY := Color8(14, 17, 25)
	const FOREST_NIGHT := Color8(10, 12, 23)
	var view: VillageView
	var part := "sky"
	var speed := 0.65
	var _sky_layers: Array[Sprite2D] = []
	var _sky_material: ShaderMaterial
	var _layout_stamp := Vector4(INF, INF, INF, INF)

	func _ready() -> void:
		show_behind_parent = true
		refresh_wind_sky()


	func refresh_wind_sky() -> void:
		for layer: Sprite2D in _sky_layers:
			remove_child(layer)
			layer.queue_free()
		_sky_layers.clear()
		_sky_material = null
		_layout_stamp = Vector4(INF, INF, INF, INF)
		if part != "sky" or view == null or not view._tex.has("real_sky_day"):
			return
		var shader := load("res://shaders/foliage_wind.gdshader") as Shader
		if shader == null:
			return
		_sky_material = ShaderMaterial.new()
		_sky_material.shader = shader
		for key: String in ["real_sky_day", "real_sky_dusk", "real_sky_night"]:
			var tex := view._tex.get(key) as Texture2D
			if tex == null:
				continue
			var layer := Sprite2D.new()
			layer.texture = tex
			layer.centered = true
			layer.material = _sky_material
			layer.name = key
			add_child(layer)
			_sky_layers.append(layer)


	func _process(_delta: float) -> void:
		if _sky_layers.is_empty() or view == null or view.def == null:
			return
		var n := view._nq()
		var wind := 0.22
		if bool(view.weather_state.get("active", false)):
			wind = float(view.weather_state.get("wind", 0.0))
		# Широкий слой неба усиливает смещение UV. Оставляем его слабым и плавным.
		var strength := 0.00020 + clampf(absf(wind), 0.0, 1.0) * 0.00035
		if view.simplified_graphics:
			strength *= 0.45
		var target_w := strip_width(SKY_W)
		var stamp := Vector4(n, strength, target_w, wind)
		if stamp == _layout_stamp:
			return
		_layout_stamp = stamp
		_sky_material.set_shader_parameter("strength", strength)
		_sky_material.set_shader_parameter("wind", wind)
		var bottom := view.def.ground_rect.position.y + 34.0
		for i in range(_sky_layers.size()):
			var layer := _sky_layers[i]
			var tex := layer.texture
			if tex == null:
				continue
			var h := target_w * tex.get_height() / tex.get_width()
			layer.position = Vector2(VillageView.LOGICAL.x * 0.5, bottom - h * 0.5)
			layer.scale = Vector2(target_w / tex.get_width(), h / tex.get_height())
			var alpha := 1.0
			if i == 1:
				alpha = clampf(n * 2.2, 0.0, 1.0)
			elif i == 2:
				alpha = clampf((n - 0.5) * 2.2, 0.0, 1.0)
			layer.modulate = Color(1.0, 1.0, 1.0, alpha)
			layer.visible = alpha > 0.001

	func _draw() -> void:
		if view == null or view.def == null or (part == "forest" and view._ground_is_composite):
			return
		var n := view._nq()
		var gy := view.def.ground_rect.position.y
		var bottom := gy + 34.0
		# сумерки: день → сумерки к середине, сумерки → ночь ко второй половине
		var realistic := view._tex.has("real_sky_day") and view._tex.has("real_sky_dusk") and view._tex.has("real_sky_night")
		if realistic:
			if part != "sky":
				return
			if not _sky_layers.is_empty():
				var top_color := Color("4b5158").lerp(Color("151c2b"), n)
				draw_rect(Rect2(-3000, bottom - 3000.0, 6720, 2990), top_color)
				return
			var realistic_layers := [["real_sky_day", 1.0], ["real_sky_dusk", clampf(n * 2.2, 0.0, 1.0)], ["real_sky_night", clampf((n - 0.5) * 2.2, 0.0, 1.0)]]
			for l: Array in realistic_layers:
				var a: float = l[1]
				if a <= 0.0:
					continue
				var tex: Texture2D = view._tex[l[0]]
				var h := SKY_W * tex.get_height() / tex.get_width()
				_strip(tex, bottom - h, SKY_W, h, Color(1, 1, 1, a))
		elif part == "sky":
			var layers := [["sky_day", 1.0], ["sky_dusk", clampf(n * 2.2, 0.0, 1.0)], ["sky_night", clampf((n - 0.5) * 2.2, 0.0, 1.0)]]
			for l: Array in layers:
				var a: float = l[1]
				if a <= 0.0:
					continue
				var tex: Texture2D = view._tex[l[0]]
				var h := SKY_W * tex.get_height() / tex.get_width()
				draw_rect(Rect2(-3000, bottom - h - 3000, 6720, 3002), Color(SKY_TOP[l[0]], a))
				_strip(tex, bottom - h, SKY_W, h, Color(1, 1, 1, a))
		else:
			# Дальний лес ниже в кадре, чтобы над верхушками оставалось чистое небо.
			for i in range(2):
				var a := clampf(1.0 - (n - 0.3) * 1.6, 0.0, 1.0) if i == 0 else clampf(n * 1.6, 0.0, 1.0)
				if a <= 0.0:
					continue
				var tex: Texture2D = view._tex["treeline_day" if i == 0 else "treeline_night"]
				var h := TREE_W * tex.get_height() / tex.get_width()
				_strip(tex, gy + h * 0.5 - h, TREE_W, h, Color(1, 1, 1, a))
			var forest := FOREST_DAY.lerp(FOREST_NIGHT, n)
			draw_rect(Rect2(-3000, gy + 50.0, 6720, 60.0), forest)

	## Ширина полосы: кадр плюс запас на самый дальний уход камеры от центра, считанный для сильного приближения,
	## чтобы край не открылся, пока посёлок приближают и полоса ещё не перерисована.
	func strip_width(w: float) -> float:
		var half := view._vp_w / maxf(view.scale.x, 0.5) * 0.5
		var half_zoomed := view._vp_w / (2.0 * ZOOM_LIMIT)
		var d_max := maxf(0.0, VillageView.LOGICAL.x * 0.5 + 20.0 - minf(half, half_zoomed))
		return maxf(w, 2.0 * half + maxf(352.0, 2.0 * speed * d_max + 64.0))

	## Полоса картинки по всей ширине, копии через одну отражены — шов не виден.
	func _strip(tex: Texture2D, y: float, w: float, h: float, mod: Color) -> void:
		var target_w := strip_width(w)
		var target_h := h * target_w / w
		var bottom := y + h
		var r := Rect2(VillageView.LOGICAL.x * 0.5 - target_w * 0.5, bottom - target_h, target_w, target_h)
		draw_texture_rect(tex, r, false, mod)


## Еловые ветки по верхним углам поля: рамка кадра, поверх посёлка. Стоят на экране, а не в посёлке:
## камера под ними двигается. Не ловят касания.
class Branches extends Node2D:
	var view: VillageView

	func _ready() -> void:
		top_level = true
		z_index = 1

	## Насколько картинка выступает за край поля: на столько ветки можно сдвигать по экрану, не открывая щель.
	func hang() -> float:
		if view == null or view._field.size.x <= 0.0:
			return 0.0
		return clampf(view._field.size.x * 0.24, 90.0, 260.0) * 0.08

	func _draw() -> void:
		if view == null or view._field.size.x <= 0.0:
			return
		var tex: Texture2D = view._tex.branches
		var f := view._field
		var w := clampf(f.size.x * 0.24, 90.0, 260.0)
		var h := w * tex.get_height() / tex.get_width()
		draw_texture_rect(tex, Rect2(f.position.x - w * 0.08, f.position.y - h * 0.3, w, h), false)
		var w2 := w * 0.8
		var h2 := w2 * tex.get_height() / tex.get_width()
		draw_set_transform(Vector2(f.end.x + w2 * 0.1, f.position.y - h2 * 0.38), 0.0, Vector2(-1, 1))
		draw_texture_rect(tex, Rect2(0, 0, w2, h2), false)
		draw_set_transform(Vector2.ZERO)
