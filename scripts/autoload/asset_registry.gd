extends Node
## Loads and indexes res://assets_manifest.json at runtime.

const MANIFEST_PATH := "res://assets_manifest.json"

var manifest_loaded: bool = false
var last_error: String = ""
var total_count: int = 0
var placeholder_count: int = 0
var ready_count: int = 0
var integrated_file_count: int = 0
var cc_by_count: int = 0
var _assets_by_id: Dictionary = {}


func _ready() -> void:
	load_manifest()


func load_manifest() -> void:
	_assets_by_id.clear()
	total_count = 0
	placeholder_count = 0
	ready_count = 0
	integrated_file_count = 0
	cc_by_count = 0
	manifest_loaded = false
	last_error = ""

	if not FileAccess.file_exists(MANIFEST_PATH):
		last_error = "Manifest not found: %s" % MANIFEST_PATH
		push_warning(last_error)
		return

	var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		last_error = "Failed to open manifest: %s" % MANIFEST_PATH
		push_warning(last_error)
		return

	var raw_text := file.get_as_text()
	file.close()

	var parsed: Variant = JSON.parse_string(raw_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		last_error = "Invalid JSON root in %s" % MANIFEST_PATH
		push_warning(last_error)
		return

	var data: Dictionary = parsed
	var assets_variant: Variant = data.get("assets", [])
	if typeof(assets_variant) != TYPE_ARRAY:
		last_error = "Invalid 'assets' array in manifest"
		push_warning(last_error)
		return

	var assets: Array = assets_variant
	for item in assets:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = item
		var asset_id: String = str(entry.get("id", ""))
		if asset_id.is_empty():
			continue
		_assets_by_id[asset_id] = entry
		total_count += 1
		var status: String = str(entry.get("status", "placeholder"))
		if status == "placeholder":
			placeholder_count += 1
		elif status == "ready" or status == "integrated":
			ready_count += 1
			var imp: Variant = entry.get("imported_files", [])
			if typeof(imp) == TYPE_ARRAY and (imp as Array).size() > 0:
				integrated_file_count += (imp as Array).size()
			else:
				integrated_file_count += 1
		if bool(entry.get("attribution_required", false)):
			cc_by_count += 1

	manifest_loaded = true


func get_asset(asset_id: String) -> Dictionary:
	return _assets_by_id.get(asset_id, {})


func is_placeholder(asset_id: String) -> bool:
	var entry: Dictionary = get_asset(asset_id)
	if entry.is_empty():
		return true
	return str(entry.get("status", "placeholder")) == "placeholder"
