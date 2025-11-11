extends Node3D

@onready var mesh_instance_3d: MeshInstance3D = $MeshInstance3D

func _ready() -> void:
	var mesh: Mesh = mesh_instance_3d.mesh
	
	if mesh == null:
		print("No mesh assigned!")
		return
	
	print("Surface count:", mesh.get_surface_count())
	
	var total_tris = 0
	for i in range(mesh.get_surface_count()):
		var arrays = mesh.surface_get_arrays(i)
		var indices = arrays[Mesh.ARRAY_INDEX]
		
		if indices:
			var tris = indices.size() / 3
			print("Surface ", i, " has ", tris, " triangles")
			total_tris += tris
		else:
			# If no index array, infer from vertex count
			var verts = arrays[Mesh.ARRAY_VERTEX]
			var tris = verts.size() / 3
			print("Surface", i, "has ~", tris, "triangles (no index array)")
			total_tris += tris
	
	print("Total triangles:", total_tris)
