#[compute]
#version 450

layout(local_size_x = 64) in;

// Transform3D format: 12 floats per instance (3x4 matrix)
// First 9 floats: basis (3x3 matrix)
// Last 3 floats: origin/position (indices 9, 10, 11)
layout(std430, set = 0, binding = 0) buffer TransformBuffer {
	float transforms[];
};

// std140 uniform block for passing per-frame data (delta time)
// Single float is fine; alignment rules allow 4 bytes here.
layout(std140, set = 0, binding = 1) uniform TimeData {
    float delta;
};

void main() {
	uint index = gl_GlobalInvocationID.x;
	uint base_index = index * 12; // 12 floats per transform
	
	// Example usage: scale position based on delta time to simulate movement decay.
	float scale = delta; // combine constant with current frame delta
	transforms[base_index + 3] += scale; // translates forward
	//transforms[base_index + 7] += scale; // translates up
	//transforms[base_index + 11] += scale; // translates sideways
}

