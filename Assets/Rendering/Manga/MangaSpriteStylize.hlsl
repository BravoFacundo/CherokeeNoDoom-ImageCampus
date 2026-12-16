#ifndef MANGA_SPRITE_STYLIZE_INCLUDED
#define MANGA_SPRITE_STYLIZE_INCLUDED

// Runtime "anime + hatching" stylize for hand drawn sprites.
// Steps: flatten color (Kuwahara) -> recolor by roles -> two tones with broken hatching
// -> spray highlights -> redraw drawn lines with a minimum width -> outer contour.
// Works in texel space of the sprite texture, so it sticks to the drawing (no swimming).
// Needs before including: TEXTURE2D(_MainTex) + SAMPLER(sampler_MainTex) and these properties:
// _MinLinePixels, _HighlightThreshold, _HighlightOnWhite, _HighlightLineLimit, _HighlightMaxV, _ToWhiteHue, _ToWhiteRange, _ToWhiteAmount, _KuwaharaRadius, _SkinRecolor, _InkMinWidth, _InkTaper, _InkDarkness, _SkinHue, _AccentHue, _AccentRange, _DeepenValue,
// _ShadowStrength, _HatchSpacing, _HatchAngle, _HatchStrength, _HighlightStrength, _ContourWidth

// texels per screen pixel (>= 1), set at the start of MangaStylizeSprite
static float MS_PixelScale = 1.0;

float2 MS_TexSize()
{
    uint w, h;
    _MainTex.GetDimensions(w, h);
    return float2(w, h);
}

half3 MS_Sample(float2 uv) { return SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv, 0).rgb; }
half MS_Alpha(float2 uv) { return SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv, 0).a; }
half MS_Luma(half3 c) { return dot(c, half3(0.299, 0.587, 0.114)); }

float MS_Hash(float2 p)
{
    p = frac(p * float2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return frac(p.x * p.y);
}

float MS_Noise(float2 p)
{
    float2 i = floor(p), f = frac(p);
    f = f * f * (3.0 - 2.0 * f);
    return lerp(lerp(MS_Hash(i), MS_Hash(i + float2(1, 0)), f.x),
                lerp(MS_Hash(i + float2(0, 1)), MS_Hash(i + float2(1, 1)), f.x), f.y);
}

// ---------- RGB <-> HSV (hue in degrees) ----------
half3 MS_RgbToHsv(half3 c)
{
    half maxC = max(c.r, max(c.g, c.b));
    half minC = min(c.r, min(c.g, c.b));
    half d = maxC - minC;
    half h = 0;
    if (d > 1e-4)
    {
        if (maxC == c.r) h = fmod((c.g - c.b) / d + 6.0, 6.0);
        else if (maxC == c.g) h = (c.b - c.r) / d + 2.0;
        else h = (c.r - c.g) / d + 4.0;
    }
    return half3(h * 60.0, maxC > 1e-4 ? d / maxC : 0, maxC);
}

half3 MS_HsvToRgb(half3 hsv)
{
    half3 k = fmod(half3(5, 3, 1) + hsv.x / 60.0, 6.0);
    return hsv.z - hsv.z * hsv.y * saturate(min(k, 4.0 - k));
}

half MS_HueBand(half hue, half center, half width)
{
    half d = abs(fmod(hue - center + 540.0, 360.0) - 180.0);
    return saturate(1.0 - (d - width) / 12.0);
}

// similar hue/saturation (chroma), independent of how light or dark it is
half MS_SameColor(half3 a, half3 b)
{
    half3 ca = a - MS_Luma(a);
    half3 cb = b - MS_Luma(b);
    return 1 - smoothstep(0.04, 0.09, length(ca - cb));
}

// ---------- 1. Flatten: Kuwahara (4 quadrants, 3x3 samples each) ----------
half3 MS_Kuwahara(float2 uv, float2 texel, float radius)
{
    // transparent texels are ignored, so the sprite border never pulls black into the colors
    float2 offsets[4] = { float2(-1, -1), float2(1, -1), float2(-1, 1), float2(1, 1) };
    half3 best = MS_Sample(uv);
    half bestVar = 1e5;
    [unroll] for (int q = 0; q < 4; q++)
    {
        half3 sum = 0, sumSq = 0;
        half count = 0;
        [unroll] for (int y = 0; y < 3; y++)
        [unroll] for (int x = 0; x < 3; x++)
        {
            float2 o = offsets[q] * float2(x, y) * (radius / 2.0);
            half4 c = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + o * texel, 0);
            half w = step(0.5, c.a);
            sum += c.rgb * w; sumSq += c.rgb * c.rgb * w; count += w;
        }
        if (count < 1) continue;
        half3 mean = sum / count;
        half3 var3 = sumSq / count - mean * mean;
        half v = var3.r + var3.g + var3.b;
        if (v < bestVar) { bestVar = v; best = mean; }
    }
    return best;
}

// ---------- 2. Recolor by roles (Persona soft) ----------
// skin -> pale peach, whites -> clean, accent kept, other saturated colors -> deeper
half3 MS_Recolor(half3 c, out half isSkin, out half isWhite)
{
    half3 hsv = MS_RgbToHsv(c);
    isSkin = MS_HueBand(hsv.x, _SkinHue, 20) * saturate((hsv.y - 0.08) / 0.1) * saturate((0.72 - hsv.y) / 0.12) * step(0.3, hsv.z);
    isWhite = saturate((0.16 - hsv.y) / 0.08) * saturate((hsv.z - 0.6) / 0.1);
    // optional: one cloth hue becomes white too (its darker values turn into grey shading)
    half toWhite = MS_HueBand(hsv.x, _ToWhiteHue, _ToWhiteRange) * saturate((hsv.y - 0.1) / 0.1) * _ToWhiteAmount;
    half isAccent = MS_HueBand(hsv.x, _AccentHue, _AccentRange) * saturate((hsv.y - 0.3) / 0.1) * (1 - isSkin) * (1 - toWhite);
    half isOther = saturate((hsv.y - 0.25) / 0.1) * (1 - isSkin) * (1 - isAccent) * (1 - isWhite) * (1 - toWhite);

    half3 o = hsv;
    o = lerp(o, half3(24, hsv.y * 0.6, min(hsv.z * 1.05, 0.97)), isSkin * _SkinRecolor);
    o = lerp(o, half3(220, 0.03, min(hsv.z * 1.02, 0.9)), isWhite);
    o = lerp(o, half3(220, 0.03, min(hsv.z * 1.4, 0.9)), toWhite);
    isWhite = max(isWhite, toWhite);
    o = lerp(o, half3(hsv.x, min(hsv.y, 0.75), hsv.z * _DeepenValue), isOther);
    return MS_HsvToRgb(o);
}

// ---------- 3. Shadow role: is this pixel the darker side of its color? ----------
half MS_ShadowMask(float2 uv, float2 texel, half3 flat, half3 recolored, half isSkin, half isWhite)
{
    half l = MS_Luma(flat);
    // Skin and whites: absolute value thresholds, so big painted gradients become one big shadow
    half skinShadow = 1 - smoothstep(0.68, 0.74, l);
    half whiteShadow = 1 - smoothstep(0.78, 0.84, MS_Luma(recolored));
    // Other colors: darker than the brightest value around (wide radius)
    half localMax = 0;
    [unroll] for (int i = 0; i < 8; i++)
    {
        float a = i * 0.7854;
        // transparent texels are often stored white: ignore them or the sprite border
        // becomes "shadow" in stripes (the barcode on the HUD arm and bow)
        half4 m = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + float2(cos(a), sin(a)) * 40.0 * texel, 0);
        localMax = max(localMax, MS_Luma(m.rgb) * step(0.5, m.a));
    }
    half otherShadow = 1 - smoothstep(0.80, 0.86, l / max(localMax, 0.05));
    half other = (1 - isSkin) * (1 - isWhite);
    // Skin keeps its own colors when not recolored (dark skin): then use the relative rule too
    skinShadow = lerp(otherShadow, skinShadow, _SkinRecolor);
    return saturate(skinShadow * isSkin + whiteShadow * isWhite + otherShadow * other);
}

// ---------- 4. Broken hatching: short strokes, slightly irregular, in texel space ----------
half MS_Hatch(float2 texelPos, half shadowDepth)
{
    float a = radians(_HatchAngle);
    float2 dir = float2(cos(a), sin(a));
    float2 p = float2(dot(texelPos, dir), dot(texelPos, float2(-dir.y, dir.x)));

    float row = floor(p.y / _HatchSpacing);
    // each row gets a tiny angle tilt and its own segments
    p.y += p.x * (MS_Hash(float2(row, 7.1)) - 0.5) * 0.12;
    row = floor(p.y / _HatchSpacing);
    float segLength = _HatchSpacing * lerp(3.0, 9.0, MS_Hash(float2(row, 3.3)));
    float seg = floor((p.x + MS_Hash(float2(row, 1.7)) * segLength) / segLength);
    float present = step(MS_Hash(float2(row, seg)), lerp(0.45, 0.85, shadowDepth));

    float across = abs(frac(p.y / _HatchSpacing) - 0.5) * _HatchSpacing;
    float along = frac((p.x + MS_Hash(float2(row, 1.7)) * segLength) / segLength);
    float taper = smoothstep(0.0, 0.15, along) * smoothstep(1.0, 0.75, along);
    half visible = saturate((_HatchSpacing / MS_PixelScale - 2.5) / 1.5); // fade to flat tone with distance
    return (1 - smoothstep(0.5, 1.2, across)) * present * taper * visible;
}

// ---------- 5. Drawn lines with a minimum width ----------
half MS_LineStrength(float2 uv, float2 texel)
{
    half4 c = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv, 0);
    if (c.a < 0.5) return 0;
    half l = MS_Luma(c.rgb);
    half local = 0, count = 0;
    [unroll] for (int i = 0; i < 6; i++)
    {
        float a = i * 1.0472;
        half4 n = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + float2(cos(a), sin(a)) * max(3.0, 1.5 * MS_PixelScale) * texel, 0);
        half w = step(0.5, n.a);
        local += MS_Luma(n.rgb) * w; count += w;
    }
    local = count > 0 ? local / count : l;
    half byContrast = saturate((local - l - 0.04) / 0.12);
    half byValue = 1 - smoothstep(0.18, 0.24, MS_RgbToHsv(c.rgb).z);
    return max(byContrast, byValue);
}

void MS_Ink(float2 uv, float2 texel, out half coverage, out half3 inkColor, out half lineMass)
{
    // grow lines up to the minimum width (max line strength in a small disc), but
    // grow less where the stroke has little mass around: stroke tips stay pointed
    float r = max(_InkMinWidth * 0.5, 0.5 * _MinLinePixels * MS_PixelScale);
    half center = MS_LineStrength(uv, texel);
    half ring = 0, mass = 0;
    half3 darkest = MS_Sample(uv);
    [unroll] for (int i = 0; i < 8; i++)
    {
        float a = i * 0.7854;
        float2 dir = float2(cos(a), sin(a));
        float2 suv = uv + dir * r * texel;
        half s = MS_LineStrength(suv, texel);
        ring = max(ring, s);
        mass += MS_LineStrength(uv + dir * r * 3.0 * texel, texel);
        half4 c = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, suv, 0);
        if (c.a > 0.5 && MS_Luma(c.rgb) < MS_Luma(darkest)) darkest = c.rgb;
    }
    mass /= 8.0;
    lineMass = mass;
    half grow = smoothstep(0.12, 0.3, mass) * _InkTaper + (1 - _InkTaper);
    coverage = max(center, ring * grow);
    coverage = smoothstep(0.35, 0.65, coverage);
    inkColor = lerp(darkest, half3(0.06, 0.05, 0.05), _InkDarkness);
}

// ---------- Full stylize ----------
half3 MangaStylizeSprite(float2 uv)
{
    float2 texSize = MS_TexSize();
    // when the sprite is drawn smaller than its texture, radii keep a minimum size in screen
    // pixels (no "barcode" aliasing) but artistic widths stay in texels (no black silhouettes)
    MS_PixelScale = max(1.0, length(fwidth(uv * texSize)) * 0.7071);
    float2 texel = 1.0 / texSize;
    float2 texelPos = uv * texSize;

    half3 flat = MS_Kuwahara(uv, texel, max(_KuwaharaRadius, 1.5 * MS_PixelScale));
    half isSkin, isWhite;
    half3 color = MS_Recolor(flat, isSkin, isWhite);

    // tones + hatching + loose shadow contour
    half shadow = MS_ShadowMask(uv, texel, flat, color, isSkin, isWhite);
    half3 shaded = color * (1 - _ShadowStrength);
    half hatch = MS_Hatch(texelPos, shadow) * _HatchStrength;
    shaded *= 1 - hatch;
    // shadow border: where the mask changes fast, broken by noise
    half border = saturate(fwidth(shadow) * 3.0) * step(0.45, MS_Noise(texelPos / 14.0));
    color = lerp(color, shaded, shadow);
    color *= 1 - border * 0.8;

    half ink, lineMass; half3 inkColor;
    MS_Ink(uv, texel, ink, inkColor, lineMass);

    // highlights as filled areas (not strokes): where the drawing is lighter than its wide
    // surroundings, measured on smoothed values so thin lines never create a white line
    // Both values are wide averages (16 samples each), so the result is a smooth field:
    // highlights come out as rounded filled shapes, not as streaks following painted strokes.
    half nearL = 0, nearCount = 0, farL = 0, farCount = 0;
    [unroll] for (int k = 0; k < 8; k++)
    {
        float a = k * 0.7854;
        float2 dir = float2(cos(a), sin(a));
        float2 dirB = dir.yx * float2(1, -1);
        half4 n1 = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + dir * max(6.0, 2.0 * MS_PixelScale) * texel, 0);
        half4 n2 = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + dirB * max(12.0, 3.0 * MS_PixelScale) * texel, 0);
        half4 f1 = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + dir * max(24.0, 5.0 * MS_PixelScale) * texel, 0);
        half4 f2 = SAMPLE_TEXTURE2D_LOD(_MainTex, sampler_MainTex, uv + dirB * max(44.0, 9.0 * MS_PixelScale) * texel, 0);
        // lines and transparency are left out
        half w; half l;
        l = MS_Luma(n1.rgb); w = step(0.5, n1.a) * step(0.25, l); nearL += l * w; nearCount += w;
        l = MS_Luma(n2.rgb); w = step(0.5, n2.a) * step(0.25, l); nearL += l * w; nearCount += w;
        l = MS_Luma(f1.rgb); w = step(0.5, f1.a) * step(0.25, l); farL += l * w; farCount += w;
        l = MS_Luma(f2.rgb); w = step(0.5, f2.a) * step(0.25, l); farL += l * w; farCount += w;
    }
    half lift = (nearCount > 0 && farCount > 0) ? nearL / nearCount - farL / farCount : 0;
    half highlight = smoothstep(_HighlightThreshold, _HighlightThreshold + 0.015, lift) * (1 - shadow);
    highlight *= lerp(1, _HighlightOnWhite, isWhite);
    // optional: no highlights above a height of the frame (keeps the face clean)
    highlight *= smoothstep(_HighlightMaxV, _HighlightMaxV - 0.03, uv.y);
    // not where many drawn lines meet (faces) ...
    highlight *= 1 - smoothstep(_HighlightLineLimit, _HighlightLineLimit + 0.16, lineMass);
    // ... and not hugging the silhouette like a second white contour
    half edgeAlpha = 1;
    [unroll] for (int e = 0; e < 8; e++)
    {
        float a = e * 0.7854;
        edgeAlpha = min(edgeAlpha, MS_Alpha(uv + float2(cos(a), sin(a)) * max(_ContourWidth * 1.5, 3.0 * MS_PixelScale) * texel));
    }
    highlight *= smoothstep(0.3, 0.7, edgeAlpha);
    // graffiti spray: a few speckles only around the edge of each highlight
    half speck = step(MS_Hash(floor(texelPos / (1.5 * MS_PixelScale))), 0.15) * saturate(2.0 - MS_PixelScale) * smoothstep(_HighlightThreshold - 0.015, _HighlightThreshold, lift) * (1 - highlight) * (1 - shadow) * smoothstep(_HighlightMaxV, _HighlightMaxV - 0.03, uv.y) * smoothstep(0.3, 0.7, edgeAlpha) * (1 - smoothstep(_HighlightLineLimit, _HighlightLineLimit + 0.16, lineMass));
    color = lerp(color, half3(1, 1, 1), saturate(highlight + speck * 0.6) * _HighlightStrength);

    // drawn lines on top, never thinner than the minimum
    color = lerp(color, inkColor, ink);

    // strong outer contour from alpha
    half minAlpha = 1;
    [unroll] for (int i = 0; i < 8; i++)
    {
        float a = i * 0.7854;
        minAlpha = min(minAlpha, MS_Alpha(uv + float2(cos(a), sin(a)) * max(_ContourWidth, _MinLinePixels * MS_PixelScale) * texel));
    }
    half contour = 1 - smoothstep(0.3, 0.7, minAlpha);
    color = lerp(color, half3(0.04, 0.04, 0.05), contour);

    return color;
}

#endif
