#include "ReShade.fxh"

uniform float GrainIntensity <
	ui_label = "Intensity";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 0.25; ui_step = 0.0005;
> = 0.10;

uniform float GrainSize <
	ui_label = "Grain size (output pixels)";
	ui_type = "slider";
	ui_min = 1.0; ui_max = 4.0; ui_step = 0.05;
> = 1.0;

uniform float GrainTexture <
	ui_label = "Coarse grain mix";
	ui_tooltip = "Mix in a softer pattern at twice the grain size. Zero keeps only fine grain.";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 1.0;
> = 0.22;

uniform float GrainRate <
	ui_label = "Animation rate (Hz)";
	ui_tooltip = "Pattern changes per second. Zero freezes the grain.";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 60.0; ui_step = 0.5;
> = 12.0;

uniform float GrainSmoothness <
	ui_label = "Animation smoothness";
	ui_tooltip = "Fraction of each interval spent blending into the next pattern.";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 1.0;
> = 0.8;

uniform float GrainPersistence <
	ui_label = "Persistence";
	ui_tooltip = "Higher values share more grain between consecutive patterns.";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 1.0;
> = 0.55;

uniform float GrainColor <
	ui_label = "Color noise";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 1.0;
> = 0.05;

uniform float ShadowReduction <
	ui_label = "Shadow attenuation";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 1.0;
> = 0.65;

uniform float HighlightReduction <
	ui_label = "Highlight attenuation";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 1.0;
> = 0.60;

uniform float GrainTime < source = "timer"; >;

// A PCG hash gives three centered byte samples from one lattice point.
float3 GrainSample(uint seed)
{
	uint state = seed * 747796405u + 2891336453u;
	uint word = ((state >> ((state >> 28u) + 4u)) ^ state) * 277803737u;
	uint bits = (word >> 22u) ^ word;
	uint3 channels = uint3(bits, bits >> 8u, bits >> 16u) & 255u;
	return (float3(channels) - 127.5) / 180.0;
}

float3 GrainPoint(uint seed, float4 weights)
{
	const uint stride = 2246822519u;
	return GrainSample(seed) * weights.x
	     + GrainSample(seed + stride) * weights.y
	     + GrainSample(seed + stride * 2u) * weights.z
	     + GrainSample(seed + stride * 3u) * weights.w;
}

float3 GrainLayer(float2 grid, uint tick, float4 weights, bool pixelAligned)
{
	uint2 cell = uint2(floor(grid));
	const uint row = 65537u;
	uint seed = cell.x + row * cell.y + tick * 2246822519u;
	float3 a = GrainPoint(seed, weights);
	if (pixelAligned)
		return a;

	// Normalize interpolation weights to prevent a faint grid of low-noise seams.
	float2 f = frac(grid);
	float2 wx = normalize(float2(1.0 - f.x, f.x));
	float2 wy = normalize(float2(1.0 - f.y, f.y));
	float3 b = GrainPoint(seed + 1u, weights);
	float3 c = GrainPoint(seed + row, weights);
	float3 d = GrainPoint(seed + row + 1u, weights);
	return (a * wx.x + b * wx.y) * wy.x + (c * wx.x + d * wx.y) * wy.y;
}

float4 PS_FineFilmGrain(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
	float4 image = tex2D(ReShade::BackBuffer, uv);
	float timeStep = GrainTime * 0.001 * GrainRate;
	uint tick = uint(timeStep);
	float width = max(GrainSmoothness, 0.0001);
	float blend = smoothstep(1.0 - width, 1.0, frac(timeStep));

	// Each pattern shares its neighbors. Normalize after combining the shared
	// samples so the contrast stays steady throughout the crossfade.
	float p = GrainPersistence * 0.75;
	float4 weights = normalize(lerp(float4(p, 1.0, p, 0.0), float4(0.0, p, 1.0, p), blend));
	float2 grid = floor(pos.xy) / GrainSize;
	float3 grain = GrainLayer(grid, tick, weights, GrainSize == 1.0);
	if (GrainTexture > 0.0)
	{
		float3 coarse = GrainLayer(grid * 0.5 + 0.25, tick + 104729u, weights, false);
		float2 mixWeights = normalize(float2(1.0 - GrainTexture, GrainTexture));
		grain = grain * mixWeights.x + coarse * mixWeights.y;
	}
	grain = lerp(grain.xxx, grain, GrainColor);

	// Scale the exposure variation by available tonal range, keeping pure
	// blacks and whites clean and leaving out-of-range channels untouched.
	float luma = dot(image.rgb, float3(0.2126, 0.7152, 0.0722));
	float weight = 1.0 - ShadowReduction * (1.0 - smoothstep(0.0, 0.45, luma));
	weight *= 1.0 - HighlightReduction * smoothstep(0.55, 1.0, luma);
	float3 tone = saturate(image.rgb);
	image.rgb += grain * (GrainIntensity * weight) * (4.0 * tone * (1.0 - tone));
	return image;
}

technique FineFilmGrain
{
	pass
	{
		VertexShader = PostProcessVS;
		PixelShader = PS_FineFilmGrain;
	}
}
