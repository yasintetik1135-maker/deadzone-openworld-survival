class_name InteractableProp
extends Area3D
## Lightweight Layer 3 interactable area for campfire, radio, crates, and emergency loot.

@export var prompt_text: String = "İncele"
@export var interact_message: String = "İncelendi."
@export var is_campfire: bool = false

var _fire_light: OmniLight3D
var _fire_mesh: Node3D
var _fire_particles: GPUParticles3D
var _is_lit: bool = true
var _flicker_time: float = 0.0
var _base_energy: float = 2.5


func setup_campfire(
	light: OmniLight3D,
	fire_mesh: Node3D,
	particles: GPUParticles3D,
	start_lit: bool = true
) -> void:
	is_campfire = true
	_fire_light = light
	_fire_mesh = fire_mesh
	_fire_particles = particles
	_is_lit = start_lit
	_base_energy = light.light_energy
	_sync_campfire_visuals()


func _process(delta: float) -> void:
	if is_campfire and _is_lit and _fire_light != null:
		_flicker_time += delta * 5.2
		var flicker: float = (
			sin(_flicker_time) * 0.22
			+ sin(_flicker_time * 2.1 + 1.3) * 0.14
			+ sin(_flicker_time * 3.7) * 0.08
		)
		_fire_light.light_energy = _base_energy + flicker


func get_interact_prompt() -> String:
	return prompt_text


func interact(_actor: Node) -> String:
	if is_campfire:
		_is_lit = not _is_lit
		_sync_campfire_visuals()
		return "Kamp ateşi yakıldı." if _is_lit else "Kamp ateşi söndürüldü."
	return interact_message


func _sync_campfire_visuals() -> void:
	if _fire_light != null:
		_fire_light.visible = _is_lit
	if _fire_mesh != null:
		_fire_mesh.visible = _is_lit
	if _fire_particles != null:
		_fire_particles.emitting = _is_lit
	prompt_text = "Kamp Ateşini Söndür" if _is_lit else "Kamp Ateşini Yak"
