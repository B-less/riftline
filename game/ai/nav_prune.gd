extends RefCounted
## Removes small disconnected pieces of a baked navmesh (tops of crates, roofs,
## ledges). Bots can't jump, so they can never reach these pieces; a goal that
## snapped onto one made every path query fail and Godot log
## "It's not expect to not find the most reachable polygons".

const MIN_AREA := 100.0  # m²; large separate land areas (BR islands) stay


static func prune(nm: NavigationMesh, min_area: float = MIN_AREA) -> void:
	var verts := nm.get_vertices()
	var n := nm.get_polygon_count()
	if n == 0:
		return
	var parent := PackedInt32Array()
	parent.resize(n)
	for i in n:
		parent[i] = i
	var owner := {}
	var polys: Array[PackedInt32Array] = []
	for i in n:
		var p := nm.get_polygon(i)
		polys.append(p)
		for vi in p:
			var k := Vector3i((verts[vi] * 8.0).round())
			if owner.has(k):
				var a := _find(parent, i)
				var b := _find(parent, owner[k])
				if a != b:
					parent[a] = b
			else:
				owner[k] = i
	var area := {}
	for i in n:
		var p := polys[i]
		var ar := 0.0
		for j in range(2, p.size()):
			ar += (verts[p[j - 1]] - verts[p[0]]).cross(verts[p[j]] - verts[p[0]]).length() * 0.5
		var r := _find(parent, i)
		area[r] = area.get(r, 0.0) + ar
	var biggest := 0.0
	for r in area:
		biggest = maxf(biggest, area[r])
	var keep := PackedInt32Array()
	for i in n:
		var a: float = area[_find(parent, i)]
		if a >= min_area or a >= biggest:
			keep.append(i)
	if keep.size() == n:
		return
	nm.clear_polygons()
	for i in keep:
		nm.add_polygon(polys[i])


static func _find(parent: PackedInt32Array, x: int) -> int:
	while parent[x] != x:
		parent[x] = parent[parent[x]]
		x = parent[x]
	return x
