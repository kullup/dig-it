@tool
extends Node3D

const HALF_WIDTH := 3.8
const SIDE_RUN := 2.4
# Each pair is the distance down the lane and the height of the driving surface.
const PROFILES := [
	[Vector2(0, 0), Vector2(1.05, 0.32), Vector2(1.5, 0.32), Vector2(2.55, 0),
		Vector2(3.35, 0), Vector2(4.65, 0.43), Vector2(5.1, 0.43), Vector2(6.45, 0)],
	[Vector2(8, 0), Vector2(10.65, 0.9), Vector2(13.45, 0.9), Vector2(16.45, 0)],
	[Vector2(18, 0), Vector2(19.45, 0.24), Vector2(21.3, 0.75), Vector2(22.1, 0.75),
		Vector2(23.6, 0.27), Vector2(24.4, 0.27), Vector2(25.8, 0)],
]
const OBSTACLE_NAMES := [&"TwinRollers", &"Tabletop", &"TerracedRidge"]
const SURFACE_COLORS := [
	Color("#a17b55"), Color("#82766b"), Color("#976a51"),
]
const SHOULDER_COLOR := Color("#6a5142")
const EDGE_COLOR := Color("#e8bf66")


func _ready() -> void:
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.94
	for index in PROFILES.size():
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		var profile: Array = PROFILES[index]
		for row in profile.size() - 1:
			var start: Vector2 = profile[row]
			var end: Vector2 = profile[row + 1]
			if start.y > 0.0 or end.y > 0.0:
				_add_section(surface, start, end, SURFACE_COLORS[index])
		surface.generate_normals()

		var obstacle := MeshInstance3D.new()
		obstacle.name = OBSTACLE_NAMES[index]
		obstacle.mesh = surface.commit()
		obstacle.material_override = material
		add_child(obstacle)


func height_above_ground(world_point: Vector3) -> float:
	var point := to_local(world_point)
	var side_height := (HALF_WIDTH - absf(point.x)) / SIDE_RUN
	if side_height <= 0.0:
		return 0.0
	for profile: Array in PROFILES:
		if point.z < profile[0].x or point.z > profile[-1].x:
			continue
		for index in profile.size() - 1:
			var end: Vector2 = profile[index + 1]
			if point.z <= end.x:
				var start: Vector2 = profile[index]
				var weight := inverse_lerp(start.x, end.x, point.z)
				return minf(lerpf(start.y, end.y, weight), side_height)
	return 0.0


func is_near(world_point: Vector3, reach: float) -> bool:
	var point := to_local(world_point)
	var last: Vector2 = PROFILES[-1][-1]
	return absf(point.x) <= HALF_WIDTH + reach and point.z >= -reach and point.z <= last.x + reach


func _add_section(surface: SurfaceTool, start: Vector2, end: Vector2, color: Color) -> void:
	var front := _cross_section(start)
	var back := _cross_section(end)
	var colors := [SHOULDER_COLOR, EDGE_COLOR, color, EDGE_COLOR, SHOULDER_COLOR]
	for column in colors.size():
		surface.set_smooth_group(-1)
		for vertex in [front[column], front[column + 1], back[column],
				front[column + 1], back[column + 1], back[column]]:
			surface.set_color(colors[column])
			surface.add_vertex(vertex)


func _cross_section(profile_point: Vector2) -> PackedVector3Array:
	var height := profile_point.y
	var distance := profile_point.x
	var shoulder := HALF_WIDTH - height * SIDE_RUN
	return PackedVector3Array([
		Vector3(-HALF_WIDTH, 0, distance),
		Vector3(-shoulder, height, distance),
		Vector3(-shoulder + 0.12, height, distance),
		Vector3(shoulder - 0.12, height, distance),
		Vector3(shoulder, height, distance),
		Vector3(HALF_WIDTH, 0, distance),
	])
