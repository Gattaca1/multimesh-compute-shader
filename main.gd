extends Node3D

@onready var multi_mesh_instance_3d: MultiMeshInstance3D = $MultiMeshInstance3D

var rd : RenderingDevice
var pipeline: RID
var uniform_set: RID
var num_workgroups: int
var multimeshAABB : AABB
var time_buffer: RID
var compute_ready: bool = false

# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	#return	
	await get_tree().process_frame
	
	call_deferred("_setup_compute_safe")

func _setup_compute_safe() -> void:
	# Get the MultiMeshInstance3D node
	var thismesh := multi_mesh_instance_3d.multimesh
	if thismesh == null:
		print("multimeshes multimesh is null")
		return
	
	# Get rendering device
	rd = RenderingServer.get_rendering_device()
	
	# Load the compute shader file
	var shader_file = load("res://transform_multiply.glsl")
	if !shader_file:
		push_error("Failed to load compute shader file")
		return
	
	# Create shader from SPIR-V bytecode
	var shader_spirv = shader_file.get_spirv()
	if !shader_spirv:
		push_error("Failed to get SPIR-V bytecode from shader")
		return
	
	var shader_rid := rd.shader_create_from_spirv(shader_spirv)
	if !shader_rid:
		push_error("Failed to create shader from SPIR-V")
		return
	
	# Create compute pipeline
	pipeline = rd.compute_pipeline_create(shader_rid)
	
	# Get the multimesh buffer RID
	var meshbuffer := RenderingServer.multimesh_get_buffer_rd_rid(thismesh)
	if meshbuffer == null:
		push_error("Failed to get multimesh buffer RID")
		return
	
	# Checkout some things about the multimesh
	#var multimeshBuffer = RenderingServer.multimesh_get_buffer(thismesh)
	multimeshAABB = RenderingServer.multimesh_get_aabb(thismesh)
	#var multimeshTransform0 = RenderingServer.multimesh_instance_get_transform(thismesh, 0)
		
	# Create uniform set with the buffer
	var sb = RDUniform.new()
	sb.uniform_type = RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER
	sb.binding = 0
	sb.add_id(meshbuffer)

	# Create a small uniform buffer for delta time (std140: 4 bytes is fine; allocate 16 for alignment safety)
	time_buffer = rd.uniform_buffer_create(16)
	_update_time_buffer(0.0) # initialize
	var sb_time = RDUniform.new()
	sb_time.uniform_type = RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER
	sb_time.binding = 1
	sb_time.add_id(time_buffer)

	uniform_set = rd.uniform_set_create([sb, sb_time], shader_rid, 0)
	
	# Calculate workgroup count
	var instance_count = thismesh.instance_count
	var workgroup_size = 64
	# Use float division then ceil for workgroup count (avoid integer division warning)
	num_workgroups = int(ceil(float(instance_count) / float(workgroup_size)))
	compute_ready = true

func _update_time_buffer(delta: float) -> void:
	if time_buffer.is_valid():
		var fa := PackedFloat32Array()
		fa.push_back(delta)
		var bytes := fa.to_byte_array()
		# Update only first 4 bytes; rest of buffer remains unused padding
		rd.buffer_update(time_buffer, 0, bytes.size(), bytes)


func _process(_delta: float) -> void:
	if !compute_ready:
		return
	# Update per-frame delta uniform
	_update_time_buffer(_delta)
	# Dispatch compute shader
	var compute_list = rd.compute_list_begin()
	rd.compute_list_bind_compute_pipeline(compute_list, pipeline)
	rd.compute_list_bind_uniform_set(compute_list, uniform_set, 0)
	rd.compute_list_dispatch(compute_list, num_workgroups, 1, 1)
	rd.compute_list_end()

func read_gpu_data(meshBufferRID: RID) -> void:
	# Read the GPU buffer back to CPU memory
	var buffer_data: PackedByteArray = rd.buffer_get_data(meshBufferRID)
	if !buffer_data:
		push_error("Failed to read back buffer data")
		return
	
	# Convert to float array
	var float_data := buffer_data.to_float32_array()

	# Print first instance transform
	var floats_per_instance = 12
	for i in range(3): # show 3 instances
		var base = i * floats_per_instance
		var mat_values = []
		for j in range(floats_per_instance):
			mat_values.append(float_data[base + j])
		print("Instance %d:" % i, mat_values)
