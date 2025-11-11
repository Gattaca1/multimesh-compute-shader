shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec4 albedo : source_color;
uniform sampler2D texture_albedo : source_color, filter_linear_mipmap, repeat_enable;
uniform ivec2 albedo_texture_size;
uniform float point_size : hint_range(0.1, 128.0, 0.1);

uniform float roughness : hint_range(0.0, 1.0);
uniform sampler2D texture_metallic : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform vec4 metallic_texture_channel;
uniform sampler2D texture_roughness : hint_roughness_r, filter_linear_mipmap, repeat_enable;

uniform float specular : hint_range(0.0, 1.0, 0.01);
uniform float metallic : hint_range(0.0, 1.0, 0.01);

uniform sampler2D texture_emission : source_color, hint_default_black, filter_linear_mipmap, repeat_enable;
uniform vec4 emission : source_color;
uniform float emission_energy : hint_range(0.0, 100.0, 0.01);

uniform vec3 uv1_scale;
uniform vec3 uv1_offset;
uniform vec3 uv2_scale;
uniform vec3 uv2_offset;


uniform float _AutomaticSwimVisualization = 1.0;
uniform float _AutomaticSwimSpeed = 5.0;
uniform float _CurrentSwimTime = 400.0;

uniform float _TailMaskFalloff = 3.0;
uniform float _TailWaveLength = 0.06;
uniform float _TailRollOffset = 0.0;
uniform float _TailRollAmplitude = 0.14;
uniform float _TailYawAmplitude = 0.05;

uniform float _YawRotationAmplitude = 0.04;
uniform float _YawRotationOffset = 0.0;
uniform float _SideToSideAmplitude = 0.02;
uniform float _SideToSideOffset = 0.0;

uniform float _YawCurl = 0.0;
uniform float _YawCurlMaxDegrees = 45.0;
uniform float _PitchCurl = 0.0;

uniform float minZ = -0.03990910947323;
uniform float maxZ = 0.03990910947323;
uniform float minX = -0.48391258716583;
uniform float maxX = 0.38404056429863;

vec3 RotateAroundPivot3D(vec3 position, vec3 rotationAxis, float angleInDegrees) 
{
    // Get sin and cosine of an angle.
    float angleInRadians = radians(angleInDegrees);
    float angleCos = cos(angleInRadians);
    float angleSin = sin(angleInRadians);

    // Making sure that the rotation axis is normalized.
    rotationAxis = normalize(rotationAxis);

    // Return the rotated point based on the Euler's rotation formula.
    return position * angleCos + 
           cross(rotationAxis, position) * angleSin + 
           rotationAxis * dot(rotationAxis, position) * (1.0 - angleCos);
}

vec2 RotateAroundPivot2D(vec2 position, float angleInDegrees)
{
    // Get sin and cosine of an angle.
    float angleInRadians = radians(angleInDegrees);
    float angleCos = cos(angleInRadians);
    float angleSin = sin(angleInRadians);

    // Apply a 2D rotation matrix to the position to get the rotated position.
    return vec2(
        position.x * angleCos - position.y * angleSin,
        position.x * angleSin + position.y * angleCos
    );
}

vec3 ApplyFishSwimmingMotion(vec3 originalLocalSpacePosition, vec2 tailMaskUV, float currentSwimTime, float sideToSideAmplitude, 
    float yawRotationAmplitude, float rollRotationAmplitude, float panningYawAmplitude) 
{
    // Calculating swim time for this fish.
    float swimTime = (TIME * _AutomaticSwimSpeed);

    // Applying side-to-side movement to the fish.
    float sideToSideMovement = sideToSideAmplitude * 0.1 * cos(swimTime + _SideToSideOffset);

    // Mask used to control the strength of the panning yaw and roll rotations to apply them only on the tail of the fish.
	float normalizedX = 1.0 - ((originalLocalSpacePosition.x - minX) / (maxX - minX)); // doing a 1.0 - function because the fish is pointing in the opposite way than this shader originally expected
	float tailMask = clamp(pow(normalizedX, _TailMaskFalloff), 0.0, 1.0);
    float headMask = clamp(pow(1.0 - normalizedX, _TailMaskFalloff), 0.0, 1.0);


    // Yaw rotation around the pivot of the fish.
    float yawRotationAngle = yawRotationAmplitude * 360.0 * sin(swimTime + _YawRotationOffset);
    vec3 yawRotatedTranslated = RotateAroundPivot3D(originalLocalSpacePosition, vec3(0, 1, 0), yawRotationAngle);

    // Panning roll rotation along the spine.
    float rollAngle = rollRotationAmplitude * 360.0 * sin(swimTime + originalLocalSpacePosition.x / _TailWaveLength + _TailRollOffset) * tailMask;
    vec3 panningRollPosition = RotateAroundPivot3D(originalLocalSpacePosition, vec3(1, 0, 0), rollAngle);

    // Panning Yaw rotation along the spline.
    float panningYawAngle = panningYawAmplitude * sin(swimTime + originalLocalSpacePosition.x / _TailWaveLength) * tailMask;
    vec3 panningYawPosition = originalLocalSpacePosition + vec3(0.0, 0.0, panningYawAngle);  

    // Combining all movements into one single motion.
    vec3 yawRotationOffset = (yawRotatedTranslated - originalLocalSpacePosition);
    vec3 rollRotationOffset = (panningRollPosition - originalLocalSpacePosition);
    vec3 panningYawOffset = (panningYawPosition - originalLocalSpacePosition);
    vec3 translationOffset = vec3(0.0, 0.0, sideToSideMovement);

    vec3 totalSwimmingMotionOffset =  yawRotationOffset + rollRotationOffset + panningYawOffset + translationOffset;

    return originalLocalSpacePosition + totalSwimmingMotionOffset;
}

vec3 ApplyFishSwimmingMotion(vec3 originalLocalSpacePosition, vec2 tailMaskUV) 
{
    return ApplyFishSwimmingMotion(originalLocalSpacePosition, tailMaskUV, _CurrentSwimTime, _SideToSideAmplitude, 
        _YawRotationAmplitude, _TailRollAmplitude, _TailYawAmplitude);
}

vec3 ApplyYawCurl(vec3 p) {
    // Normalize along length (0 at head, 1 at tail depending on orientation).
    float len = (maxX - minX);
    // Adjust if fish points opposite; using previous normalizedX logic:
    float t =((p.x - minX) / (maxX - minX)); // t=0 head, t=1 tail (matching tailMask earlier)
    t = clamp(t, 0.0, 1.0);

    // Target angle in degrees for this vertex.
    float angleDeg = _YawCurl * t;
    float rad = radians(angleDeg);

    // Pivot at head (so tail curls). Use head x (maxX) as pivot; switch to minX if desired.
    vec3 pivot = vec3((maxX+minX)/2.0, 0.0, 0.0);

    // Translate to pivot.
    vec3 offset = p - pivot;

    float c = cos(rad);
    float s = sin(rad);

    // Yaw rotation (around Y axis) affecting X/Z.
    float nx = offset.x * c - offset.z * s;
    float nz = offset.x * s + offset.z * c;

    vec3 bent = vec3(nx, offset.y, nz) + pivot;
    return bent;
}

void vertex() {
    vec2 tailMaskUV = UV;
	
    vec3 swum = ApplyFishSwimmingMotion(VERTEX, tailMaskUV);

    VERTEX = ApplyYawCurl(swum);
}

void fragment() {
	vec2 base_uv = UV;

	vec4 albedo_tex = texture(texture_albedo, base_uv);

	// Vertex Color Use as Albedo: Enabled
	albedo_tex *= COLOR;

	ALBEDO = albedo.rgb * albedo_tex.rgb;

	float metallic_tex = dot(texture(texture_metallic, base_uv), metallic_texture_channel);
	METALLIC = metallic_tex * metallic;
	SPECULAR = specular;

	vec4 roughness_texture_channel = vec4(1.0, 0.0, 0.0, 0.0);
	float roughness_tex = dot(texture(texture_roughness, base_uv), roughness_texture_channel);
	ROUGHNESS = roughness_tex * roughness;

	// Emission: Enabled
	vec3 emission_tex = texture(texture_emission, base_uv).rgb;
	// Emission Operator: Add
	EMISSION = (emission.rgb + emission_tex) * emission_energy;
}