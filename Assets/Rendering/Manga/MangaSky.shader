Shader "Manga/Sky"
{
    // Painted sky: a few flat color bands with brushy, wobbly edges (no smooth gradient),
    // and a banded yellow sun at a fixed direction (behind the mountain).
    // Built from 3D noise on the view direction, so it has no seams or box corners.
    Properties
    {
        [Header(Colors)]
        _ZenithColor ("Zenith", Color) = (0.38, 0.62, 0.95, 1)
        _MidColor ("Middle", Color) = (0.55, 0.76, 0.98, 1)
        _HorizonColor ("Horizon", Color) = (0.80, 0.90, 0.99, 1)
        _Bands ("Color Bands", Range(2, 6)) = 3
        _HorizonHeight ("Horizon Band Height", Range(0.05, 1)) = 0.45

        [Header(Painted)]
        _BandWobble ("Band Edge Wobble", Range(0, 0.5)) = 0.18
        _BrushStrength ("Brush Strokes", Range(0, 0.3)) = 0.07
        _BrushScale ("Brush Scale", Range(1, 20)) = 6

        [Header(Sun)]
        _SunColor ("Sun", Color) = (1, 0.86, 0.42, 1)
        _SunHaloColor ("Sun Halo", Color) = (1, 0.95, 0.75, 1)
        _SunAzimuth ("Sun Azimuth (180 = behind the mountain)", Range(0, 360)) = 180
        _SunElevation ("Sun Elevation", Range(-10, 90)) = 16
        _SunSize ("Sun Size", Range(0.5, 15)) = 3.5
        _SunHaloSize ("Sun Halo Size", Range(1, 40)) = 14
    }

    SubShader
    {
        Tags { "Queue"="Background" "RenderType"="Background" "PreviewType"="Skybox" "RenderPipeline"="UniversalPipeline" }
        Cull Off
        ZWrite Off

        Pass
        {
            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            CBUFFER_START(UnityPerMaterial)
                half4 _ZenithColor, _MidColor, _HorizonColor;
                float _Bands, _HorizonHeight, _BandWobble, _BrushStrength, _BrushScale;
                half4 _SunColor, _SunHaloColor;
                float _SunAzimuth, _SunElevation, _SunSize, _SunHaloSize;
            CBUFFER_END

            struct Attributes { float4 positionOS : POSITION; };
            struct Varyings { float4 positionCS : SV_POSITION; float3 direction : TEXCOORD0; };

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
                output.direction = input.positionOS.xyz;
                return output;
            }

            float Hash3(float3 p)
            {
                p = frac(p * 0.3183099 + 0.1);
                p *= 17.0;
                return frac(p.x * p.y * p.z * (p.x + p.y + p.z));
            }

            float Noise3(float3 p)
            {
                float3 i = floor(p), f = frac(p);
                f = f * f * (3.0 - 2.0 * f);
                return lerp(lerp(lerp(Hash3(i), Hash3(i + float3(1, 0, 0)), f.x),
                                 lerp(Hash3(i + float3(0, 1, 0)), Hash3(i + float3(1, 1, 0)), f.x), f.y),
                            lerp(lerp(Hash3(i + float3(0, 0, 1)), Hash3(i + float3(1, 0, 1)), f.x),
                                 lerp(Hash3(i + float3(0, 1, 1)), Hash3(i + float3(1, 1, 1)), f.x), f.y), f.z);
            }

            float Fbm(float3 p)
            {
                float v = 0, a = 0.5;
                [unroll] for (int i = 0; i < 4; i++) { v += Noise3(p) * a; p *= 2.03; a *= 0.5; }
                return v;
            }

            half3 BandColor(float t)
            {
                // t: 0 horizon .. 1 zenith, three key colors
                return t < 0.5 ? lerp(_HorizonColor.rgb, _MidColor.rgb, t * 2.0)
                               : lerp(_MidColor.rgb, _ZenithColor.rgb, t * 2.0 - 1.0);
            }

            half4 Frag(Varyings input) : SV_Target
            {
                float3 dir = normalize(input.direction);

                // height in the sky, wobbled by noise so band edges look painted
                float h = saturate(dir.y / _HorizonHeight);
                h = saturate(h + (Fbm(dir * 3.0) - 0.5) * _BandWobble);

                // flat bands instead of a smooth gradient
                float band = floor(h * _Bands) / max(_Bands - 1.0, 1.0);
                half3 color = BandColor(saturate(band));

                // brush strokes: stretched horizontally, subtle light/dark variation
                float brush = Fbm(dir * float3(_BrushScale, _BrushScale * 4.0, _BrushScale));
                color *= 1.0 + (brush - 0.5) * 2.0 * _BrushStrength;

                // sun: fixed direction, banded disk + halo with brushy edges
                float az = radians(_SunAzimuth), el = radians(_SunElevation);
                float3 sunDir = float3(sin(az) * cos(el), sin(el), cos(az) * cos(el));
                float angle = degrees(acos(saturate(dot(dir, sunDir))));
                float edgeNoise = (Fbm(dir * 18.0) - 0.5);
                float halo = step(angle + edgeNoise * _SunHaloSize * 0.25, _SunHaloSize);
                float halo2 = step(angle + edgeNoise * _SunHaloSize * 0.2, _SunHaloSize * 0.55);
                float disk = step(angle + edgeNoise * _SunSize * 0.3, _SunSize);
                color = lerp(color, lerp(color, _SunHaloColor.rgb, 0.35), halo);
                color = lerp(color, lerp(color, _SunHaloColor.rgb, 0.7), halo2);
                color = lerp(color, _SunColor.rgb, disk);

                return half4(color, 1);
            }
            ENDHLSL
        }
    }
}
