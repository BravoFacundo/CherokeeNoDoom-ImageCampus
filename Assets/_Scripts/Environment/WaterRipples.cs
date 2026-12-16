using System.Collections.Generic;
using UnityEngine;

// On the water plane: the player and enemies inside the water get foam around them, leave a trail of
// expanding rings while they move and throw droplets (all drawn by Manga/Water and Manga/Splash).
public class WaterRipples : MonoBehaviour
{
    [Header("Who counts as in the water")]
    [SerializeField] private float depthBelow = 2f;       // how far under the surface something still counts
    [SerializeField] private float heightAbove = 0.5f;    // and above it (feet just touching)
    [SerializeField] private float rescanInterval = 1f;   // how often it looks for new enemies

    [Header("Trail")]
    [SerializeField] private float trailInterval = 0.5f;  // one ring every this many seconds while moving
    [SerializeField] private float minSpeed = 0.5f;       // slower than this, no trail or droplets
    [SerializeField] private float contactRadius = 1f;    // scale of the foam ring around each one (shader radius x this)

    [Header("Droplets")]
    [SerializeField] private Material splashMaterial;
    [SerializeField] private int enterBurst = 20;
    [SerializeField] private float dropletsPerMeter = 8f;
    [SerializeField] private float churnPerSecond = 10f;   // droplets while standing in the water
    [SerializeField] private Vector2 dropletSize = new(0.06f, 0.16f);
    [SerializeField] private Vector2 dropletSpeed = new(1f, 2.5f);

    private const int MaxRipples = 32, MaxContacts = 8;
    private static readonly int RipplesID = Shader.PropertyToID("_WaterRipples");
    private static readonly int ContactsID = Shader.PropertyToID("_WaterContacts");
    private readonly Vector4[] ripples = new Vector4[MaxRipples];
    private readonly Vector4[] contacts = new Vector4[MaxContacts];
    private int nextRipple;

    private class Tracked
    {
        public Transform target;
        public bool wasInside;
        public float lastRipple;
        public Vector3 lastPosition;
        public float dropletDebt;
    }

    private readonly List<Tracked> tracked = new();
    private Bounds area;
    private float nextScan;
    private ParticleSystem droplets;

    private void OnEnable()
    {
        Renderer waterRenderer = GetComponent<Renderer>();
        area = waterRenderer != null ? waterRenderer.bounds : new Bounds(transform.position, Vector3.one * 10f);
        System.Array.Clear(ripples, 0, ripples.Length);
        System.Array.Clear(contacts, 0, contacts.Length);
        Shader.SetGlobalVectorArray(RipplesID, ripples);
        Shader.SetGlobalVectorArray(ContactsID, contacts);
        if (droplets == null && splashMaterial != null) droplets = CreateDroplets();
    }

    private void OnDisable()
    {
        System.Array.Clear(contacts, 0, contacts.Length);
        Shader.SetGlobalVectorArray(ContactsID, contacts);
    }

    private void Update()
    {
        if (Time.time >= nextScan) Rescan();

        float surface = transform.position.y;
        int contactCount = 0;
        System.Array.Clear(contacts, 0, contacts.Length);

        foreach (Tracked item in tracked)
        {
            if (item.target == null || !item.target.gameObject.activeInHierarchy) continue;
            Vector3 p = item.target.position;
            bool inside = p.x > area.min.x && p.x < area.max.x && p.z > area.min.z && p.z < area.max.z
                          && p.y > surface - depthBelow && p.y < surface + heightAbove;

            Vector3 moved = p - item.lastPosition;
            moved.y = 0f;
            float speed = moved.magnitude / Mathf.Max(Time.deltaTime, 1e-4f);
            item.lastPosition = p;
            Vector3 atSurface = new(p.x, surface, p.z);

            if (inside)
            {
                if (contactCount < MaxContacts) contacts[contactCount++] = new Vector4(p.x, p.z, contactRadius, 1f);

                if (!item.wasInside)
                {
                    AddRipple(atSurface, 1f);
                    Splash(atSurface, enterBurst, moved.normalized);
                    item.lastRipple = Time.time;
                }
                else if (speed > minSpeed)
                {
                    if (Time.time - item.lastRipple > trailInterval)
                    {
                        AddRipple(atSurface, 0.45f);
                        item.lastRipple = Time.time;
                    }
                    item.dropletDebt += moved.magnitude * dropletsPerMeter;
                }
                // always some churn, more when moving
                item.dropletDebt += churnPerSecond * Time.deltaTime;
                int count = Mathf.FloorToInt(item.dropletDebt);
                if (count > 0) { Splash(atSurface, count, moved.normalized); item.dropletDebt -= count; }
            }
            item.wasInside = inside;
        }
        Shader.SetGlobalVectorArray(RipplesID, ripples);
        Shader.SetGlobalVectorArray(ContactsID, contacts);
    }

    public void AddRipple(Vector3 position, float strength = 1f)
    {
        ripples[nextRipple] = new Vector4(position.x, position.z, Time.timeSinceLevelLoad, strength);
        nextRipple = (nextRipple + 1) % MaxRipples;
    }

    public void Splash(Vector3 position, int count, Vector3 forward = default)
    {
        if (droplets == null) return;
        var emit = new ParticleSystem.EmitParams();
        for (int i = 0; i < count; i++)
        {
            Vector2 side = Random.insideUnitCircle * 0.3f;
            emit.position = position + new Vector3(side.x, 0.02f, side.y);
            Vector3 outward = new Vector3(side.x, 0f, side.y).normalized * Random.Range(0.3f, 1f) + forward * 0.5f;
            emit.velocity = outward + Vector3.up * Random.Range(dropletSpeed.x, dropletSpeed.y);
            emit.startSize = Random.Range(dropletSize.x, dropletSize.y);
            emit.startLifetime = Random.Range(0.4f, 0.7f);
            emit.startColor = Color.white;
            droplets.Emit(emit, 1);
        }
    }

    private ParticleSystem CreateDroplets()
    {
        GameObject holder = new("WaterDroplets") { hideFlags = HideFlags.DontSave };
        holder.transform.SetParent(transform, false);
        ParticleSystem system = holder.AddComponent<ParticleSystem>();
        system.Stop(true, ParticleSystemStopBehavior.StopEmittingAndClear);

        var main = system.main;
        main.loop = false;
        main.playOnAwake = false;
        main.simulationSpace = ParticleSystemSimulationSpace.World;
        main.gravityModifier = 1f;
        main.maxParticles = 400;
        var emission = system.emission;
        emission.enabled = false;
        var shape = system.shape;
        shape.enabled = false;
        var size = system.sizeOverLifetime;
        size.enabled = true;
        size.size = new ParticleSystem.MinMaxCurve(1f, AnimationCurve.Linear(0f, 1f, 1f, 0.3f));

        ParticleSystemRenderer particleRenderer = holder.GetComponent<ParticleSystemRenderer>();
        particleRenderer.sharedMaterial = splashMaterial;
        // stretched along their motion: drops and streaks instead of round dots
        particleRenderer.renderMode = ParticleSystemRenderMode.Stretch;
        particleRenderer.velocityScale = 0.08f;
        particleRenderer.lengthScale = 1.2f;
        // a random value per particle (uv.z in Manga/Splash) gives each droplet its own shape
        particleRenderer.SetActiveVertexStreams(new List<ParticleSystemVertexStream>
        {
            ParticleSystemVertexStream.Position, ParticleSystemVertexStream.Color,
            ParticleSystemVertexStream.UV, ParticleSystemVertexStream.StableRandomX,
        });
        return system;
    }

    private void Rescan()
    {
        nextScan = Time.time + rescanInterval;
        tracked.RemoveAll(t => t.target == null);
        GameObject player = GameObject.FindGameObjectWithTag("Player");
        if (player != null) Track(player.transform);
        foreach (Enemy enemy in FindObjectsOfType<Enemy>()) Track(enemy.transform);
    }

    private void Track(Transform target)
    {
        foreach (Tracked item in tracked) if (item.target == target) return;
        tracked.Add(new Tracked { target = target, lastPosition = target.position });
    }
}
