class_name CampaignDoorMemory
extends RefCounted

## Записи двери для сюжета. Идентификаторы жителей не зависят от состава партии.
const ADMITTED := "admitted"
const REFUSED := "refused"
const REFUSED_DIED := "refused_died"


static func identity(v: Villager) -> String:
	if v == null or v.is_player:
		return ""
	if not v.guest_id.is_empty():
		return "guest:" + v.guest_id
	return "resident:%d" % v.story_id if v.story_id >= 0 else ""


static func capture(m: Match) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	var player := m.player()
	for event: WorldLog.Event in m.world.events:
		if event.actor != player.id or event.kind not in [WorldLog.Kind.ADMIT, WorldLog.Kind.REFUSE]:
			continue
		var visitor := m.get_villager(event.target)
		var visitor_key := identity(visitor)
		if visitor_key.is_empty() or bool(event.info.get("mimic", false)):
			continue
		var outcome := ADMITTED if event.kind == WorldLog.Kind.ADMIT else REFUSED
		if outcome == REFUSED:
			var death := m.world.last(WorldLog.Kind.DIED, -1, event.target, event.day)
			if death != null and int(death.info.get("refused_by", -1)) == player.id:
				outcome = REFUSED_DIED
		var promise_kind := WorldLog.Kind.PROMISE_KEPT if outcome == ADMITTED else WorldLog.Kind.PROMISE_BROKEN
		var promise := m.world.last(promise_kind, player.id, event.target, event.day)
		var promised := promise != null and String(promise.info.get("promise", "")) == "open"
		var knowledge := {}
		for villager: Villager in m.villagers:
			var key := identity(villager)
			var source := m.world.source(villager.id, event)
			if key.is_empty() or source.is_empty():
				continue
			var via := identity(m.get_villager(int(source.via)))
			if int(source.via) == player.id:
				via = "player"
			knowledge[key] = {"how": String(source.how), "via": via}
		records.append({"day": event.day, "house": event.house, "visitor": visitor_key, "outcome": outcome,
			"promised": promised, "full": bool(event.info.get("full", false)), "knowledge": knowledge,
			"human": not visitor.is_upyr})
	return records


static func clean_chapter(raw: Variant) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not (raw is Array):
		return result
	for value: Variant in raw:
		if not (value is Dictionary):
			continue
		var day: Variant = value.get("day")
		var house: Variant = value.get("house")
		var visitor: Variant = value.get("visitor")
		var outcome: Variant = value.get("outcome")
		if not (day is int and day > 0 and house is int and visitor is String and not visitor.is_empty()):
			continue
		if outcome not in [ADMITTED, REFUSED, REFUSED_DIED]:
			continue
		var knowledge := {}
		var sources: Variant = value.get("knowledge")
		if sources is Dictionary:
			for key: Variant in sources:
				var source: Variant = sources[key]
				if key is String and source is Dictionary and source.get("how") in [WorldLog.SAW, WorldLog.TOLD, WorldLog.PUBLIC]:
					var via: Variant = source.get("via")
					knowledge[key] = {"how": source.how, "via": via if via is String else ""}
		result.append({"day": day, "house": house, "visitor": visitor, "outcome": outcome,
			"promised": value.get("promised") == true, "full": value.get("full") == true,
			"human": value.get("human") == true, "knowledge": knowledge})
	return result


## Свидетель оценивает только известные ему решения. Один человек подаёт один голос.
static func testimony(chapters: Dictionary, witnesses: Array[Villager]) -> Dictionary:
	var defense: Array[Dictionary] = []
	var accusation: Array[Dictionary] = []
	for witness: Villager in witnesses:
		var key := identity(witness)
		if key.is_empty() or not witness.alive or witness.departed:
			continue
		var positive := {}
		var negative := {}
		for chapter: String in Campaign.ORDER:
			for record: Dictionary in chapters.get(chapter, []):
				var source: Dictionary = record.knowledge.get(key, {})
				if source.is_empty() or not record.human or record.full:
					continue
				var strength := _strength(record, key)
				if strength == 0:
					continue
				var reason := {"who": witness, "chapter": chapter, "record": record, "source": source, "strength": absi(strength)}
				if strength > 0 and absi(strength) > int(positive.get("strength", 0)):
					positive = reason
				if strength < 0 and absi(strength) > int(negative.get("strength", 0)):
					negative = reason
		var good := int(positive.get("strength", 0))
		var bad := int(negative.get("strength", 0))
		if good > bad:
			defense.append(positive)
		elif bad > good:
			accusation.append(negative)
	return {"defense": defense, "accusation": accusation, "opens": defense.size() >= accusation.size()}


static func _strength(record: Dictionary, witness: String) -> int:
	# Обещание между двумя людьми раскрывается только участнику. Очевидец знает о самой двери.
	var bound: bool = record.promised and witness == record.visitor
	if record.outcome == ADMITTED:
		return 2 if bound else 1
	if record.outcome == REFUSED_DIED:
		return -3
	return -2 if bound else 0
