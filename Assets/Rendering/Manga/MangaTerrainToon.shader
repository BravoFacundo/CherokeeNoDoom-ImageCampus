Shader "Manga/TerrainToon"
{
    // Terrain version of Manga/Toon: blends up to 4 terrain layers, flattens them
    // and applies the same two-tone cel shading.
    Properties
    {
        [HideInInspector] _Control ("Control (RGBA)", 2D) = "red" {}
        [HideInInspector] _Splat0 ("Layer 0", 2D) = "grey" {}
        [HideInInspector] _Splat1 ("Layer 1", 2D) = "grey" {}
        [HideInInspector] _Splat2 ("Layer 2", 2D) = "grey" {}
        [HideInInspector] _Splat3 ("Layer 3", 2D) = "grey" {}

        [Header(Toon)]
        _ShadowColor ("Shadow Color", Color) = (0.62, 0.66, 0.82, 1)
        _ShadowVibrance ("Shadow Vibrance", Range(0, 1)) = 0.3
        _ShadowThreshold ("Shadow Threshold", Range(-1, 1)) = 0.05
        _ShadowSoftness ("Shadow Softness", Range(0.001, 0.5)) = 0.06

        [Header(Color)]
        _TextureDetail ("Texture Detail", Range(0, 1)) = 0.75
        _Vibrance ("Vibrance", Range(0, 1)) = 0.35

        [Header(Hatching)]
        _HatchSpacing ("Hatch Spacing (meters)", Range(0.02, 0.5)) = 0.08
        _HatchStrength ("Hatch Strength", Range(0, 1)) = 0.45

        _CastShadowGrey ("Cast Shadow Grey", Range(0, 1)) = 0.9
        _CastShadowLine ("Cast Shadow Contour", Range(0, 1)) = 0.7

        [Header(Texture)]
        _TextureSize ("Texture Size (bigger = less repetition)", Range(0.25, 8)) = 1
        _DetailFadeStart ("Detail Fade Start (m)", Float) = 12
        _DetailFadeEnd ("Detail Fade End (m)", Float) = 45
        _Brightness ("Brightness", Range(0.3, 1.5)) = 1

        [Header(Rim)]
        _RimColor ("Rim Color", Color) = (1, 1, 1, 1)
        _RimStrength ("Rim Strength", Range(0, 1)) = 0
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" "Queue"="Geometry-100" "TerrainCompatible"="True" }

        HLSLINCLUDE
        #include "MangaToonCommon.hlsl"

        TEXTURE2D(_Control); SAMPLER(sampler_Control);
        TEXTURE2D(_Splat0); SAMPLER(sampler_Splat0);
        TEXTURE2D(_Splat1);
        TEXTURE2D(_Splat2);
        TEXTURE2D(_Splat3);

        float4 _Splat0_ST, _Splat1_ST, _Splat2_ST, _Splat3_ST;
        half4 _ShadowColor;
        half _ShadowVibrance;
        half _ShadowThreshold;
        half _ShadowSoftness;
        half _TextureDetail;
        half _Vibrance;
        half4 _RimColor;
        half _RimStrength;
        float _HatchSpacing;
        half _HatchStrength;
        float _TextureSize;
        float _DetailFadeStart;
        float _DetailFadeEnd;
        half _Brightness;
        half _CastShadowGrey;
        half _CastShadowLine;

        struct Attributes
        {
            float4 positionOS : POSITION;
            float3 normalOS : NORMAL;
            float2 uv : TEXCOORD0;
        };

        struct Varyings
        {
            float4 positionCS : SV_POSITION;
            float2 uv : TEXCOORD0;
            float3 positionWS : TEXCOORD1;
            float3 normalWS : TEXCOORD2;
            half fogFactor : TEXCOORD3;
        };

        Varyings Vert(Attributes input)
        {
            Varyings output;
            output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
            output.positionCS = TransformWorldToHClip(output.positionWS);
            output.normalWS = TransformObjectToWorldNormal(input.normalOS);
            output.uv = input.uv;
            output.fogFactor = ComputeFogFactor(output.positionCS.z);
            return output;
        }
        ENDHLSL

        Pass
        {
            Name "ForwardToon"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog

            // Layer texture flattened toward its average color (highest mip)
            half3 SampleLayer(TEXTURE2D_PARAM(tex, samp), float2 uv, half detailAmount)
            {
                half3 detail = SAMPLE_TEXTURE2D(tex, samp, uv).rgb;
                half3 average = SAMPLE_TEXTURE2D_LOD(tex, samp, uv, 12).rgb;
                return lerp(average, detail, detailAmount);
            }

            half4 Frag(Varyings input) : SV_Target
            {
                half4 splat = SAMPLE_TEXTURE2D(_Control, sampler_Control, input.uv);

                // far away the ground reads as plain color instead of texture
                float distance = length(_WorldSpaceCameraPos - input.positionWS);
                half detailAmount = _TextureDetail * (1 - saturate((distance - _DetailFadeStart) / max(_DetailFadeEnd - _DetailFadeStart, 0.01)));
                half weight = max(dot(splat, 1.0), 0.0001);

                half3 albedo = 0;
                albedo += splat.r * SampleLayer(TEXTURE2D_ARGS(_Splat0, sampler_Splat0), input.uv * _Splat0_ST.xy / _TextureSize + _Splat0_ST.zw, detailAmount);
                albedo += splat.g * SampleLayer(TEXTURE2D_ARGS(_Splat1, sampler_Splat0), input.uv * _Splat1_ST.xy / _TextureSize + _Splat1_ST.zw, detailAmount);
                albedo += splat.b * SampleLayer(TEXTURE2D_ARGS(_Splat2, sampler_Splat0), input.uv * _Splat2_ST.xy / _TextureSize + _Splat2_ST.zw, detailAmount);
                albedo += splat.a * SampleLayer(TEXTURE2D_ARGS(_Splat3, sampler_Splat0), input.uv * _Splat3_ST.xy / _TextureSize + _Splat3_ST.zw, detailAmount);
                albedo = albedo / weight * _Brightness;

                half3 color = MangaToonShade(albedo, input.positionWS, normalize(input.normalWS),
                    _ShadowColor.rgb, _ShadowVibrance, _ShadowThreshold, _ShadowSoftness, _RimColor.rgb, _RimStrength, _HatchSpacing, _HatchStrength, _CastShadowGrey, _CastShadowLine);

                color = MangaVibrance(color, _Vibrance);
                color = MixFog(color, input.fogFactor);
                return half4(color, 1);
            }
            ENDHLSL
        }

        Pass
        {
            Name "ShadowCaster"
            Tags { "LightMode"="ShadowCaster" }
            ZWrite On
            ZTest LEqual
            ColorMask 0

            HLSLPROGRAM
            #pragma vertex ShadowVert
            #pragma fragment ShadowFrag
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW

            Varyings ShadowVert(Attributes input)
            {
                Varyings output = (Varyings)0;
                float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
                output.positionCS = MangaShadowPositionCS(positionWS, TransformObjectToWorldNormal(input.normalOS));
                return output;
            }

            half4 ShadowFrag(Varyings input) : SV_Target { return 0; }
            ENDHLSL
        }

        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ZWrite On
            ColorMask R

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment DepthFrag

            half4 DepthFrag(Varyings input) : SV_Target { return 0; }
            ENDHLSL
        }

        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode"="DepthNormals" }
            ZWrite On

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment NormalsFrag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            half4 NormalsFrag(Varyings input) : SV_Target
            {
                return MangaPackNormal(normalize(input.normalWS));
            }
            ENDHLSL
        }
    }
}
