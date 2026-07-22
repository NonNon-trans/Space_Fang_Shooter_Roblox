# LUA-034 Part1 EnemyService 現状調査・責務設計

## 1. 実装概要

LUA-033で確定したFormationConfig契約を前提に、複数のEnemy Modelを生成・追跡・破棄するEnemyServiceの責務、ActiveEnemies構造、公開API、既存Combat Prototypeとの移行境界を確定した。

Part1は調査・設計のみとし、ランタイムLuauコードは変更しない。Part2では既存の実行基盤に合わせ、`src/ServerScriptService/Systems/EnemyService.luau`を追加する。

## 2. 現状調査

### 2.1 TargetEnemyServiceの生成フロー

現行の敵生成は`ServerScriptService.Systems.TargetEnemyService`だけが担当している。

1. `EnemyConfig.Get("TARGET_DRONE")`でEnemyDefinitionを取得する。
2. `Workspace.StageRoot`を検索する。StageRoot自体は生成しない。
3. `StageRoot.Enemies`がなければFolderを生成し、既存ならFolderであることを確認する。
4. FANGのVULCAN Muzzleを検索し、40 studs前方へTarget Droneを配置する。取得できない場合は固定CFrameへフォールバックする。
5. Model、Visual Model、Body、LeftWing、RightWing、Hitboxをプロシージャル生成または再利用する。
6. EnemyId、MaxHealth、Health、DisplayName、Score、Experience Attributeと`Enemy`タグを設定する。
7. Target Modelを1件だけ保持し、Destroying接続で参照を解除する。
8. `Destroy()`で接続と自分が生成したTargetを破棄し、自分が生成したEnemies Folderが空ならFolderも破棄する。

この実装は単体標的・FANG Muzzle相対配置・Target Drone固有Visualへ強く結合しており、FormationConfigの複数配置にはそのまま拡張しない。

### 2.2 EnemyConfigとの契約

EnemyServiceが生成時に使用するEnemyDefinitionフィールドは次のとおり。

| フィールド | EnemyServiceでの用途 |
| --- | --- |
| `Id` | EnemyId Attribute、定義整合性、ActiveEnemy識別 |
| `DisplayName` | DisplayName Attribute |
| `ModelName` | 現段階ではInstance名の基底値。テンプレート検索契約ではない |
| `MaxHealth` | MaxHealth / Health Attribute初期値 |
| `HitboxSize` | 暫定Target Drone Hitbox寸法 |
| `Score` | 互換Attribute。実際の加点値はScoreServiceがEnemyConfigから再解決 |
| `Experience` | 将来利用向け互換Attribute |
| `MoveSpeed` | LUA-035以降の移動側が利用。Part2では適用しない |
| `FireInterval` / `ProjectileSpeed` | 攻撃処理側が利用。Part2では適用しない |

EnemyConfigは凍結済みデータであり、EnemyServiceは変更しない。FormationDefinition.EnemyIdを`EnemyConfig.Get`で解決できない場合はFormation全体の生成を拒否する。

### 2.3 FormationConfigとの契約

公開入口は`SpawnFormation(formationId)`とし、EnemyService内部で`FormationConfig.Get(formationId)`を呼ぶ。呼び出し側から可変なDefinitionを受け取らず、LUA-033の凍結済みDefinitionだけを生成契約に使う。

配置はindexを1始まりとして次の式を使う。

```luau
local offset = definition.UnitSpacing * (index - 1)
local spawnCFrame = definition.SpawnCFrame * CFrame.new(offset)
```

- `UnitCount`件を同一EnemyIdで生成する。
- `SpawnCFrame`は先頭個体のステージ座標として扱う。
- `PathId`と`AttackStart`はActiveEnemyのメタデータとして保持するだけで、移動・監視・攻撃開始は実行しない。
- 無効FormationIdは例外ではなく失敗結果を返す。
- EnemyId不整合、StageRoot欠落、生成失敗時は部分的なFormationを残さない。

### 2.4 Studio PlaceのWorkspace / ServerStorage

2026-07-20のStudio編集モードで次を確認した。

- `Workspace.StageRoot`: Folderとして存在。
- StageRootの子: `Aircrafts` Folderだけ。
- `Workspace.StageRoot.Enemies`: Play停止後は存在しない。
- `ServerStorage.EnemyModels`: Folderは存在するが子は0件。

リポジトリ上の`src/ServerStorage/EnemyModels`も空である。したがって、現時点の`EnemyConfig.ModelName`をServerStorageテンプレート名として扱うことはできない。

Part2ではTargetEnemyServiceのTarget Drone生成処理を、EnemyService内部の暫定Model factoryへ移す。これは現在の`TARGET_DRONE`だけを成立させるVertical Slice用経路であり、将来のEnemy Modelテンプレート契約はAssetが提供された時点で別途確定する。

### 2.5 Damage・撃破・Scoreとの契約

既存Combat処理は特定Serviceを参照せず、ModelのタグとAttributeでEnemyを認識する。

- DamageService: 祖先Modelの`Enemy`タグを検索し、`MaxHealth` / `Health`を読み書きする。
- ProjectileService: EnemyId AttributeをEnemyConfigで再解決し、死亡時にEnemyDestructionServiceへModelを渡す。
- EnemyDestructionService: Enemyタグを外し、当たり判定を無効化し、演出後にModelをDestroyする。
- ScoreService: EnemyId AttributeからEnemyConfigを取得し、Healthが0以下のModelに対して加点する。

EnemyServiceはこれらをrequireしない。EnemyDestructionServiceがModelをDestroyしたとき、EnemyServiceはModel.Destroying接続を通じてActiveEnemiesから解除する。これにより循環参照を作らず、既存の撃破経路を維持する。

## 3. EnemyServiceの責務

EnemyServiceが担当するもの:

- FormationIdからFormationDefinitionを解決する。
- EnemyIdからEnemyDefinitionを解決する。
- `StageRoot.Enemies` Folderを解決または必要時に生成する。
- UnitCountとUnitSpacingから各個体のCFrameを算出する。
- Enemy Model、Hitbox、必須Attribute、Enemyタグを構成する。
- 生成したEnemyだけをActiveEnemiesへ登録する。
- 個別破棄、全破棄、外部Destroy時の登録解除を行う。
- 呼び出し側へActiveEnemyの読み取り用snapshotを返す。
- 多重Initialize / Destroyを安全に扱う。

EnemyServiceが担当しないもの:

- Path補間、移動、向き制御。
- AttackStartの時間監視、Path進行率監視、攻撃実行。
- Wave、Stage、Mission、Bossの進行。
- Difficulty倍率の決定・適用。LUA-034指示に含まれておらず、現DifficultyConfigにも速度・攻撃頻度倍率の確定値がない。
- Damage計算、撃破演出、Score、Experience付与。
- HUD、Remote通信、Client演出。
- StageRoot自体の生成・所有。
- Enemy Model Asset仕様の先取り。

## 4. ActiveEnemies構造

Part2ではModelをキーにする内部Mapを採用する。既存Damage・Projectile・Destructionの境界がModel参照であり、同じEnemyIdを複数生成しても一意に追跡できるためである。

```luau
export type ActiveEnemy = {
	Model: Model,
	EnemyId: SharedTypes.EnemyId,
	FormationId: SharedTypes.FormationId,
	FormationIndex: number,
	PathId: FormationConfig.PathId,
	AttackStart: FormationConfig.AttackStartCondition,
	SpawnSequence: number,
}

type ActiveEnemyRecord = ActiveEnemy & {
	DestroyingConnection: RBXScriptConnection,
}

local ActiveEnemiesByModel: { [Model]: ActiveEnemyRecord } = {}
```

- `FormationIndex`は1からUnitCountまで。
- `SpawnSequence`はService内の単調増加値で、snapshotの安定した並び順と重複しないInstance名に使う。
- `DestroyingConnection`は内部だけが所有し、公開snapshotへ含めない。
- `AttackStart`はFormationConfigの凍結済み値を参照する。
- `GetActiveEnemies`は内部Mapを公開せず、SpawnSequence順のコピー配列を返す。
- 呼び出し側がsnapshotテーブルを変更しても内部登録へ影響しない。

## 5. 公開API設計

```luau
export type SpawnFormationResult = {
	Success: boolean,
	FormationId: SharedTypes.FormationId,
	Enemies: { ActiveEnemy },
	Reason: string?,
}

function EnemyService.Initialize(): ()

function EnemyService.SpawnFormation(
	formationId: SharedTypes.FormationId
): SpawnFormationResult

function EnemyService.DestroyEnemy(enemy: Model): boolean

function EnemyService.DestroyAll(): ()

function EnemyService.GetActiveEnemies(): { ActiveEnemy }

function EnemyService.Destroy(): ()
```

API挙動:

- `Initialize`: 状態だけを初期化し、Formationを自動生成しない。Wave/Stage判断を所有しないため。
- `SpawnFormation`: FormationConfigとEnemyConfigを解決し、全個体を生成する。失敗時はその呼び出しで生成した個体をrollbackし、空のEnemies配列とReasonを返す。
- `DestroyEnemy`: ActiveEnemiesに登録されたModelだけを即時破棄する。未登録Modelには触れずfalseを返す。撃破演出・Score処理は呼ばない。
- `DestroyAll`: snapshotを作ってから登録済みModelだけを破棄する。外部所有Modelは破棄しない。
- `GetActiveEnemies`: 内部Connectionを含まない読み取り用snapshotをSpawnSequence順で返す。
- `Destroy`: DestroyAll、接続解除、所有Folderの条件付き削除、状態初期化を行う。未初期化・多重呼び出しでも安全。

主な失敗Reason候補:

- `NOT_INITIALIZED`
- `FORMATION_NOT_FOUND`
- `ENEMY_DEFINITION_NOT_FOUND`
- `STAGE_ROOT_NOT_FOUND`
- `INVALID_ENEMIES_FOLDER`
- `MODEL_CREATION_FAILED`
- `MODEL_CONFIGURATION_FAILED`
- `MODEL_PARENT_FAILED`

## 6. Spawnの原子性とInstance所有権

Formation生成は次の順序とする。

1. FormationDefinitionとEnemyDefinitionを解決する。
2. StageRootとEnemies Folderを解決する。
3. 各ModelをFolder外で生成・構成する。
4. 必須Attribute、タグ、PrimaryPart、CFrameを設定する。
5. ModelをEnemies FolderへParentする。
6. ActiveEnemiesへ登録し、Destroying接続を作る。
7. UnitCount件すべて成功後にSuccessを返す。

途中で失敗した場合は、そのSpawnFormation呼び出しで作成・登録したModelと接続だけを逆順で破棄する。先行FormationやTargetEnemyServiceが所有するInstanceには触れない。

Enemies Folderの所有ルール:

- 既存Folderは再利用し、EnemyServiceは所有しない。
- EnemyServiceが作成したFolderだけを所有記録する。
- Destroy時、所有Folderが同じ参照のままで子が0件の場合だけ破棄する。
- Folderが外部移動・置換された場合は破棄しない。
- StageRoot自体は絶対に生成・破棄しない。

## 7. Model・名前・Attribute契約

ServerStorageにテンプレートがないため、Part2はTarget Drone用の暫定factoryをEnemyService内部へ実装する。

- Model名: `{EnemyDefinition.ModelName}_{SpawnSequence}`。現行の単体`TargetDrone`と衝突させない。
- HitboxをPrimaryPartに設定する。
- Visual部品とHitboxはAnchored、非衝突とする。HitboxだけCanQueryをtrueにする。
- Model全体を算出済みspawnCFrameへ配置する。
- `Enemy` CollectionServiceタグを付与する。

必須Attribute:

- `EnemyId`
- `FormationId`
- `FormationIndex`
- `MaxHealth`
- `Health`
- `DisplayName`
- `Score`
- `Experience`
- `PathId`

AttackStartはtableのためAttributeへ直接保存せず、ActiveEnemy metadataに保持する。LUA-035または攻撃処理が必要になった時点で、EnemyServiceのsnapshotまたはFormationConfig再参照から取得する。

## 8. TargetEnemyServiceとの共存・移行

Part2ではEnemyServiceをBootstrapへ追加しない。TargetEnemyServiceを既存Combat Prototypeの唯一の自動生成Serviceとして維持し、EnemyServiceは明示的なStudio検証からだけInitialize / Spawn / Destroyする。

この方針により:

- 通常PlayでTarget Droneが二重生成されない。
- LUA-001〜033の戦闘回帰を避けられる。
- EnemyServiceは自分が生成した一意名Modelだけを追跡・破棄できる。
- 共有Enemies Folderに既存Targetがいても、DestroyAllがTargetを削除しない。

EnemyServiceの受入試験完了後、後続PartでBootstrapとBootstrapLifecycleのTargetEnemyService参照をEnemyServiceへ置換する。同じBootstrap内で両Serviceを自動Initializeしない。置換時はEnemyServiceをDamageServiceの後、EnemyDestructionServiceの前に初期化し、逆順DestroyでEnemyDestructionServiceを先に停止してからEnemyServiceを破棄する。

## 9. 依存方向

Part2で採用する依存方向:

`SharedTypes + EnemyConfig + FormationConfig + Logger -> EnemyService`

既存Combatとの連携:

`EnemyService --(Model tag / Attributes)--> DamageService -> EnemyDestructionService -> Model.Destroying -> EnemyService registry cleanup`

EnemyServiceはDamageService、EnemyDestructionService、ScoreService、ProjectileService、TargetEnemyServiceをrequireしない。これにより循環参照を避ける。

## 10. Destroy・Connectionクリーンアップ

- 各ActiveEnemyはModel.Destroying接続を1件だけ持つ。
- 外部Destroy時は接続を解除し、ActiveEnemiesByModelからrecordを削除する。
- DestroyEnemyはrecordをMapから外して接続解除後にModelをDestroyし、Destroying callbackとの二重処理を防ぐ。
- DestroyAllはMapの反復中に変更せず、対象Modelのsnapshotを作ってからDestroyEnemyを呼ぶ。
- rollbackもDestroyEnemyと同じ内部解除関数を使う。
- Destroy後はActiveEnemies、警告抑制状態、SpawnSequence、Folder参照、初期化フラグを初期状態へ戻す。

## 11. Part2の変更予定ファイル

追加:

- `src/ServerScriptService/Systems/EnemyService.luau`

Part2では変更しない:

- `src/ReplicatedStorage/Modules/SharedTypes.luau`
- `src/ReplicatedStorage/Modules/EnemyConfig.luau`
- `src/ReplicatedStorage/Modules/FormationConfig.luau`
- `src/ServerScriptService/Systems/TargetEnemyService.luau`
- `src/ServerScriptService/Bootstrap.server.luau`
- `src/ServerScriptService/BootstrapLifecycle.server.luau`
- Damage、Projectile、EnemyDestruction、Score、Combat関連
- Remote、UI、Stage、Wave、Path関連

Part2はModule基盤と明示呼び出しAPIまでに限定する。Bootstrap置換と通常Playへの自動統合は、EnemyService単体検証後の後続Partで行う。

## 12. Part2の検証計画

- Rojo build / sourcemap。
- `--!strict`とrequire成功。
- Initialize多重呼び出し。
- 無効FormationIdの安全な失敗。
- `TARGET_DRONE_LINE`から3体生成。
- 各ModelのCFrame差がUnitSpacing `(8, 0, 0)`と一致。
- EnemyId、FormationId、FormationIndex、Health、PathId、Enemyタグを確認。
- GetActiveEnemiesの件数・順序・snapshot非破壊性。
- 1体の外部Destroyで自動登録解除。
- DestroyEnemyが未登録TargetEnemyService Modelを破壊しない。
- DestroyAll / Destroyの全件解除とFolder所有権。
- 途中失敗時に部分Formationを残さない。
- TargetEnemyService、射撃、Damage、撃破、Score、HUDの回帰。

## 13. Acceptance Criteria

| Criteria | 結果 | 根拠 |
| --- | --- | --- |
| EnemyService責務が明文化されている | PASS | Sections 3、6、10で生成・管理・破棄責務と非責務を確定 |
| FormationConfigとの契約が確定 | PASS | Section 2.3で入口、配置式、異常系、メタデータ扱いを確定 |
| ActiveEnemies構造が確定 | PASS | Section 4でModel-keyed recordとsnapshot方針を確定 |
| Part2で変更するファイル一覧が確定 | PASS | Section 11で追加1ファイルと変更禁止対象を確定 |

## 14. 既存機能への影響

Part1で変更するのは本設計文書だけである。TargetEnemyService、Bootstrap、敵生成、射撃、Damage、撃破、Score、HUDのランタイム挙動に影響はない。

## 15. 残課題・注意点

- Enemy Model templateは存在しない。Part2の暫定factoryは`TARGET_DRONE`専用とし、Asset契約を推測しない。
- `ModelName`は現状Instance名としてしか実証されていない。ServerStorage template keyへの意味変更はAsset導入時に明示する。
- PathIdの実在定義、移動、向き制御はLUA-035へ引き継ぐ。
- SpawnCFrameのStageRoot相対変換はLUA-039 StageServiceの座標契約が確定するまで行わず、現段階ではWorkspace座標として扱う。
- AttackStartの実行責務は後続の攻撃・Path処理へ引き継ぐ。
- Difficulty適用は今回の指示範囲外であり、確定倍率が提供されるまで実装しない。

## 16. 次Partへの引継ぎ事項

Part2ではSection 11のEnemyService Moduleだけを追加し、TargetEnemyServiceとBootstrapを変更しない。Target Droneの暫定Model factory、原子的Spawn、Model-keyed registry、Destroying自動解除、所有Folderの条件付きcleanupを実装する。

Part2完了時点では通常Playの自動生成経路はTargetEnemyServiceのまま維持し、EnemyServiceはStudioの明示試験経路から検証する。
