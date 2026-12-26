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
	ui_tooltip = "Smooth the transition when the picture is already visible. Dark fades engage immediately.";
> = 65.0;

uniform float StorybookFrameMs < source = "frametime"; >;

// Run the detector once per frame, not once per screen pixel.
texture StorybookDecision { Width = 1; Height = 1; Format = R8; };
sampler StorybookRead { Texture = StorybookDecision; };
texture StorybookPrevious { Width = 1; Height = 1; Format = R8; };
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
	float2 sideLight = 0.0;
	float faint = 0.0;
	float peak = 0.0;
	float picture = 0.0;
	float edges = 0.0;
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

		// Require detail just inside the expected picture as well as in its body.
		float4 rim = float4(
			StorybookLevel(float2(x, bar + 0.018)),
			StorybookLevel(float2(x, 1.0 - bar - 0.018)),
			StorybookLevel(float2(side + 0.015, y)),
			StorybookLevel(float2(1.0 - side - 0.015, y)));
		float2 body = float2(StorybookLevel(float2(x, 0.36)), StorybookLevel(float2(x, 0.64)));
		edges += dot(step(bright, rim), float4(1.0, 1.0, 1.0, 1.0));
		sideLight += step(0.015, rim.zw);
		picture += dot(step(bright, body), float2(1.0, 1.0));
		float strongest = max(max(rim.x, rim.y), max(rim.z, rim.w));
		strongest = max(strongest, max(body.x, body.y));
		faint += step(0.015, strongest);
		peak = max(peak, strongest);
	}

	// Release immediately on gameplay. Preserve the zoom through black frames.
	if (min(min(hits.x, hits.y), min(hits.z, hits.w)) < 14.0)
		return 0.0;
	float previous = tex2Dlod(StorybookHistory, float4(0.5, 0.5, 0.0, 0.0)).r;
	// During fades the art can start in the center or at just one edge.
	// Accept that weaker signal only against four nearly pure black borders.
	bool cleanBars = all(deepBlack >= 14.0);
	// A few clips wipe in from one side before the middle becomes visible.
	bool sideWipe = all(deepBlack >= 15.0) && max(sideLight.x, sideLight.y) >= 2.0;
	if (peak < 0.12 && cleanBars && (faint >= 3.0 || sideWipe))
		return 1.0;
	if (previous < 0.5 && (edges < 3.0 || picture < 3.0))
		return 0.0;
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
