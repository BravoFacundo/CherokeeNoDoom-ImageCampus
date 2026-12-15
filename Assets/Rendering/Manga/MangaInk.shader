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
            float _NormalThreshold;
            float4 _FadeParams; // x: start, y: end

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

                // Depth edges, relative to distance so far objects behave like near ones
                float d0 = EyeDepth(uv0);
                float d1 = EyeDepth(uv1);
                float d2 = EyeDepth(uv2);
                float d3 = EyeDepth(uv3);
                float dMin = min(min(d0, d1), min(d2, d3));
                float depthDiff = sqrt((d1 - d0) * (d1 - d0) + (d3 - d2) * (d3 - d2)) / max(dMin, 0.0001);
                float depthEdge = step(_DepthThreshold, depthDiff);

                // Normal edges (creases)
                float3 n0 = SampleSceneNormals(uv0);
                float3 n1 = SampleSceneNormals(uv1);
                float3 n2 = SampleSceneNormals(uv2);
                float3 n3 = SampleSceneNormals(uv3);
                float normalDiff = sqrt(dot(n1 - n0, n1 - n0) + dot(n3 - n2, n3 - n2));
                float normalEdge = step(_NormalThreshold, normalDiff);

                // Fade lines with distance (uses nearest sample so silhouettes against the sky stay)
                float fade = 1.0 - saturate((dMin - _FadeParams.x) / (_FadeParams.y - _FadeParams.x));

                float edge = max(depthEdge, normalEdge) * fade * _InkColor.a;
                color.rgb = lerp(color.rgb, _InkColor.rgb, edge);
                return color;
            }
            ENDHLSL
        }
    }
}
