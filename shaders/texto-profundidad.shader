// Texto con profundidad: pone otra fuente (un titulo de markdown-fx, con todos sus efectos en vivo)
// dentro de la foto, a una profundidad fija. Lo que esta mas cerca que el texto lo tapa: el titulo
// pasa por detras de la persona y por delante de la pared, como en una portada de revista.
// Para OBS Studio (plugin obs-shaderfilter): en la FOTO, Filtros → + → User-defined shader →
// Load shader text from file.
//
// Uso:
//   1. La fuente del texto (markdown-fx o cualquier otra) no va visible en la escena: dejala en una
//      escena auxiliar o con el ojo apagado. El filtro la dibuja por su cuenta cada cuadro, asi que
//      sus animaciones (wavy, rainbow, trace...) siguen corriendo.
//   2. En "Texto" elige esa fuente. Se estira a todo el tamano de la foto: lo mas simple es darle al
//      lienzo de markdown-fx el mismo tamano que la foto y acomodar el titulo en el dock.
//   3. El mapa (Depth Contract v1, ../include/depth_contract.effect): con Schnusky Depth Engine en la
//      misma foto se llena solo; si no, elige a mano foto.depth.png en "Mapa de profundidad".
//   4. Mueve "Profundidad del texto" hasta que el corte caiga donde quieres. La vista "Profundidad"
//      pinta en magenta el contorno de ese plano: lo que queda dentro (mas claro) tapa al texto.
//
// Limitaciones:
//   - El vidrio de markdown-fx (glass, crystal) no ve la foto desde aqui: cae a su vidrio esmerilado.
//   - Este filtro no expande bordes: el mapa se lee con el uv de la foto (§6 del contrato).
//   - El include solo funciona con "Load shader text from file", con este archivo junto a include/.
#include "../include/depth_contract.effect"

uniform texture2d text_layer<
    string label = "Texto (fuente: titulo de markdown-fx u otra)";
    string widget_type = "source";
>;

uniform float text_depth<
    string label = "Profundidad del texto (0 = al fondo, 1 = hasta adelante)";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.001;
> = 0.6;

uniform float depth_soft<
    string label = "Suavidad del corte";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 0.2; float step = 0.001;
> = 0.02;

uniform float edge_grow<
    string label = "Ajuste del contorno en px (+ crece lo cercano y tapa halos, - lo encoge)";
    string widget_type = "slider";
    float minimum = -12.0; float maximum = 12.0; float step = 0.5;
> = 0.0;

uniform float text_opacity<
    string label = "Opacidad del texto";
    string widget_type = "slider";
    float minimum = 0.0; float maximum = 1.0; float step = 0.01;
> = 1.0;

uniform float text_scale<
    string label = "Escala del texto";
    string widget_type = "slider";
    float minimum = 0.1; float maximum = 4.0; float step = 0.01;
> = 1.0;

uniform float text_x<
    string label = "Posicion X (fraccion de la foto)";
    string widget_type = "slider";
    float minimum = -1.0; float maximum = 1.0; float step = 0.001;
> = 0.0;

uniform float text_y<
    string label = "Posicion Y (fraccion de la foto)";
    string widget_type = "slider";
    float minimum = -1.0; float maximum = 1.0; float step = 0.001;
> = 0.0;

uniform int view<
    string label = "Vista";
    string widget_type = "select";
    int    option_0_value = 0; string option_0_label = "Resultado";
    int    option_1_value = 1; string option_1_label = "Profundidad (magenta = plano del texto)";
    int    option_2_value = 2; string option_2_label = "Mascara (rojo = texto tapado)";
> = 0;

// Cuanto se ve el texto (a profundidad z) sobre una escena a profundidad d. §7 del contrato:
// delante si z + depth_edge_bias >= d, con un borde suave de ancho depth_soft
float depthVis(float z, float d)
{
    float k = max(depth_soft, 1e-4);
    return smoothstep(-k, k, z + depth_edge_bias - d);
}

// Profundidad con el contorno ajustado: el maximo (crece lo cercano) o el minimo (lo encoge) en un
// anillo de 8 muestras de radio |edge_grow| px, mas la del centro
float sceneDepth(float2 uv)
{
    float d = depth_sample(uv);
    if (abs(edge_grow) < 0.25)
        return d;
    float2 r = uv_pixel_interval * abs(edge_grow);
    float grow = edge_grow > 0.0 ? 1.0 : -1.0;
    for (int i = 0; i < 8; i++) {
        float a = float(i) * 0.7853982;
        float s = depth_sample(uv + float2(cos(a), sin(a)) * r);
        d = grow > 0.0 ? max(d, s) : min(d, s);
    }
    return d;
}

// El texto, premultiplicado, en el uv de la foto (transparente fuera de su rectangulo)
float4 textAt(float2 uv)
{
    float2 tuv = (uv - 0.5 - float2(text_x, text_y)) / max(text_scale, 0.01) + 0.5;
    float inside = step(0.0, tuv.x) * step(tuv.x, 1.0) * step(0.0, tuv.y) * step(tuv.y, 1.0);
    return text_layer.Sample(textureSampler, tuv) * inside * text_opacity;
}

float4 mainImage(VertData v_in) : TARGET
{
    float2 uv = v_in.uv;
    float4 src = image.Sample(textureSampler, uv); // premultiplicado, como lo entrega el filtro
    float d = sceneDepth(uv);
    float vis = depthVis(text_depth, d);
    float4 txt = textAt(uv);

    if (view == 1) {
        float k = max(depth_soft, 2.0 * length(float2(ddx(d), ddy(d))));
        float mark = 1.0 - smoothstep(0.0, max(k, 1e-3), abs(d - text_depth)); // "line" es reservada en HLSL
        float3 g = float3(d, d, d);
        return float4(lerp(g, float3(1.0, 0.0, 1.0), mark), 1.0);
    }
    if (view == 2) {
        float3 base = src.rgb * 0.35;
        base += txt.rgb * vis;                                   // lo que se ve del texto
        base = lerp(base, float3(1.0, 0.1, 0.1), txt.a * (1.0 - vis)); // lo que tapa la escena
        return float4(base, 1.0);
    }

    float4 t = txt * vis;
    return t + src * (1.0 - t.a);
}
