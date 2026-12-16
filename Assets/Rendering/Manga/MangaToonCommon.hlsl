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

// ---------- World space broken hatching (same look as the sprite stylize) ----------
float MangaHash(float2 p)
{
    p = frac(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return frac(p.x * p.y);
}

// Long strokes at 45 degrees on the plane that best faces the surface, in world units.
// No scale switching: far away the strokes simply get denser and read as a grey tone.
half MangaWorldHatch(float3 positionWS, float3 normalWS, float spacing)
{
    float3 n = abs(normalWS);
    float2 p = n.y > max(n.x, n.z) ? positionWS.xz : (n.x > n.z ? positionWS.zy : positionWS.xy);
    p /= spacing;
    float2 dir = float2(0.7071, 0.7071);
    float2 q = float2(dot(p, dir), dot(p, float2(-dir.y, dir.x)));

    float row = floor(q.y);
    q.y += q.x * (MangaHash(float2(row, 7.1)) - 0.5) * 0.06;   // slight tilt per stroke
    row = floor(q.y);
    float segLength = lerp(8.0, 20.0, MangaHash(float2(row, 3.3)));
    float offset = MangaHash(float2(row, 1.7)) * segLength;
    float seg = floor((q.x + offset) / segLength);
    float present = step(MangaHash(float2(row, seg)), 0.85);
    float along = frac((q.x + offset) / segLength);
    float taper = smoothstep(0.0, 0.08, along) * smoothstep(1.0, 0.85, along);

    // width never under ~1 pixel; when strokes are thinner than that they fade proportionally
    float across = abs(frac(q.y) - 0.5);
    float pixel = max(fwidth(q.y), 1e-4);
    float halfWidth = max(0.08, pixel * 0.75);
    float stroke = 1.0 - smoothstep(halfWidth - pixel, halfWidth + pixel, across);
    stroke *= saturate(0.16 / (halfWidth * 2.0));
    return stroke * present * taper;
}

// Max cast shadow around the point (to let hatching run a little past the shadow edge)
half MangaShadowAround(float3 positionWS, float3 normalWS, float radius)
{
    float3 t1 = normalize(cross(normalWS, abs(normalWS.y) < 0.9 ? float3(0, 1, 0) : float3(1, 0, 0)));
    float3 t2 = cross(normalWS, t1);
    half around = 0;
    around = max(around, 1 - MainLightRealtimeShadow(TransformWorldToShadowCoord(positionWS + t1 * radius)));
    around = max(around, 1 - MainLightRealtimeShadow(TransformWorldToShadowCoord(positionWS - t1 * radius)));
    around = max(around, 1 - MainLightRealtimeShadow(TransformWorldToShadowCoord(positionWS + t2 * radius)));
    around = max(around, 1 - MainLightRealtimeShadow(TransformWorldToShadowCoord(positionWS - t2 * radius)));
    return around;
}

// Two tones: direct light and cast shadows share the same edge, shadows take a tinted color
half3 MangaToonShade(half3 albedo, float3 positionWS, float3 normalWS,
                     half3 shadowColor, half shadowVibrance, half threshold, half softness,
                     half3 rimColor, half rimStrength, float hatchSpacing, half hatchStrength,
                     half castGrey, half castLine)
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
    // Cast shadows (from other objects) are greyer and carry most of the hatching;
    // the object's own dark side keeps its color with lighter hatching
    half cast = (1 - shadowBand) * lightBand;
    half shadowLuma = dot(shadowed, half3(0.2126, 0.7152, 0.0722));
    half greyValue = lerp(shadowLuma, 0.42, 0.85);  // almost the same grey on any color
    // on walk-around objects (tree crowns shadowing themselves) the grey stays much lighter
    half groundness = smoothstep(0.6, 0.85, normalWS.y);
    shadowed = lerp(shadowed, greyValue.xxx * shadowColor, cast * castGrey * lerp(0.3, 1.0, groundness));

    half hatch = MangaWorldHatch(positionWS, normalWS, hatchSpacing);
    // Hatching is an accent, not a fill: on the ground it covers the shadows as before,
    // on objects only cast shadows get it (lighter), their own dark side stays a clean tone
    half hatchAmount = lerp(lerp(0.6, 1.0, cast), cast * 0.6, 1 - groundness);
    shadowed *= 1 - hatch * hatchStrength * hatchAmount;
    half3 color = lerp(min(shadowed, litColor), litColor, lit);

    // On objects you can walk around (posts, trunks; not the ground) strokes run a little past
    // the shadow edge, so the shading wraps the form instead of ending abruptly
    half notGround = 1 - smoothstep(0.6, 0.85, normalWS.y);
    half nearCast = MangaShadowAround(positionWS, normalWS, hatchSpacing) * shadowBand * lightBand;
    half nearTerminator = smoothstep(threshold + softness + 0.2, threshold + softness, nDotL) * lightBand * shadowBand;
    color *= 1 - hatch * hatchStrength * 0.25 * nearCast * notGround;

    // Broken ink contour along the edge of cast shadows (constant width on screen)
    half att = mainLight.shadowAttenuation;
    half distToEdge = abs(att - 0.5) / max(fwidth(att), 1e-4);
    half edge = (1 - smoothstep(0.5, 1.5, distToEdge)) * lightBand;
    float3 n = abs(normalWS);
    float2 planar = n.y > max(n.x, n.z) ? positionWS.xz : (n.x > n.z ? positionWS.zy : positionWS.xy);
    edge *= step(0.35, MangaHash(floor(planar / 0.35)));
    // edge of the object's own shadow (curved surfaces), same grey line
    half selfDist = abs(nDotL - threshold) / max(fwidth(nDotL), 1e-4);
    half selfEdge = (1 - smoothstep(0.5, 1.5, selfDist)) * shadowBand;
    color = lerp(color, color * 0.55, saturate(edge + selfEdge) * castLine);

    // Optional rim light on the lit side
    float3 viewWS = normalize(GetWorldSpaceViewDir(positionWS));
    half rim = smoothstep(0.6, 0.7, 1.0 - saturate(dot(normalWS, viewWS))) * lit;
    return color + rimColor * rim * rimStrength;
}

// ---------- Mid tone and painted brush (props only) ----------
// Third band between light and shadow: slightly cooler with sparse hatching, so flat
// low-poly faces that face the sun still get some shading. Skipped on ground-like faces.
half3 MangaMidTone(half3 color, float3 positionWS, float3 normalWS, half3 shadowColor,
                   half threshold, half softness, half width, half darken, float hatchSpacing, half hatchStrength)
{
    Light mainLight = GetMainLight(TransformWorldToShadowCoord(positionWS));
    half nDotL = dot(normalWS, mainLight.direction);
    half lightBand = smoothstep(threshold - softness, threshold + softness, nDotL);
    half shadowBand = smoothstep(0.5 - softness, 0.5 + softness, mainLight.shadowAttenuation);
    half top = threshold + softness + width;
    half mid = lightBand * (1 - smoothstep(top - softness, top + softness, nDotL)) * shadowBand;
    mid *= 1 - smoothstep(0.92, 0.98, normalWS.y);   // only flat floors are skipped

    half3 toned = color * lerp(half3(1, 1, 1), shadowColor, darken);
    half hatch = MangaWorldHatch(positionWS + 0.37, normalWS, hatchSpacing * 1.6);
    toned *= 1 - hatch * hatchStrength;
    return lerp(color, toned, mid);
}

float MangaValueNoise(float2 p)
{
    float2 i = floor(p);
    float2 f = frac(p);
    f = f * f * (3 - 2 * f);
    float a = MangaHash(i);
    float b = MangaHash(i + float2(1, 0));
    float c = MangaHash(i + float2(0, 1));
    float d = MangaHash(i + float2(1, 1));
    return lerp(lerp(a, b, f.x), lerp(c, d, f.x), f.y);
}

// Long paint daubs in world space with a few flat value steps (like the painted ground textures).
// Returns -0.5..0.5, fades out when the daubs get smaller than a few pixels.
half MangaBrush(float3 positionWS, float3 normalWS, float scale)
{
    float3 n = abs(normalWS);
    float2 p = n.y > max(n.x, n.z) ? positionWS.xz : (n.x > n.z ? positionWS.zy : positionWS.xy);
    p /= scale;
    p = float2(dot(p, float2(0.866, 0.5)), dot(p, float2(-0.5, 0.866)));
    p.x *= 0.35;                                     // stretch: strokes are ~3x longer than wide

    float v = MangaValueNoise(p) * 0.65 + MangaValueNoise(p * 2.3 + 17.0) * 0.35;
    float f = v * 4.0;
    v = (floor(f) + smoothstep(0.35, 0.65, frac(f))) / 4.0;   // flat paint steps with soft edges

    float fade = saturate(1.5 - length(fwidth(p)) * 6.0);
    return (v - 0.5) * fade;
}

// Manga highlight: flat white-ish patches on the faces that look straight at the sun,
// broken up by the brush noise so they read as painted blotches, not a full face
half3 MangaHighlight(half3 color, float3 positionWS, float3 normalWS, half threshold, half strength, float brushScale)
{
    Light mainLight = GetMainLight(TransformWorldToShadowCoord(positionWS));
    half nDotL = dot(normalWS, mainLight.direction);
    half shadowBand = smoothstep(0.4, 0.6, mainLight.shadowAttenuation);
    half facing = smoothstep(threshold - 0.03, threshold + 0.03, nDotL);
    half blotch = smoothstep(0.05, 0.12, MangaBrush(positionWS + 3.1, normalWS, brushScale * 0.7));
    half notGround = 1 - smoothstep(0.92, 0.98, normalWS.y);
    half mask = facing * blotch * shadowBand * notGround;
    return lerp(color, lerp(color, half3(1, 1, 1), 0.55), mask * strength);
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
