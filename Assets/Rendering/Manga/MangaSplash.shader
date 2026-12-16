Shader "Manga/Splash"
{
    // Water droplets for WaterRipples' particles: irregular splashy blobs (noisy edge, a few drops torn off)
    // with a thin dark edge, no texture needed. Each particle gets its own shape from its random value.
    Properties
    {
        _EdgeColor ("Edge Color", Color) = (0.15, 0.3, 0.35, 1)
        _EdgeWidth ("Edge Width", Range(0, 0.5)) = 0.18
    }

    SubShader
    {
        Tags { "RenderType"="Transparent" "Queue"="Transparent+10" "RenderPipeline"="UniversalPipeline" }
        Blend SrcAlpha OneMinusSrcAlpha
        ZWrite Off
        Cull Off

        Pass
        {
            Name "Splash"
            Tags { "LightMode"="UniversalForward" }

            HLSLPROGRAM
            #pragma vertex Vert
            #pragma fragment Frag
            #include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"

            CBUFFER_START(UnityPerMaterial)
                half4 _EdgeColor;
                half _EdgeWidth;
            CBUFFER_END

            struct Attributes { float4 positionOS : POSITION; half4 color : COLOR; float3 uv : TEXCOORD0; };  // z = per-particle random (custom vertex stream)
            struct Varyings { float4 positionCS : SV_POSITION; half4 color : COLOR; float2 uv : TEXCOORD0; float seed : TEXCOORD1; };

            float Hash(float2 p) { p = frac(p * float2(123.34, 456.21)); p += dot(p, p + 45.32); return frac(p.x * p.y); }
            float Noise(float2 p)
            {
                float2 i = floor(p), f = frac(p);
                f = f * f * (3 - 2 * f);
                return lerp(lerp(Hash(i), Hash(i + float2(1, 0)), f.x), lerp(Hash(i + float2(0, 1)), Hash(i + float2(1, 1)), f.x), f.y);
            }

            Varyings Vert(Attributes input)
            {
                Varyings output;
                output.positionCS = TransformObjectToHClip(input.positionOS.xyz);
                output.color = input.color;
                output.uv = input.uv.xy;
                output.seed = input.uv.z;
                return output;
            }

            half4 Frag(Varyings input) : SV_Target
            {
                float2 q = input.uv - 0.5;
                float angle = atan2(q.y, q.x);
                // noisy edge: lobes and dents around the blob
                float edgeNoise = Noise(float2(angle * 1.6 + input.seed * 40, input.seed * 13)) * 0.55
                                + Noise(float2(angle * 4.0 - input.seed * 17, 3.1)) * 0.25;
                float d = length(q) * 2 / lerp(0.55, 1.0, edgeNoise + 0.2);
                float pixel = max(fwidth(d), 1e-4);
                clip(1 - d);
                half alpha = 1 - smoothstep(1 - pixel, 1, d);
                half edge = smoothstep(1 - _EdgeWidth - pixel, 1 - _EdgeWidth, d);
                return half4(lerp(input.color.rgb, _EdgeColor.rgb, edge), alpha * input.color.a);
            }
            ENDHLSL
        }
    }
}
