extends OmniLight3D


@export_range(0.0, 1.0) var energy_flicker: float = 0.45
@export_range(0.0, 1.0) var energy_floor: float = 0.55
@export var flicker_speed: float = 9.0
@export var color_cool: Color = Color(1.0, 0.38, 0.10)
@export var color_hot: Color = Color(1.0, 0.72, 0.34)

var _base_energy: float
var _noise := FastNoiseLite.new()
var _t: float = 0.0

func _ready() -> void:
	_base_energy = light_energy
	_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	_noise.frequency = 0.6
	_noise.seed = randi()          # each fire gets its own pattern
	_t = randf() * 1000.0          # and its own phase, so they don't sync

func _process(delta: float) -> void:
	_t += delta * flicker_speed

	var n := _noise.get_noise_1d(_t) * 0.65 + _noise.get_noise_1d(_t * 2.7 + 100.0) * 0.35
	var scale_fire := 1.0 + n * energy_flicker
	scale_fire = maxf(scale_fire, energy_floor)
	light_energy = _base_energy * scale_fire

	var mix := _noise.get_noise_1d(_t * 0.5 + 500.0) * 0.5 + 0.5 # -> [0, 1]
	light_color = color_cool.lerp(color_hot, mix)
