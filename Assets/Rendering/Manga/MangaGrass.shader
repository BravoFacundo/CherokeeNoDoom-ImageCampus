Shader "Manga/Grass"
{
    // Dense grass cards drawn by GrassField (GPU instancing), ported from Memetica's grass.
    // Each card gets the terrain color and normal under it: the root is colored and lit like the ground,
    // the tip gets lighter and turns its normal up. Lit with the same manga toon as the terrain.
    // No depth/normals passes on purpose: the ink outline doesn't draw around every blade.
    // Drawn in the transparent queue (still opaque, alpha clipped) so it goes after the ink pass and covers the
    // outlines of whatever is behind it.
    Properties
    {
        _MainTex ("Blades (white + alpha)", 2D) = "white" {}
        _Cutoff ("Alpha Cutoff", Range(0, 1)) = 0.5

        [Header(Color)]
        _RootBrightness ("Root Brightness (match the ground)", Range(0.5, 1.5)) = 0.92
        _TipTint ("Tip Tint", Color) = (0.83, 0.99, 0.63, 1)
        _TipBrightness ("Tip Brightness", Range(1, 3)) = 1.43
        _GradientStart ("Gradient Start (0 base, 1 tip)", Range(0, 0.95)) = 0.35
        _GradientPower ("Gradient Power", Range(0.2, 3)) = 1
        _PatchColor ("Patch Color", Color) = (0.85, 0.85, 0.45, 1)
        _PatchScale ("Patch Size", Range(0.01, 1)) = 0.08
        _PatchAmount ("Patch Amount", Range(0, 1)) = 0.3
        _Vibrance ("Vibrance", Range(0, 1)) = 0.35

        [Header(Toon)]
        _ShadowColor ("Shadow Color", Color) = (0.62, 0.66, 0.82, 1)
        _ShadowVibrance ("Shadow Vibrance", Range(0, 1)) = 0.3
        _ShadowThreshold ("Shadow Threshold", Range(-1, 1)) = 0.05
        _ShadowSoftness ("Shadow Softness", Range(0.001, 0.5)) = 0.06
        _HatchSpacing ("Hatch Spacing (meters)", Range(0.02, 0.5)) = 0.08
        _HatchStrength ("Hatch Strength", Range(0, 1)) = 0.3
        _CastShadowGrey ("Cast Shadow Grey", Range(0, 1)) = 0.9

        [Header(Wind)]
        _WindDirection ("Wind Direction", Vector) = (1, 0, 0.4, 0)
        _WindStrength ("Wind Strength", Range(0, 1)) = 0.25
        _WindSpeed ("Wind Speed", Range(0, 5)) = 1.2
        _WaveScale ("Wave Frequency", Range(0.01, 1)) = 0.15
        _FlutterStrength ("Flutter Strength", Range(0, 0.3)) = 0.05
        _FlutterSpeed ("Flutter Speed", Range(0, 20)) = 6
        _WindFadeStart ("Wind Stops From", Float) = 20
        _WindFadeEnd ("Wind Stopped At", Float) = 30

        [Header(Interaction)]
        _InteractStrength ("Push Strength", Range(0, 2)) = 1

        [Header(Distance)]
        _FadeStart ("Shrink Start", Float) = 30
        _FadeEnd ("Shrink End", Float) = 45
    }

    SubShader
    {
        Tags { "Queue"="Transparent-400" "RenderType"="TransparentCutout" "RenderPipeline"="UniversalPipeline" }
        Cull Off

        Pass
        {
            Name "ForwardGrass"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_instancing
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog

            #include "MangaToonCommon.hlsl"

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);

            CBUFFER_START(UnityPerMaterial)
                float4 _MainTex_ST;
                half _Cutoff;
                half _RootBrightness;
                half4 _TipTint;
                half _TipBrightness;
                half _GradientStart;
                half _GradientPower;
                half4 _PatchColor;
                float _PatchScale;
                half _PatchAmount;
                half _Vibrance;
                half4 _ShadowColor;
                half _ShadowVibrance;
                half _ShadowThreshold;
                half _ShadowSoftness;
                float _HatchSpacing;
                half _HatchStrength;
                half _CastShadowGrey;
                float4 _WindDirection;
                float _WindStrength;
                float _WindSpeed;
                float _WaveScale;
                float _FlutterStrength;
                float _FlutterSpeed;
                float _WindFadeStart;
                float _WindFadeEnd;
                float _InteractStrength;
                float _FadeStart;
                float _FadeEnd;
            CBUFFER_END

            // Set by GrassField: player position (xyz) and push radius (w, 0 = none)
            float4 _GrassInteractor;

            UNITY_INSTANCING_BUFFER_START(GrassProps)
                UNITY_DEFINE_INSTANCED_PROP(float4, _GroundColor)
                UNITY_DEFINE_INSTANCED_PROP(float4, _GroundNormal)
            UNITY_INSTANCING_BUFFER_END(GrassProps)

            struct Attributes
            {
                float4 positionOS : POSITION;
                float2 uv : TEXCOORD0;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                float2 uv : TEXCOORD0;
                float3 positionWS : TEXCOORD1;
                float3 normalWS : TEXCOORD2;
                float height : TEXCOORD3;
                float patch : TEXCOORD4;
                half fogFactor : TEXCOORD5;
                UNITY_VERTEX_INPUT_INSTANCE_ID
            };

            Varyings Vert(Attributes input)
            {
                Varyings output = (Varyings)0;
                UNITY_SETUP_INSTANCE_ID(input);
                UNITY_TRANSFER_INSTANCE_ID(input, output);

                float h = input.uv.y;
                float3 basePos = TransformObjectToWorld(float3(0, 0, 0));
                float cameraDistance = distance(_WorldSpaceCameraPos, basePos);
                float distanceFade = 1 - saturate((cameraDistance - _FadeStart) / max(_FadeEnd - _FadeStart, 0.01));
                float windFade = 1 - saturate((cameraDistance - _WindFadeStart) / max(_WindFadeEnd - _WindFadeStart, 0.01));
                float3 worldPos = TransformObjectToWorld(input.positionOS.xyz * distanceFade);
                float cardHeight = length(float3(UNITY_MATRIX_M._m01, UNITY_MATRIX_M._m11, UNITY_MATRIX_M._m21));

                // Wind: slow waves rolling across the field plus a quick flutter
                float3 dir = normalize(float3(_WindDirection.x, 0, _WindDirection.z) + float3(1e-5, 0, 0));
                float t = _Time.y * _WindSpeed;
                float along = dot(basePos.xz, dir.xz) * _WaveScale * 6.2832;
                float wave = sin(t * 1.3 - along) * 0.5 + 0.5;
                float gust = sin(t * 0.4 - along * 0.27) * 0.5 + 0.5;
                float bend = wave * _WindStrength * (0.5 + gust) * windFade;
                float flutter = sin(_Time.y * _FlutterSpeed + worldPos.x * 3.1 + worldPos.z * 2.3) * _FlutterStrength * windFade;
                float3 offset = dir * (bend + flutter) * h * h * cardHeight;
                offset.y -= bend * bend * h * h * 0.5 * cardHeight;

                // The player pushes the grass aside
                if (_GrassInteractor.w > 0)
                {
                    float2 diff = basePos.xz - _GrassInteractor.xz;
                    float push = saturate(1 - length(diff) / _GrassInteractor.w) * step(abs(basePos.y - _GrassInteractor.y), 2.5);
                    offset.xz += normalize(diff + float2(1e-4, 0)) * push * _InteractStrength * cardHeight * h;
                    offset.y -= push * _InteractStrength * cardHeight * h * 0.5;
                }
                worldPos += offset;

                float3 groundNormal = normalize(UNITY_ACCESS_INSTANCED_PROP(GrassProps, _GroundNormal).xyz + float3(0, 1e-4, 0));
                float gradient = saturate((h - _GradientStart) / (1 - _GradientStart));

                output.positionWS = worldPos;
                output.positionCS = TransformWorldToHClip(worldPos);
                output.normalWS = normalize(lerp(groundNormal, float3(0, 1, 0), gradient));
                output.uv = TRANSFORM_TEX(input.uv, _MainTex);
                output.height = h;
                output.patch = MangaValueNoise(basePos.xz * _PatchScale);
                output.fogFactor = ComputeFogFactor(output.positionCS.z);
                return output;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(input);
                half4 tex = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);
                clip(tex.a - _Cutoff);

                half3 ground = UNITY_ACCESS_INSTANCED_PROP(GrassProps, _GroundColor).rgb * _RootBrightness;
                half3 tip = saturate(ground * _TipBrightness * _TipTint.rgb);
                half gradient = pow(saturate((input.height - _GradientStart) / (1 - _GradientStart)), _GradientPower);
                half3 albedo = lerp(ground, tip, gradient);
                albedo = lerp(albedo, albedo * _PatchColor.rgb * 1.4, input.patch * _PatchAmount * gradient);
                albedo *= lerp(1, tex.rgb, gradient);

                // Same toon as the terrain; no shadow contour line on the blades
                half3 color = MangaToonShade(albedo, input.positionWS, normalize(input.normalWS),
                    _ShadowColor.rgb, _ShadowVibrance, _ShadowThreshold, _ShadowSoftness, half3(0, 0, 0), 0,
                    _HatchSpacing, _HatchStrength, _CastShadowGrey, 0);
                color = MangaVibrance(color, _Vibrance);
                color = MixFog(color, input.fogFactor);
                return half4(color, 1);
            }
            ENDHLSL
        }
    }
}
