# res://scripts/ui/inventory_drop_tray.gd
# Bottom shared inventory tray accepting items dragged off EquipmentDropSlots to unequip them.
class_name InventoryDropTray
extends PanelContainer

signal slot_item_unequipped(slot_id: String, payload: Dictionary)


func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
	if typeof(data) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = data as Dictionary
	return str(d.get("source", "")) == "slot" and not str(d.get("slot_id", "")).is_empty()


func _drop_data(_at_position: Vector2, data: Variant) -> void:
	if not _can_drop_data(_at_position, data):
		return
	var d: Dictionary = (data as Dictionary).duplicate(true)
	_play_sfx("ui_cancel")
	slot_item_unequipped.emit(str(d.get("slot_id", "")), d)


func _play_sfx(cue_id: String) -> void:
	var ml: MainLoop = Engine.get_main_loop()
	if ml is SceneTree:
		var am: Node = (ml as SceneTree).root.get_node_or_null("AudioManager")
		if am != null and am.has_method("play_sfx"):
			am.call("play_sfx", cue_id)
