using System.Collections;
using System.Collections.Generic;
using UnityEngine;
using UnityEngine.AI;
using UnityEngine.UI;
using TMPro;

public class Enemy : MonoBehaviour
{

    [Header("Configuration")]
    public float health;
    [SerializeField] private float speed;
    [SerializeField] private float speedGain;
    [SerializeField] private float speedGainInterval;
    [SerializeField] private float sightRange;
    [SerializeField] private float attackRange;

    [Header("States")]
    [SerializeField] private bool playerInSightRange;
    [SerializeField] private bool playerInAttackRange;
    private bool enemyDied = false;
    private bool alreadyAttack = false;

    [Header("Configuration")]
    public LayerMask groundLayer;
    public LayerMask playerLayer;

    [Header("Local References")]
    [SerializeField] private CustomBillboardRenderer billboardSpriteRenderer;
    [SerializeField] private NavMeshAgent agent;
    [SerializeField] private Animator enemyAnimator;
    [SerializeField] private Animator enemyAttackAnimator;
    [SerializeField] Transform attackAnimPivot;
    [SerializeField] GameObject spriteCollider;

    [Header("References")]
    [SerializeField] Transform target;

    private float elapsedTime = 0f;
    private bool lookTestMode;

    private void Awake()
    {
        // Enemies placed in the scene can wake up before the player is spawned
        if (target == null)
        {
            GameObject player = GameObject.FindGameObjectWithTag("Player");
            if (player != null) target = player.transform;
        }

        agent = GetComponent<NavMeshAgent>();       
    }

    private void Start()
    {
        agent.speed = speed;
    }

    // Look test: stays in place running, never chases or attacks
    public void EnableLookTest()
    {
        lookTestMode = true;
        if (agent != null && agent.isOnNavMesh) agent.isStopped = true;
        if (enemyAnimator != null) StartCoroutine(nameof(LookTestAnimations));
    }

    // Look test: alternate idle and run so every animation can be reviewed
    private IEnumerator LookTestAnimations()
    {
        bool running = true;
        while (lookTestMode)
        {
            enemyAnimator.SetBool("Idle", !running);
            enemyAnimator.SetBool("Run", running);
            yield return new WaitForSeconds(3f);
            running = !running;
        }
    }

    private void Update()
    {
        if (lookTestMode || target == null) return;

        StateMachine();
        ControlSpeed();
    }

    void StateMachine()
    {
        if (!enemyDied && alreadyAttack == false)
        {
            if (playerInSightRange)
            {
                if (!playerInAttackRange) ChasePlayer();
                else AttackPlayer();
            }
            else if (!playerInAttackRange) WaitForPlayer();
        }
    }

    void ControlSpeed()
    {
        elapsedTime += Time.deltaTime;
        if (elapsedTime >= speedGainInterval && !enemyDied)
        {
            speed += speedGain;
            agent.speed = speed;
            elapsedTime = 0f;
        }
    }

    private void WaitForPlayer()
    {
        enemyAnimator.SetBool("Idle", true);
        enemyAnimator.SetBool("Run", false);
        agent.SetDestination(transform.position);
    }
    private void ChasePlayer()
    {
        enemyAnimator.SetBool("Idle", false);
        enemyAnimator.SetBool("Run", true);
        agent.SetDestination(target.position);
    }
    private void AttackPlayer()
    {
        alreadyAttack = true;
        agent.SetDestination(transform.position);        
        enemyAnimator.SetBool("Idle", true);
        enemyAnimator.SetBool("Run", false);

        billboardSpriteRenderer.maxRotationX = -5f;
        agent.obstacleAvoidanceType = 0;

        var playerController = target.GetComponent<PlayerController>();
        if (playerController.isAlive) Invoke(nameof(AttackAnim), 0);
        playerController.PlayerDie(attackAnimPivot);
        
    }
    private void AttackAnim()
    {
        enemyAnimator.SetTrigger("Hide");
        enemyAttackAnimator.SetTrigger("Attack");
    }

    public void EnemyDie()
    {
        enemyDied = true;
        enemyAnimator.SetBool("Death", true);
        enemyAnimator.SetBool("Idle", false);
        enemyAnimator.SetBool("Run", false);
        agent.SetDestination(transform.position);
        Destroy(gameObject, 5f);
        Destroy(spriteCollider);

        GameObject.FindGameObjectWithTag("Spawner").GetComponent<EnemySpawner>().EnemyKilled();
    }
    public void EnemyDamage(float damage)
    {
        health -= damage;
        if (health <= 0 && !enemyDied) EnemyDie();
        else StartCoroutine(nameof(EnemyHurt));
    }
    private IEnumerator EnemyHurt()
    {
        agent.speed = 0f;
        yield return new WaitForSeconds(0.5f);
        agent.speed = speed;
    }

    private void FixedUpdate()
    {
        playerInSightRange = Physics.CheckSphere(transform.position, sightRange, playerLayer);
        playerInAttackRange = Physics.CheckSphere(transform.position, attackRange, playerLayer);
    }
}
