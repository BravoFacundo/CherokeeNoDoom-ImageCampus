Shader "Manga/Sprite"
{
    // Billboard sprite (characters and diorama layers) with the same two-tone
    // shading as Manga/Toon. Alpha-clipped and writes depth/normals so the ink
    // pass outlines it. Cutoff matches GameConstants.ALPHA_THRESHOLD (visual = hitbox).
    Properties
    {
        [PerRendererData] _MainTex ("Sprite Texture", 2D) = "white" {}
        _Color ("Tint", Color) = (1,1,1,1)
        _Cutoff ("Alpha Cutoff", Range(0,1)) = 0.05

        [Header(Toon)]
        _ShadowColor ("Shadow Color", Color) = (0.62, 0.66, 0.82, 1)
        _ShadowVibrance ("Shadow Vibrance", Range(0, 1)) = 0.3
        _ShadowSoftness ("Shadow Softness", Range(0.001, 0.5)) = 0.05
        _LightInfluence ("Light Influence", Range(0, 1)) = 0
        _ShadowThreshold ("Shadow Threshold", Range(-1, 1)) = -0.2

        [Header(Stylize)]
        [Toggle(_MANGA_STYLIZE)] _Stylize ("Stylize Drawing", Float) = 0
        _ToWhiteHue ("To White Hue", Range(0, 360)) = 0
        _ToWhiteRange ("To White Hue Range", Range(0, 60)) = 20
        _ToWhiteAmount ("To White Amount", Range(0, 1)) = 0
        _KuwaharaRadius ("Flatten Radius (texels)", Range(1, 10)) = 4
        _SkinHue ("Skin Hue", Range(0, 360)) = 35
        _SkinRecolor ("Skin Recolor", Range(0, 1)) = 1
        _AccentHue ("Accent Hue", Range(0, 360)) = 35
        _AccentRange ("Accent Hue Range", Range(0, 60)) = 14
        _DeepenValue ("Other Colors Value", Range(0.3, 1)) = 0.62
        _ShadowStrength ("Shadow Darkening", Range(0, 0.6)) = 0.16
        _HatchSpacing ("Hatch Spacing (texels)", Range(3, 20)) = 8
        _HatchAngle ("Hatch Angle", Range(0, 180)) = 45
        _HatchStrength ("Hatch Strength", Range(0, 1)) = 0.6
        _HighlightStrength ("Highlight Strength", Range(0, 1)) = 0.85
        _HighlightThreshold ("Highlight Threshold", Range(0.01, 0.2)) = 0.058
        _HighlightOnWhite ("Highlight On Whites", Range(0, 1)) = 0.7
        _HighlightLineLimit ("Highlight Line Limit", Range(0, 0.5)) = 0.16
        _HighlightMaxV ("Highlight Max Height (UV)", Range(0, 1.05)) = 1.05
        _InkMinWidth ("Ink Min Width (texels)", Range(1, 10)) = 3
        _InkTaper ("Ink Taper", Range(0, 1)) = 0.8
        _InkDarkness ("Ink Darkness", Range(0, 1)) = 0.65
        _ContourWidth ("Outer Contour Width (texels)", Range(0, 12)) = 6
        _MinLinePixels ("Min Line Width On Screen (px)", Range(1, 6)) = 1.5

        [Header(Color)]
        _Vibrance ("Vibrance", Range(0, 1)) = 0
    }

    SubShader
    {
        Tags { "RenderType"="TransparentCutout" "Queue"="AlphaTest" "RenderPipeline"="UniversalPipeline" "IgnoreProjector"="True" }
        Cull Off
        ZWrite On

        HLSLINCLUDE
        #include "MangaToonCommon.hlsl"

        TEXTURE2D(_MainTex);
        SAMPLER(sampler_MainTex);

        CBUFFER_START(UnityPerMaterial)
            float4 _MainTex_ST;
            half4 _Color;
            half _Cutoff;
            half4 _ShadowColor;
            half _ShadowVibrance;
            half _ShadowSoftness;
            half _LightInfluence;
            half _ShadowThreshold;
            half _Vibrance;
            float _MinLinePixels, _HighlightThreshold, _HighlightOnWhite, _HighlightLineLimit, _HighlightMaxV, _ToWhiteHue, _ToWhiteRange, _ToWhiteAmount, _KuwaharaRadius, _SkinRecolor, _InkTaper, _SkinHue, _AccentHue, _AccentRange, _DeepenValue, _ShadowStrength;
            float _HatchSpacing, _HatchAngle, _HatchStrength, _HighlightStrength, _InkMinWidth, _InkDarkness, _ContourWidth;
        CBUFFER_END

        struct Attributes
        {
            float4 positionOS : POSITION;
            float2 uv : TEXCOORD0;
            half4 color : COLOR;
        };

        struct Varyings
        {
            float4 positionCS : SV_POSITION;
            float2 uv : TEXCOORD0;
            half4 color : COLOR;
            float3 positionWS : TEXCOORD1;
            half fogFactor : TEXCOORD2;
        };

        Varyings Vert(Attributes input)
        {
            Varyings output;
            output.positionWS = TransformObjectToWorld(input.positionOS.xyz);
            output.positionCS = TransformWorldToHClip(output.positionWS);
            output.uv = input.uv;
            output.color = input.color * _Color;
            output.fogFactor = ComputeFogFactor(output.positionCS.z);
            return output;
        }

        half4 SampleSprite(Varyings input)
        {
            half4 color = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv) * input.color;
            clip(color.a - _Cutoff);
            return color;
        }

        // Billboard faces the camera: the view direction works as its normal
        float3 BillboardNormal(float3 positionWS)
        {
            return normalize(_WorldSpaceCameraPos - positionWS);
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
            #pragma shader_feature_local _MANGA_STYLIZE

            #include "MangaSpriteStylize.hlsl"

            half4 Frag(Varyings input) : SV_Target
            {
                half4 sprite = SampleSprite(input);

                #if defined(_MANGA_STYLIZE)
                    // Redraw the sprite in the anime + hatching style (alpha untouched: same hitbox)
                    sprite.rgb = MangaStylizeSprite(input.uv) * input.color.rgb;
                #endif

                Light mainLight = GetMainLight(TransformWorldToShadowCoord(input.positionWS));

                // Cast shadows (trees, buildings) always tint the sprite
                half lit = smoothstep(0.5 - _ShadowSoftness, 0.5 + _ShadowSoftness, mainLight.shadowAttenuation);

                // Optional backlight: sun behind the sprite puts it in shadow
                half nDotL = dot(BillboardNormal(input.positionWS), mainLight.direction);
                half lightBand = smoothstep(_ShadowThreshold - _ShadowSoftness, _ShadowThreshold + _ShadowSoftness, nDotL);
                lit = min(lit, lerp(1.0, lightBand, _LightInfluence));

                // Lit: exact sprite color. Shadow: tint + sky ambient + vibrance (never brighter than lit)
                half3 litColor = sprite.rgb * MangaLightTint(mainLight.color);
                half3 shadowed = MangaVibrance(sprite.rgb * _ShadowColor.rgb + sprite.rgb * MangaAmbient(BillboardNormal(input.positionWS)), _ShadowVibrance);
                half3 color = lerp(min(shadowed, litColor), litColor, lit);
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
                Varyings output = Vert(input);
                output.positionCS = MangaShadowPositionCS(output.positionWS, BillboardNormal(output.positionWS));
                return output;
            }

            half4 ShadowFrag(Varyings input) : SV_Target
            {
                SampleSprite(input);
                return 0;
            }
            ENDHLSL
        }

        Pass
        {
            Name "DepthOnly"
            Tags { "LightMode"="DepthOnly" }
            ColorMask R

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment DepthFrag

            half4 DepthFrag(Varyings input) : SV_Target
            {
                SampleSprite(input);
                return 0;
            }
            ENDHLSL
        }

        Pass
        {
            Name "DepthNormals"
            Tags { "LightMode"="DepthNormals" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment NormalsFrag
            #pragma multi_compile_fragment _ _GBUFFER_NORMALS_OCT

            half4 NormalsFrag(Varyings input) : SV_Target
            {
                SampleSprite(input);
                return MangaPackNormal(BillboardNormal(input.positionWS));
            }
            ENDHLSL
        }
    }
}
