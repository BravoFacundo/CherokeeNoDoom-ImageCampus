#ifndef MANGA_TOON_COMMON_INCLUDED
#define MANGA_TOON_COMMON_INCLUDED

// Shared cel shading for Manga/Toon (props) and Manga/TerrainToon (ground)

#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Core.hlsl"
#include "Packages/com.unity.render-pipelines.core/ShaderLibrary/CommonMaterial.hlsl"
#include "Packages/com.unity.render-pipelines.universal/ShaderLibrary/Lighting.hlsl"

// Set by MangaInkFeature: 0 = lit areas keep the exact texture color, 1 = tinted by the sun color
float _MangaLightColorInfluence;
// Set by MangaInkFeature: sky ambient added like URP/Lit does, so exposure matches the original look
float _MangaAmbientStrength;

half3 MangaAmbient(float3 normalWS)
{
    return SampleSH(normalWS) * _MangaAmbientStrength;
}

half3 MangaLightTint(half3 lightColor)
{
    return lerp(half3(1, 1, 1), lightColor, _MangaLightColorInfluence);
}

// Vibrance: boosts dull colors more than already saturated ones, so nothing clips or shifts hue
half3 MangaVibrance(half3 color, half vibrance)
{
    half maxC = max(color.r, max(color.g, color.b));
    half minC = min(color.r, min(color.g, color.b));
    half luma = dot(color, half3(0.2126, 0.7152, 0.0722));
    half boost = 1.0 + vibrance * (1.0 - saturate(maxC - minC));
    return saturate(lerp(luma.xxx, color, boost));
}

half3 MangaSaturation(half3 color, half saturation)
{
    half luma = dot(color, half3(0.2126, 0.7152, 0.0722));
    return max(0, lerp(luma.xxx, color, saturation));
}

// Two tones: direct light and cast shadows share the same edge, shadows take a tinted color
half3 MangaToonShade(half3 albedo, float3 positionWS, float3 normalWS,
                     half3 shadowColor, half shadowVibrance, half threshold, half softness,
                     half3 rimColor, half rimStrength)
{
    Light mainLight = GetMainLight(TransformWorldToShadowCoord(positionWS));

    half nDotL = dot(normalWS, mainLight.direction);
    half lightBand = smoothstep(threshold - softness, threshold + softness, nDotL);
    half shadowBand = smoothstep(0.5 - softness, 0.5 + softness, mainLight.shadowAttenuation);
    half lit = min(lightBand, shadowBand);

    // Lit areas: sun + sky ambient, the same exposure URP/Lit gives (the original brightness).
    // Shadows: tinted, filled with sky ambient and a vibrance boost instead of plain darkening.
    half3 ambient = MangaAmbient(normalWS);
    half3 litColor = albedo * (MangaLightTint(mainLight.color) + ambient);
    half3 shadowed = MangaVibrance(albedo * (shadowColor + ambient), shadowVibrance);
    half3 color = lerp(min(shadowed, litColor), litColor, lit);

    // Optional rim light on the lit side
    float3 viewWS = normalize(GetWorldSpaceViewDir(positionWS));
    half rim = smoothstep(0.6, 0.7, 1.0 - saturate(dot(normalWS, viewWS))) * lit;
    return color + rimColor * rim * rimStrength;
}

// ---------- Shadow caster helpers ----------
float3 _LightDirection;
float3 _LightPosition;

float4 MangaShadowPositionCS(float3 positionWS, float3 normalWS)
{
    #if defined(_CASTING_PUNCTUAL_LIGHT_SHADOW)
        float3 lightDirectionWS = normalize(_LightPosition - positionWS);
    #else
        float3 lightDirectionWS = _LightDirection;
    #endif

    float4 positionCS = TransformWorldToHClip(ApplyShadowBias(positionWS, normalWS, lightDirectionWS));
    #if UNITY_REVERSED_Z
        positionCS.z = min(positionCS.z, UNITY_NEAR_CLIP_VALUE);
    #else
        positionCS.z = max(positionCS.z, UNITY_NEAR_CLIP_VALUE);
    #endif
    return positionCS;
}

half4 MangaPackNormal(float3 normalWS)
{
    #if defined(_GBUFFER_NORMALS_OCT)
        float2 octNormalWS = PackNormalOctQuadEncode(normalWS);
        return half4(PackFloat2To888(saturate(octNormalWS * 0.5 + 0.5)), 0);
    #else
        return half4(normalWS, 0);
    #endif
}

#endif
