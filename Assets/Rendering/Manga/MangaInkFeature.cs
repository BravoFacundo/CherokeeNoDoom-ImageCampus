using UnityEngine;
using UnityEngine.Rendering;
using UnityEngine.Rendering.Universal;

// Fullscreen ink lines from scene depth and normals (manga look).
// Runs before transparents, so billboard sprites are drawn on top of the lines.
public class MangaInkFeature : ScriptableRendererFeature
{
    [System.Serializable]
    public class Settings
    {
        [Header("Ink")]
        public Color inkColor = Color.black;
        [Range(0.5f, 4f)] public float thickness = 1f;

        [Header("Depth Edges")]
        [Tooltip("Relative depth jump needed to draw a line (silhouettes)")]
        [Range(0.001f, 0.5f)] public float depthThreshold = 0.05f;

        [Header("Normal Edges")]
        [Tooltip("Normal difference needed to draw a line (creases)")]
        [Range(0.01f, 2f)] public float normalThreshold = 0.5f;

        [Header("Distance Fade")]
        public float fadeStart = 40f;
        public float fadeEnd = 120f;
    }

    [Header("References")]
    [SerializeField] Shader inkShader;

    [Header("Settings")]
    [SerializeField] Settings settings = new();

    Material material;
    MangaInkPass pass;

    public override void Create()
    {
        pass = new MangaInkPass { renderPassEvent = RenderPassEvent.BeforeRenderingTransparents };
    }

    public override void AddRenderPasses(ScriptableRenderer renderer, ref RenderingData renderingData)
    {
        if (inkShader == null) return;
        var cameraType = renderingData.cameraData.cameraType;
        if (cameraType == CameraType.Preview || cameraType == CameraType.Reflection) return;

        if (material == null) material = CoreUtils.CreateEngineMaterial(inkShader);

        pass.Setup(material, settings);
        pass.ConfigureInput(ScriptableRenderPassInput.Depth | ScriptableRenderPassInput.Normal);
        renderer.EnqueuePass(pass);
    }

    public override void SetupRenderPasses(ScriptableRenderer renderer, in RenderingData renderingData)
    {
        pass.SetTarget(renderer.cameraColorTargetHandle);
    }

    protected override void Dispose(bool disposing)
    {
        pass?.Dispose();
        CoreUtils.Destroy(material);
    }

    class MangaInkPass : ScriptableRenderPass
    {
        static readonly int InkColorId = Shader.PropertyToID("_InkColor");
        static readonly int ThicknessId = Shader.PropertyToID("_Thickness");
        static readonly int DepthThresholdId = Shader.PropertyToID("_DepthThreshold");
        static readonly int NormalThresholdId = Shader.PropertyToID("_NormalThreshold");
        static readonly int FadeParamsId = Shader.PropertyToID("_FadeParams");

        readonly ProfilingSampler sampler = new("MangaInk");
        Material material;
        Settings settings;
        RTHandle cameraColor;
        RTHandle tempColor;

        public void Setup(Material material, Settings settings)
        {
            this.material = material;
            this.settings = settings;
        }

        public void SetTarget(RTHandle cameraColor) => this.cameraColor = cameraColor;

        public override void OnCameraSetup(CommandBuffer cmd, ref RenderingData renderingData)
        {
            var desc = renderingData.cameraData.cameraTargetDescriptor;
            desc.depthBufferBits = 0;
            desc.msaaSamples = 1;
            RenderingUtils.ReAllocateIfNeeded(ref tempColor, desc, name: "_MangaInkTemp");
            ConfigureTarget(cameraColor);
        }

        public override void Execute(ScriptableRenderContext context, ref RenderingData renderingData)
        {
            if (material == null || cameraColor == null) return;

            material.SetColor(InkColorId, settings.inkColor);
            material.SetFloat(ThicknessId, settings.thickness);
            material.SetFloat(DepthThresholdId, settings.depthThreshold);
            material.SetFloat(NormalThresholdId, settings.normalThreshold);
            material.SetVector(FadeParamsId, new Vector4(settings.fadeStart, Mathf.Max(settings.fadeEnd, settings.fadeStart + 0.01f)));

            var cmd = CommandBufferPool.Get();
            using (new ProfilingScope(cmd, sampler))
            {
                Blitter.BlitCameraTexture(cmd, cameraColor, tempColor);
                Blitter.BlitCameraTexture(cmd, tempColor, cameraColor, material, 0);
            }
            context.ExecuteCommandBuffer(cmd);
            CommandBufferPool.Release(cmd);
        }

        public void Dispose() => tempColor?.Release();
    }
}
