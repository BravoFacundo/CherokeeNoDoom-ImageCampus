using System.Collections;
using System.Collections.Generic;
using UnityEngine;

public class EnemyHitData : MonoBehaviour
{
    [Header("Stored Data References")]
    public Transform enemyTransform;
    public Enemy enemyScript;
    public SpriteRenderer spriteRenderer;
    public MeshRenderer meshRenderer;
    public Texture2D dataTexture;

    void Awake()
    {
        if (enemyScript == null) enemyScript = GetComponentInParent<Enemy>();
        if (enemyTransform == null) enemyTransform = enemyScript.transform;
        if (spriteRenderer == null) spriteRenderer = GetComponentInChildren<SpriteRenderer>();
        if (meshRenderer == null) meshRenderer = GetComponent<MeshRenderer>();
        if (dataTexture == null) dataTexture = enemyTransform.GetComponentInChildren<CustomBillboardRenderer>().dataTexture;
    }
}
