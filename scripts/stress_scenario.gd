class_name StressScenario
extends RefCounted

## M4-3: 内置性能压测场景。生成 ~2000 个轻量实体（AGV + 传送带在途货物），
## 用于在 Web 导出环境测量 MultiMesh 批量渲染与每帧更新的真实开销。
## 实体运动为简化直线巡逻（视觉与变换开销与正式 AGV 渲染路径一致），
## 常规调度 AI 仍由 24 台正式 AGV 承担，二者叠加构成峰值负载。

const AGV_SPRITE_KEYS: Array[String] = ["standard", "fast", "heavy", "shuttle", "picker", "restocker"]
const CARGO_SKU_KEYS: Array[String] = ["elec", "pack", "part", "med"]

var agv_positions := PackedVector2Array()
var agv_velocities := PackedVector2Array()
var agv_speeds := PackedFloat32Array()
var agv_kinds := PackedInt32Array()
var cargo_positions := PackedVector2Array()
var cargo_speeds := PackedFloat32Array()
var cargo_lane_y := PackedFloat32Array()
var cargo_phase := PackedFloat32Array()
var cargo_kinds := PackedInt32Array()

var bounds := Rect2()
var active: bool = false
var lane_count: int = 20


func total_entities() -> int:
	return agv_positions.size() + cargo_positions.size()


func spawn(agv_n: int, cargo_n: int, world_rect: Rect2, seed_value: int = 20261213) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	bounds = world_rect
	agv_positions = PackedVector2Array()
	agv_velocities = PackedVector2Array()
	agv_speeds = PackedFloat32Array()
	agv_kinds = PackedInt32Array()
	cargo_positions = PackedVector2Array()
	cargo_speeds = PackedFloat32Array()
	cargo_lane_y = PackedFloat32Array()
	cargo_phase = PackedFloat32Array()
	cargo_kinds = PackedInt32Array()

	for i in range(agv_n):
		agv_positions.append(Vector2(
			rng.randf_range(bounds.position.x, bounds.end.x),
			rng.randf_range(bounds.position.y, bounds.end.y)
		))
		var ang := rng.randf_range(0.0, TAU)
		agv_velocities.append(Vector2(cos(ang), sin(ang)))
		agv_speeds.append(rng.randf_range(38.0, 92.0))
		agv_kinds.append(i % AGV_SPRITE_KEYS.size())

	lane_count = maxi(4, cargo_n / 90)
	var lane_h := bounds.size.y / float(lane_count)
	for i in range(cargo_n):
		var lane := i % lane_count
		var y := bounds.position.y + lane_h * (float(lane) + 0.5)
		cargo_lane_y.append(y)
		cargo_positions.append(Vector2(
			rng.randf_range(bounds.position.x, bounds.end.x),
			y
		))
		var going_right := lane % 2 == 0
		cargo_speeds.append((1.0 if going_right else -1.0) * rng.randf_range(46.0, 110.0))
		cargo_phase.append(rng.randf_range(0.0, TAU))
		cargo_kinds.append(i % CARGO_SKU_KEYS.size())
	active = true


func step(delta: float) -> void:
	if not active:
		return
	var pad := 6.0
	var min_x := bounds.position.x + pad
	var max_x := bounds.end.x - pad
	var min_y := bounds.position.y + pad
	var max_y := bounds.end.y - pad
	for i in range(agv_positions.size()):
		var p := agv_positions[i]
		var v := agv_velocities[i]
		var spd := agv_speeds[i]
		p += v * spd * delta
		if p.x < min_x:
			p.x = min_x
			v.x = absf(v.x)
		elif p.x > max_x:
			p.x = max_x
			v.x = -absf(v.x)
		if p.y < min_y:
			p.y = min_y
			v.y = absf(v.y)
		elif p.y > max_y:
			p.y = max_y
			v.y = -absf(v.y)
		agv_positions[i] = p
		agv_velocities[i] = v
	for i in range(cargo_positions.size()):
		var p := cargo_positions[i]
		p.x += cargo_speeds[i] * delta
		if cargo_speeds[i] > 0.0 and p.x > max_x:
			p.x = min_x
		elif cargo_speeds[i] < 0.0 and p.x < min_x:
			p.x = max_x
		cargo_phase[i] = fmod(cargo_phase[i] + delta * 3.0, TAU)
		p.y = cargo_lane_y[i] + sin(cargo_phase[i]) * 2.2
		cargo_positions[i] = p
