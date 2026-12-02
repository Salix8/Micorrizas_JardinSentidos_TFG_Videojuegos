// Esfera de cuenta atrás estilo "film leader" (cine antiguo, sin filtro de película) con estética de raíces,
// hojas y red de micorrizas. Todo es procedural: no necesita texturas.
// Se usa sobre un Image de uGUI sin sprite (UV 0..1 del rectángulo).
//   _Sweep  : 0..1, fracción de vuelta completada en el segundo actual.
//   _Pulse  : 0..1, destello al cambiar de número (decae desde C#).
//   _Reveal : 0..1, aparición/desaparición del conjunto.
Shader "UI/Deeproot/FilmLeaderCountdown"
{
    Properties
    {
        [PerRendererData] _MainTex ("Sprite Texture", 2D) = "white" {}
        _Color ("Tint", Color) = (1,1,1,1)

        _Paper ("Paper (fondo)", Color) = (0.93, 0.86, 0.70, 1)
        _Soil ("Soil (borde del fondo)", Color) = (0.55, 0.40, 0.24, 1)
        _Ink ("Ink (raíces)", Color) = (0.20, 0.12, 0.06, 1)
        _Moss ("Moss (sector recorrido)", Color) = (0.36, 0.52, 0.22, 1)
        _Leaf ("Leaf (hojas)", Color) = (0.42, 0.66, 0.26, 1)
        _Hypha ("Hypha (micorrizas)", Color) = (1.00, 0.88, 0.55, 1)

        _Sweep ("Sweep", Range(0,1)) = 0
        _Pulse ("Pulse", Range(0,1)) = 0
        _Reveal ("Reveal", Range(0,1)) = 1

        _StencilComp ("Stencil Comparison", Float) = 8
        _Stencil ("Stencil ID", Float) = 0
        _StencilOp ("Stencil Operation", Float) = 0
        _StencilWriteMask ("Stencil Write Mask", Float) = 255
        _StencilReadMask ("Stencil Read Mask", Float) = 255
        _ColorMask ("Color Mask", Float) = 15
        [Toggle(UNITY_UI_ALPHACLIP)] _UseUIAlphaClip ("Use Alpha Clip", Float) = 0
    }

    SubShader
    {
        Tags
        {
            "Queue"="Transparent"
            "IgnoreProjector"="True"
            "RenderType"="Transparent"
            "PreviewType"="Plane"
            "CanUseSpriteAtlas"="True"
        }

        Stencil
        {
            Ref [_Stencil]
            Comp [_StencilComp]
            Pass [_StencilOp]
            ReadMask [_StencilReadMask]
            WriteMask [_StencilWriteMask]
        }

        Cull Off
        Lighting Off
        ZWrite Off
        ZTest [unity_GUIZTestMode]
        Blend SrcAlpha OneMinusSrcAlpha
        ColorMask [_ColorMask]

        Pass
        {
            Name "Default"
            CGPROGRAM
            #pragma vertex vert
            #pragma fragment frag
            #pragma target 3.0

            #include "UnityCG.cginc"
            #include "UnityUI.cginc"

            #pragma multi_compile_local _ UNITY_UI_CLIP_RECT
            #pragma multi_compile_local _ UNITY_UI_ALPHACLIP

            struct appdata_t
            {
                float4 vertex   : POSITION;
                float4 color    : COLOR;
                float2 texcoord : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct v2f
            {
                float4 vertex        : SV_POSITION;
                fixed4 color         : COLOR;
                float2 uv            : TEXCOORD0;
                float4 worldPosition : TEXCOORD1;
                UNITY_VERTEX_OUTPUT_STEREO
            };

            fixed4 _Color;
            fixed4 _TextureSampleAdd;
            float4 _ClipRect;

            fixed4 _Paper, _Soil, _Ink, _Moss, _Leaf, _Hypha;
            float _Sweep, _Pulse, _Reveal;

            static const float PI = 3.14159265;
            static const float TAU = 6.28318531;

            v2f vert(appdata_t v)
            {
                v2f o;
                UNITY_SETUP_INSTANCE_ID(v);
                UNITY_INITIALIZE_VERTEX_OUTPUT_STEREO(o);
                o.worldPosition = v.vertex;
                o.vertex = UnityObjectToClipPos(o.worldPosition);
                o.uv = v.texcoord;
                o.color = v.color * _Color;
                return o;
            }

            // ---------- utilidades ----------
            float hash11(float n) { return frac(sin(n * 127.1) * 43758.5453); }
            float hash21(float2 p) { return frac(sin(dot(p, float2(127.1, 311.7))) * 43758.5453); }
            float2 hash22(float2 p)
            {
                p = float2(dot(p, float2(127.1, 311.7)), dot(p, float2(269.5, 183.3)));
                return frac(sin(p) * 43758.5453);
            }

            float vnoise(float2 p)
            {
                float2 i = floor(p);
                float2 f = frac(p);
                float2 u = f * f * (3.0 - 2.0 * f);
                float a = hash21(i);
                float b = hash21(i + float2(1, 0));
                float c = hash21(i + float2(0, 1));
                float d = hash21(i + float2(1, 1));
                return lerp(lerp(a, b, u.x), lerp(c, d, u.x), u.y);
            }

            // Línea suave con antialias (d = distancia, w = medio grosor).
            float stroke(float d, float w, float aa) { return 1.0 - smoothstep(w - aa, w + aa, abs(d)); }

            // Distancia a segmento.
            float sdSegment(float2 p, float2 a, float2 b)
            {
                float2 pa = p - a, ba = b - a;
                float h = saturate(dot(pa, ba) / dot(ba, ba));
                return length(pa - ba * h);
            }

            // Vesica (forma de hoja). r = radio de los círculos, d = separación.
            float sdVesica(float2 p, float r, float d)
            {
                p = abs(p);
                float b = sqrt(r * r - d * d);
                return ((p.y - b) * d > p.x * b) ? length(p - float2(0.0, b)) : length(p - float2(-d, 0.0)) - r;
            }

            float2 rot(float2 p, float a)
            {
                float s = sin(a), c = cos(a);
                return float2(c * p.x - s * p.y, s * p.x + c * p.y);
            }

            // Distancia a bordes de Voronoi: filamentos de la red de hifas.
            float voronoiEdge(float2 p, out float nodeDist)
            {
                float2 n = floor(p);
                float2 f = frac(p);
                float2 mg, mr;
                float md = 8.0;
                for (int j = -1; j <= 1; j++)
                for (int i = -1; i <= 1; i++)
                {
                    float2 g = float2(i, j);
                    float2 o = hash22(n + g);
                    float2 r = g + o - f;
                    float d = dot(r, r);
                    if (d < md) { md = d; mr = r; mg = g; }
                }
                nodeDist = sqrt(md);
                md = 8.0;
                for (int j2 = -2; j2 <= 2; j2++)
                for (int i2 = -2; i2 <= 2; i2++)
                {
                    float2 g = mg + float2(i2, j2);
                    float2 o = hash22(n + g);
                    float2 r = g + o - f;
                    if (dot(mr - r, mr - r) > 0.00001)
                        md = min(md, dot(0.5 * (mr + r), normalize(r - mr)));
                }
                return md;
            }

            fixed4 frag(v2f IN) : SV_Target
            {
                float2 p = IN.uv * 2.0 - 1.0;           // -1..1, centro en 0
                float r = length(p);
                float aa = fwidth(r) * 1.25 + 1e-4;
                float t = _Time.y;

                // Ángulo desde las 12 en punto, sentido horario, 0..1.
                float ang = atan2(p.x, p.y);
                float a01 = frac(ang / TAU + 1.0);

                // Contorno orgánico de los anillos (ligera ondulación tipo raíz).
                float wob = (vnoise(float2(a01 * 24.0, 3.1)) - 0.5) * 0.025;

                const float R_DISC = 0.725;      // disco central
                const float R_RING = 0.74;      // anillo de raíz principal
                const float R_OUT  = 0.98;      // límite de las raíces exteriores

                float3 col = 0;
                float alpha = 0;

                // ---------- disco central (papel/tierra + sector recorrido) ----------
                float disc = 1.0 - smoothstep(R_DISC - aa, R_DISC + aa, r + wob * 0.5);
                float3 paper = lerp(_Paper.rgb, _Soil.rgb, smoothstep(0.15, R_DISC, r) * 0.55);
                // Fibras del papel/corteza.
                paper *= 0.94 + 0.06 * vnoise(p * 38.0);

                // Sector ya recorrido en este segundo (verde musgo, como el gris del leader clásico).
                float swept = (1.0 - smoothstep(_Sweep - 0.004, _Sweep, a01)) * step(0.001, _Sweep);
                paper = lerp(paper, paper * _Moss.rgb * 1.25, swept * 0.75);

                col = paper;
                alpha = disc;

                // Cruz de mira del leader (dibujada como raicillas finas).
                float cross = max(stroke(p.x + wob * 0.4, 0.006, aa), stroke(p.y - wob * 0.4, 0.006, aa));
                cross *= disc * smoothstep(0.30, 0.36, r);                     // hueco para el número
                col = lerp(col, _Ink.rgb, cross * 0.55);

                // Anillo interior fino.
                float inner = stroke(r - 0.36 + wob, 0.007, aa);
                col = lerp(col, _Ink.rgb, inner * 0.65 * disc);

                // ---------- manecilla: una raíz que crece desde el centro ----------
                float handAng = _Sweep * TAU;
                float2 hp = rot(p, handAng);                // la manecilla queda sobre +Y
                float along = saturate(hp.y / R_DISC);
                float bend = sin(along * 7.0 + t * 1.5) * 0.012 * along;
                float handW = lerp(0.022, 0.004, along);
                float hand = stroke(hp.x - bend, handW, aa) * step(0.0, hp.y) * (1.0 - smoothstep(R_DISC - 0.02, R_DISC, hp.y));
                // Raicillas laterales de la manecilla.
                for (int k = 1; k <= 3; k++)
                {
                    float y0 = R_DISC * (0.25 + 0.2 * k);
                    float side = (k == 2) ? 1.0 : -1.0;
                    float2 b0 = float2(bend, y0);
                    float2 b1 = b0 + float2(side * 0.07, 0.06);
                    hand = max(hand, stroke(sdSegment(hp, b0, b1), 0.004, aa));
                }
                hand *= step(0.001, _Sweep);
                col = lerp(col, _Ink.rgb, hand * 0.9);

                // ---------- anillo de raíz principal ----------
                float ringW = 0.024 + 0.008 * vnoise(float2(a01 * 40.0, 1.7));
                float ring = stroke(r - R_RING + wob, ringW, aa);
                // Textura de corteza en el anillo.
                float bark = 0.75 + 0.25 * vnoise(float2(a01 * 120.0, r * 60.0));
                float3 ringCol = _Ink.rgb * bark + _Hypha.rgb * _Pulse * 0.3;
                col = lerp(col, ringCol, ring);
                alpha = max(alpha, ring);

                // ---------- raíces exteriores ramificadas ----------
                float roots = 0;
                float outerMask = smoothstep(R_RING - 0.01, R_RING + 0.02, r) * (1.0 - smoothstep(R_OUT - 0.03, R_OUT, r));
                const int N_ROOTS = 14;
                for (int i = 0; i < N_ROOTS; i++)
                {
                    float fi = (float)i;
                    float baseA = (fi + hash11(fi * 3.7) * 0.6) / N_ROOTS;
                    float rr = saturate((r - R_RING) / (R_OUT - R_RING));          // 0 en el anillo, 1 fuera
                    float len = 0.55 + 0.45 * hash11(fi * 9.1);
                    float curve = sin(rr * 5.0 + fi) * 0.012 + (hash11(fi) - 0.5) * 0.03 * rr;
                    float da = frac(a01 - baseA - curve + 0.5) - 0.5;              // diferencia angular
                    float dist = da * TAU * r;                                     // a distancia lineal
                    float w = lerp(0.016, 0.002, rr / len);
                    float main = stroke(dist, w, aa) * step(rr, len);
                    // Una ramificación por raíz.
                    float br0 = 0.35 + 0.2 * hash11(fi * 5.3);
                    float sideDir = hash11(fi * 2.9) > 0.5 ? 1.0 : -1.0;
                    float daB = da - sideDir * (rr - br0) * 0.06;
                    float branch = stroke(daB * TAU * r, lerp(0.007, 0.0015, (rr - br0) / 0.5), aa) * step(br0, rr) * step(rr, br0 + 0.45 * len);
                    roots = max(roots, max(main, branch));
                }
                roots *= outerMask;
                col = lerp(col, _Ink.rgb * 0.95, roots);
                alpha = max(alpha, roots);

                // ---------- red de micorrizas (hifas brillantes entre raíces) ----------
                float nodeD;
                float2 vp = float2(a01 * 18.0, r * 9.0);
                vp.x = frac(vp.x / 18.0) * 18.0;
                float edge = voronoiEdge(vp, nodeD);
                float hyphae = stroke(edge, 0.025, fwidth(edge) + 1e-4);
                float hyMask = smoothstep(R_RING + 0.01, R_RING + 0.05, r) * (1.0 - smoothstep(R_OUT - 0.08, R_OUT, r));
                // Pulso que viaja por la red cada segundo + destello al cambiar de número.
                float travel = 0.5 + 0.5 * sin(TAU * (a01 * 3.0 - _Sweep) );
                float hyI = hyphae * hyMask * (0.25 + 0.35 * travel + 0.6 * _Pulse);
                float nodes = (1.0 - smoothstep(0.05, 0.11, nodeD)) * hyMask * (0.5 + 0.5 * _Pulse);
                float3 hyCol = _Hypha.rgb;
                col = lerp(col, hyCol, saturate(hyI + nodes) * (1.0 - roots));
                alpha = max(alpha, saturate(hyI + nodes) * 0.9);

                // ---------- hojas en los cuatro puntos cardinales ----------
                float leaves = 0;
                float leafVein = 0;
                for (int L = 0; L < 4; L++)
                {
                    float la = L * (PI * 0.5) + PI * 0.25;               // diagonales
                    float sway = sin(t * 1.3 + L) * 0.08;
                    float2 lp = rot(p, la);                               // eje +Y hacia la hoja
                    lp -= float2(0.0, R_RING + 0.13);
                    lp = rot(lp, sway);
                    float d = sdVesica(lp, 0.15, 0.105);
                    float leaf = 1.0 - smoothstep(-aa, aa, d);
                    leaves = max(leaves, leaf);
                    leafVein = max(leafVein, stroke(lp.x, 0.003, aa) * leaf);
                }
                float3 leafCol = _Leaf.rgb * (0.85 + 0.15 * vnoise(p * 30.0));
                col = lerp(col, leafCol, leaves);
                col = lerp(col, _Leaf.rgb * 0.5, leafVein);
                alpha = max(alpha, leaves);

                // Destello del cambio de número.
                col += _Hypha.rgb * _Pulse * 0.10 * disc;

                // Aparición: crece desde el centro.
                float reveal = smoothstep(_Reveal * 1.1 - 0.05, _Reveal * 1.1, r);
                alpha *= 1.0 - reveal;

                fixed4 outCol = fixed4(saturate(col), alpha) * IN.color;

                #ifdef UNITY_UI_CLIP_RECT
                outCol.a *= UnityGet2DClipping(IN.worldPosition.xy, _ClipRect);
                #endif
                #ifdef UNITY_UI_ALPHACLIP
                clip(outCol.a - 0.001);
                #endif
                return outCol;
            }
            ENDCG
        }
    }
}
