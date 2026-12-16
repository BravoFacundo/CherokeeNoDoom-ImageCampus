using System.Collections.Generic;
using UnityEngine;
using UnityEngine.Rendering;

// Dense grass cards over the terrain's grass layer, drawn with GPU instancing (no GameObjects).
// Ported from Memetica's GrassField: here the ground is a Terrain, and the cards are generated when enabled
// (same seed, same grass) instead of being painted and saved in the scene.
// Each card takes the terrain color and normal under it (TerrainSampler), so its root matches the ground.
[ExecuteAlways]
public class GrassField : MonoBehaviour
{
    [Header("Ground")]
    [SerializeField] private Terrain terrain;
    [Tooltip("Terrain layer that gets grass (-1 = the first layer whose texture name has the Layer Keyword)")]
    [SerializeField] private int grassLayer = -1;
    [SerializeField] private string layerKeyword = "grass";
    [SerializeField, Range(0f, 1f)] private float minLayerWeight = 0.5f;
    [Tooltip("Area centered on this object (meters)")]
    [SerializeField] private Vector2 areaSize = new(100f, 100f);
    [SerializeField] private float density = 4f;    // cards per square meter
    [SerializeField, Range(0f, 1f)] private float minUpNormal = 0.7f;
    [SerializeField] private int seed = 1;

    [Header("Cards")]
    [SerializeField] private Material grassMaterial;
    [SerializeField] private float bladeWidth = 0.6f, bladeHeight = 0.45f;
    [SerializeField] private Vector2 scaleRange = new(0.7f, 1.3f);
    [SerializeField] private float shrinkStart = 30f, shrinkEnd = 45f;    // grass shrinks to nothing between these camera distances
    [SerializeField] private float thinDistance = 25f;                    // farther than this, only part of the grass is drawn
    [SerializeField, Range(0.1f, 1f)] private float farDensity = 0.5f;
    [SerializeField] private float cellSize = 8f;

    [Header("Interaction")]
    [SerializeField] private float playerRadius = 0.8f;

    [Header("Debug")]
    [SerializeField] private int instanceCount;

    private class Cell
    {
        public Bounds bounds;
        public List<Matrix4x4[]> batches = new();
        public List<MaterialPropertyBlock> blocks = new();
    }

    private const int MaxBatch = 1023;
    private static readonly int GroundColorID = Shader.PropertyToID("_GroundColor");
    private static readonly int GroundNormalID = Shader.PropertyToID("_GroundNormal");
    private static readonly int FadeStartID = Shader.PropertyToID("_FadeStart");
    private static readonly int FadeEndID = Shader.PropertyToID("_FadeEnd");
    private static readonly int InteractorID = Shader.PropertyToID("_GrassInteractor");
    private static readonly Plane[] planes = new Plane[6];
    private static Mesh cardMesh;

    private readonly List<Cell> cells = new();
    private bool isDirty = true;
    private Transform player;

    private void OnEnable()
    {
        isDirty = true;
        RenderPipelineManager.beginCameraRendering += DrawForCamera;
#if UNITY_EDITOR
        if (!Application.isPlaying) UnityEditor.EditorApplication.QueuePlayerLoopUpdate();
#endif
    }

    // Built outside rendering (it reads the terrain textures through the GPU)
    private void Update()
    {
        if (isDirty && grassMaterial != null && terrain != null) Generate();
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

    //-------------------------------------------------------------------------------------------------------------------

    private void DrawForCamera(ScriptableRenderContext context, Camera cam)
    {
        if (grassMaterial == null || terrain == null) return;
        if (cam.cameraType == CameraType.Preview || cam.cameraType == CameraType.Reflection) return;
        if (cells.Count == 0) return;
        if (cardMesh == null) cardMesh = CreateCardMesh();
        UpdateInteractor();

        GeometryUtility.CalculateFrustumPlanes(cam, planes);
        Vector3 camPos = cam.transform.position;
        RenderParams renderParams = new(grassMaterial)
        {
            camera = cam,
            layer = gameObject.layer,
            shadowCastingMode = ShadowCastingMode.Off,
            receiveShadows = true,
        };

        foreach (Cell cell in cells)
        {
            float sqrDistance = cell.bounds.SqrDistance(camPos);
            if (sqrDistance > shrinkEnd * shrinkEnd) continue;
            if (!GeometryUtility.TestPlanesAABB(planes, cell.bounds)) continue;

            // Cards were placed in random order, so drawing only the first part thins the cell evenly
            float drawDensity = sqrDistance > thinDistance * thinDistance ? farDensity : 1f;
            renderParams.worldBounds = cell.bounds;
            for (int i = 0; i < cell.batches.Count; i++)
            {
                renderParams.matProps = cell.blocks[i];
                Graphics.RenderMeshInstanced(renderParams, cardMesh, 0, cell.batches[i], Mathf.CeilToInt(cell.batches[i].Length * drawDensity));
            }
        }
    }

    private void UpdateInteractor()
    {
        if (!Application.isPlaying) { Shader.SetGlobalVector(InteractorID, Vector4.zero); return; }
        if (player == null)
        {
            GameObject found = GameObject.FindGameObjectWithTag("Player");
            if (found != null) player = found.transform;
        }
        Vector3 p = player != null ? player.position : Vector3.zero;
        Shader.SetGlobalVector(InteractorID, new Vector4(p.x, p.y, p.z, player != null ? playerRadius : 0f));
    }

    //-------------------------------------------------------------------------------------------------------------------

    private void Generate()
    {
        isDirty = false;
        cells.Clear();
        instanceCount = 0;

        using TerrainSampler sampler = new(terrain);
        int layer = grassLayer >= 0 ? grassLayer : sampler.FindLayer(layerKeyword);
        if (layer < 0 || layer >= sampler.LayerCount) { Debug.LogWarning($"[Grass] {name}: no terrain layer with '{layerKeyword}' found", this); return; }

        bool linear = QualitySettings.activeColorSpace == ColorSpace.Linear;
        var random = new System.Random(seed);
        Vector3 center = transform.position;
        int attempts = Mathf.RoundToInt(areaSize.x * areaSize.y * density);
        Vector3 cardSize = new(bladeWidth, bladeHeight, bladeWidth);

        var cellMatrices = new Dictionary<Vector2Int, List<Matrix4x4>>();
        var cellColors = new Dictionary<Vector2Int, List<Vector4>>();
        var cellNormals = new Dictionary<Vector2Int, List<Vector4>>();
        var cellBounds = new Dictionary<Vector2Int, Bounds>();

        for (int i = 0; i < attempts; i++)
        {
            float x = center.x + ((float)random.NextDouble() - 0.5f) * areaSize.x;
            float z = center.z + ((float)random.NextDouble() - 0.5f) * areaSize.y;
            float keepRoll = (float)random.NextDouble(), scaleRoll = (float)random.NextDouble(), yaw = (float)random.NextDouble() * 360f;
            if (!sampler.TrySample(x, z, out Vector3 position, out Vector3 normal, out Vector2 uv)) continue;

            // Fewer and shorter cards where the grass layer fades into another one
            float edge = Mathf.InverseLerp(minLayerWeight, Mathf.Min(1f, minLayerWeight + 0.3f), sampler.LayerWeight(uv, layer));
            if (keepRoll > edge || normal.y < minUpNormal) continue;

            Color color = sampler.GroundColor(uv, 0.75f);
            float scale = Mathf.Lerp(scaleRange.x, scaleRange.y, scaleRoll) * Mathf.Lerp(0.5f, 1f, edge);

            Vector2Int key = new(Mathf.FloorToInt(x / cellSize), Mathf.FloorToInt(z / cellSize));
            if (!cellMatrices.ContainsKey(key))
            {
                cellMatrices[key] = new List<Matrix4x4>();
                cellColors[key] = new List<Vector4>();
                cellNormals[key] = new List<Vector4>();
                cellBounds[key] = new Bounds(position, cardSize * 2f);
            }
            cellMatrices[key].Add(Matrix4x4.TRS(position, Quaternion.Euler(0f, yaw, 0f), cardSize * scale));
            cellColors[key].Add(linear ? color.linear : color);
            cellNormals[key].Add(normal);
            Bounds bounds = cellBounds[key];
            bounds.Encapsulate(new Bounds(position + Vector3.up * bladeHeight * 0.5f, cardSize * 2f));
            cellBounds[key] = bounds;
            instanceCount++;
        }

        foreach (var pair in cellMatrices)
        {
            Cell cell = new() { bounds = cellBounds[pair.Key] };
            for (int i = 0; i < pair.Value.Count; i += MaxBatch)
            {
                int count = Mathf.Min(MaxBatch, pair.Value.Count - i);
                cell.batches.Add(pair.Value.GetRange(i, count).ToArray());
                MaterialPropertyBlock block = new();
                block.SetFloat(FadeStartID, shrinkStart);
                block.SetFloat(FadeEndID, shrinkEnd);
                block.SetVectorArray(GroundColorID, cellColors[pair.Key].GetRange(i, count));
                block.SetVectorArray(GroundNormalID, cellNormals[pair.Key].GetRange(i, count));
                cell.blocks.Add(block);
            }
            cells.Add(cell);
        }
    }

    // Three quads crossed like a star; base at y = 0, tip at y = 1
    private static Mesh CreateCardMesh()
    {
        var vertices = new List<Vector3>();
        var meshNormals = new List<Vector3>();
        var uvs = new List<Vector2>();
        var triangles = new List<int>();
        for (int i = 0; i < 3; i++)
        {
            Quaternion rotation = Quaternion.Euler(0f, i * 60f, 0f);
            int start = vertices.Count;
            vertices.Add(rotation * new Vector3(-0.5f, 0f, 0f));
            vertices.Add(rotation * new Vector3(0.5f, 0f, 0f));
            vertices.Add(rotation * new Vector3(-0.5f, 1f, 0f));
            vertices.Add(rotation * new Vector3(0.5f, 1f, 0f));
            meshNormals.AddRange(new[] { Vector3.up, Vector3.up, Vector3.up, Vector3.up });
            uvs.AddRange(new[] { new Vector2(0, 0), new Vector2(1, 0), new Vector2(0, 1), new Vector2(1, 1) });
            triangles.AddRange(new[] { start, start + 2, start + 1, start + 1, start + 2, start + 3 });
        }
        Mesh mesh = new() { name = "GrassCard", hideFlags = HideFlags.HideAndDontSave };
        mesh.SetVertices(vertices);
        mesh.SetNormals(meshNormals);
        mesh.SetUVs(0, uvs);
        mesh.SetTriangles(triangles, 0);
        mesh.RecalculateBounds();
        return mesh;
    }

#if UNITY_EDITOR
    private void OnDrawGizmosSelected()
    {
        Gizmos.color = new Color(0.4f, 1f, 0.3f, 0.6f);
        Gizmos.DrawWireCube(transform.position, new Vector3(areaSize.x, 2f, areaSize.y));
    }
#endif
}
