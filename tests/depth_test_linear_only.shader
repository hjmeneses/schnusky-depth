// Prueba del Depth Contract v1 en obs-shaderfilter. Cada píxel de salida es 0 o 1 por canal
// (R: err > t1, G: err > t2, B: err > t3), así que ninguna conversión de color del destino
// puede ocultar ni inventar un error.
uniform texture2d depth_map<string widget_type = "file";>;
uniform float2 depth_size = {256.0, 256.0};
uniform int mode = 0;
uniform float t1 = 0.0000076;
uniform float t2 = 0.001;
uniform float t3 = 0.01;
uniform int layers = 16;

sampler_state depth_point {
	Filter = Point;
	AddressU = Clamp;
	AddressV = Clamp;
};

sampler_state depth_linear {
	Filter = Linear;
	AddressU = Clamp;
	AddressV = Clamp;
};

float depth_decode(float2 rg)
{
	return (rg.r * 65280.0 + rg.g * 255.0) / 65535.0;
}

float fetch_load(int2 p)
{
	int2 last = int2(depth_size) - int2(1, 1);
	p = clamp(p, int2(0, 0), last);
	return depth_decode(depth_map.Load(int3(p, 0)).rg);
}

float bilinear_load(float2 uv)
{
	float2 p = uv * depth_size - 0.5;
	float2 f = frac(p);
	int2 b = int2(floor(p));
	float d00 = fetch_load(b);
	float d10 = fetch_load(b + int2(1, 0));
	float d01 = fetch_load(b + int2(0, 1));
	float d11 = fetch_load(b + int2(1, 1));
	return lerp(lerp(d00, d10, f.x), lerp(d01, d11, f.x), f.y);
}

float bilinear_hw(float2 uv)
{
	return depth_decode(depth_map.SampleLevel(depth_linear, uv, 0.0).rg);
}

float4 mainImage(VertData v_in) : TARGET
{
	float2 uv = v_in.uv;
	int2 px = int2(floor(uv * depth_size));
	float expected = (float(px.y) * 256.0 + float(px.x)) / 65535.0;
	float2 q = uv + float2(0.37, 0.61) / depth_size;
	float err = 0.0;

	if (mode == 0) {
		// V2: bytes exactos leídos con Load
		err = abs(fetch_load(px) - expected);
	} else if (mode == 1) {
		// V3: Sample con Filter = Point en el centro del texel
		err = abs(depth_decode(depth_map.SampleLevel(depth_linear, uv, 0.0).rg) - expected);
	} else if (mode == 2) {
		// Filtrado lineal del hardware contra bilineal manual, fuera del centro del texel
		err = abs(bilinear_hw(q) - bilinear_load(q));
	} else if (mode == 3) {
		// V1: PNG de 16 bits nativo, profundidad en R
		err = abs(depth_map.SampleLevel(depth_linear, uv, 0.0).r - expected);
	} else if (mode == 4) {
		// Sanity: el bilineal manual en el centro del texel devuelve el texel
		err = abs(bilinear_load(uv) - expected);
	} else if (mode >= 10) {
		// V4: costo por capa. 10 = bilineal manual (4 Load), 11 = lineal del hardware (1 lectura)
		float acc = 0.0;
		for (int i = 0; i < layers; i++) {
			float2 o = uv + float2(0.013, 0.007) * float(i);
			acc += (mode == 10) ? bilinear_load(o) : bilinear_hw(o);
		}
		return float4(frac(acc), 0.0, 0.0, 1.0);
	}

	return float4(err > t1 ? 1.0 : 0.0, err > t2 ? 1.0 : 0.0, err > t3 ? 1.0 : 0.0, 1.0);
}
