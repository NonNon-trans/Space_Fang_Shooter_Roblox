# LUA-032 Part2 Acceptance Test and Quality Report

## 1. Decision

**Accepted for the current single-player PC Studio combat-prototype scope.**

All Part2 mandatory functional cases completed without a remaining production Error or Warning. The lifecycle defect found during AT-10 was corrected and retested. The document-authorized external matrices remain `HOLD`: two-or-more-player concurrency, physical mobile safe-area behavior, extreme-resolution coverage, and a long MicroProfiler capture.

This approval does not expand the implemented game scope beyond LUA-019 through LUA-031.

## 2. Environment and fixed values

- Date: 2026-07-20 (Asia/Tokyo)
- Environment: Roblox Studio Play Solo, Rojo 7.7.0 live sync
- Weapon: `VULCAN`
- Damage / interval: 10 / 0.1 seconds
- Projectile speed / range: 240 studs/s / 300 studs
- Target: `TARGET_DRONE`, Health 30, Score 100
- Pool: initial 32, maximum 128
- Client state: legal `StateMachine:Transition` path from `BOOT` to `COMBAT`

The pre-existing dirty worktree was recorded before testing and preserved. Temporary Studio-only acceptance scripts used for AT-06, AT-07, AT-09, and AT-10 were removed before the final build.

## 3. Acceptance results

| Case | Result | Operation and actual result | Evidence / expected comparison |
| --- | --- | --- | --- |
| AT-01 Initial state | PASS | Fresh Play Solo after both Bootstraps initialized | Player `Kills=0`, `Score=0`; HUD `HP 100 / 100`, `KILLS 0`, `SCORE 0`; target `Health=30`; Active=0. Server reported pool Available=32. No Error/Warning. |
| AT-02 Single hit | PASS | One short `F` tap | One accepted request; target Health `30 -> 20`; score remained 0; Active returned to 0. |
| AT-03 Sustained fire / rate | PASS | Sent 60 requests over 1.01626 s at roughly 0.01 s spacing | Server accepted 10 requests, consistent with the authoritative 0.1 s interval. No catch-up burst or continued input-loop firing was observed after release. |
| AT-04 Defeat | PASS | Delivered the third accepted VULCAN hit | Target reached Health 0, was removed after destruction processing, and produced exactly one award. Player/HUD became `Kills=1`, `Score=100`; Active=0 and destruction FX count returned to 0. |
| AT-05 Race / follow-up | PASS | Continued requests during and after destruction | Only one score-award log occurred. Final values remained `Kills=1`, `Score=100`; no target or Active projectile remained. |
| AT-06 Ten consecutive defeats | PASS | In one server session, sequentially spawned and defeated 10 formally configured/tagged `TARGET_DRONE` clones using a temporary Studio-only harness | Each cycle produced exactly one additional Kill and 100 Score. Final `Kills=10`, `Score=1000`; after every cycle Active=0 and Available=32. The harness was deleted afterward. |
| AT-07 Recovery routes | PASS | Exercised normal hit, range completion, non-target collision, and target external destruction during flight | Range: Active=0/Available=32. Non-target: 0/32. External target Destroy: score unchanged, 0/32. The lifetime guard is derived as `Range / ProjectileSpeed + 0.5`; with valid continuously moving projectiles Range normally completes first, so the fallback branch was verified statically rather than by altering production timing. |
| AT-08 HUD / Character follow | PASS | Reset the Player after a defeat | New Humanoid was 100/100; Player score persisted at 1/100; HUD showed `HP 100 / 100`, `KILLS 1`, `SCORE 100`; exactly one BattleHUD existed. |
| AT-09 60-second stress | PASS | Sent 973 client RemoteEvent requests over 60 seconds (62.047 s including settle), with server rate limiting active | One target award only; final `Kills=1`, `Score=100`; Active returned to 0. Pool samples used at most 11 of 32 instances. Memory samples at the latter 30/45/60-second points were 3656.52/3660.82/3661.40 MB, showing no unbounded trend. No Error/Warning. |
| AT-10 Bootstrap Destroy | PASS after fix | Explicitly destroyed client and server Bootstrap scripts in isolated runs, then observed post-destroy behavior and Studio stop | Client: HUD count 0, weapon-presentation folder removed, no HUD regeneration after Attribute mutation. Server: Active=0, Available=0, owned Runtime removed. Normal and explicit-destroy shutdowns emitted no remaining warning after BindToClose ownership was moved to the lifecycle Script. |

## 4. Defects found and scoped corrections

### D-032-01: Incomplete lifecycle teardown

Initial behavior left most server services and client controllers alive when Bootstrap was removed. A Script also could not reliably observe its own `Destroying` event.

Correction:

- Added independent sibling lifecycle scripts on server and client.
- Destroyed dependencies in reverse initialization order.
- Added idempotent `CharacterService.Destroy()` to disconnect Player and Character subscriptions.
- Moved server `BindToClose` ownership to `BootstrapLifecycle.server.luau`, preventing the Studio warning produced when a Bootstrap Script owning a callback was explicitly destroyed.

Retest result: PASS on client explicit removal, server explicit removal, and ordinary Studio stop.

No combat values, RemoteEvent payloads, score rules, HUD layout, projectile simulation, damage rules, or enemy rules were changed.

## 5. Static and regression checks

- `rojo build default.project.json -o /tmp/space-fang-lua032-final.rbxlx`: PASS
- `rojo sourcemap default.project.json -o /tmp/space-fang-lua032-final-sourcemap.json`: PASS
- `git diff --check`: PASS
- New lifecycle scripts are present in the Rojo build/sourcemap.
- No temporary acceptance or stress Script remains under `src`.
- Existing one-loop Heartbeat projectile update, server-owned damage/score, Remote payload, client-only presentation, and HUD ownership boundaries remain unchanged.
- Existing uncommitted work outside the scoped lifecycle correction was not discarded or overwritten.

## 6. HOLD matrix

The following items require environments outside the completed Play Solo matrix and are recorded as authorized HOLD items, not hidden as passes:

- Two or more real/simulated Players and PlayerRemoving concurrency
- Physical mobile-device safe area and touch behavior
- Extreme resolution combinations beyond the current Studio desktop view
- Long-duration MicroProfiler capture beyond the completed 60-second memory/pool sampling

## 7. Final approval basis

The full local combat loop was observed from input/Remote acceptance through projectile, damage, destruction, one-time score, HUD reflection, recovery, repeated defeat, respawn, stress, and teardown. Ten distinct defeats yielded exactly 10 Kills and 1000 Score, all sampled projectile cycles returned to Active=0/Available=32, and the 60-second request load settled to Active=0 without an Error or Warning. The only defect discovered during Part2 was fixed within lifecycle ownership and passed isolated regression.

Therefore LUA-032 is approved for the defined single-player PC Studio combat-prototype acceptance scope, with only the explicitly listed external matrices held.
