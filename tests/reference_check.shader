#define DEPTH_CONTRACT_VERSION 1

uniform texture2d depth_map<string label = "Mapa de profundidad"; string widget_type = "file";>;
uniform bool  depth_invert = false;
uniform float depth_gamma<string widget_type = "slider"; float minimum = 0.01; float maximum = 4.0; float step = 0.01;> = 1.0;
uniform float depth_edge_bias<string widget_type = "slider"; float minimum = -0.2; float maximum = 0.2; float step = 0.001;> = 0.0;

// El único sampler de depth_map (§4: uno por textura)
sampler_state depth_linear {
    Filter   = Linear;
    AddressU = Clamp;
    AddressV = Clamp;
};

float depth_decode(float2 rg)
{
    return (rg.r * 65280.0 + rg.g * 255.0) / 65535.0;
}

// uv de la fuente (§8): con expansión de bordes en el filtro, convertir antes de llamar
float depth_sample(float2 uv)
{
    // SampleLevel y no Sample: se puede llamar dentro de bucles por capa
    float d = depth_decode(depth_map.SampleLevel(depth_linear, uv, 0.0).rg);
    if (depth_invert)
        d = 1.0 - d;
    return pow(saturate(d), max(depth_gamma, 0.01));
}

float4 mainImage(VertData v_in) : TARGET
{
	float d = depth_sample(v_in.uv);
	float4 c = image.Sample(textureSampler, v_in.uv);
	return (0.5 + depth_edge_bias >= d) ? c : float4(d, d, d, 1.0);
}

