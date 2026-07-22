# LUA-032 Part1 Acceptance Test Plan

## 1. Purpose and status

This document fixes the acceptance-test scope, values, evidence, and execution order for the LUA-019 through LUA-031 combat prototype.

- Part1 status: test design and environment audit complete.
- Acceptance execution status: not started by this document.
- Production combat values and behavior are not changed.
- No permanent test RemoteEvent, client-authoritative state, or executable test hook is added.

## 2. Confirmed combat path

1. `InputController` accepts mouse button 1 or `F` only while the client state is `COMBAT`.
2. `WeaponFireController` presents one client visual and sends `FireWeapon:FireServer("VULCAN")` immediately, then at the configured interval while held.
3. `CombatService` validates the WeaponId and applies an authoritative per-player/per-weapon interval limit.
4. `ProjectileService` resolves `Workspace.StageRoot.Aircrafts.FANG` and its configured Muzzle, acquires a projectile, and advances it from the Muzzle `LookVector` with one Heartbeat loop.
5. A segment raycast resolves a hit. `DamageService` accepts only tagged Enemy models and applies the configured VULCAN damage to server-owned Health Attributes.
6. At Health 0, `EnemyDestructionService` atomically marks `IsDestroyed`, removes the Enemy tag, disables hit parts, requests one score award, runs destruction FX, and removes the model.
7. `ScoreService` adds one kill and `EnemyConfig.Score`, then writes authoritative Player Attributes.
8. `BattleHUDController` subscribes to those Attributes and to the current Humanoid, while `BattleHUDPresentation` is the sole HUD writer.

Compact path:

`Input -> WeaponFireController -> FireWeapon Remote -> CombatService -> ProjectilePool/ProjectileService -> DamageService -> EnemyDestructionService -> ScoreService -> Player Attributes -> BattleHUD`

## 3. Confirmed values and fixed conditions

| Item | Confirmed value | Source / meaning |
| --- | ---: | --- |
| WeaponId | `VULCAN` | Only weapon in the current acceptance scope |
| VULCAN Damage | 10 | Damage per accepted hit |
| FireInterval | 0.1 s | Used by both client cadence and server rate limit |
| ProjectileSpeed | 240 studs/s | Server projectile movement |
| Range | 300 studs | Maximum server travel distance |
| Derived travel lifetime | 1.25 s | `Range / ProjectileSpeed` |
| Server maximum lifetime | 1.75 s | Derived lifetime plus 0.5 s safety margin |
| Target EnemyId | `TARGET_DRONE` | Only EnemyId in `EnemyConfig` |
| Target MaxHealth | 30 | Exactly three VULCAN hits |
| Target Score | 100 | Awarded once per authoritative defeat |
| Kills per defeat | 1 | `ScoreConfig.KillsPerEnemyDefeat` |
| Target distance | 40 studs | Muzzle-forward placement by `TargetEnemyService` |
| Nominal target flight time | about 0.167 s | `40 / 240`, excluding scheduling/network latency |
| Destruction delay | 0.35 s | Enemy presentation and model-removal window |
| Explosion lifetime | 0.60 s | World FX cleanup bound |
| Projectile pool initial/max | 32 / 128 | Managed VULCAN projectile limits |
| Player initial HP | 100 | Current prototype Player configuration |

Fixed environment:

- Run a fresh Studio Play Solo session from the Rojo-synced place.
- Keep `Workspace.StageRoot.Aircrafts.FANG` and its configured `Muzzle` unchanged.
- `TargetEnemyService` creates `Workspace.StageRoot.Enemies.TargetDrone` 40 studs along the Muzzle LookVector.
- The client Bootstrap follows legal state transitions from `BOOT` to `COMBAT` in Studio.
- Do not move the aircraft, target, Muzzle, or camera during a measured case unless the case explicitly requires a miss.
- Start each independent case from a clean Play session unless the case explicitly depends on prior state.

## 4. Initialization, shutdown, and observability

Server initialization order:

`RemoteRegistry -> StateMachine -> CharacterService -> ScoreService -> ProjectilePool -> DamageService -> TargetEnemyService -> EnemyDestructionService -> ProjectileService -> CombatService`

Client initialization order:

`StateMachine -> InputController -> BattleHUDController -> AircraftController -> WeaponPresentation -> WeaponFireController -> HitFeedbackPresentation -> CameraController -> AspectRatioController -> Studio COMBAT transition`

Available evidence without new production hooks:

- Output DEBUG timestamps for PrimaryFire changes, first client FireWeapon send, every accepted server request, and score award.
- `TargetDrone` Attributes: `EnemyId`, `Health`, `MaxHealth`, `IsDestroyed`, and `Score`.
- Player Attributes: `Kills` and `Score`.
- HUD labels: `HPLabel`, `KillsLabel`, and `ScoreLabel`.
- Workspace counts: `Runtime.Projectiles.Active` and `Runtime.Projectiles.Available` children.
- Read-only service APIs: `ProjectilePool.GetActiveCount`, `GetAvailableCount`; `TargetEnemyService.GetTarget`; `ScoreService.GetKills`, `GetScore`, `GetPlayerStats`.
- Studio MicroProfiler for AT-10 when available.

Current shutdown gap:

- Server `BindToClose` calls only `EnemyDestructionService.Destroy` and `ScoreService.Destroy`; it does not destroy the remaining initialized services in reverse order.
- Client `Bootstrap.Destroying` calls only `BattleHUDController.Destroy`; input, fire loop, presentation, hit feedback, aircraft, and camera controllers are not destroyed there.
- Therefore the Bootstrap-destruction acceptance case is expected to fail until Part2 confirms and minimally repairs the lifecycle wiring.

Current repeat-target gap:

- `TargetEnemyService` creates one target at initialization and exposes only `GetTarget`.
- After destruction, no supported same-session respawn/reset API exists.
- Restarting Play also resets Player score, so it cannot prove cumulative multi-target scoring.
- AT-06 and the multi-defeat portion of AT-10 require a separately approved, Studio-only target regeneration strategy or must remain blocked. Direct cloning, direct Health reset, and a permanent RemoteEvent are not acceptable substitutes.

## 5. Acceptance cases

### AT-01 Initial state

- Operation: Start a clean Play Solo session and wait until both Bootstraps report completion and the client reports `COMBAT`.
- Expected: one BattleHUD; Player `Kills=0`, `Score=0`; HUD `HP 100 / 100`, `KILLS 0`, `SCORE 0`; target `Health=30`; projectile Active count 0 and Available count 32.
- Evidence: Output, Player and target Attributes, HUD text, Active/Available folder counts.
- Pass: every value matches and no production Error or Warning is emitted.

### AT-02 Single hit

- Operation: Tap `F` once, then wait at least 0.5 s.
- Expected: exactly one accepted server request; target Health changes `30 -> 20`; projectile returns so Active is 0.
- Evidence: accepted-request Output timestamp, Health before/after, Active count after settling.
- Pass: damage is exactly 10, score remains 0, and no second accepted request occurs.

### AT-03 Sustained fire and rate limit

- Operation: From a clean target, hold primary fire for 1.0 s, then release and observe for another 0.5 s. For interval-only measurement, destroy or avoid the target before firing so target removal does not end the observation path.
- Expected: the first request is immediate; consecutive accepted server timestamps are never less than 0.1 s apart; at most 11 requests are accepted in a 1.0 s inclusive window; no request is accepted after input release.
- Evidence: PrimaryFire true/false timestamps and all CombatService accepted-request timestamps.
- Pass: no interval violation, catch-up burst, or post-release request.

### AT-04 One defeat

- Operation: From Health 30, deliver three taps separated by at least 0.15 s.
- Expected: Health `30 -> 20 -> 10 -> 0`; one `IsDestroyed=true` transition; one score-award log; target removed after about 0.35 s; Player/HUD become `Kills=1`, `Score=100`.
- Evidence: Health changes, destruction state/model existence, score log count, Player Attributes, HUD, Active count.
- Pass: exactly one defeat and one award, with Active 0 after settling.

### AT-05 Fire during and after destruction

- Operation: After the third hit, fire once during the 0.35 s destruction window and once after target removal.
- Expected: no further damage, destruction, kill, or score award; projectiles are eventually returned.
- Evidence: award-log count, Player Attributes/HUD before and after, Active count.
- Pass: values remain `Kills=1`, `Score=100`, and Active returns to 0.

### AT-06 Repeated defeats

- Operation: Sequentially defeat at least five formally generated `TARGET_DRONE` instances in one server session.
- Expected after defeat `n`: `Kills=n`, `Score=100*n`; one award log per distinct target; Active returns to 0 after every cycle.
- Evidence: per-target identity, per-cycle award log, cumulative Player Attributes/HUD, Active count.
- Pass: five distinct defeats produce `Kills=5`, `Score=500` with no duplicate award.
- Status: blocked by the current lack of a supported same-session target regeneration path.

### AT-07 Projectile recovery

- Operation: Exercise (a) normal hit, (b) miss/range completion with target absent, and (c) lifetime safety cleanup; sample Active immediately and after 2.0 s.
- Expected: Active may increase transiently, but is 0 after each case; Available plus Active remains within the managed pool bounds.
- Evidence: Active/Available counts and Output.
- Pass: no projectile remains Active after the 1.75 s maximum lifetime plus observation margin.

### AT-08 Target disappears during flight

- Operation: Schedule external target destruction shortly after one accepted shot, before the nominal 0.167 s impact time.
- Expected: no server-loop failure; projectile continues to range/lifetime completion or safely releases; no score is awarded.
- Evidence: Output, target existence, Player Attributes, Active count at 2.0 s.
- Pass: no production Error/Warning, score unchanged, Active 0.

### AT-09 Player Respawn

- Operation: Complete one defeat, record Attributes/HUD, reset the Player, then change the new Humanoid Health using a safe Studio-local probe.
- Expected: Player score remains `Kills=1`, `Score=100`; HUD follows the new Humanoid and ignores the old one; HUD remains a single ScreenGui.
- Evidence: Character identity, old/new Humanoid values, Player Attributes, HUD text/count.
- Pass: score is preserved and HP follows only the new Humanoid.

### AT-10 High-frequency and lifecycle soak

- Operation: Run sustained fire for 30 s with a target absent, observe pool counts, then perform the approved repeated-defeat sequence. Sample instance counts and MicroProfiler at start/end.
- Expected: no major Error/Warning, no unbounded Active/Available/FX growth, Active returns to 0 within 2.0 s after release, and accepted cadence remains rate-limited.
- Evidence: Output, accepted count/timestamps, pool and FX counts, profiler capture, score totals.
- Pass: counts return to baseline bounds, no connection/instance growth trend, and totals match distinct defeats.
- Status: projectile/fire soak is executable; multi-defeat soak shares the AT-06 blocker.

### AT-11 Bootstrap destruction lifecycle gate

- Operation: After active combat initialization, destroy the server/client Bootstrap scripts in an isolated Studio run and then attempt input, fire, Attribute changes, and delayed callbacks.
- Expected: all dependencies are destroyed in reverse order; no new projectile, combat processing, HUD, or presentation instance appears.
- Evidence: Destroy logs, connection behavior, HUD/presentation folder counts, Active count, Output.
- Pass: no post-destroy processing or UI regeneration.
- Status: expected failure with current Bootstrap cleanup wiring; this gate must be resolved before final LUA-032 acceptance.

## 6. Part2 execution order

1. Run static build/sourcemap/diff checks and capture the dirty-worktree baseline.
2. Run AT-01 and AT-02 to validate the environment and fixed values.
3. Run AT-03 independently without a target obstructing the cadence window.
4. Run AT-04, AT-05, AT-07, AT-08, and AT-09 in isolated sessions as specified.
5. Confirm the Bootstrap lifecycle gap with AT-11; make only a scoped lifecycle correction if authorized by Part2.
6. Resolve or explicitly defer the AT-06 target-regeneration gate before claiming full acceptance.
7. Run the executable portion of AT-10 last, after functional cases are stable.
8. Do not mark LUA-032 complete until every required case passes or an explicitly approved deferral is recorded.

## 7. Out of scope

- New weapons, enemies, AI, stages, game flow, UI redesign, or balance changes.
- Client-authoritative damage, Health, score, or pool state.
- New permanent test RemoteEvents or forced resets that conceal lifecycle defects.
- Changes to VULCAN Damage, FireInterval, speed, range, target Health, or score for test convenience.

