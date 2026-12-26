// 16:9 playback with a 1920x820 (or 3840x1640) picture inside the video.
#include "ReShade.fxh"

uniform int StorybookMode <
	ui_label = "Recap zoom";
	ui_type = "combo";
	ui_items = "Automatic\0Force zoom\0Off\0";
	ui_tooltip = "Force zoom affects the entire game. Return to Automatic after testing.";
> = 0;

uniform float StorybookTrim <
	ui_label = "Zoom adjustment (%)";
	ui_type = "slider";
	ui_min = -5.0; ui_max = 5.0; ui_step = 0.1;
	ui_tooltip = "At 3440x1440, use 0 for full width or -2 for nearly all of the picture height.";
> = 0.0;

uniform float StorybookBlack <
	ui_label = "Black bar threshold";
	ui_type = "slider";
	ui_min = 0.005; ui_max = 0.12; ui_step = 0.005;
	ui_tooltip = "Increase slightly for gray borders. Lower if dark gameplay triggers zoom.";
> = 0.035;

uniform float StorybookTransition <
	ui_label = "Zoom transition (ms)";
	ui_type = "slider";
	ui_min = 0.0; ui_max = 200.0; ui_step = 5.0;
	ui_tooltip = "Smooth the zoom for gray borders. Clear black borders with sharp picture edges engage immediately.";
> = 65.0;

uniform float StorybookFrameMs < source = "frametime"; >;

// Run the detector once per frame, not once per screen pixel.
texture StorybookDecision { Width = 1; Height = 1; Format = R16F; };
sampler StorybookRead { Texture = StorybookDecision; };
texture StorybookPrevious { Width = 1; Height = 1; Format = R16F; };
sampler StorybookHistory { Texture = StorybookPrevious; };

float StorybookLevel(float2 uv)
{
	float3 rgb = tex2Dlod(ReShade::BackBuffer, float4(uv, 0.0, 0.0)).rgb;
	return max(rgb.r, max(rgb.g, rgb.b));
}

float4 StorybookDetect(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
	float videoWidth = (16.0 / 9.0) / BUFFER_ASPECT_RATIO;
	if (StorybookMode != 0 || videoWidth >= 0.99)
		return StorybookMode == 1 ? 1.0 : 0.0;

	float side = (1.0 - videoWidth) * 0.5;
	float bar = 130.0 / 1080.0;
	float4 hits = 0.0;
	float4 deepBlack = 0.0;
	float4 sharp = 0.0;
	float dx = 3.0 * BUFFER_RCP_WIDTH;
	float dy = 3.0 * BUFFER_RCP_HEIGHT;
	float picture = 0.0;
	float bright = max(0.075, StorybookBlack * 1.5);
	// Probe both the outer and inner parts of each border. Avoid corners
	// and the center of the lower bar where loading text often appears.
	[loop]
	for (int i = 0; i < 16; ++i)
	{
		float u = (float(i) + 0.5) / 16.0;
		float x = 0.5 + (u - 0.5) * videoWidth * 0.94;
		float y = 0.18 + u * 0.64;
		float depth = (i & 1) == 0 ? 0.45 : 0.93;
		float bx = 0.5 + (u < 0.5 ? u * 0.44 - 0.47 : u * 0.44 + 0.03) * videoWidth;
		float4 border = float4(
			StorybookLevel(float2(side * depth, y)),
			StorybookLevel(float2(1.0 - side * depth, y)),
			StorybookLevel(float2(x, bar * depth)),
			StorybookLevel(float2(bx, 1.0 - bar * depth)));
		hits += step(border, StorybookBlack);
		deepBlack += step(border, 0.009);

		// A menu fade can leave dark margins. Look for a brightness jump
		// across the exact video boundary at the same position on each side.
		float4 outerLevel = float4(
			StorybookLevel(float2(side - dx, y)),
			StorybookLevel(float2(1.0 - side + dx, y)),
			StorybookLevel(float2(x, bar - dy)),
			StorybookLevel(float2(bx, 1.0 - bar + dy)));
		float4 innerLevel = float4(
			StorybookLevel(float2(side + dx, y)),
			StorybookLevel(float2(1.0 - side - dx, y)),
			StorybookLevel(float2(x, bar + dy)),
			StorybookLevel(float2(bx, 1.0 - bar - dy)));
		sharp += step(outerLevel, StorybookBlack) * step(0.015, innerLevel - outerLevel);
		float2 body = float2(StorybookLevel(float2(x, 0.36)), StorybookLevel(float2(x, 0.64)));
		picture += dot(step(bright, body), float2(1.0, 1.0));
	}

	// Release immediately on gameplay. Preserve the zoom through black frames.
	if (min(min(hits.x, hits.y), min(hits.z, hits.w)) < 14.0)
		return 0.0;
	float previous = tex2Dlod(StorybookHistory, float4(0.5, 0.5, 0.0, 0.0)).r;
	// Some clips wipe in from one side before the center is visible.
	bool sideWipe = all(deepBlack >= 15.0) && max(sharp.x, sharp.y) >= 2.0;
	bool boundary = any(sharp >= 3.0);
	if (sideWipe || (boundary && all(deepBlack >= 14.0)))
		return 1.0;
	if (previous < 0.5)
	{
		// For gray bars, also require visible detail in the picture.
		if (!boundary || picture < 3.0)
			return 0.0;
	}
	float advance = max(1.0, StorybookFrameMs) / max(1.0, StorybookTransition);
	return saturate(max(0.5, previous) + 0.5 * advance);
}

float4 StorybookRemember(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
	return tex2D(StorybookRead, uv);
}

float4 StorybookPresent(float4 pos : SV_Position, float2 uv : TEXCOORD) : SV_Target
{
	float progress = tex2D(StorybookRead, float2(0.5, 0.5)).r;
	if (progress >= 0.5)
	{
		float zoom = max(BUFFER_ASPECT_RATIO * 9.0 / 16.0, 1080.0 / 820.0);
		float factor = lerp(1.0, zoom * (1.0 + StorybookTrim * 0.01), smoothstep(0.5, 1.0, progress));
		uv = 0.5 + (uv - 0.5) / factor;
	}
	return tex2D(ReShade::BackBuffer, uv);
}

technique UltrawideStorybook
{
	pass Detect
	{
		VertexShader = PostProcessVS;
		PixelShader = StorybookDetect;
		RenderTarget = StorybookDecision;
	}
	pass Remember
	{
		VertexShader = PostProcessVS;
		PixelShader = StorybookRemember;
		RenderTarget = StorybookPrevious;
	}
	pass Present
	{
		VertexShader = PostProcessVS;
		PixelShader = StorybookPresent;
	}
}
