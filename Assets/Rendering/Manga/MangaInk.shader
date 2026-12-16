Shader "Hidden/Manga/Ink"
{
    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" }
        ZWrite Off ZTest Always Cull Off

        Pass
        {
            Name "MangaInk"

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
            #include "Packages/com.unity.render-pipelines.core/Runtime/Utilities/Blit.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareNormalsTexture.hlsl"

            float4 _InkColor;
            float _Thickness;
            float _DepthThreshold;
            float _CreaseCos; // cos of the minimum crease angle
            float _CreaseDarken; // creases are a darker version of the color, not black
            float4 _FadeParams; // x: start, y: end
            float4 _ToneParams; // x: strength, y: steps
            float4 _HalftoneParams; // x: start luminance, y: dot size in pixels, z: darken
            float4 _DetailParams; // x: threshold, y: strength

            float Luma(float3 c)
            {
                return dot(c, float3(0.2126, 0.7152, 0.0722));
            }

            float SampleLuma(float2 uv)
            {
                return Luma(SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_PointClamp, uv).rgb);
            }

            bool IsSky(float2 uv)
            {
                float rawDepth = SampleSceneDepth(uv);
                #if UNITY_REVERSED_Z
                    return rawDepth <= 0.0;
                #else
                    return rawDepth >= 1.0;
                #endif
            }

            float EyeDepth(float2 uv)
            {
                return LinearEyeDepth(SampleSceneDepth(uv), _ZBufferParams);
            }

            half4 Frag(Varyings input) : SV_Target
            {
                float2 uv = input.texcoord;
                half4 color = SAMPLE_TEXTURE2D_X(_BlitTexture, sampler_PointClamp, uv);

                // Roberts cross sample positions
                float2 o = _ScreenSize.zw * _Thickness;
                float2 uv0 = uv + float2(-o.x, -o.y);
                float2 uv1 = uv + float2( o.x,  o.y);
                float2 uv2 = uv + float2( o.x, -o.y);
                float2 uv3 = uv + float2(-o.x,  o.y);

                // Depth edges: second difference of inverse depth.
                // 1/depth is linear across the screen on flat surfaces, so planes seen
                // at grazing angles give ~0 and only real silhouettes produce lines.
                float dc = EyeDepth(uv);
                float d0 = EyeDepth(uv0);
                float d1 = EyeDepth(uv1);
                float d2 = EyeDepth(uv2);
                float d3 = EyeDepth(uv3);
                float ic = 1.0 / dc;
                float diagA = abs((1.0 / d0 + 1.0 / d1) * 0.5 - ic);
                float diagB = abs((1.0 / d2 + 1.0 / d3) * 0.5 - ic);
                float depthDiff = max(diagA, diagB) * dc; // relative to distance
                float depthEdge = step(_DepthThreshold, depthDiff);
                float dMin = min(dc, min(min(d0, d1), min(d2, d3)));

                // Normal edges (creases)
                float3 n0 = SampleSceneNormals(uv0);
                float3 n1 = SampleSceneNormals(uv1);
                float3 n2 = SampleSceneNormals(uv2);
                float3 n3 = SampleSceneNormals(uv3);
                // Crease if the normals across the pixel bend more than the crease angle
                float normalDot = min(dot(n0, n1), dot(n2, n3));
                float normalEdge = step(normalDot, _CreaseCos);

                // Fade lines with distance (uses nearest sample so silhouettes against the sky stay)
                float fade = 1.0 - saturate((dMin - _FadeParams.x) / (_FadeParams.y - _FadeParams.x));

                // ---------- Unify: same print treatment for models, textures and sprites ----------
                if (!IsSky(uv))
                {
                    float lum = Luma(color.rgb);

                    // Tone: posterize luminance into a few flat steps, keep hue
                    float steps = _ToneParams.y;
                    float toneLum = (floor(lum * steps) + 0.5) / steps;
                    float3 toned = color.rgb * (toneLum / max(lum, 0.001));
                    color.rgb = lerp(color.rgb, saturate(toned), _ToneParams.x);

                    // Halftone: screen-space dots (45 degrees) that grow in the shadows
                    float darkness = saturate((_HalftoneParams.x - lum) / max(_HalftoneParams.x, 0.001));
                    float2 pixel = uv * _ScreenSize.xy;
                    float2 rotated = float2(pixel.x + pixel.y, pixel.x - pixel.y) * 0.7071;
                    float2 cell = frac(rotated / _HalftoneParams.y) - 0.5;
                    float radius = sqrt(darkness) * 0.6;
                    float aa = 1.0 / _HalftoneParams.y;
                    float dotMask = 1.0 - smoothstep(radius - aa, radius + aa, length(cell));
                    color.rgb *= lerp(1.0, _HalftoneParams.z, dotMask * step(0.001, darkness));

                    // Detail lines: contrast inside textures and sprites (bricks, drawn details)
                    float l0 = SampleLuma(uv0);
                    float l1 = SampleLuma(uv1);
                    float l2 = SampleLuma(uv2);
                    float l3 = SampleLuma(uv3);
                    float lumaDiff = sqrt((l1 - l0) * (l1 - l0) + (l3 - l2) * (l3 - l2));
                    float detailEdge = step(_DetailParams.x, lumaDiff) * _DetailParams.y * fade;
                    color.rgb = lerp(color.rgb, _InkColor.rgb, detailEdge * _InkColor.a);
                }

                // Creases (inner edges): darker grey of the surface. Silhouettes: black ink.
                color.rgb = lerp(color.rgb, color.rgb * _CreaseDarken, normalEdge * (1 - depthEdge) * fade);
                float edge = depthEdge * fade * _InkColor.a;
                color.rgb = lerp(color.rgb, _InkColor.rgb, edge);
                return color;
            }
            ENDHLSL
        }
    }
}
