# Cherokee No Doom — Notas migradas de Notion

Origen: base "Game Ideas" de Notion. Las páginas son **ToDo** (mar 2024) y **Game Concept** (mar 2024).
Revisadas contra el repo (último commit: 3/3/2024).

**Leyenda:** ✅ hecho · ⬜ pendiente · 🔀 cambiado

## Game Concept (texto original)
> "Sos Hayato vengando a la madre. Arco basado en Hanzo. Dashes laterales para esquivar. Instakill si te tocan. Ulti: te elevás unos metros y disparás varias flechas."

- ✅ Arco (`BowCharacterShoot`)
- ✅ Dash para esquivar (`BowCharacterMovement.PlayerDash`)
- ✅ Instakill al tocarte (`Enemy` → `PlayerController.PlayerDie`)
- ⬜ Ulti (elevarse y disparar varias flechas): no aparece en el código
- 🔀 El concepto creció a 3 personajes jugables: arco, shuriken y kunai (`PlayableCharacters/`). Según tus notas, faltan 2 personajes y sus miniquests de desbloqueo.

## ToDo — Shooting System (refactor)
El formato en Notion era un toggle con checkboxes.

- ⬜ Asignar las referencias dentro del prefab antes de instanciar
- 🔀 Sprite Collider con la mayor cantidad de referencias posible. Existe `EnemyHitData` como contenedor de referencias (transform, Enemy, renderers, textura), así que está parcialmente resuelto.
- ⬜ Que el Sprite Collider reciba las referencias al instanciarse, para no usar muchos `GetComponent`
- ⬜ Prescindir del collider y del trigger (no del rigidbody)
- 🔀 LookAt de lo que no es enemigo en `LateUpdate`, y separar LookAtCamera de BillboardRenderer:
  - ✅ separados: `LookAtCamera.cs` y `CustomBillboardRenderer.cs`;
  - ⬜ los dos siguen en `Update`.
- ✅ 0.05 de alpha como constante (`GameConstants.ALPHA_THRESHOLD`)

## Project Description
En Notion había textos para GitHub y Behance. El de GitHub aclara que las animaciones se reutilizaron de Cherokee No Food. El README actual ya cubre esto.
