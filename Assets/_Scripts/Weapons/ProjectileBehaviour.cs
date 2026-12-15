using System.Collections;
using System.Collections.Generic;
using System.Linq;
using UnityEngine;

public class ProjectileBehaviour : MonoBehaviour
{
    [Header("Values")]
    public float shootDamage;
    public float initialSpeed = 110f;
    public float checkDistance = 2.5f;

    [Header("Data")]
    RaycastHit[] hits;
    List<RaycastHit> newHits = new();

    [Header("Local References")]
    [SerializeField] Rigidbody rb;
    [SerializeField] GameObject colliderObj;
    [SerializeField] GameObject modelObj;
    [SerializeField] GameObject particlesObj;

    [Header("References")]
    [SerializeField] private EnemyHitData hitData;
    public PlayerHUD playerHUD;

    [Header("Check")]
    private Vector3 initialPos;
    private Vector3 lastPos;
    private Vector3 currentPosition;
    private Vector3 currentVelocity;
    private bool hasHit;

    private void Awake() => colliderObj.SetActive(false);
    private void Start() => initialPos = lastPos = transform.position;
    private void Update() => ColisionDetection();

    private void ColisionDetection()
    {
        if (hasHit) return;

        currentPosition = transform.position;
        currentVelocity = rb.velocity;

        hits = Physics.RaycastAll(lastPos, currentVelocity.normalized, checkDistance);
        Debug.DrawRay(lastPos, currentVelocity.normalized * checkDistance, Color.red);

        if (hits.Length > 0)        
        {
            newHits = new(hits.Where(x => x.transform.GetComponent<EnemyHitData>() != null));
            newHits = new(newHits.OrderBy(x => Vector3.Distance(x.transform.position, lastPos)));

            foreach (RaycastHit hit in newHits)
            {
                hitData = hit.transform.GetComponent<EnemyHitData>();
                if (hitData.dataTexture == null || hitData.spriteRenderer.sprite == null) continue;

                Texture2D dataTexture = hitData.dataTexture;
                Texture2D animTexture = hitData.spriteRenderer.sprite.texture;

                Color dataPixelColor = GetPixelFromTextureCoord(hit, dataTexture);
                Color hitPixelColor = GetPixelFromTextureCoord(hit, animTexture);

                if (dataPixelColor.a > GameConstants.ALPHA_THRESHOLD) HitEnemy(2, hit);
                else if (hitPixelColor.a > GameConstants.ALPHA_THRESHOLD) HitEnemy(1, hit);

                break;
            }
        }

        lastPos = transform.position;
    }

    private Color GetPixelFromTextureCoord(RaycastHit hit, Texture2D texture)
    {
        Vector2 textureCoord = hit.textureCoord;

        int uvX = Mathf.FloorToInt(textureCoord.x * texture.width);
        int uvY = Mathf.FloorToInt(textureCoord.y * texture.height);

        return texture.GetPixel(uvX, uvY);
    }

    private void HitEnemy(float damageMultiplier, RaycastHit hit)
    {
        // Stop checking right away so only one hit is processed
        hasHit = true;

        transform.position = hit.point;
        rb.isKinematic = true;

        // Skip damage if the enemy is gone or already dead, but always destroy the arrow
        Enemy enemy = hitData.enemyScript;
        if (enemy != null && enemy.health > 0)
        {
            float damage = shootDamage * damageMultiplier;
            if (damageMultiplier == 1) playerHUD.NormalHit(); else playerHUD.CriticalHit();
            if (enemy.health - damage <= 0) playerHUD.KillHit();
            enemy.EnemyDamage(damage);
        }

        StartCoroutine(DestroyProjectile());
    }

    private IEnumerator DestroyProjectile()
    {
        yield return new WaitForSeconds(0.2f);

        // Detach particles so they finish playing after the arrow is gone
        if (particlesObj != null)
        {
            particlesObj.transform.parent = null;
            Destroy(particlesObj, 7f);
        }
        Destroy(gameObject);
    }
}
