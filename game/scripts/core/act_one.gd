class_name ActOne
extends RefCounted

const ABLE_EXHAUSTION := 0.65
const PATCH_KIT := {"iron": 1}
const AID_KIT := {"medicine": 1}


static func resident(m: Match, key: String) -> Villager:
	for v: Villager in m.alive_bots():
		if CampaignDoorMemory.identity(v) == key and not v.departed:
			return v
	return null


static func option(id: String, key: String) -> Dictionary:
	return {"id": id, "text": L.t("sc.v2." + key)}


static func scene(id: String, art: String, lines: Array, target: Villager = null, options: Array = []) -> Dictionary:
	var shot := Scenes.cast_shot(target, Scenes.art(art), "", "dawn", lines)
	var data := {"id": id, "target": target.id if target != null else -1, "frames": [shot], "compact_subtitles": true}
	if not options.is_empty():
		data["choice"] = {"prompt": L.t("sc.v2." + id + ".ask"), "options": options}
	return Scenes.sealed(data)


static func inquiries(m: Match) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var soldier := resident(m, "guest:soldier")
	var widow := resident(m, "guest:widow")
	var kostya := resident(m, "resident:3")
	if soldier != null:
		result.append(scene("fog_coat", "a1c2", [{"text": L.t("sc.v2.fog.coat", {"who": soldier})}],
			soldier, [option("inspect", "fog.inspect"), option("wait", "fog.wait")]))
	if widow != null:
		result.append(scene("fog_cart", "a1c2", [{"text": L.t("sc.v2.fog.cart")}], widow,
			[option("ask", "fog.ask_widow"), option("lift", "fog.lift"), option("wait", "fog.wait")]))
	if kostya != null:
		result.append(scene("fog_asya", "a1c2", [{"who": kostya.name, "text": L.t("sc.v2.fog.asya")}],
			kostya, [option("promise", "fog.promise"), option("forbid", "fog.forbid"), option("wait", "fog.wait")]))
	if soldier != null:
		var testimony := witnesses(m, soldier)
		if not testimony.is_empty():
			result.append(testimony)
	return result


static func witnesses(m: Match, soldier: Villager) -> Dictionary:
	var observers: Array[Villager] = []
	for v: Villager in m.alive_bots():
		if v.guest_id.is_empty() and not v.departed:
			observers.append(v)
	if observers.size() < 2:
		return {}
	var data := scene("fog_witnesses", "a1c2", [
		{"who": observers[0].name, "text": L.t("sc.v2.fog.seen")},
		{"who": observers[1].name, "text": L.t("sc.v2.fog.alibi")}], soldier,
		[option("accuse", "fog.accuse"), option("protect", "fog.protect"), option("wait", "fog.wait")])
	data["observers"] = [observers[0].id, observers[1].id]
	return data


static func fog_reply(m: Match, sc: Dictionary, choice: String) -> Dictionary:
	if m.act_one_choices.has(sc.id) or choice.is_empty():
		return {}
	m.act_one_choices[sc.id] = choice
	var v := m.get_villager(int(sc.target))
	if v == null or not v.alive:
		return {}
	var key := ""
	match String(sc.id):
		"fog_coat":
			if choice == "inspect":
				key = "coat_upyr" if v.is_upyr else "coat_human"
				m.clues.add("find", v.id, L.t("sc.v2.fog.coat_mark"), {"source": m.player().id})
		"fog_cart":
			if choice in ["ask", "lift"]:
				key = "cart_upyr" if v.is_upyr else "cart_human"
				if not v.is_upyr and choice == "ask":
					CampaignSupplies.add(m.campaign_stock, "medicine")
					key = "cart_aid"
				if choice == "lift":
					m.feelings.add(v.id, Feelings.F.TRUST, -0.15)
		"fog_asya":
			var impact := 0.12 if choice == "promise" else (-0.12 if choice == "forbid" else -0.04)
			m.feelings.add(v.id, Feelings.F.TRUST, impact)
			key = "asya_" + choice
		"fog_witnesses":
			var seen := m.clues.add("seen", v.id, L.t("sc.v2.fog.seen"), {"source": int(sc.observers[0])})
			var claim := m.clues.add("claim", v.id, L.t("sc.v2.fog.alibi"), {"source": int(sc.observers[1]), "pair": seen.id})
			seen.pair = claim.id
			if choice == "accuse":
				m.world.add(WorldLog.Kind.ACCUSE, m.day, m.player().id, v.id, -1, sc.observers, true)
				m.feelings.add(v.id, Feelings.F.SUSPICION, 0.25)
			elif choice == "protect":
				m.feelings.add(v.id, Feelings.F.SUSPICION, -0.18)
	if key.is_empty():
		return {}
	var line := L.t("sc.v2.fog." + key)
	m.clues.add("find", v.id, line, {"source": m.player().id})
	return scene("fog_result", "a1c2", [{"text": line}], v)


static func ferry_inspection(m: Match) -> Array[Dictionary]:
	var marina := resident(m, "resident:0")
	var merchant := resident(m, "guest:merchant")
	var result: Array[Dictionary] = [scene("ferry_knot", "a1c3", [
		{"text": L.t("sc.v2.ferry.names")},
		{"text": L.t("sc.v2.ferry.knot" if marina != null else "sc.v2.ferry.knot_alone")}], marina,
		[option("rope", "ferry.take_rope"), option("leave", "fog.wait")])]
	if merchant != null:
		result.append(scene("ferry_merchant", "a1c3", [{"text": L.t("sc.v2.ferry.trade")}], merchant,
			[option("inspect", "ferry.inspect"), option("expose", "ferry.expose"), option("leave", "fog.wait")]))
	else:
		result.append(scene("ferry_merchant", "a1c3", [{"text": L.t("sc.v2.ferry.scrap")}], null,
			[option("salvage", "ferry.salvage"), option("leave", "fog.wait")]))
	return result


static func ferry_reply(m: Match, sc: Dictionary, choice: String) -> Dictionary:
	if m.act_one_choices.has(sc.id) or choice.is_empty():
		return {}
	m.act_one_choices[sc.id] = choice
	if sc.id == "ferry_knot":
		if choice == "rope":
			CampaignSupplies.add(m.campaign_stock, "rope")
		return {}
	var merchant := m.get_villager(int(sc.target))
	if choice == "salvage":
		CampaignSupplies.add(m.campaign_stock, "iron")
		return {}
	if choice == "leave" or merchant == null:
		return {}
	var key := "sc.v2.ferry.merchant_upyr" if merchant.is_upyr else "sc.v2.ferry.merchant_human"
	m.clues.add("find", merchant.id, L.t(key), {"source": m.player().id})
	if choice == "inspect" and not merchant.is_upyr:
		CampaignSupplies.add(m.campaign_stock, "iron")
		m.act_one_choices["ward_recipe"] = true
	elif choice == "expose":
		m.world.add(WorldLog.Kind.ACCUSE, m.day, m.player().id, merchant.id, -1, [], true)
		m.feelings.add(merchant.id, Feelings.F.SUSPICION, 0.25)
	return scene("ferry_trade_result", "a1c3", [{"text": L.t(key)}], merchant)


static func plan_scene(m: Match) -> Dictionary:
	var stock := m.campaign_stock_at_departure()
	var options := [option("walk", "ferry.one_trip")]
	var missing := CampaignSupplies.shortage(stock, CampaignSupplies.EXTRA_RUN)
	var forecast := L.t("sc.v2.ferry.extra_price")
	if missing.is_empty():
		options.append(option("return", "ferry.two_trips"))
	else:
		forecast = L.t("sc.v2.ferry.missing", {"list": missing})
	return scene("ferry_route", "a1c3", [{"text": CampaignSupplies.summary(stock)}, {"text": forecast}], null, options)


static func choose_person(m: Match, id: String, key: String) -> Dictionary:
	var options := [option("auto", "ferry.choose_auto")]
	for v: Villager in m.alive_bots():
		if v.departed:
			continue
		options.append({"id": CampaignDoorMemory.identity(v), "text": v.name})
	# Обработчик сцены получает выбранное имя через стабильный идентификатор.
	return scene(id, "a1c3", [{"text": L.t("sc.v2." + key)}], null, options)


static func evacuate(m: Match, stock: Dictionary) -> Dictionary:
	var people: Array[Villager] = []
	for v: Villager in m.alive_bots():
		if not v.departed and not CampaignDoorMemory.identity(v).is_empty():
			people.append(v)
	var rower := resident(m, String(m.act_one_choices.get("rower", "")))
	if rower == null or _tired(m, rower):
		rower = resident(m, "resident:0")
	if rower == null or _tired(m, rower):
		rower = null
		for v: Villager in people:
			if not _tired(m, v):
				rower = v
				break
	var passenger := resident(m, String(m.act_one_choices.get("passenger", "")))
	if passenger != null and people.has(passenger):
		people.erase(passenger)
		people.push_front(passenger)
	var result := {"trips": 1, "boat": [], "road": [], "delayed": [], "tired": [], "rower": "",
		"packed": String(m.act_one_choices.get("cargo", "keep")) == "keep"}
	if rower != null:
		people.erase(rower)
		result.rower = CampaignDoorMemory.identity(rower)
		result.boat.append(result.rower)
	var extra := String(m.act_one_choices.get("route", "walk")) == "return"
	# Герой везёт лодку, если среди спутников некому грести.
	if not people.is_empty() and extra and CampaignSupplies.spend(stock, CampaignSupplies.EXTRA_RUN):
		result.trips = 2
	var places := int(result.trips) * 2
	if people.size() > places and CampaignSupplies.spend(stock, PATCH_KIT):
		places += 1
	if result.packed:
		places -= 1
	else:
		var left := CampaignSupplies.clean(stock)
		stock.clear()
		if int(left.get("fish", 0)) > 0:
			stock["fish"] = 1  # взяли одну порцию на пеший переход
	var road_ready := false
	for v: Villager in people:
		var who := CampaignDoorMemory.identity(v)
		if places > 0:
			places -= 1
			result.boat.append(who)
		else:
			if result.road.is_empty() and result.delayed.is_empty():
				road_ready = CampaignSupplies.spend(stock, CampaignSupplies.ROAD_KIT)
			if _tired(m, v) and not road_ready and not CampaignSupplies.spend(stock, AID_KIT):
				result.delayed.append(who)
			else:
				result.road.append(who)
				if not road_ready:
					result.tired.append(who)
	return result


static func _tired(m: Match, v: Villager) -> bool:
	return m.feelings.get_f(v.id, Feelings.F.EXHAUSTION) >= ABLE_EXHAUSTION


static func name_for(key: String) -> String:
	if key.begins_with("guest:"):
		return Guests.name_of(key.trim_prefix("guest:"))
	var idx := int(key.trim_prefix("resident:"))
	var names := L.names()
	return String(names[idx][0]) if key.begins_with("resident:") and idx >= 0 and idx < names.size() else ""


static func names_for(keys: Array) -> String:
	var names := PackedStringArray()
	for stable_id: String in keys:
		var shown := name_for(stable_id)
		if not shown.is_empty():
			names.append(shown)
	return ", ".join(names) if not names.is_empty() else L.t("sc.v2.ferry.none")


static func ferry_summary(report: Dictionary) -> Array:
	return [
		L.t("sc.v2.ferry.report", {"n": int(report.trips), "boat": names_for(report.boat), "road": names_for(report.road)}),
		L.t("sc.v2.ferry.delayed", {"list": names_for(report.delayed)}),
	]


static func chapter_state(m: Match) -> Dictionary:
	var stock := m.campaign_stock_at_departure()
	var state := {"stock": stock, "choices": m.act_one_choices.duplicate(true)}
	if m.chapter_id == "a1c3":
		state["ferry"] = evacuate(m, stock)
	for event: WorldLog.Event in m.world.events:
		if event.kind != WorldLog.Kind.DIED:
			continue
		var v := m.get_villager(event.target)
		var key := CampaignDoorMemory.identity(v)
		if not key.is_empty():
			state["first_loss"] = {"who": key, "day": event.day, "cause": String(event.info.get("cause", ""))}
			break
	return state


static func first_loss() -> Dictionary:
	for chapter: String in Campaign.ORDER:
		var state: Dictionary = Save.campaign_cargo.get(chapter, {})
		if state.has("first_loss"):
			return state.first_loss
	return {}
