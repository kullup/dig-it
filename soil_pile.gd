extends Node3D

const SOIL_MATERIAL := preload("res://soil.tres")
const CELL_SIZE := 0.08
const CELL_AREA := CELL_SIZE * CELL_SIZE
const CHUNK_SIZE := 16
const REPOSE_SLOPE := 0.66
const SURFACE_OFFSET := 0.004
const NEIGHBORS := [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP,
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1)]
const MAX_FALLING_CLUMPS := 96
const CLUMPS_PER_CHUNK := 44
const Parcours := preload("res://parcours.gd")

@export var pile_radius := Vector2(1.42, 1.58)
@export var pile_height := 0.83
@export var parcours: Parcours

# Cells store the loose layer above the solid ground. Chunks only own the render mesh, so
# one cut can cross a seam and a dump can make a new pile anywhere on the site.
var _depths: Dictionary[Vector2i, float] = {}
var _chunks: Dictionary[Vector2i, MeshInstance3D] = {}
var _dirty_chunks: Dictionary[Vector2i, bool] = {}
var _unstable: Dictionary[Vector2i, bool] = {}
var _clumps: Array[Clump] = []
var _clod_mesh: Mesh
var _falling_mesh: MultiMesh
var _rng := RandomNumberGenerator.new()
var _surface_rng := RandomNumberGenerator.new()


class Clump:
	var position: Vector3
	var velocity: Vector3
	var volume: float
	var spin: Basis


func _ready() -> void:
	_rng.seed = 301483
	var noise := FastNoiseLite.new()
	noise.seed = 7651
	noise.frequency = 0.11
	var extent := Vector2i((pile_radius * 1.3 / CELL_SIZE).ceil())
	for z in range(-extent.y, extent.y + 1):
		for x in range(-extent.x, extent.x + 1):
			var p := Vector2(x, z) * CELL_SIZE / pile_radius
			var irregularity := noise.get_noise_2d(x * 0.75, z * 0.75)
			var shoulder := 1.0 - (p - Vector2(0.22, 0.17)).length()
			var crest := 1.0 - (p - Vector2(-0.15, -0.02)).length()
			var outline := maxf(crest, 0.79 * shoulder) + 0.19 * irregularity
			if outline > 0.0:
				var depth := pile_height * pow(outline, 1.19)
				depth += minf(depth * 0.4, 0.019) * noise.get_noise_2d(x * 4.0, z * 4.0)
				_set_depth(Vector2i(x, z), depth)
	_prepare_falling_mesh()
	_rebuild_dirty_chunks()


func _physics_process(delta: float) -> void:
	_advance_clumps(delta)
	_settle(delta)


func _process(_delta: float) -> void:
	_rebuild_dirty_chunks()


func cut_edge(previous: Transform3D, current: Transform3D, width: float, room: float,
		plowing := false) -> float:
	var edge := to_local(current.origin)
	var old_edge := to_local(previous.origin)
	var travel := edge.distance_to(old_edge)
	if travel < 0.001:
		return 0.0
	var across := (global_basis.inverse() * current.basis.x).normalized()
	var center := (edge + old_edge) * 0.5
	var half_width := width * 0.5
	var reach := half_width + travel + CELL_SIZE
	var first := Vector2i((Vector2(center.x - reach, center.z - reach) / CELL_SIZE).floor())
	var last := Vector2i((Vector2(center.x + reach, center.z + reach) / CELL_SIZE).ceil())
	var advance := Vector2(edge.x - old_edge.x, edge.z - old_edge.z)
	var across_xz := Vector2(across.x, across.z)
	var start := Vector2(old_edge.x, old_edge.z)
	var removed := 0.0
	var overflow := Vector2.ZERO
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, z)
			var depth := _depth(cell)
			if depth <= 0.0:
				continue
			var offset := Vector2(cell) * CELL_SIZE - start
			var t := clampf(offset.dot(advance) / maxf(advance.length_squared(), 0.00001), 0.0, 1.0)
			var along_edge := clampf((offset - advance * t).dot(across_xz), -half_width, half_width)
			if (offset - advance * t - across_xz * along_edge).length() > CELL_SIZE * 0.85:
				continue
			var cutting_height := lerpf(old_edge.y, edge.y, t) + across.y * along_edge
			var base := _solid_height(Vector3(x * CELL_SIZE, 0.0, z * CELL_SIZE))
			var bite := minf(depth - maxf(cutting_height - base, 0.0), travel * 1.25)
			if bite <= 0.0:
				continue
			_set_depth(cell, depth - bite)
			var volume := bite * CELL_AREA
			var captured := minf(volume, room - removed)
			removed += captured
			if along_edge < 0.0:
				overflow.x += volume - captured
			else:
				overflow.y += volume - captured
	if plowing:
		# Roll the cut material into a low windrow ahead of the blade.
		var forward := (global_basis.inverse() * current.basis.z).slide(Vector3.UP).normalized()
		var ahead := edge + forward * 0.27
		for sample in 3:
			var offset := across * half_width * (0.25 + 0.27 * sample)
			_deposit(ahead - offset, overflow.x / 3.0)
			_deposit(ahead + offset, overflow.y / 3.0)
		return overflow.x + overflow.y

	# A full bucket pushes the excess out along the sides of the cut.
	var side := across * (half_width + CELL_SIZE * 2.4)
	if overflow.x > 0.0:
		_deposit(edge - side, overflow.x)
	if overflow.y > 0.0:
		_deposit(edge + side, overflow.y)
	return removed


func press_patch(frame: Transform3D, size: Vector2, stroke: float) -> void:
	if stroke < 0.001:
		return
	var center := to_local(frame.origin)
	var half_size := size * 0.5
	var reach := half_size.length() + CELL_SIZE
	var center_xz := Vector2(center.x, center.z)
	var first := Vector2i(((center_xz - Vector2.ONE * reach) / CELL_SIZE).floor())
	var last := Vector2i(((center_xz + Vector2.ONE * reach) / CELL_SIZE).ceil())
	var to_patch := frame.affine_inverse() * global_transform
	var displaced := Vector2.ZERO
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var cell := Vector2i(x, z)
			var depth := _depth(cell)
			if depth <= 0.002:
				continue
			var point := Vector3(x * CELL_SIZE, 0.0, z * CELL_SIZE)
			point.y = _solid_height(point) + depth
			var contact := to_patch * point
			if absf(contact.x) > half_size.x or absf(contact.z) > half_size.y:
				continue
			var pressed := minf(minf(contact.y - 0.008, depth), stroke * 0.11)
			if pressed <= 0.0:
				continue
			_set_depth(cell, depth - pressed)
			if contact.x < 0.0:
				displaced.x += pressed * CELL_AREA
			else:
				displaced.y += pressed * CELL_AREA
	# The loose material under a loaded belt moves toward the edges of the rut.
	var across := (global_basis.inverse() * frame.basis.x).slide(Vector3.UP).normalized()
	var forward := (global_basis.inverse() * frame.basis.z).slide(Vector3.UP).normalized()
	var shoulder := across * (half_size.x + CELL_SIZE * 0.8)
	for station: float in [-0.62, 0.0, 0.62]:
		var row := center + forward * half_size.y * station
		_deposit(row - shoulder, displaced.x / 3.0)
		_deposit(row + shoulder, displaced.y / 3.0)


func release_clump(world_position: Vector3, world_velocity: Vector3, volume: float) -> void:
	var clump := Clump.new()
	clump.position = to_local(world_position)
	clump.velocity = global_basis.inverse() * world_velocity
	clump.volume = volume
	clump.spin = Basis.from_euler(Vector3(_rng.randf(), _rng.randf(), _rng.randf()) * TAU)
	if _clumps.size() >= MAX_FALLING_CLUMPS:
		_deposit(clump.position, volume)
		return
	_clumps.append(clump)


func depth_at(world_point: Vector3) -> float:
	var point := to_local(world_point)
	var depth := _loose_depth(point)
	return clampf(_solid_height(point) + depth - point.y, 0.0, depth)


func loose_depth_at(world_point: Vector3) -> float:
	return _loose_depth(to_local(world_point))


func _prepare_falling_mesh() -> void:
	var clod := SphereMesh.new()
	clod.radial_segments = 7
	clod.rings = 4
	var source := clod.get_mesh_arrays()
	var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	for i in vertices.size():
		var point := vertices[i]
		vertices[i] = point * (1.0 + 0.18 * sin(point.dot(Vector3(12.0, -6.0, 7.0))))
	source[Mesh.ARRAY_VERTEX] = vertices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, source)
	mesh.surface_set_material(0, SOIL_MATERIAL)
	_clod_mesh = mesh
	_falling_mesh = MultiMesh.new()
	_falling_mesh.transform_format = MultiMesh.TRANSFORM_3D
	_falling_mesh.mesh = _clod_mesh
	_falling_mesh.instance_count = MAX_FALLING_CLUMPS
	_falling_mesh.visible_instance_count = 0
	var view := MultiMeshInstance3D.new()
	# Clump slots are reassigned when a clump lands.
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	view.multimesh = _falling_mesh
	add_child(view)


func _advance_clumps(delta: float) -> void:
	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	for i in range(_clumps.size() - 1, -1, -1):
		var clump := _clumps[i]
		clump.velocity.y -= gravity * delta
		clump.position += clump.velocity * delta
		var radius := pow(clump.volume * 0.239, 1.0 / 3.0)
		if clump.position.y - radius <= _surface_height(clump.position):
			_deposit(clump.position, clump.volume)
			_clumps.remove_at(i)
		else:
			clump.spin = Basis(Vector3(0.6, 0.0, 0.8), delta * 4.0) * clump.spin
	for i in _clumps.size():
		var clump := _clumps[i]
		var diameter := 2.0 * pow(clump.volume * 0.239, 1.0 / 3.0)
		var shape := clump.spin.scaled(Vector3(1.0, 0.78, 1.22) * diameter)
		_falling_mesh.set_instance_transform(i, Transform3D(shape, clump.position))
	_falling_mesh.visible_instance_count = _clumps.size()


func _deposit(point: Vector3, volume: float) -> void:
	if volume <= 0.0:
		return
	# Bilinear deposition spreads a clump without snapping it to cell centers.
	var p := Vector2(point.x, point.z) / CELL_SIZE
	var cell := Vector2i(p.floor())
	var f := p - Vector2(cell)
	var depth := volume / CELL_AREA
	_add_depth(cell, depth * (1.0 - f.x) * (1.0 - f.y))
	_add_depth(cell + Vector2i.RIGHT, depth * f.x * (1.0 - f.y))
	_add_depth(cell + Vector2i.DOWN, depth * (1.0 - f.x) * f.y)
	_add_depth(cell + Vector2i.ONE, depth * f.x * f.y)


func _settle(delta: float) -> void:
	var active := _unstable
	_unstable = {}
	for cell in active:
		var depth := _depth(cell)
		if depth <= 0.0:
			continue
		var downhill := cell
		var overflow := 0.001
		var height := depth + _cell_base(cell)
		for offset: Vector2i in NEIGHBORS:
			var neighbor := cell + offset
			var excess := height - _depth(neighbor) - _cell_base(neighbor) - REPOSE_SLOPE * CELL_SIZE * offset.length()
			if excess > overflow:
				overflow = excess
				downhill = neighbor
		if downhill != cell:
			var moved := minf(depth, overflow * minf(delta * 16.0, 0.5))
			_set_depth(cell, depth - moved)
			_add_depth(downhill, moved)


func _surface_height(point: Vector3) -> float:
	return _solid_height(point) + _loose_depth(point)


func _solid_height(point: Vector3) -> float:
	return parcours.height_above_ground(to_global(point)) if parcours != null else 0.0


func _cell_base(cell: Vector2i) -> float:
	return _solid_height(Vector3(cell.x * CELL_SIZE, 0.0, cell.y * CELL_SIZE))


func _cell_height(cell: Vector2i) -> float:
	return _cell_base(cell) + _depth(cell)


func _loose_depth(point: Vector3) -> float:
	var p := Vector2(point.x, point.z) / CELL_SIZE
	var cell := Vector2i(p.floor())
	var f := p - Vector2(cell)
	var right := _depth(cell + Vector2i.RIGHT)
	var down := _depth(cell + Vector2i.DOWN)
	if f.x + f.y <= 1.0:
		return (1.0 - f.x - f.y) * _depth(cell) + f.x * right + f.y * down
	return (f.x + f.y - 1.0) * _depth(cell + Vector2i.ONE) + (1.0 - f.y) * right + (1.0 - f.x) * down


func _depth(cell: Vector2i) -> float:
	return _depths.get(cell, 0.0)


func _add_depth(cell: Vector2i, amount: float) -> void:
	if amount > 0.0:
		_set_depth(cell, _depth(cell) + amount)


func _set_depth(cell: Vector2i, depth: float) -> void:
	if depth <= 0.0:
		_depths.erase(cell)
	else:
		_depths[cell] = depth
	_unstable[cell] = true
	for offset: Vector2i in NEIGHBORS:
		_unstable[cell + offset] = true
	# Adjacent normals change as well as this vertex, including across chunk seams.
	var first := Vector2i((Vector2(cell - Vector2i(2, 2)) / CHUNK_SIZE).floor())
	var last := Vector2i((Vector2(cell + Vector2i.ONE) / CHUNK_SIZE).floor())
	for z in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			_dirty_chunks[Vector2i(x, z)] = true


func _rebuild_dirty_chunks() -> void:
	for key in _dirty_chunks:
		_rebuild_chunk(key)
	_dirty_chunks.clear()


func _rebuild_chunk(key: Vector2i) -> void:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var depths := PackedFloat32Array()
	var first := key * CHUNK_SIZE
	var stride := CHUNK_SIZE + 1
	for z in stride:
		for x in stride:
			var cell := first + Vector2i(x, z)
			var depth := _depth(cell)
			depths.append(depth)
			vertices.append(Vector3(cell.x * CELL_SIZE, _cell_base(cell) + depth - SURFACE_OFFSET, cell.y * CELL_SIZE))
			var dx := _cell_height(cell + Vector2i.RIGHT) - _cell_height(cell + Vector2i.LEFT)
			var dz := _cell_height(cell + Vector2i.DOWN) - _cell_height(cell + Vector2i.UP)
			normals.append(Vector3(-dx, 2.0 * CELL_SIZE, -dz).normalized())
	for z in CHUNK_SIZE:
		for x in CHUNK_SIZE:
			var a := z * stride + x
			var b := a + 1
			var c := a + stride
			var d := c + 1
			if maxf(depths[a], maxf(depths[b], depths[c])) > SURFACE_OFFSET:
				indices.append_array(PackedInt32Array([a, b, c]))
			if maxf(depths[b], maxf(depths[d], depths[c])) > SURFACE_OFFSET:
				indices.append_array(PackedInt32Array([b, d, c]))
	var chunk: MeshInstance3D = _chunks.get(key)
	if indices.is_empty():
		if chunk != null:
			chunk.queue_free()
			_chunks.erase(key)
		return
	if chunk == null:
		chunk = MeshInstance3D.new()
		chunk.material_override = SOIL_MATERIAL
		add_child(chunk)
		_chunks[key] = chunk
		var clods := MultiMeshInstance3D.new()
		clods.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		clods.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		clods.multimesh = MultiMesh.new()
		clods.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		clods.multimesh.mesh = _clod_mesh
		clods.multimesh.instance_count = CLUMPS_PER_CHUNK
		chunk.add_child(clods)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	chunk.mesh = mesh
	var clods := chunk.get_child(0) as MultiMeshInstance3D
	_update_surface_clods(key, clods.multimesh)


func _update_surface_clods(key: Vector2i, clods: MultiMesh) -> void:
	_surface_rng.seed = hash(key)
	var origin := Vector2(key * CHUNK_SIZE) * CELL_SIZE
	var length := CHUNK_SIZE * CELL_SIZE
	var count := 0
	for i in CLUMPS_PER_CHUNK:
		var p := origin + Vector2(_surface_rng.randf(), _surface_rng.randf()) * length
		var diameter := lerpf(0.022, 0.116, pow(_surface_rng.randf(), 2.8))
		var yaw := _surface_rng.randf() * TAU
		var center := Vector3(p.x, 0.0, p.y)
		var depth := _loose_depth(center)
		if depth < 0.011:
			continue
		# Keep the clod partially embedded and shrink it with the shallow toe of the pile.
		diameter = minf(diameter, depth * 2.0)
		center.y = _solid_height(center) + depth - SURFACE_OFFSET - diameter * 0.06
		var shape := Basis(Vector3.UP, yaw).scaled(Vector3(1.0, 0.62, 1.14) * diameter)
		clods.set_instance_transform(count, Transform3D(shape, center))
		count += 1
	clods.visible_instance_count = count
