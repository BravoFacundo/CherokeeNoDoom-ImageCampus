Shader "Manga/Toon"
{
    // Cel shading for the environment (Persona-like): flat simplified albedo,
    // two light tones with a cool shadow color, and the same shadow color for cast shadows.
    // Uses URP/Lit property names so Lit materials can switch shader without losing data.
    Properties
    {
        [MainTexture] _BaseMap ("Base Map", 2D) = "white" {}
        [MainColor] _BaseColor ("Base Color", Color) = (1,1,1,1)

        [Header(Toon)]
        _ShadowColor ("Shadow Color", Color) = (0.62, 0.66, 0.82, 1)
        _ShadowVibrance ("Shadow Vibrance", Range(0, 1)) = 0.3
        _ShadowThreshold ("Shadow Threshold", Range(-1, 1)) = 0.05
        _ShadowSoftness ("Shadow Softness", Range(0.001, 0.5)) = 0.06

        [Header(Color)]
        _TextureDetail ("Texture Detail", Range(0, 1)) = 0.85
        _Vibrance ("Vibrance", Range(0, 1)) = 0.35

        [Header(Hatching)]
        _HatchSpacing ("Hatch Spacing (meters)", Range(0.02, 0.5)) = 0.08
        _HatchStrength ("Hatch Strength", Range(0, 1)) = 0.45

        [Header(Mid Tone)]
        _ShadowExtend ("Shadow Extend (pushes shadow into the lit side)", Range(0, 0.6)) = 0.05
        _MidToneWidth ("Mid Tone Width", Range(0, 1)) = 0.45
        _MidToneDarken ("Mid Tone Darken", Range(0, 1)) = 0.6
        _MidToneHatch ("Mid Tone Hatch", Range(0, 1)) = 0

        [Header(Brush)]
        _BrushScale ("Brush Scale (meters)", Range(0.05, 3)) = 0.6
        _BrushStrength ("Brush Strength", Range(0, 0.5)) = 0.1

        [Header(Highlight)]
        _HighlightThreshold ("Highlight Threshold (facing the sun)", Range(0, 1)) = 0.8
        _HighlightStrength ("Highlight Strength", Range(0, 1)) = 0.6

        _CastShadowGrey ("Cast Shadow Grey", Range(0, 1)) = 0.9
        _CastShadowLine ("Cast Shadow Contour", Range(0, 1)) = 0.7

        [Header(Texture)]
        _TextureSize ("Texture Size (bigger = less repetition)", Range(0.25, 8)) = 1
        _Brightness ("Brightness", Range(0.3, 1.5)) = 1

        [Header(Rim)]
        _RimColor ("Rim Color", Color) = (1, 1, 1, 1)
        _RimStrength ("Rim Strength", Range(0, 1)) = 0

        [Header(Surface)]
        [Toggle(_ALPHATEST_ON)] _AlphaClip ("Alpha Clip", Float) = 0
        _Cutoff ("Alpha Cutoff", Range(0, 1)) = 0.5
        [Enum(UnityEngine.Rendering.CullMode)] _Cull ("Cull", Float) = 2
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" "Queue"="Geometry" }
        Cull [_Cull]

        HLSLINCLUDE
        #include "MangaToonCommon.hlsl"

        TEXTURE2D(_BaseMap);
        SAMPLER(sampler_BaseMap);

        CBUFFER_START(UnityPerMaterial)
            float4 _BaseMap_ST;
            half4 _BaseColor;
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
            half _Brightness;
            half _CastShadowGrey;
            half _CastShadowLine;
            half _Cutoff;
            half _ShadowExtend;
            half _HighlightThreshold;
            half _HighlightStrength;
            half _MidToneWidth;
            half _MidToneDarken;
            half _MidToneHatch;
            float _BrushScale;
            half _BrushStrength;
        CBUFFER_END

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
            output.uv = TRANSFORM_TEX(input.uv, _BaseMap) / _TextureSize;
            output.fogFactor = ComputeFogFactor(output.positionCS.z);
            return output;
        }

        void AlphaTest(float2 uv)
        {
            #if defined(_ALPHATEST_ON)
                clip(SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, uv).a * _BaseColor.a - _Cutoff);
            #endif
        }
        ENDHLSL

        Pass
        {
            Name "ForwardToon"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma shader_feature_local _ALPHATEST_ON
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog

            half3 SimplifiedAlbedo(float2 uv)
            {
                // Blend the texture toward its average color (highest mip) to flatten noisy textures
                half3 detail = SAMPLE_TEXTURE2D(_BaseMap, sampler_BaseMap, uv).rgb;
                half3 average = SAMPLE_TEXTURE2D_LOD(_BaseMap, sampler_BaseMap, uv, 12).rgb;
                return lerp(average, detail, _TextureDetail) * _BaseColor.rgb * _Brightness;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                AlphaTest(input.uv);

                float3 normalWS = normalize(input.normalWS);
                half3 albedo = SimplifiedAlbedo(input.uv);
                albedo *= 1 + MangaBrush(input.positionWS, normalWS, _BrushScale) * 2 * _BrushStrength;

                half threshold = _ShadowThreshold + _ShadowExtend;
                half3 color = MangaToonShade(albedo, input.positionWS, normalWS,
                    _ShadowColor.rgb, _ShadowVibrance, threshold, _ShadowSoftness, _RimColor.rgb, _RimStrength, _HatchSpacing, _HatchStrength, _CastShadowGrey, _CastShadowLine);
                color = MangaMidTone(color, input.positionWS, normalWS, _ShadowColor.rgb,
                    threshold, _ShadowSoftness, _MidToneWidth, _MidToneDarken, _HatchSpacing, _MidToneHatch);
                color = MangaHighlight(color, input.positionWS, normalWS, _HighlightThreshold, _HighlightStrength, _BrushScale);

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
            #pragma shader_feature_local _ALPHATEST_ON
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW

            Varyings ShadowVert(Attributes input)
            {
                Varyings output = (Varyings)0;
                float3 positionWS = TransformObjectToWorld(input.positionOS.xyz);
                output.positionCS = MangaShadowPositionCS(positionWS, TransformObjectToWorldNormal(input.normalOS));
                output.uv = TRANSFORM_TEX(input.uv, _BaseMap) / _TextureSize;
                return output;
            }

            half4 ShadowFrag(Varyings input) : SV_Target
            {
                AlphaTest(input.uv);
                return 0;
            }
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
            #pragma shader_feature_local _ALPHATEST_ON

            half4 DepthFrag(Varyings input) : SV_Target
            {
                AlphaTest(input.uv);
                return 0;
            }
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
            #pragma shader_feature_local _ALPHATEST_ON
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            half4 NormalsFrag(Varyings input) : SV_Target
            {
                AlphaTest(input.uv);
                return MangaPackNormal(normalize(input.normalWS));
            }
            ENDHLSL
        }
    }
}
