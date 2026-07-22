# LUA-034 Part4 EnemyService 堅牢化・受入試験

## 1. 結論

LUA-034のEnemyService基盤、Studio限定検証導線、所有権・解放処理は受入条件を満たした。

- `TARGET_DRONE_LINE`を2回生成し、2編隊・計6体を同時にActiveEnemiesで管理できる。
- 無効FormationIdは例外や部分生成を起こさず、`FORMATION_NOT_FOUND`で失敗する。
- `DestroyAll`後は6体すべてとActiveEnemies登録が解放される。
- TargetEnemyService所有の既存`TargetDrone`はEnemyServiceの破棄対象にならない。
- Studio Validator、Rojo build、sourcemap、diff check、Play Solo 3回、Combat Prototype回帰がPASSした。

## 2. 受入試験結果

| 項目 | 結果 | 確認内容 |
| --- | --- | --- |
| 複数編隊生成 | PASS | 同じFormationを2回生成し、3体×2編隊の計6体を同時管理 |
| FormationIndex | PASS | 各編隊で`1, 2, 3`へ再開始 |
| SpawnSequence | PASS | 6体をService全体の単調増加順で取得 |
| EnemyConfig連携 | PASS | EnemyId、Health、Hitbox、Score、Experienceを定義から構成 |
| FormationConfig連携 | PASS | SpawnCFrame、UnitSpacing、PathId、AttackStartを反映 |
| StageRoot配置 | PASS | `Workspace.StageRoot.Enemies`配下へ配置 |
| 無効FormationId | PASS | `Success=false`、`Reason=FORMATION_NOT_FOUND`、生成数0 |
| DestroyEnemy | PASS | 登録済みModelだけを破棄し、ActiveEnemiesから解除 |
| DestroyAll | PASS | 6体と全登録を解放 |
| 外部所有Model保護 | PASS | TargetEnemyServiceの`TargetDrone`を維持 |
| snapshot保護 | PASS | result、Enemies配列、ActiveEnemies配列を凍結 |
| Rojo build | PASS | `rojo build default.project.json`成功 |
| Rojo sourcemap | PASS | sourcemap生成成功 |
| git diff --check | PASS | whitespace errorなし |
| Play Solo | PASS | 3回連続でValidator 126 checksがPASS |
| Combat Prototype | PASS | VULCAN 3発、Kills 1、Score 100 |

## 3. 品質保証

### 3.1 循環参照

EnemyServiceのrequire先は次の一方向だけである。

`SharedTypes + EnemyConfig + FormationConfig + Logger -> EnemyService`

EnemyServiceからDamage、Projectile、EnemyDestruction、Score、TargetEnemyService、Debug、Path関連へのrequireはない。Combat連携はModelの`Enemy`タグ、Attribute、Destroying通知で行うため、循環参照はない。

### 3.2 Connection・Instance解放

- ActiveEnemyごとに`Model.Destroying` Connectionを1件だけ保持する。
- 外部Destroy、DestroyEnemy、DestroyAll、Destroyの各経路でConnectionを解除し、内部Mapからrecordを除去する。
- Validatorは2編隊6体をDestroyAllした後、ActiveEnemiesが0で全ModelのParentがnilであることを確認する。
- EnemyServiceが生成した空のEnemies Folderだけを削除し、既存Folderと外部所有Modelは保持する。
- Play/Stop反復で重複Model、残留編隊、エラー増加は確認されなかった。

### 3.3 Debugの公開環境分離

- `EnemyServiceValidation.server.luau`は他Moduleをrequireする前に`RunService:IsStudio()`で終了する。
- `EnemyServiceValidator.Validate()`にもStudio判定があり、公開環境では生成・削除を実行しない。
- EnemyService自体はDebug Moduleをrequireしない。

## 4. LUA-035への引継ぎ

- `PathId`の値解釈、Path検索、補間、向き制御、移動完了判定はPathServiceが所有する。
- EnemyServiceはFormationConfigから受け取った`PathId`をActiveEnemy metadataとModel Attributeへ転送するだけとする。
- EnemyServiceは引き続き生成、登録、検索、所有Modelの破棄だけを担当する。
- `AttackStart`の実行もEnemyServiceへ追加せず、後続のPath・攻撃制御へ委譲する。

## 5. 現段階の制約

- ServerStorageにEnemy Model Assetがないため、`TARGET_DRONE`はVertical Slice用の暫定プロシージャルfactoryで生成する。
- Part4ではBootstrapのTargetEnemyServiceをEnemyServiceへ置換していない。通常Playの自動標的生成は引き続きTargetEnemyServiceが担当する。
- Path移動、Stage進行、Wave、Boss、HUD、RemoteはLUA-034の責務外である。
