using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

// Low-poly rocks (prefabs or meshes) scattered over the terrain, tinted with the ground color under each one (TerrainSampler),
// drawn with GPU instancing (no GameObjects). Same seed, same rocks: generated when enabled, nothing saved in the scene.
[ExecuteAlways]
public class RockField : MonoBehaviour
{
    [Header("Ground")]
    [SerializeField] private Terrain terrain;
    [Tooltip("Terrain layers that get rocks (empty = all)")]
    [SerializeField] private List<int> onLayers = new();
    [SerializeField, Range(0f, 1f)] private float minLayerWeight = 0.5f;
    [Tooltip("Area centered on this object (meters)")]
    [SerializeField] private Vector2 areaSize = new(100f, 100f);
    [SerializeField] private float density = 0.03f;    // rocks per square meter
    [SerializeField, Range(0f, 1f)] private float minUpNormal = 0.6f;
    [SerializeField] private int seed = 1;

    [Header("Rocks")]
    [SerializeField] private Material rockMaterial;
    [Tooltip("Rock prefabs: every mesh inside, with its own position, rotation and scale (e.g. squashed in Y)")]
    [SerializeField] private List<GameObject> prefabs = new();
    [Tooltip("Plain meshes, used as they are")]
    [SerializeField] private List<Mesh> meshes = new();
    [SerializeField] private Vector2 scaleRange = new(0.4f, 1.2f);
    [Tooltip("How much of each rock is buried (fraction of its height)")]
    [SerializeField, Range(0f, 0.8f)] private float sink = 0.25f;
    [Tooltip("0 = upright, 1 = follows the slope")]
    [SerializeField, Range(0f, 1f)] private float alignToGround = 0.6f;
    [SerializeField] private float drawDistance = 80f;
    [SerializeField] private float cellSize = 16f;

    [Header("Color")]
    [Tooltip("0 = the ground's average color, 1 = the exact texel under the rock")]
    [SerializeField, Range(0f, 1f)] private float colorDetail = 0.2f;
    [SerializeField, Range(0.3f, 1.5f)] private float brightness = 0.85f;
    [SerializeField, Range(0f, 0.5f)] private float brightnessVariation = 0.15f;

    [Header("Debug")]
    [SerializeField] private int instanceCount;

    private class Cell
    {
        public Bounds bounds;
        public List<(Mesh mesh, Matrix4x4[] matrices, MaterialPropertyBlock block)> batches = new();
    }

    // One kind of rock: its meshes relative to the rock's root, and its size
    private class Variant
    {
        public List<(Mesh mesh, Matrix4x4 local)> pieces = new();
        public Bounds bounds;
    }

    private const int MaxBatch = 1023;
    private static readonly int GroundColorID = Shader.PropertyToID("_GroundColor");
    private static readonly Plane[] planes = new Plane[6];
    private readonly List<Cell> cells = new();
    private bool isDirty = true;

    private void OnEnable()
    {
        isDirty = true;
        RenderPipelineManager.beginCameraRendering += DrawForCamera;
#if UNITY_EDITOR
        if (!Application.isPlaying) UnityEditor.EditorApplication.QueuePlayerLoopUpdate();
#endif
    }
    private void OnDisable() => RenderPipelineManager.beginCameraRendering -= DrawForCamera;
    private void OnValidate()
    {
        isDirty = true;
#if UNITY_EDITOR
        if (!Application.isPlaying) UnityEditor.EditorApplication.QueuePlayerLoopUpdate();
#endif
    }

    [ContextMenu("Regenerate")]
    public void Regenerate() => isDirty = true;

    // Built outside rendering (it reads the terrain textures through the GPU)
    private void Update()
    {
        if (isDirty && rockMaterial != null && terrain != null) Generate();
    }

    private void DrawForCamera(ScriptableRenderContext context, Camera cam)
    {
        if (rockMaterial == null || cells.Count == 0) return;
        if (cam.cameraType == CameraType.Preview || cam.cameraType == CameraType.Reflection) return;

        GeometryUtility.CalculateFrustumPlanes(cam, planes);
        Vector3 camPos = cam.transform.position;
        RenderParams renderParams = new(rockMaterial)
        {
            camera = cam,
            layer = gameObject.layer,
            shadowCastingMode = ShadowCastingMode.On,
            receiveShadows = true,
        };

        foreach (Cell cell in cells)
        {
            if (cell.bounds.SqrDistance(camPos) > drawDistance * drawDistance) continue;
            if (!GeometryUtility.TestPlanesAABB(planes, cell.bounds)) continue;
            renderParams.worldBounds = cell.bounds;
            foreach (var batch in cell.batches)
            {
                renderParams.matProps = batch.block;
                Graphics.RenderMeshInstanced(renderParams, batch.mesh, 0, batch.matrices);
            }
        }
    }

    private void Generate()
    {
        isDirty = false;
        cells.Clear();
        instanceCount = 0;
        List<Variant> variants = BuildVariants();
        if (variants.Count == 0) return;

        using TerrainSampler sampler = new(terrain);
        bool linear = QualitySettings.activeColorSpace == ColorSpace.Linear;
        var random = new System.Random(seed);
        Vector3 center = transform.position;
        int attempts = Mathf.RoundToInt(areaSize.x * areaSize.y * density);

        // cell -> (variant, piece) -> instances
        var cellData = new Dictionary<Vector2Int, Dictionary<(int, int), (List<Matrix4x4> matrices, List<Vector4> colors)>>();
        var cellBounds = new Dictionary<Vector2Int, Bounds>();

        for (int i = 0; i < attempts; i++)
        {
            float x = center.x + ((float)random.NextDouble() - 0.5f) * areaSize.x;
            float z = center.z + ((float)random.NextDouble() - 0.5f) * areaSize.y;
            int variantIndex = random.Next(variants.Count);
            float scaleRoll = (float)random.NextDouble(), yaw = (float)random.NextDouble() * 360f, tone = (float)random.NextDouble() * 2f - 1f;
            if (!sampler.TrySample(x, z, out Vector3 position, out Vector3 normal, out Vector2 uv)) continue;
            if (normal.y < minUpNormal || !OnAllowedLayer(sampler, uv)) continue;

            Variant variant = variants[variantIndex];
            float scale = Mathf.Lerp(scaleRange.x, scaleRange.y, scaleRoll);
            Quaternion rotation = Quaternion.FromToRotation(Vector3.up, Vector3.Slerp(Vector3.up, normal, alignToGround)) * Quaternion.Euler(0f, yaw, 0f);
            position -= rotation * Vector3.up * (variant.bounds.min.y + variant.bounds.size.y * sink) * scale;
            Matrix4x4 matrix = Matrix4x4.TRS(position, rotation, Vector3.one * scale);

            Color color = sampler.GroundColor(uv, colorDetail) * brightness * (1f + tone * brightnessVariation);
            color.a = 1f;

            Vector2Int key = new(Mathf.FloorToInt(x / cellSize), Mathf.FloorToInt(z / cellSize));
            if (!cellData.TryGetValue(key, out var perMesh)) cellData[key] = perMesh = new();
            for (int p = 0; p < variant.pieces.Count; p++)
            {
                if (!perMesh.TryGetValue((variantIndex, p), out var list)) perMesh[(variantIndex, p)] = list = (new List<Matrix4x4>(), new List<Vector4>());
                list.matrices.Add(matrix * variant.pieces[p].local);
                list.colors.Add(linear ? color.linear : color);
            }

            Bounds rockBounds = new(matrix.MultiplyPoint3x4(variant.bounds.center), variant.bounds.size * scale * 1.5f);
            if (cellBounds.TryGetValue(key, out Bounds bounds)) { bounds.Encapsulate(rockBounds); cellBounds[key] = bounds; }
            else cellBounds[key] = rockBounds;
            instanceCount++;
        }

        foreach (var pair in cellData)
        {
            Cell cell = new() { bounds = cellBounds[pair.Key] };
            foreach (var meshPair in pair.Value)
            {
                var (matrices, colors) = meshPair.Value;
                for (int i = 0; i < matrices.Count; i += MaxBatch)
                {
                    int count = Mathf.Min(MaxBatch, matrices.Count - i);
                    MaterialPropertyBlock block = new();
                    block.SetVectorArray(GroundColorID, colors.GetRange(i, count));
                    (int v, int p) = meshPair.Key;
                    cell.batches.Add((variants[v].pieces[p].mesh, matrices.GetRange(i, count).ToArray(), block));
                }
            }
            cells.Add(cell);
        }
    }

    private List<Variant> BuildVariants()
    {
        var variants = new List<Variant>();
        foreach (GameObject prefab in prefabs)
        {
            if (prefab == null) continue;
            Transform root = prefab.transform;
            // root scale and rotation count (a prefab squashed in Y stays squashed), its position doesn't
            Matrix4x4 rootSpace = Matrix4x4.TRS(Vector3.zero, root.localRotation, root.localScale) * root.worldToLocalMatrix;
            Variant variant = new();
            foreach (MeshFilter filter in prefab.GetComponentsInChildren<MeshFilter>(true))
                if (filter.sharedMesh != null) variant.pieces.Add((filter.sharedMesh, rootSpace * filter.transform.localToWorldMatrix));
            AddVariant(variants, variant);
        }
        foreach (Mesh mesh in meshes)
        {
            if (mesh == null) continue;
            Variant variant = new();
            variant.pieces.Add((mesh, Matrix4x4.identity));
            AddVariant(variants, variant);
        }
        return variants;
    }

    private static void AddVariant(List<Variant> variants, Variant variant)
    {
        if (variant.pieces.Count == 0) return;
        bool first = true;
        foreach ((Mesh mesh, Matrix4x4 local) in variant.pieces)
        {
            Bounds b = mesh.bounds;
            for (int c = 0; c < 8; c++)
            {
                Vector3 corner = local.MultiplyPoint3x4(b.center + Vector3.Scale(b.extents, new Vector3((c & 1) == 0 ? -1 : 1, (c & 2) == 0 ? -1 : 1, (c & 4) == 0 ? -1 : 1)));
                if (first) { variant.bounds = new Bounds(corner, Vector3.zero); first = false; }
                else variant.bounds.Encapsulate(corner);
            }
        }
        variants.Add(variant);
    }

    private bool OnAllowedLayer(TerrainSampler sampler, Vector2 uv)
    {
        if (onLayers.Count == 0) return true;
        foreach (int layer in onLayers)
            if (sampler.LayerWeight(uv, layer) >= minLayerWeight) return true;
        return false;
    }

#if UNITY_EDITOR
    private void OnDrawGizmosSelected()
    {
        Gizmos.color = new Color(0.7f, 0.6f, 0.5f, 0.6f);
        Gizmos.DrawWireCube(transform.position, new Vector3(areaSize.x, 2f, areaSize.y));
    }
#endif
}
