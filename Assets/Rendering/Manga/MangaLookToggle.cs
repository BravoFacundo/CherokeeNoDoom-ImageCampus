using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering.Universal;
using UnityEngine.UI;

// Debug tool: press the key to compare the manga look with the original look.
// Only swaps materials on renderers (reverted when Play stops), never edits assets.
public class MangaLookToggle : MonoBehaviour
{
    [Header("Input")]
    [SerializeField] KeyCode toggleKey = KeyCode.F1;
    [SerializeField] bool mangaLookOnStart = true;

    [Header("Manga")]
    [SerializeField] ScriptableRendererFeature inkFeature;

    [Header("Original Look")]
    [SerializeField] Shader originalLitShader;
    [SerializeField] Material originalSpriteMaterial;
    [SerializeField] Material originalTerrainMaterial;

    readonly Dictionary<Material, Material> originalCopies = new();
    readonly Dictionary<Renderer, Material[]> mangaMaterials = new();
    readonly Dictionary<Terrain, Material> mangaTerrainMaterials = new();
    readonly Dictionary<Graphic, Material> mangaUIMaterials = new();

    bool mangaLook = true;
    float rescanTimer;

    void Start()
    {
        if (!mangaLookOnStart) SetMangaLook(false);
    }

    void Update()
    {
        if (Input.GetKeyDown(toggleKey)) SetMangaLook(!mangaLook);

        // Enemies spawned while the original look is active also get swapped
        if (!mangaLook && (rescanTimer -= Time.unscaledDeltaTime) <= 0f)
        {
            rescanTimer = 0.5f;
            ApplyOriginalLook();
        }
    }

    void OnDisable()
    {
        // The feature lives in an asset: always leave it enabled
        if (inkFeature != null) inkFeature.SetActive(true);
    }

    void SetMangaLook(bool enabled)
    {
        mangaLook = enabled;
        if (inkFeature != null) inkFeature.SetActive(enabled);

        if (enabled) RestoreMangaLook();
        else ApplyOriginalLook();

        Debug.Log($"[MangaLookToggle] Manga look: {(enabled ? "ON" : "OFF")}");
    }

    void ApplyOriginalLook()
    {
        foreach (var renderer in FindObjectsOfType<Renderer>())
        {
            if (mangaMaterials.ContainsKey(renderer)) continue;

            var materials = renderer.sharedMaterials;
            var swapped = new Material[materials.Length];
            bool changed = false;

            for (int i = 0; i < materials.Length; i++)
            {
                swapped[i] = GetOriginal(materials[i], renderer is SpriteRenderer);
                changed |= swapped[i] != materials[i];
            }

            if (!changed) continue;
            mangaMaterials[renderer] = materials;
            renderer.sharedMaterials = swapped;
        }

        foreach (var terrain in FindObjectsOfType<Terrain>())
        {
            if (mangaTerrainMaterials.ContainsKey(terrain) || originalTerrainMaterial == null) continue;
            mangaTerrainMaterials[terrain] = terrain.materialTemplate;
            terrain.materialTemplate = originalTerrainMaterial;
        }

        foreach (var graphic in FindObjectsOfType<Graphic>())
        {
            if (mangaUIMaterials.ContainsKey(graphic) || !IsManga(graphic.material)) continue;
            mangaUIMaterials[graphic] = graphic.material;
            graphic.material = null;
        }
    }

    void RestoreMangaLook()
    {
        foreach (var pair in mangaMaterials)
            if (pair.Key != null) pair.Key.sharedMaterials = pair.Value;
        foreach (var pair in mangaTerrainMaterials)
            if (pair.Key != null) pair.Key.materialTemplate = pair.Value;
        foreach (var pair in mangaUIMaterials)
            if (pair.Key != null) pair.Key.material = pair.Value;

        mangaMaterials.Clear();
        mangaTerrainMaterials.Clear();
        mangaUIMaterials.Clear();
    }

    Material GetOriginal(Material material, bool isSprite)
    {
        if (!IsManga(material)) return material;
        if (isSprite) return originalSpriteMaterial != null ? originalSpriteMaterial : material;
        if (originalLitShader == null) return material;

        // Runtime copy with the original shader: same textures and colors, asset untouched
        if (!originalCopies.TryGetValue(material, out var copy))
        {
            copy = new Material(material) { shader = originalLitShader, name = material.name + " (Original)" };
            originalCopies[material] = copy;
        }
        return copy;
    }

    static bool IsManga(Material material)
    {
        return material != null && material.shader != null && material.shader.name.StartsWith("Manga/");
    }
}
