class_name CampaignSupplies
extends RefCounted

const KINDS := ["fish", "wood", "water", "lamp", "iron", "medicine", "rope"]
const EXTRA_RUN := {"wood": 1, "lamp": 1, "rope": 1}
const ROAD_KIT := {"fish": 1, "water": 1}


static func clean(raw: Variant) -> Dictionary:
	var stock := {}
	if raw is Dictionary:
		for kind: String in KINDS:
			var count: Variant = raw.get(kind, 0)
			if (count is int or count is float) and is_finite(float(count)) and float(count) >= 1.0:
				stock[kind] = int(count)
	return stock


static func add(stock: Dictionary, kind: String, units: int = 1) -> void:
	if KINDS.has(kind) and units > 0:
		stock[kind] = int(stock.get(kind, 0)) + units


static func can_spend(stock: Dictionary, cost: Dictionary) -> bool:
	for kind: String in cost:
		if int(stock.get(kind, 0)) < int(cost[kind]):
			return false
	return true


static func spend(stock: Dictionary, cost: Dictionary) -> bool:
	if not can_spend(stock, cost):
		return false
	for kind: String in cost:
		stock[kind] = int(stock[kind]) - int(cost[kind])
		if stock[kind] == 0:
			stock.erase(kind)
	return true


static func summary(stock: Dictionary) -> String:
	var numbers := PackedStringArray()
	for kind: String in KINDS:
		numbers.append(L.t("sc.v2.stock." + kind, {"n": int(stock.get(kind, 0))}))
	return L.t("sc.v2.stock.summary", {"list": ", ".join(numbers)})


static func before(chapter: String) -> Dictionary:
	var index := Campaign.ORDER.find(chapter)
	if index <= 0:
		return {}
	for i in range(index - 1, -1, -1):
		var saved: Dictionary = Save.campaign_cargo.get(Campaign.ORDER[i], {})
		if saved.has("stock"):
			return clean(saved.stock)
	return {}


static func shortage(stock: Dictionary, cost: Dictionary) -> String:
	var missing := PackedStringArray()
	for kind: String in cost:
		var difference := int(cost[kind]) - int(stock.get(kind, 0))
		if difference > 0:
			missing.append(L.t("sc.v2.stock." + kind, {"n": difference}))
	return ", ".join(missing)
