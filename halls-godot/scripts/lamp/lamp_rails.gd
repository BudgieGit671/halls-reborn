extends Node2D
# The tracks the Lamp rides on. Every child Line2D is one rail: move, add or delete points in
# the editor and the Lamp follows. Two rails are connected where they cross or touch.

const STEP := 40.0          # distance between two path points
const JOIN := 10.0          # points closer than this count as the same junction

var graph := AStar2D.new()

func _ready():
	build()

func build():
	graph.clear()
	var segments := []
	for line in get_children():
		if line is Line2D:
			for i in range(line.get_point_count() - 1):
				segments.append([line.transform * line.get_point_position(i), line.transform * line.get_point_position(i + 1)])
	for s in segments:
		var a: Vector2 = s[0]
		var b: Vector2 = s[1]
		# junctions with the other rails must be exact points of this one
		var cuts := [0.0, 1.0]
		var length := a.distance_to(b)
		if length < 1.0:
			continue
		for other in segments:
			if other == s:
				continue
			var hit = Geometry2D.segment_intersects_segment(a, b, other[0], other[1])
			if hit != null:
				cuts.append(a.distance_to(hit) / length)
			for p in other:
				var near := Geometry2D.get_closest_point_to_segment(p, a, b)
				if near.distance_to(p) < JOIN:
					cuts.append(a.distance_to(near) / length)
		var n := int(length / STEP)
		for i in range(1, n):
			cuts.append(float(i) / n)
		cuts.sort()
		var previous := -1
		for c in cuts:
			var id := _point(a.lerp(b, c))
			if previous != -1 and previous != id:
				graph.connect_points(previous, id)
			previous = id

func _point(p: Vector2) -> int:
	var near := graph.get_closest_point(p)
	if near != -1 and graph.get_point_position(near).distance_to(p) < JOIN:
		return near
	var id := graph.get_available_point_id()
	graph.add_point(id, p)
	return id

func closest(p: Vector2) -> Vector2:
	return graph.get_closest_position_in_segment(p)

func random_point() -> Vector2:
	var ids := graph.get_point_ids()
	return graph.get_point_position(ids[randi() % ids.size()])

func points_near(p: Vector2, radius: float) -> PackedVector2Array:
	var result := PackedVector2Array()
	for id in graph.get_point_ids():
		var q := graph.get_point_position(id)
		if q.distance_to(p) <= radius:
			result.append(q)
	return result

func path(from: Vector2, to: Vector2) -> PackedVector2Array:
	var points := graph.get_point_path(graph.get_closest_point(from), graph.get_closest_point(to))
	# already past the first point? don't turn back for it
	if points.size() > 1 and from.distance_to(points[1]) <= points[0].distance_to(points[1]):
		points.remove_at(0)
	return points
