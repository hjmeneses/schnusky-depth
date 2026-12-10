// Prueba del include oficial (include/depth_contract.effect) con depthprobe.
// Cada píxel de salida es 0 o 1 por canal (R: err > t1, G: err > t2, B: err > t3).
// depthprobe fija depth_size = 256×256 (camino bilineal manual); con -nosize queda en 0 (filtro del hardware).
#include "../include/depth_contract.effect"

uniform int mode = 0;
uniform float t1 = 0.0000076;
uniform float t2 = 0.001;
uniform float t3 = 0.01;
uniform int layers = 16;

// Referencia propia, independiente del include: tamaño fijo del mapa de prueba
float ref_texel(int2 p)
{
	p = clamp(p, int2(0, 0), int2(255, 255));
	return depth_decode(depth_map.Load(int3(p, 0)).rg);
}

float ref_bilinear(float2 uv)
{
	float2 p = uv * 256.0 - 0.5;
	float2 f = frac(p);
	int2 b = int2(floor(p));
	return lerp(lerp(ref_texel(b), ref_texel(b + int2(1, 0)), f.x),
		    lerp(ref_texel(b + int2(0, 1)), ref_texel(b + int2(1, 1)), f.x), f.y);
}

float4 mainImage(VertData v_in) : TARGET
{
	float2 uv = v_in.uv;
	int2 px = int2(floor(uv * 256.0));
	float expected = (float(px.y) * 256.0 + float(px.x)) / 65535.0;
	float2 q = uv + float2(0.37, 0.61) / 256.0;
	float err = 0.0;

	if (mode == 0) {
		err = abs(ref_texel(px) - expected);
	} else if (mode == 1) {
		// depth_raw en el centro del texel devuelve el texel
		err = abs(depth_raw(uv) - expected);
	} else if (mode == 2) {
		// depth_raw fuera del centro contra el bilineal de referencia
		err = abs(depth_raw(q) - ref_bilinear(q));
	} else if (mode == 3) {
		err = abs(depth_map.SampleLevel(depth_linear, uv, 0.0).r - expected);
	} else if (mode == 4) {
		err = abs(depth_sample(uv) - expected); // gamma 1, sin invertir
	} else if (mode >= 10) {
		float acc = 0.0;
		for (int i = 0; i < layers; i++)
			acc += depth_sample(uv + float2(0.013, 0.007) * float(i));
		return float4(frac(acc), 0.0, 0.0, 1.0);
	}

	return float4(err > t1 ? 1.0 : 0.0, err > t2 ? 1.0 : 0.0, err > t3 ? 1.0 : 0.0, 1.0);
}
