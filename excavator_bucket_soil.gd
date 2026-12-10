extends RefCounted

const SoilPile := preload("res://soil_pile.gd")
const SOIL_MATERIAL := preload("res://soil.tres")

# Measured in the imported bucket pivot's frame. The cross-section fits inside
# the shell and closes at the opening between the rear rim and the tooth roots.
const CUTTING_EDGE := Vector3(0.0, 0.572, 0.152)
const CUTTING_WIDTH := 0.49
const INSIDE_WIDTH := 0.42
const REAR_RIM := Vector2(0.105, 0.058)
const FRONT_RIM := Vector2(0.525, 0.107)
const CAVITY := [REAR_RIM, FRONT_RIM, Vector2(0.497, 0.039), Vector2(0.447, -0.100),
	Vector2(0.409, -0.198), Vector2(0.343, -0.253), Vector2(0.259, -0.281),
	Vector2(0.179, -0.266), Vector2(0.133, -0.214), Vector2(0.105, -0.140)]
const MOUTH := Vector2(-0.116, 0.993)
const CLUMP_VOLUME := 0.0016

var resistance := 0.0
var _volume := 0.0
var _capacity: float
var _previous: Transform3D
var _bucket: Node3D
var _terrain: SoilPile
var _fill: MeshInstance3D
var _rng := RandomNumberGenerator.new()


func _init(bucket: Node3D, terrain: SoilPile) -> void:
	_bucket = bucket
	_terrain = terrain
	_previous = bucket.global_transform
	_capacity = _area(PackedVector2Array(CAVITY)) * INSIDE_WIDTH
	_rng.seed = 485092
	_fill = MeshInstance3D.new()
	_fill.name = "BucketSoil"
	_fill.material_override = SOIL_MATERIAL
	_bucket.add_child(_fill)


func step(digging: bool, delta: float) -> void:
	var current := _bucket.global_transform
	var last_edge := _previous * CUTTING_EDGE
	var edge := current * CUTTING_EDGE
	var velocity := (edge - last_edge) / delta
	var mouth := current.basis * Vector3(0.0, MOUTH.x, MOUTH.y)
	var feed := velocity.normalized()
	var previous_volume := _volume
	resistance = 0.0
	if digging and (feed.dot(mouth) > 0.04 or feed.y < -0.35):
		var a := Transform3D(_previous.basis, last_edge)
		var b := Transform3D(current.basis, edge)
		_volume += _terrain.cut_edge(a, b, CUTTING_WIDTH, _capacity - _volume)
		var penetration := _terrain.depth_at(edge)
		resistance = smoothstep(0.005, 0.13, penetration) * lerpf(0.30, 0.63, _volume / _capacity)

	var bucket_up := current.basis.inverse() * Vector3.UP
	# A tilted free surface can hold a heap up to the soil's angle of repose.
	var up := Vector2(bucket_up.y, bucket_up.z).normalized()
	var slope_allowance := 0.57 * sqrt(maxf(0.0, 1.0 - pow(up.dot(MOUTH), 2.0)))
	var fill_up := (up + MOUTH * slope_allowance).normalized()
	if _volume > 0.0:
		_spill(fill_up, current, velocity, delta)
	if _volume != previous_volume or (current.basis != _previous.basis and _volume > 0.0):
		_draw_fill(fill_up)
	_previous = current


func _spill(up: Vector2, frame: Transform3D, velocity: Vector3, delta: float) -> void:
	var lip := FRONT_RIM if FRONT_RIM.dot(up) < REAR_RIM.dot(up) else REAR_RIM
	var retained := INSIDE_WIDTH * _area(_below_plane(up, lip.dot(up)))
	var excess := _volume - retained
	if excess <= 0.0:
		return
	var flow_rate := lerpf(0.018, 0.20, clampf(excess / _capacity, 0.0, 1.0))
	var released := minf(excess, flow_rate * delta)
	var count := ceili(released / CLUMP_VOLUME)
	for i in count:
		var across := _rng.randf_range(-0.16, 0.16)
		var start := frame * Vector3(across, lip.x, lip.y + 0.035)
		var flow := frame.basis * Vector3(_rng.randf_range(-0.3, 0.3), 0.0, _rng.randf_range(0.45, 0.95))
		_terrain.release_clump(start, velocity.limit_length(1.8) * 0.5 + flow, released / count)
	_volume -= released


func _below_plane(up: Vector2, level: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	var previous: Vector2 = CAVITY.back()
	var previous_distance := previous.dot(up) - level
	for point: Vector2 in CAVITY:
		var distance := point.dot(up) - level
		if (previous_distance < 0.0) != (distance < 0.0):
			result.append(previous.lerp(point, previous_distance / (previous_distance - distance)))
		if distance < 0.0:
			result.append(point)
		previous = point
		previous_distance = distance
	return result


func _area(polygon: PackedVector2Array) -> float:
	var twice_area := 0.0
	for i in polygon.size():
		twice_area += polygon[i - 1].cross(polygon[i])
	return absf(twice_area) * 0.5


func _draw_fill(up: Vector2) -> void:
	if _volume < 0.00006:
		_fill.mesh = null
		return
	var low := INF
	var high := -INF
	for point: Vector2 in CAVITY:
		low = minf(low, point.dot(up))
		high = maxf(high, point.dot(up))
	var target_area := _volume / INSIDE_WIDTH
	for i in 12:
		var level := (low + high) * 0.5
		if _area(_below_plane(up, level)) < target_area:
			low = level
		else:
			high = level

	var rim := PackedVector2Array()
	for point in _below_plane(up, high):
		if absf(point.dot(up) - high) < 0.00001:
			rim.append(point)
	if rim.size() < 2:
		return
	var along := Vector2(up.y, -up.x)
	if (rim[1] - rim[0]).dot(along) > 0.0:
		rim.reverse()

	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	const ROWS := 8
	const COLUMNS := 8
	for row in (ROWS + 1):
		var t := float(row) / ROWS
		var cross_section := rim[0].lerp(rim[1], t)
		for column in (COLUMNS + 1):
			var u := float(column) / COLUMNS
			var x := lerpf(-INSIDE_WIDTH * 0.5, INSIDE_WIDTH * 0.5, u)
			var roughness := sin(PI * t) * sin(PI * u) * sin(22.0 * u + 15.0 * t) * 0.013
			var point := cross_section + up * roughness
			surface.add_vertex(Vector3(x, point.x, point.y))
	for row in ROWS:
		for column in COLUMNS:
			var a := row * (COLUMNS + 1) + column
			var c := a + COLUMNS + 1
			for index: int in [a, a + 1, c, a + 1, c + 1, c]:
				surface.add_index(index)
	surface.generate_normals()
	_fill.mesh = surface.commit()
