extends MultiMeshInstance3D

var total_count = 50_625
var edge_count = int(sqrt(total_count))
# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	for x in range(edge_count):
		for z in range(edge_count):
			self.multimesh.set_instance_transform(z*edge_count+x, Transform3D(Basis(), Vector3(x, 0.0, -z)))
