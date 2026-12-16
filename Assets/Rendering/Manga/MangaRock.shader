Shader "Manga/Rock"
{
    // Low-poly rocks drawn by RockField (GPU instancing). Each rock takes the ground color under it
    // (_GroundColor, per instance) and is shaded like the props: toon, mid tone, painted brush and highlight.
    Properties
    {
        [Header(Toon)]
        _ShadowColor ("Shadow Color", Color) = (0.62, 0.66, 0.82, 1)
        _ShadowVibrance ("Shadow Vibrance", Range(0, 1)) = 0.3
        _ShadowThreshold ("Shadow Threshold", Range(-1, 1)) = 0.1
        _ShadowSoftness ("Shadow Softness", Range(0.001, 0.5)) = 0.06
        _Vibrance ("Vibrance", Range(0, 1)) = 0.35

        [Header(Hatching)]
        _HatchSpacing ("Hatch Spacing (meters)", Range(0.02, 0.5)) = 0.08
        _HatchStrength ("Hatch Strength", Range(0, 1)) = 0.45
        _CastShadowGrey ("Cast Shadow Grey", Range(0, 1)) = 0.9
        _CastShadowLine ("Cast Shadow Contour", Range(0, 1)) = 0.7

        [Header(Mid Tone)]
        _MidToneWidth ("Mid Tone Width", Range(0, 1)) = 0.45
        _MidToneDarken ("Mid Tone Darken", Range(0, 1)) = 0.6
        _MidToneHatch ("Mid Tone Hatch", Range(0, 1)) = 0

        [Header(Brush)]
        _BrushScale ("Brush Scale (meters)", Range(0.05, 3)) = 0.3
        _BrushStrength ("Brush Strength", Range(0, 0.5)) = 0.1

        [Header(Highlight)]
        _HighlightThreshold ("Highlight Threshold (facing the sun)", Range(0, 1)) = 0.8
        _HighlightStrength ("Highlight Strength", Range(0, 1)) = 0.5
    }

    SubShader
    {
        Tags { "RenderType"="Opaque" "RenderPipeline"="UniversalPipeline" "Queue"="Geometry" }

        HLSLINCLUDE
        #pragma multi_compile_instancing
        #include "MangaToonCommon.hlsl"

        CBUFFER_START(UnityPerMaterial)
            half4 _ShadowColor;
            half _ShadowVibrance;
            half _ShadowThreshold;
            half _ShadowSoftness;
            half _Vibrance;
            float _HatchSpacing;
            half _HatchStrength;
            half _CastShadowGrey;
            half _CastShadowLine;
            half _MidToneWidth;
            half _MidToneDarken;
            half _MidToneHatch;
            float _BrushScale;
            half _BrushStrength;
            half _HighlightThreshold;
            half _HighlightStrength;
        CBUFFER_END

        UNITY_INSTANCING_BUFFER_START(RockProps)
            UNITY_DEFINE_INSTANCED_PROP(float4, _GroundColor)
        UNITY_INSTANCING_BUFFER_END(RockProps)

        struct Attributes
        {
            float4 positionOS : POSITION;
            float3 normalOS : NORMAL;
            UNITY_VERTEX_INPUT_INSTANCE_ID
        };

        struct Varyings
        {
            float4 positionCS : SV_POSITION;
            float3 positionWS : TEXCOORD0;
            float3 normalWS : TEXCOORD1;
            half fogFactor : TEXCOORD2;
            UNITY_VERTEX_INPUT_INSTANCE_ID
        };

        Varyings Vert(Attributes input)
        {
            Varyings output = (Varyings)0;
            UNITY_SETUP_INSTANCE_ID(input);
            UNITY_TRANSFER_INSTANCE_ID(input, output);
            output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
            output.positionCS = TransformWorldToHClip(output.positionWS);
            output.normalWS = TransformObjectToWorldNormal(input.normalOS);
            output.fogFactor = ComputeFogFactor(output.positionCS.z);
            return output;
        }
        ENDHLSL

        Pass
        {
            Name "ForwardRock"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile _ _MAIN_LIGHT_SHADOWS _MAIN_LIGHT_SHADOWS_CASCADE _MAIN_LIGHT_SHADOWS_SCREEN
            #pragma multi_compile_fragment _ _SHADOWS_SOFT
            #pragma multi_compile_fog

            half4 Frag(Varyings input) : SV_Target
            {
                UNITY_SETUP_INSTANCE_ID(input);
                float3 normalWS = normalize(input.normalWS);
                half3 albedo = UNITY_ACCESS_INSTANCED_PROP(RockProps, _GroundColor).rgb;
                albedo *= 1 + MangaBrush(input.positionWS, normalWS, _BrushScale) * 2 * _BrushStrength;

                half3 color = MangaToonShade(albedo, input.positionWS, normalWS,
                    _ShadowColor.rgb, _ShadowVibrance, _ShadowThreshold, _ShadowSoftness, half3(0, 0, 0), 0,
                    _HatchSpacing, _HatchStrength, _CastShadowGrey, _CastShadowLine);
                color = MangaMidTone(color, input.positionWS, normalWS, _ShadowColor.rgb,
                    _ShadowThreshold, _ShadowSoftness, _MidToneWidth, _MidToneDarken, _HatchSpacing, _MidToneHatch);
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
            #pragma multi_compile_vertex _ _CASTING_PUNCTUAL_LIGHT_SHADOW

            Varyings ShadowVert(Attributes input)
            {
                Varyings output = (Varyings)0;
                UNITY_SETUP_INSTANCE_ID(input);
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
            half4 NormalsFrag(Varyings input) : SV_Target { return MangaPackNormal(normalize(input.normalWS)); }
            ENDHLSL
        }
    }
}
