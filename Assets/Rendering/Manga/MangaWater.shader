Shader "Manga/Water"
{
    // Transparent toon water: the water texture drifts in two directions in world space, more see-through
    // in the shallows, and a wobbling white contour line along the shore (from the scene depth). Characters walking in leave rings (WaterRipples).
    Properties
    {
        [MainTexture] _BaseMap ("Water Texture", 2D) = "white" {}
        _TextureScale ("Texture Size (meters)", Float) = 6
        _ShallowColor ("Shallow Color", Color) = (0.52, 0.76, 0.95, 1)
        _DeepColor ("Deep Color", Color) = (0.3, 0.55, 0.85, 1)
        _TextureDetail ("Texture Detail (its light and dark, not its hue)", Range(0, 1)) = 0.15
        _ShallowAlpha ("Shallow Opacity", Range(0, 1)) = 0.25
        _DeepAlpha ("Deep Opacity", Range(0, 1)) = 0.6
        _DepthRange ("Depth For Full Deep (meters)", Float) = 1.5

        [Header(Flow)]
        _FlowSpeed ("Flow Speed", Range(0, 1)) = 0.05
        _FlowAngle ("Flow Angle", Range(0, 360)) = 30
        _FlowWarp ("Flow Warp", Range(0, 0.5)) = 0.12

        [Header(Shore)]
        _LineColor ("Contour Line Color", Color) = (1, 1, 1, 1)
        _LineDistance ("Contour Line Distance (meters deep)", Range(0.02, 1)) = 0.1
        _LineWidth ("Contour Line Width", Range(0.005, 0.2)) = 0.04
        _LineWobble ("Contour Line Wobble", Range(0, 0.3)) = 0.04
        _LineSpeed ("Contour Line Speed", Range(0, 5)) = 1.2
        _FoamFill ("Foam Between Line And Shore", Range(0, 1)) = 0.2

        [Header(Light)]
        _ShadowColor ("Shadow Color", Color) = (0.62, 0.66, 0.82, 1)
        _GlintAmount ("Sun Glints", Range(0, 1)) = 0.1

        [Header(Ripples)]
        _RippleColor ("Ripple Color", Color) = (1, 1, 1, 1)
        _RippleSpeed ("Ripple Speed (m/s)", Range(0.1, 5)) = 1.2
        _RippleWidth ("Ripple Width (meters)", Range(0.01, 0.3)) = 0.05
        _RippleLife ("Ripple Life (seconds)", Range(0.2, 5)) = 2.2
        _ContactRadius ("Contact Foam Radius (meters)", Range(0.1, 2)) = 0.8
        _ContactBubbles ("Contact Foam Bubble Size", Range(1, 20)) = 7
    }

    SubShader
    {
        Tags { "RenderType"="Transparent" "Queue"="Transparent" "RenderPipeline"="UniversalPipeline" }

        Pass
        {
            Name "ForwardWater"
            Tags { "LightMode"="UniversalForward" }
            Blend SrcAlpha OneMinusSrcAlpha
            ZWrite Off

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog

            #include "MangaToonCommon.hlsl"
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/DeclareDepthTexture.hlsl"

            TEXTURE2D(_BaseMap);
            SAMPLER(sampler_BaseMap);

            CBUFFER_START(UnityPerMaterial)
                float4 _BaseMap_ST;
                float _TextureScale;
                half4 _ShallowColor;
                half4 _DeepColor;
                half _ShallowAlpha;
                half _DeepAlpha;
                float _DepthRange;
                float _FlowSpeed;
                float _FlowAngle;
                float _FlowWarp;
                half4 _LineColor;
                float _LineDistance;
                float _LineWidth;
                float _LineWobble;
                float _LineSpeed;
                half _FoamFill;
                half4 _ShadowColor;
                half _GlintAmount;
                half _TextureDetail;
                half4 _RippleColor;
                float _RippleSpeed;
                float _RippleWidth;
                float _RippleLife;
                float _ContactRadius;
                float _ContactBubbles;
            CBUFFER_END

            // Set by WaterRipples: xz = center, z = start time, w = strength (0 = empty slot)
            #define MAX_RIPPLES 32
            float4 _WaterRipples[MAX_RIPPLES];
            // Set by WaterRipples: who is standing in the water right now (xy = position, z = radius scale, w = 1 if used)
            #define MAX_CONTACTS 8
            float4 _WaterContacts[MAX_CONTACTS];

            // Churning foam around whatever stands in the water, like the bottom of a waterfall:
            // bubbly white blobs that boil in place, thinning out towards a wobbly edge
            float ContactFoam(float3 positionWS, float t)
            {
                float foam = 0;
                for (int i = 0; i < MAX_CONTACTS; i++)
                {
                    float4 c = _WaterContacts[i];
                    if (c.w <= 0) continue;
                    float2 offset = positionWS.xz - c.xy;
                    float dist = length(offset);
                    float2 around = offset / max(dist, 1e-4);
                    float radius = _ContactRadius * c.z * (1 + (MangaValueNoise(around * 2.5 + t * 1.5 + i) - 0.5) * 0.6);
                    float falloff = 1 - smoothstep(radius * 0.35, radius, dist);
                    float2 p = positionWS.xz * _ContactBubbles;
                    float bubbles = MangaValueNoise(p + float2(t * 2.1, -t * 1.7)) * 0.6 + MangaValueNoise(p * 2.1 - t * 2.6) * 0.4;
                    float pixel = max(fwidth(bubbles), 1e-4);
                    float threshold = lerp(0.75, 0.25, falloff);    // dense in the middle, sparse at the edge
                    foam = max(foam, smoothstep(threshold - pixel, threshold + pixel, bubbles) * step(0.01, falloff));
                }
                return foam;
            }

            // Expanding broken rings, two per ripple (the second one a little behind)
            float RippleRings(float3 positionWS, float t)
            {
                float rings = 0;
                for (int i = 0; i < MAX_RIPPLES; i++)
                {
                    float4 r = _WaterRipples[i];
                    if (r.w <= 0) continue;
                    float age = t - r.z;
                    if (age < 0 || age > _RippleLife) continue;
                    float dist = distance(positionWS.xz, r.xy);
                    float pixel = max(fwidth(dist), 1e-4);
                    float life = 1 - age / _RippleLife;
                    for (int k = 0; k < 2; k++)
                    {
                        float radius = max(age - k * 0.35, 0) * _RippleSpeed * (k == 0 ? 1 : 0.8);
                        if (radius <= 0) continue;
                        float width = _RippleWidth * lerp(0.4, 1, life);
                        float ring = 1 - smoothstep(width - pixel, width + pixel, abs(dist - radius));
                        float2 around = normalize(positionWS.xz - r.xy + 1e-4);
                        ring *= step(0.2, MangaValueNoise(around * 3 + r.xy + k * 7));    // broken like a brush stroke
                        rings = max(rings, ring * saturate(life * 1.6) * r.w);
                    }
                }
                return rings;
            }

            struct Attributes
            {
                float4 positionOS : POSITION;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float3 positionWS : TEXCOORD0;
                half fogFactor : TEXCOORD1;
            };

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
                output.positionCS = TransformWorldToHClip(output.positionWS);
                output.fogFactor = ComputeFogFactor(output.positionCS.z);
                return output;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                float t = _Time.y;
                float a = radians(_FlowAngle);
                float2 dir = float2(cos(a), sin(a));
                float2 uv = input.positionWS.xz / _TextureScale;

                // Two layers drifting in different directions, warped a little: reads as moving water
                float2 warp = float2(MangaValueNoise(uv * 2.0 + t * 0.15), MangaValueNoise(uv * 2.0 - t * 0.15 + 5.2)) - 0.5;
                half3 texA = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, uv + dir * t * _FlowSpeed + warp * _FlowWarp).rgb;
                half3 texB = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, uv * 0.8 + float2(-dir.y, dir.x) * t * _FlowSpeed * 0.7 - warp * _FlowWarp).rgb;
                half3 water = (texA + texB) * 0.5;
                // Only the texture's light and dark pattern is kept: the hue comes from the colors below
                // (around the texture's own average, so it never brightens the whole water)
                half luma = dot(water, half3(0.2126, 0.7152, 0.0722));
                half averageLuma = dot(SAMPLE_TEXTURE2D_LOD(_BaseMap, sampler_BaseMap, uv, 12).rgb, half3(0.2126, 0.7152, 0.0722));
                half detail = 1 + (luma - averageLuma) * 2 * _TextureDetail;

                // How deep the water is here (scene depth behind the surface minus the surface)
                float2 screenUV = input.positionCS.xy / _ScaledScreenParams.xy;
                float sceneDepth = LinearEyeDepth(SampleSceneDepth(screenUV), _ZBufferParams);
                float surfaceDepth = LinearEyeDepth(input.positionCS.z, _ZBufferParams);
                float depth = max(sceneDepth - surfaceDepth, 0);
                float deep = saturate(depth / max(_DepthRange, 0.01));

                half3 color = lerp(_ShallowColor.rgb, _DeepColor.rgb, deep) * detail;
                half alpha = lerp(_ShallowAlpha, _DeepAlpha, deep);

                // Toon light: cast shadows tint the water, the sun adds a few broken white glints
                Light mainLight = GetMainLight(TransformWorldToShadowCoord(input.positionWS));
                half lit = smoothstep(0.4, 0.6, mainLight.shadowAttenuation);
                color *= lerp(_ShadowColor.rgb, half3(1, 1, 1), lit);
                float glint = MangaValueNoise(uv * 6.0 + dir * t * 0.4) * MangaValueNoise(uv * 3.1 - dir * t * 0.25 + 3.3);
                glint = smoothstep(0.42, 0.48, glint) * lit * _GlintAmount;
                color = lerp(color, half3(1, 1, 1), glint);
                alpha = max(alpha, glint);

                // White contour line a little off the shore, wobbling as if the water came and went
                float wobble = (sin(t * _LineSpeed + MangaValueNoise(input.positionWS.xz * 0.8) * 6.2832) * 0.5 + 0.5) * _LineWobble;
                float lineCenter = _LineDistance + wobble;
                float pixel = max(fwidth(depth), 1e-4);
                float shoreLine = 1 - smoothstep(_LineWidth - pixel, _LineWidth + pixel, abs(depth - lineCenter));
                shoreLine *= step(0.3, MangaValueNoise(input.positionWS.xz * 1.3 + t * 0.2));    // broken in places
                float foam = (1 - smoothstep(0, lineCenter, depth)) * _FoamFill;
                color = lerp(color, _LineColor.rgb, saturate(shoreLine + foam));
                alpha = max(alpha, saturate(shoreLine + foam));

                // Rings where characters walk into the water
                float ripple = max(RippleRings(input.positionWS, t), ContactFoam(input.positionWS, t));
                color = lerp(color, _RippleColor.rgb, ripple);
                alpha = max(alpha, ripple);

                color = MixFog(color, input.fogFactor);
                return half4(color, alpha);
            }
            ENDHLSL
        }
    }
}
