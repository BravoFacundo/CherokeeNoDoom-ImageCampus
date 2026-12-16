Shader "Manga/UISprite"
{
    // UI Image (HUD bow and arrow) redrawn with the same anime + hatching stylize as Manga/Sprite.
    Properties
    {
        [PerRendererData] _MainTex ("Sprite Texture", 2D) = "white" {}
        _Color ("Tint", Color) = (1,1,1,1)

        [Header(Stylize)]
        [Toggle(_MANGA_STYLIZE)] _Stylize ("Stylize Drawing", Float) = 1
        _ToWhiteHue ("To White Hue", Range(0, 360)) = 0
        _ToWhiteRange ("To White Hue Range", Range(0, 60)) = 20
        _ToWhiteAmount ("To White Amount", Range(0, 1)) = 0
        _KuwaharaRadius ("Flatten Radius (texels)", Range(1, 10)) = 4
        _SkinHue ("Skin Hue", Range(0, 360)) = 20
        _SkinRecolor ("Skin Recolor", Range(0, 1)) = 0
        _AccentHue ("Accent Hue", Range(0, 360)) = 0
        _AccentRange ("Accent Hue Range", Range(0, 60)) = 20
        _DeepenValue ("Other Colors Value", Range(0.3, 1)) = 0.85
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

        _StencilComp ("Stencil Comparison", Float) = 8
        _Stencil ("Stencil ID", Float) = 0
        _StencilOp ("Stencil Operation", Float) = 0
        _StencilWriteMask ("Stencil Write Mask", Float) = 255
        _StencilReadMask ("Stencil Read Mask", Float) = 255
        _ColorMask ("Color Mask", Float) = 15
    }

    SubShader
    {
        Tags { "Queue"="Transparent" "IgnoreProjector"="True" "RenderType"="Transparent" "PreviewType"="Plane" "CanUseSpriteAtlas"="True" }

        Stencil
        {
            Ref [_Stencil]
            Comp [_StencilComp]
            Pass [_StencilOp]
            ReadMask [_StencilReadMask]
            WriteMask [_StencilWriteMask]
        }

        Cull Off
        ZWrite Off
        ZTest [unity_GUIZTestMode]
        Blend One OneMinusSrcAlpha
        ColorMask [_ColorMask]

        Pass
        {
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #pragma multi_compile_local _ UNITY_UI_CLIP_RECT
            #pragma shader_feature_local _MANGA_STYLIZE

            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            TEXTURE2D(_MainTex);
            SAMPLER(sampler_MainTex);
            half4 _Color;
            float4 _ClipRect;
            float _MinLinePixels, _HighlightThreshold, _HighlightOnWhite, _HighlightLineLimit, _HighlightMaxV, _ToWhiteHue, _ToWhiteRange, _ToWhiteAmount, _KuwaharaRadius, _SkinRecolor, _InkTaper, _SkinHue, _AccentHue, _AccentRange, _DeepenValue, _ShadowStrength;
            float _HatchSpacing, _HatchAngle, _HatchStrength, _HighlightStrength, _InkMinWidth, _InkDarkness, _ContourWidth;

            #include "MangaSpriteStylize.hlsl"

            struct Attributes
            {
                float4 positionOS : POSITION;
                half4 color : COLOR;
                float2 uv : TEXCOORD0;
            };

            struct Varyings
            {
                float4 positionCS : SV_POSITION;
                half4 color : COLOR;
                float2 uv : TEXCOORD0;
                float4 positionLocal : TEXCOORD1;
            };

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionLocal = input.positionOS;
                output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
                output.uv = input.uv;
                output.color = input.color * _Color;
                return output;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                half4 sprite = SAMPLE_TEXTURE2D(_MainTex, sampler_MainTex, input.uv);

                #if defined(_MANGA_STYLIZE)
                    sprite.rgb = MangaStylizeSprite(input.uv);
                #endif

                sprite *= input.color;

                #ifdef UNITY_UI_CLIP_RECT
                    float2 inside = step(_ClipRect.xy, input.positionLocal.xy) * step(input.positionLocal.xy, _ClipRect.zw);
                    sprite.a *= inside.x * inside.y;
                #endif

                // premultiplied output
                return half4(sprite.rgb * sprite.a, sprite.a);
            }
            ENDHLSL
        }
    }
}
