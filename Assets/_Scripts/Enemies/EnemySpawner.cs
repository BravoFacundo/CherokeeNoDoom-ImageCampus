using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.AI;

public class EnemySpawner : MonoBehaviour
{
    [Header("Debug")]
    public float currentSpawnedEnemies;
    [SerializeField] private float totalSpawnedCount;

    [Header("Configuration")]
    [SerializeField] float spawnDelay;
    [SerializeField] float maxEnemySpawn;
    [SerializeField] float maxMaxEnemySpawn;

    [Header("References")]
    [SerializeField] List<Transform> spawnPositions;
    private int currentSpawnIndex = 0;

    [Header("Prefabs")]
    [SerializeField] GameObject enemyPrefab;

    [Header("References")]
    [SerializeField] PlayerHUD playerHUD;

    [Header("Look Test")]
    [Tooltip("Replaces the waves with static enemies in front of the player, to review visuals")]
    [SerializeField] bool lookTestMode;
    [Tooltip("Enemies already placed in the scene (visible in Scene view). If empty, the prefabs below are spawned")]
    [SerializeField] Transform lookTestGroup;
    [SerializeField] List<GameObject> lookTestPrefabs = new();
    [SerializeField] float lookTestDistance = 6f;
    [SerializeField] float lookTestSpacing = 3f;

    private void Start()
    {
        currentSpawnedEnemies = 0;

        // The placed look test enemies only exist while reviewing visuals
        if (!lookTestMode && lookTestGroup != null) lookTestGroup.gameObject.SetActive(false);

        if (lookTestMode) StartCoroutine(nameof(SpawnLookTest));
        else StartCoroutine(nameof(InstaciateEnemy));
    }

    IEnumerator SpawnLookTest()
    {
        // Wait a frame so CharacterManager has spawned the player
        yield return null;

        if (lookTestGroup != null)
        {
            foreach (Enemy placedEnemy in lookTestGroup.GetComponentsInChildren<Enemy>()) placedEnemy.EnableLookTest();
            yield break;
        }

        Transform player = GameObject.FindGameObjectWithTag("Player").transform;
        Transform cam = Camera.main.transform;
        Vector3 forward = Vector3.ProjectOnPlane(cam.forward, Vector3.up).normalized;
        Vector3 right = Vector3.Cross(Vector3.up, forward);

        for (int i = 0; i < lookTestPrefabs.Count; i++)
        {
            float offset = (i - (lookTestPrefabs.Count - 1) * 0.5f) * lookTestSpacing;
            Vector3 position = player.position + forward * lookTestDistance + right * offset;
            if (NavMesh.SamplePosition(position, out NavMeshHit hit, 5f, NavMesh.AllAreas)) position = hit.position;

            GameObject enemy = Instantiate(lookTestPrefabs[i], position, Quaternion.identity);
            enemy.GetComponent<Enemy>().EnableLookTest();
        }
    }

    IEnumerator InstaciateEnemy()
    {
        Instantiate(enemyPrefab, spawnPositions[currentSpawnIndex].position, Quaternion.identity);
        currentSpawnIndex++; if (currentSpawnIndex > spawnPositions.Count -1) currentSpawnIndex = 0;

        totalSpawnedCount++;
        currentSpawnedEnemies++;
        if (currentSpawnedEnemies < maxEnemySpawn && currentSpawnedEnemies < maxMaxEnemySpawn)
        {
            yield return new WaitForSeconds(spawnDelay);
            StartCoroutine(nameof(InstaciateEnemy));            
        }
        CheckForSpawnUpgrade();
    }

    private void CheckForSpawnUpgrade()
    {
        int threshold = Mathf.CeilToInt(maxEnemySpawn * 1.25f);

        if (totalSpawnedCount > threshold)
        {
            maxEnemySpawn = Mathf.CeilToInt(maxEnemySpawn * 1.25f);
            totalSpawnedCount = 0;
        }
    }

    public void EnemyKilled()
    {
        playerHUD.UpdateEnemyKills();
        currentSpawnedEnemies--;
        if (currentSpawnedEnemies < maxEnemySpawn)
        {            
            StartCoroutine(nameof(InstaciateEnemy));
        }
    }
}
