using System;
using System.Collections.Generic;
using UnityEngine;

// Reads a Terrain the way the manga terrain shader draws it: height, normal, layer weights and ground color.
// Shared by GrassField and RockField. Terrain textures are copied through the GPU (they are not Read/Write):
// call Dispose when done.
public class TerrainSampler : IDisposable
{
    private readonly Terrain terrain;
    private readonly TerrainData data;
    private readonly TerrainLayer[] layers;
    private readonly float[,,] alphamaps;
    private readonly Vector3 origin, size;
    private readonly float textureSize = 1f, brightness = 1f;
    private readonly Dictionary<int, (Texture2D tex, Color average)> readable = new();

    public int LayerCount => layers.Length;

    public TerrainSampler(Terrain terrain)
    {
        this.terrain = terrain;
        data = terrain.terrainData;
        layers = data.terrainLayers;
        alphamaps = data.GetAlphamaps(0, 0, data.alphamapWidth, data.alphamapHeight);
        origin = terrain.GetPosition();
        size = data.size;

        // Same texture scale and brightness the terrain shader uses
        Material material = terrain.materialTemplate;
        if (material != null && material.HasProperty("_TextureSize")) textureSize = material.GetFloat("_TextureSize");
        if (material != null && material.HasProperty("_Brightness")) brightness = material.GetFloat("_Brightness");
    }

    // A point on the terrain under (x, z); false if outside it
    public bool TrySample(float x, float z, out Vector3 position, out Vector3 normal, out Vector2 uv)
    {
        uv = new Vector2((x - origin.x) / size.x, (z - origin.z) / size.z);
        position = default;
        normal = Vector3.up;
        if (uv.x < 0f || uv.x > 1f || uv.y < 0f || uv.y > 1f) return false;
        normal = data.GetInterpolatedNormal(uv.x, uv.y);
        position = new Vector3(x, terrain.SampleHeight(new Vector3(x, 0f, z)) + origin.y, z);
        return true;
    }

    public float LayerWeight(Vector2 uv, int layer)
    {
        if (layer < 0 || layer >= layers.Length) return 0f;
        (int ax, int az) = AlphamapIndex(uv);
        return alphamaps[az, ax, layer];
    }

    // First layer whose texture name has the given word (-1 if none)
    public int FindLayer(string word)
    {
        for (int i = 0; i < layers.Length; i++)
            if (layers[i] != null && layers[i].diffuseTexture != null && layers[i].diffuseTexture.name.ToLower().Contains(word.ToLower())) return i;
        return -1;
    }

    // Blend of the layers here. detail 0 = each layer's average color, 1 = the exact texel
    public Color GroundColor(Vector2 uv, float detail)
    {
        (int ax, int az) = AlphamapIndex(uv);
        Color sum = Color.black;
        float weight = 0f;
        for (int l = 0; l < layers.Length; l++)
        {
            float w = alphamaps[az, ax, l];
            TerrainLayer layer = layers[l];
            if (w <= 0.001f || layer == null || layer.diffuseTexture == null) continue;
            if (!readable.TryGetValue(l, out var source)) readable[l] = source = ReadableCopy(layer.diffuseTexture);

            float tu = (uv.x * size.x / layer.tileSize.x) / textureSize + layer.tileOffset.x / layer.tileSize.x;
            float tv = (uv.y * size.z / layer.tileSize.y) / textureSize + layer.tileOffset.y / layer.tileSize.y;
            sum += Color.Lerp(source.average, source.tex.GetPixelBilinear(tu, tv), detail) * w;
            weight += w;
        }
        return (weight > 0f ? sum / weight : Color.gray) * brightness;
    }

    public void Dispose()
    {
        foreach ((Texture2D tex, Color _) in readable.Values) UnityEngine.Object.DestroyImmediate(tex);
        readable.Clear();
    }

    private (int, int) AlphamapIndex(Vector2 uv) => (
        Mathf.Clamp(Mathf.RoundToInt(uv.x * (data.alphamapWidth - 1)), 0, data.alphamapWidth - 1),
        Mathf.Clamp(Mathf.RoundToInt(uv.y * (data.alphamapHeight - 1)), 0, data.alphamapHeight - 1));

    private static (Texture2D, Color) ReadableCopy(Texture source)
    {
        RenderTexture temporary = RenderTexture.GetTemporary(source.width, source.height, 0, RenderTextureFormat.ARGB32, RenderTextureReadWrite.sRGB);
        Graphics.Blit(source, temporary);
        RenderTexture previous = RenderTexture.active;
        RenderTexture.active = temporary;
        Texture2D copy = new(source.width, source.height, TextureFormat.RGBA32, false) { hideFlags = HideFlags.HideAndDontSave };
        copy.ReadPixels(new Rect(0, 0, source.width, source.height), 0, 0);
        copy.Apply();
        RenderTexture.active = previous;
        RenderTexture.ReleaseTemporary(temporary);

        Color[] pixels = copy.GetPixels();
        Color average = Color.black;
        int count = 0;
        for (int i = 0; i < pixels.Length; i += 7) { average += pixels[i]; count++; }
        return (copy, average / Mathf.Max(count, 1));
    }
}
