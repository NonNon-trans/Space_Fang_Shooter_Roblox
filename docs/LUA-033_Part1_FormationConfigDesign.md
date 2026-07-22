# LUA-033 Part1 FormationConfig 現状調査・責務設計

## 1. 実装概要

LUA-033〜048のVertical Sliceに先立ち、FormationConfigの責務、データ構造、公開API、読み取り専用方針、後続タスクとの境界を確定した。

Part1は設計中心のため、ランタイムLuauコードは変更しない。現行リポジトリにはFormationの確定ID、配置値、Path値、攻撃開始条件の確定値が存在せず、推測値やTODO中心の仮Moduleを追加すると後続実装の契約を誤って固定するためである。

Part2では次の2ファイルだけを変更・追加する。

- 変更: `src/ReplicatedStorage/Modules/SharedTypes.luau`
- 追加: `src/ReplicatedStorage/Modules/FormationConfig.luau`

## 2. 調査結果

### 2.1 ReplicatedStorageとConfigの規則

`default.project.json`は`src/ReplicatedStorage`全体を`ReplicatedStorage`へマッピングしている。したがって`src/ReplicatedStorage/Modules/FormationConfig.luau`を追加すれば、Rojo上は`ReplicatedStorage.Modules.FormationConfig`となり、projectファイルの変更は不要である。

現在の共有設定Moduleは`GameConfig.luau`、`DifficultyConfig.luau`、`EnemyConfig.luau`、`WeaponConfig.luau`、`ScoreConfig.luau`で、PascalCaseの`<Domain>Config.luau`という命名で統一されている。新規FormationConfigもこの規則に合わせる。

### 2.2 EnemyConfigとSharedTypes

`SharedTypes`には次の関連型がある。

- `EnemyId = "TARGET_DRONE"`
- `StageId = number`。Luauの制約により、値域`1〜6`は利用側が検証する。

`EnemyConfig.EnemyDefinition`の必須フィールド:

| フィールド | 型 | 責務 |
| --- | --- | --- |
| `Id` | `EnemyId` | 敵種別ID |
| `DisplayName` | `string` | 表示名 |
| `ModelName` | `string` | モデル名 |
| `MaxHealth` | `number` | 基礎HP |
| `MoveSpeed` | `number` | 基礎移動速度 |
| `FireInterval` | `number` | 基礎攻撃間隔 |
| `ProjectileSpeed` | `number` | 基礎弾速 |
| `Score` | `number` | 基礎Score |
| `Experience` | `number` | 基礎Experience |
| `HitboxSize` | `Vector3` | Hitbox寸法 |

公開契約は`EnemyConfig.Get(enemyId): EnemyDefinition?`と`EnemyConfig.Enemies`である。定義、Map、戻りModuleは`table.freeze`されており、外部からの上書きを実行時に防いでいる。

FormationConfigは`EnemyId`だけを参照する。HP、速度、攻撃間隔、弾速、Score、Experience、Hitboxは重複保持しない。

### 2.3 DifficultyConfig

`DifficultyConfig`は`EASY`、`NORMAL`、`HARD`ごとの空テーブルを持ち、型上は次の任意倍率だけを予約している。

- `EnemyHealthMultiplier`
- `EnemyDamageMultiplier`
- `ScoreMultiplier`
- `ExperienceMultiplier`

現時点で確定倍率はなく、Enemy生成やCombat処理へ倍率を適用するコードもない。また、改訂指示書が調査対象とする敵速度・攻撃頻度の倍率フィールド自体も現在は存在しない。

FormationConfigはDifficultyConfigをrequireせず、倍率適用を行わない。LUA-034 EnemyServiceまたは別途確定する難易度適用責務が、EnemyConfigの基礎値とDifficultyConfigを合成する。これにより循環参照と編隊データへの性能値混入を防ぐ。

### 2.4 敵生成・標的生成・DebugScene

現在の敵生成相当処理は`ServerScriptService.Systems.TargetEnemyService`だけである。

- `EnemyConfig.Get("TARGET_DRONE")`を参照する。
- 1体の`TargetDrone`だけを生成または再利用する。
- 位置はFANGのMuzzleから40 studs前方、取得失敗時は固定`CFrame`という試作用実装である。
- `Workspace.StageRoot.Enemies`を必要に応じて作成する。
- 編隊、複数敵、Path、Wave、SpawnMarkerは扱わない。

`ServerScriptService/Services/Enemy`と`ServerScriptService/Debug`は空で、EnemyServiceやDebugSceneの実装は存在しない。FormationConfigはTargetEnemyServiceをrequireせず、現行の標的生成処理も変更しない。

### 2.5 Workspace、Runtime、StageRoot、SpawnMarkers

- `Workspace.StageRoot.Aircrafts.FANG`はStudio Place内に存在し、Rojo管理外である。
- Aircraft、Camera、Weapon、Projectile、Damage、TargetEnemyの各処理が`StageRoot`を参照する。
- `Workspace.Runtime`は`ProjectilePool`が実行時に作成し、Projectile用Folderを所有する。
- Rojo管理ツリーとコード検索には`SpawnMarkers`が存在しない。
- `StageRoot`はRojo管理外のため、このリポジトリだけではInstanceのClass、Pivot、子構造を確定できない。

FormationConfigはWorkspace Instanceを保持、検索、生成しない。Part2の`SpawnCFrame`はデータ上のステージ座標として保持し、LUA-034がStageRootまたはLUA-039 StageConfigとの座標変換を担当する。座標変換方式が確定するまではFormationConfigを実行時生成へ接続しない。

### 2.6 Formation、複数配置、Pathの既存定義

リポジトリ全体を検索した結果、FormationId、編隊定義、SpawnMarkers、Waypoint、PathId、敵移動Pathの仮定義はない。`STUDIO_COMBAT_TRANSITION_PATH`はGameStateの遷移列であり、敵移動Pathとは無関係である。

PC版HTMLは指定ディレクトリとリポジトリ内に見つからず、今回の入力にも含まれていない。このためPart1ではFormation ID、出現座標、台数、間隔、Path ID、攻撃開始閾値の具体値を決めない。

## 3. FormationConfigの責務

FormationConfigが所有するもの:

- FormationIdからFormationDefinitionを取得する読み取り専用データ
- 1編隊に属するEnemyId
- 編隊の出現基準`CFrame`
- 編隊内の台数
- 編隊ローカル座標での個体間隔
- LUA-035が解釈するPathId
- 攻撃開始条件を表す宣言的データ
- ID存在確認と全ID列挙

FormationConfigが所有しないもの:

- Enemy Modelまたは他のInstanceの生成、clone、parent設定
- Workspace、StageRoot、Runtime、SpawnMarkersの検索または変更
- 敵性能値。HP、速度、攻撃間隔、弾速、Score、Experience、HitboxはEnemyConfigの責務
- Difficulty倍率の決定または適用
- Spawn時刻、Wave進行、Mission進行、Stage進行
- Pathの補間、移動、向き制御
- 攻撃開始条件の監視、時間計測、攻撃処理
- Damage、Score、HUD、RemoteEvent

## 4. 型設計

### 4.1 SharedTypesへの追加案

```luau
export type FormationId = string
```

FormationIdを文字列literal unionにしない。新しいFormationをFormationConfigへ追加するたびにSharedTypesも変更する構造は、「Formation追加が既存Script変更なしで可能」という完了条件に反するためである。

PathIdはLUA-035で正式な共有型になる可能性があるため、Part2ではFormationConfig内のexport型として定義する。

```luau
export type PathId = string
```

### 4.2 攻撃開始条件

Part2では挙動を実装せず、次の宣言的なdiscriminated unionだけを確定する。

```luau
export type AttackStartCondition =
	{ Kind: "IMMEDIATE" }
	| { Kind: "AFTER_DELAY", DelaySeconds: number }
	| { Kind: "PATH_PROGRESS", Progress: number }
```

意味と検証条件:

| `Kind` | 意味 | 必須検証 |
| --- | --- | --- |
| `IMMEDIATE` | Enemy生成完了後に攻撃可能 | 追加値なし |
| `AFTER_DELAY` | 生成後の指定時間経過で攻撃可能 | `DelaySeconds >= 0`かつ有限値 |
| `PATH_PROGRESS` | Path進行率が閾値へ達したら攻撃可能 | `0 <= Progress <= 1`かつ有限値 |

時間計測、Path進行率算出、攻撃可否の切替はFormationConfigでは行わない。LUA-034とLUA-035がこのデータを解釈する。

### 4.3 FormationDefinition

```luau
export type FormationDefinition = {
	Id: SharedTypes.FormationId,
	EnemyId: SharedTypes.EnemyId,
	SpawnCFrame: CFrame,
	UnitCount: number,
	UnitSpacing: Vector3,
	PathId: PathId,
	AttackStart: AttackStartCondition,
}
```

必須フィールドの契約:

| フィールド | 意味 | 検証方針 |
| --- | --- | --- |
| `Id` | FormationConfig内の一意キー | 空文字禁止、Mapキーと一致 |
| `EnemyId` | 全個体が参照するEnemyConfig ID | `EnemyConfig.Get`で存在確認可能であること |
| `SpawnCFrame` | 編隊先頭個体のステージ座標 | CFrame値。Instance参照は禁止 |
| `UnitCount` | 編隊内の台数 | 1以上の有限整数 |
| `UnitSpacing` | 後続個体ごとの編隊ローカル位置差 | 有限なVector3。0も許可 |
| `PathId` | LUA-035が解釈するPath識別子 | 空文字禁止 |
| `AttackStart` | 攻撃開始条件 | `Kind`ごとの上記条件を満たす |

個体`index`を1始まりとした配置候補は、LUA-034で次のように解釈する。

```luau
local offset = definition.UnitSpacing * (index - 1)
local unitCFrame = definition.SpawnCFrame * CFrame.new(offset)
```

FormationConfigはこの計算もInstance配置も実行しない。`UnitSpacing`をVector3にすることで、横一列だけでなく縦・奥行きを含む直線編隊を設定値で表現できる。複数列、円形、任意スロットは現時点で要求されていないため先取りしない。

## 5. 公開API

Part2の公開契約:

```luau
function FormationConfig.Get(
	formationId: SharedTypes.FormationId
): FormationDefinition?

function FormationConfig.Has(
	formationId: SharedTypes.FormationId
): boolean

function FormationConfig.GetAllIds(): { SharedTypes.FormationId }
```

API挙動:

- `Get`: 登録済みIDなら凍結済みDefinition、未登録・空IDなら`nil`。
- `Has`: 登録済みなら`true`、未登録・空IDなら`false`。
- `GetAllIds`: 登録済みIDを辞書順で返す。呼び出し側が変更できない凍結済み配列とする。
- 無効IDは通常の問い合わせ失敗として扱い、`error`やWarningを出さない。
- `Formations` Map自体は公開しない。全走査が必要な利用側は`GetAllIds`と`Get`を使う。

## 6. 読み取り専用・防御方針

Part2では防御的コピーではなく、構築時の再帰的freezeを採用する。

- 各`AttackStart`テーブルを`table.freeze`する。
- 各FormationDefinitionを`table.freeze`する。
- 内部Formation Mapを`table.freeze`する。
- ID配列を辞書順に構築して`table.freeze`する。
- 戻りModuleを`table.freeze`する。

`CFrame`と`Vector3`は値型であり、外部から内部値をin-place変更できない。凍結済みDefinitionをそのまま返すため、毎回のコピー割当を避けつつ外部破壊を防げる。

## 7. 依存方向

採用する依存方向:

`SharedTypes <- EnemyConfig`

`SharedTypes <- FormationConfig`

LUA-034以降:

`SharedTypes + EnemyConfig + FormationConfig + DifficultyConfig -> EnemyService`

FormationConfigはEnemyConfigまたはDifficultyConfigをrequireしない。`EnemyId`の型だけをSharedTypes経由で参照するため循環参照は発生しない。

EnemyIdの実在検証はPart2のConfig構築時静的レビューと、LUA-034のEnemyService初期化時検証で行う。FormationConfigからEnemyConfigをrequireして検証する案は、依存を増やし将来のConfig合成順を固定するため採用しない。

## 8. Part2の具体的変更

### `src/ReplicatedStorage/Modules/SharedTypes.luau`

- `export type FormationId = string`を追加する。
- 既存型と値は変更しない。

### `src/ReplicatedStorage/Modules/FormationConfig.luau`

- `--!strict`を付ける。
- `PathId`、`AttackStartCondition`、`FormationDefinition`、内部Map型を定義する。
- 確定したFormationDefinitionを少なくとも1件登録する。
- `Get`、`Has`、`GetAllIds`を実装する。
- 全ネストテーブルと戻りModuleをfreezeする。
- Instance生成、Logger、Remote、時間処理は追加しない。

具体的なFormation IDと各値はPC版参照資料または次Partの指示で確定する。値が提供されないまま推測して登録しない。

変更しないファイル:

- `EnemyConfig.luau`
- `DifficultyConfig.luau`
- `GameConfig.luau`
- `TargetEnemyService.luau`
- Server/Client Bootstrap
- RemoteRegistry
- Combat、Damage、Score、HUD関連
- `default.project.json`

## 9. 設計判断と理由

### Spawn位置にInstanceを保持しない

純粋な共有Configを維持し、サーバーとクライアントのrequire時にWorkspace状態へ依存しないため。StageRootまたはSpawnMarkerの解決はEnemyService/StageConfigへ委譲する。

### `SpawnCFrame`と`UnitSpacing`を分ける

先頭の位置・向きと個体間隔を独立してConfig編集でき、1編隊のためだけの個別座標配列を持たずに複数台を表現できるため。

### Pathを識別子にする

LUA-033が移動アルゴリズムやWaypointを所有せず、LUA-035がPathデータと解釈方式を変更できるようにするため。

### 攻撃開始条件をデータ化する

時間監視やPath監視をConfigへ混ぜず、後続サービスが同じ型を安全に解釈できるため。

### `Get`は無効IDで`nil`

外部入力に由来し得るIDを安全に拒否でき、既存`EnemyConfig.Get`とも一貫するため。存在を明示的に確認したい場合は`Has`を使う。

### Mapを公開しない

既存EnemyConfigより狭いAPIにし、利用側が内部Map構造へ依存することと外部破壊を防ぐため。

## 10. 採用しなかった案

- FormationごとにModuleを分割する案: 現在は規模が小さく、追加構造が過剰。
- 全個体のCFrame配列を持つ案: 1編隊へ過剰適合し、単純な台数・間隔編集が冗長。
- `Model`、`Folder`、`Attachment`をConfigへ格納する案: 純粋データModuleではなくなり、ロード順依存が生じる。
- Enemy性能値をFormationへ複製する案: EnemyConfigと責務・数値が重複する。
- DifficultyごとのFormationを複製する案: 倍率適用責務が分散する。
- FormationConfigがEnemyConfigをrequireして実在検証する案: 不要なConfig間依存を作る。
- 文字列literal unionのFormationId: Formation追加時にSharedTypesまで変更が必要になる。
- Part1で仮Formationを実装する案: 参照値がなく、推測値禁止と変更範囲の制約に反する。

## 11. 静的検証結果

- Formation、Path、SpawnMarkersの既存IDとの重複: 該当定義なし。
- EnemyConfigとの循環参照: 採用依存方向では発生しない。
- 設定値の責務重複: Enemy性能はEnemyConfig、編隊構成はFormationConfig、難易度合成はEnemyService側へ分離。
- Formation追加: FormationConfig内の定義追加だけで`Get`、`Has`、`GetAllIds`利用側の変更は不要。
- Rojo mapping: `Modules`配下へのファイル追加を自動反映できる。
- `git diff --check`: PASS。
- `rojo build`: PASS。

## 12. Studio試験結果

未実施。Part1ではランタイムLuauコードを変更しておらず、改訂指示書の「コードを変更した場合のみPlay Solo」に該当しない。

## 13. 既存機能への影響

設計文書の差し替えだけであり、既存の操作、射撃、Projectile、Damage、標的撃破、Score、HUD、Bootstrap、Remoteに実行時影響はない。

## 14. 残課題・注意点

- PC版HTMLまたは同等の確定資料から、最初のFormation IDと各値を取得する必要がある。
- `SpawnCFrame`の基準となるステージ座標と、Studio Place内`StageRoot`のClass/PivotをLUA-034またはLUA-039前に確認する。
- LUA-035でPathIdの正式な定義元と存在検証方法を決める。
- 攻撃開始条件の3種類がPC版仕様と一致するか、実データ投入前に照合する。
- DifficultyConfigには敵速度・攻撃頻度倍率が現状ない。必要ならFormationConfigではなく難易度責務側の別タスクで追加する。
- TargetEnemyServiceは1体専用のCombat Prototypeとして残し、EnemyService導入時の共存・置換順をLUA-034で決める。

## 15. 次Partへの引継ぎ事項

Part2開始前に最初のFormationについて以下を確定する。

- Formation ID
- Enemy ID
- Spawn CFrameとその座標基準
- UnitCount
- UnitSpacing
- Path ID
- AttackStartのKindと必要な閾値

値の確定後は、Section 8の2ファイルだけを変更し、`rojo build`、`rojo sourcemap`、`git diff --check`を実行する。Luauコードを変更するため、Play Soloで既存Combat Prototypeの回帰がないことも確認する。
