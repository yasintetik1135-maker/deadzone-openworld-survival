extends Node
## Global project constants and runtime camera mode state.

signal camera_mode_changed(mode: int)

enum CameraMode {
	FPS,
	TPS,
}

const GAME_TITLE := "Deadzone Survival"
const GAME_VERSION := "0.1.8-multitouch-and-tps-fix"
const VERSION_CODE := 6

# Open-world dimensions (4096 x 4096 m, 32 x 32 chunks of 128 m)
const WORLD_SIZE_M := 4096.0
const CHUNK_SIZE_M := 128.0
const CHUNKS_PER_AXIS := 32

# Mobile hardware budget targets (~8 GB RAM, Exynos 2400 class)
const MAX_TEXTURE_PX := 1024
const TARGET_FPS := 60
const MAX_DRAW_CALLS_CITY := 150
const MAX_VISIBLE_TRIANGLES := 450000
const MOBILE_RENDER_SCALE := 0.88

var camera_mode: int = CameraMode.FPS


func _ready() -> void:
	if OS.has_feature("mobile") or OS.has_feature("android"):
		var vp: Viewport = get_viewport()
		if vp != null:
			vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.scaling_3d_scale = MOBILE_RENDER_SCALE


func toggle_camera_mode() -> void:
	if camera_mode == CameraMode.FPS:
		set_camera_mode(CameraMode.TPS)
	else:
		set_camera_mode(CameraMode.FPS)


func set_camera_mode(new_mode: int) -> void:
	if camera_mode == new_mode:
		return
	camera_mode = new_mode
	camera_mode_changed.emit(camera_mode)


func get_camera_mode_label() -> String:
	return "FPS" if camera_mode == CameraMode.FPS else "TPS"
