@tool
extends Node3D

const SURFACE := preload("res://parcours.gdshader")
const EDGE_COLOR := Color("dbc17a")
const SHOULDER_COLOR := Color("635343")
const WIDTH_STATIONS := [-2.95, -1.58, -1.48, -0.70, 0.70, 1.48, 1.58, 2.95]
# Rows contain distance down the course and the heights under the left and right tracks.
const OBSTACLES := [
	[Vector3(0, 0, 0), Vector3(1.05, 0.26, 0.26), Vector3(1.5, 0.29, 0.29),
		Vector3(2.6, 0, 0), Vector3(3.05, 0, 0), Vector3(4.35, 0.44, 0.34),
		Vector3(4.88, 0.45, 0.35), Vector3(6.32, 0, 0)],
	[Vector3(7.50, 0, 0), Vector3(8.10, 0.12, 0.12), Vector3(10.24, 0.89, 0.89),
		Vector3(10.72, 0.98, 0.98), Vector3(12.54, 0.98, 0.98),
		Vector3(13.04, 0.90, 0.90), Vector3(15.02, 0.14, 0.14), Vector3(15.70, 0, 0)],
	[Vector3(16.93, 0, 0), Vector3(18.65, 0.63, 0.18), Vector3(19.42, 0.68, 0.22),
		Vector3(21.22, 0.19, 0.70), Vector3(22.12, 0.15, 0.66), Vector3(24.05, 0, 0)],
]
const OBSTACLE_NAMES := [&"TwinRollers", &"Tabletop", &"OffsetBanks"]
const SURFACE_COLORS := [Color("966f50"), Color("84715e"), Color("876349")]


func _ready() -> void:
	var material := ShaderMaterial.new()
	material.shader = SURFACE
	for index in OBSTACLES.size():
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var rows: Array = OBSTACLES[index]
		for row in rows.size() - 1:
			for column in WIDTH_STATIONS.size() - 1:
				_add_cell(surface, rows[row], rows[row + 1], column, SURFACE_COLORS[index])
		surface.generate_normals()

		var obstacle := MeshInstance3D.new()
		obstacle.name = OBSTACLE_NAMES[index]
		obstacle.mesh = surface.commit()
		obstacle.material_override = material
		add_child(obstacle)
		obstacle.create_trimesh_collision()


func height_above_ground(world_point: Vector3) -> float:
	var point := to_local(world_point)
	if absf(point.x) >= WIDTH_STATIONS[-1]:
		return 0.0
	for rows: Array in OBSTACLES:
		if point.z < rows[0].x or point.z > rows[-1].x:
			continue
		for row in rows.size() - 1:
			var end: Vector3 = rows[row + 1]
			if point.z <= end.x:
				return _height_in_row(point, rows[row], end)
	return 0.0


func _height_in_row(point: Vector3, start: Vector3, end: Vector3) -> float:
	var column := 0
	while point.x > WIDTH_STATIONS[column + 1]:
		column += 1
	var x := inverse_lerp(WIDTH_STATIONS[column], WIDTH_STATIONS[column + 1], point.x)
	var z := inverse_lerp(start.x, end.x, point.z)
	# Interpolate on the same pair of triangles used by the mesh and collider.
	var b := _station_height(start, column + 1)
	var c := _station_height(end, column)
	if x + z <= 1.0:
		return _station_height(start, column) * (1.0 - x - z) + b * x + c * z
	return _station_height(end, column + 1) * (x + z - 1.0) + b * (1.0 - z) + c * (1.0 - x)


func _add_cell(surface: SurfaceTool, start: Vector3, end: Vector3, column: int, color: Color) -> void:
	var a := _vertex(start, column)
	var b := _vertex(start, column + 1)
	var c := _vertex(end, column)
	var d := _vertex(end, column + 1)
	if maxf(maxf(a.y, b.y), maxf(c.y, d.y)) <= 0.0:
		return
	if column == 0 or column == WIDTH_STATIONS.size() - 2:
		color = SHOULDER_COLOR
	elif column == 1 or column == WIDTH_STATIONS.size() - 3:
		color = EDGE_COLOR
	color = color.srgb_to_linear()
	# A shoulder cell can contain one flat triangle alongside a raised one.
	# Omit the coplanar face so it cannot flicker against the ground plane.
	if maxf(a.y, maxf(b.y, c.y)) > 0.0:
		_add_triangle(surface, a, b, c, color)
	if maxf(b.y, maxf(d.y, c.y)) > 0.0:
		_add_triangle(surface, b, d, c, color)


func _add_triangle(surface: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	surface.set_smooth_group(-1)
	for point in [a, b, c]:
		surface.set_color(color)
		surface.add_vertex(point)


func _vertex(row: Vector3, column: int) -> Vector3:
	return Vector3(WIDTH_STATIONS[column], _station_height(row, column), row.x)


func _station_height(row: Vector3, column: int) -> float:
	if column == 0 or column == WIDTH_STATIONS.size() - 1:
		return 0.0
	return row.y if column <= 3 else row.z
