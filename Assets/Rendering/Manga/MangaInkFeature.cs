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

        [Header("Crease Edges")]
        [Tooltip("Minimum angle between faces to draw a line. Higher hides low poly facets")]
        [Range(10f, 120f)] public float creaseAngle = 60f;
        [Tooltip("Inner edges are a darker version of the surface color (1 = invisible, 0 = black)")]
        [Range(0f, 1f)] public float creaseDarken = 0.55f;

        [Header("Tone")]
        [Tooltip("How much colors are flattened into luminance steps")]
        [Range(0f, 1f)] public float toneStrength = 0f;
        [Range(2, 6)] public int toneSteps = 3;

        [Header("Halftone")]
        [Tooltip("Luminance below which dots start to appear")]
        [Range(0f, 1f)] public float halftoneStart = 0.35f;
        [Tooltip("Dot cell size in screen pixels")]
        [Range(2f, 16f)] public float halftoneSize = 5f;
        [Tooltip("Color multiplier inside the dots")]
        [Range(0f, 1f)] public float halftoneDarken = 1f;

        [Header("Detail Lines")]
        [Tooltip("Luminance contrast needed to draw a line inside textures and sprites")]
        [Range(0.01f, 1f)] public float detailThreshold = 0.3f;
        [Range(0f, 1f)] public float detailStrength = 0f;

        [Header("Lighting")]
        [Tooltip("0: lit areas keep the exact texture color. 1: tinted by the sun color")]
        [Range(0f, 1f)] public float lightColorInfluence = 0.2f;
        [Tooltip("Sky ambient light added to every surface (URP/Lit uses 1)")]
        [Range(0f, 2f)] public float ambientStrength = 1f;

        [Header("Distance Fade")]
        public float fadeStart = 40f;
        public float fadeEnd = 120f;
    }

    [Header("References")]
    [SerializeField] Shader inkShader;

    [Header("Settings")]
    [SerializeField] Settings settings = new();

    static readonly int GlobalInkColorId = Shader.PropertyToID("_MangaInkColor");
    static readonly int GlobalInkThicknessId = Shader.PropertyToID("_MangaInkThickness");
    static readonly int GlobalLightColorInfluenceId = Shader.PropertyToID("_MangaLightColorInfluence");
    static readonly int GlobalAmbientStrengthId = Shader.PropertyToID("_MangaAmbientStrength");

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

        // Shared with sprite and UI shaders so every outline matches
        Shader.SetGlobalColor(GlobalInkColorId, settings.inkColor);
        Shader.SetGlobalFloat(GlobalInkThicknessId, settings.thickness);
        Shader.SetGlobalFloat(GlobalLightColorInfluenceId, settings.lightColorInfluence);
        Shader.SetGlobalFloat(GlobalAmbientStrengthId, settings.ambientStrength);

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
        static readonly int CreaseCosId = Shader.PropertyToID("_CreaseCos");
        static readonly int CreaseDarkenId = Shader.PropertyToID("_CreaseDarken");
        static readonly int FadeParamsId = Shader.PropertyToID("_FadeParams");
        static readonly int ToneParamsId = Shader.PropertyToID("_ToneParams");
        static readonly int HalftoneParamsId = Shader.PropertyToID("_HalftoneParams");
        static readonly int DetailParamsId = Shader.PropertyToID("_DetailParams");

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
            material.SetFloat(CreaseCosId, Mathf.Cos(settings.creaseAngle * Mathf.Deg2Rad));
            material.SetFloat(CreaseDarkenId, settings.creaseDarken);
            material.SetVector(ToneParamsId, new Vector4(settings.toneStrength, settings.toneSteps));
            material.SetVector(HalftoneParamsId, new Vector4(settings.halftoneStart, settings.halftoneSize, settings.halftoneDarken));
            material.SetVector(DetailParamsId, new Vector4(settings.detailThreshold, settings.detailStrength));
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
