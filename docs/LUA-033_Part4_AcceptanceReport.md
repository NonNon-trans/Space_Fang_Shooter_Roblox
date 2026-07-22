# LUA-033 Part4 FormationConfig 堅牢化・受入試験報告

## 1. 実装概要

LUA-033 Part1〜3の設計・実装を自己レビューし、FormationConfigをLUA-034 EnemyServiceおよびLUA-035 Path処理へ引き渡せる状態へ固定した。

Part4では、FormationConfigのrequire時に実行していた内部Validationを除去し、純粋な読み取り専用Configへ戻した。全件Validationと異常データ検証は`ServerScriptService.Debug.FormationConfigValidator`へ集約し、Studio自動実行または明示的な呼び出しに限定した。

## 2. 調査結果

- FormationConfigはSharedTypesだけをrequireし、EnemyConfig、Workspace、Service、Debug処理へ依存していない。
- EnemyConfigとの参照整合性はサーバー側Debug Validatorが一方向に検証するため、循環参照はない。
- `SpawnCFrame`、`UnitCount`、`UnitSpacing`、`PathId`、`AttackStart`はFormationDefinitionに集約され、敵生成・移動・攻撃実行とは分離されている。
- 独立したOffset配列は存在しない。LUA-034は`UnitSpacing * (index - 1)`を編隊ローカルOffsetとして解釈する契約である。
- Path定義元はLUA-035で未実装のため、現段階ではPathIdの型と空文字だけを検証する。Path実在確認はLUA-035導入時に追加する。
- `FormationConfigValidation.server.luau`は`RunService:IsStudio()`をrequireより前に判定する。公開サーバーではLogger、FormationConfig、Validatorを読み込まず終了する。

## 3. 変更・追加ファイル一覧

### LUA-033全体

- `docs/LUA-033_Part1_FormationConfigDesign.md`
- `src/ReplicatedStorage/Modules/SharedTypes.luau`
- `src/ReplicatedStorage/Modules/FormationConfig.luau`
- `src/ServerScriptService/Debug/FormationConfigValidator.luau`
- `src/ServerScriptService/Debug/FormationConfigValidation.server.luau`
- `docs/LUA-033_Part4_AcceptanceReport.md`

### Part4での実変更

- `FormationConfig.luau`: require時Validationを除去し、通常環境のValidationコストとEnemyConfig依存を持たない純粋Configへ整理。
- `FormationConfigValidator.luau`: `ValidateDefinition`を追加し、型欠落・nil相当・不正型を例外化せずフィールド別に報告。結果とErrors配列をfreeze。
- 本報告書を追加。

## 4. 設計判断と理由

### ValidationをDebug境界へ限定

FormationConfig本体は型注釈、内部Map、ID列挙、freezeだけを所有する。EnemyId実在確認などの横断ValidationはDebug Validatorだけが行う。これにより公開環境の通常requireへ不要な検証コストを追加せず、Config間の依存方向も維持できる。

### 異常入力境界だけ`any`を使用

`ValidateDefinition`の入力は、Studioで意図的に壊したテーブルも検査対象にできるよう`any`とした。関数内ではすべてのフィールドを`typeof`と値域で検査し、アクセス例外ではなく診断結果へ変換する。通常利用のFormationDefinitionと公開Config APIは引き続きstrict型である。

### 読み取り専用性

AttackStart、FormationDefinition、内部Map、ID配列、公開Moduleをfreezeする。Validatorの結果とErrors配列もfreezeし、呼び出し側による内部状態・検証結果の破壊を防ぐ。CFrameとVector3は値型として保持する。

## 5. Studio試験結果

### 正常系とAPI

- `TARGET_DRONE_LINE`の全フィールド取得: PASS
  - Id: `TARGET_DRONE_LINE`
  - EnemyId: `TARGET_DRONE`
  - Spawn position: `(0, 20, -40)`
  - UnitCount: `3`
  - UnitSpacing: `(8, 0, 0)`
  - PathId: `STRAIGHT`
  - AttackStart: `IMMEDIATE`
- 無効FormationId: `Get`はnil、`Has`はfalseでPASS。
- 同一Moduleの多重require: 同じModule値を返し、状態変化なしでPASS。
- Definition、AttackStart、GetAllIds戻り値の変更試行: すべて拒否されPASS。
- 全件Validation: Formation 1件、Errors 0件でPASS。

### Config編集だけによる反映

試験中だけ`UnitCount`を3から4、`UnitSpacing`を`(8, 0, 0)`から`(10, 0, 0)`へ変更した。別Scriptを変更せず、次のPlayで自動検証ログが4と`(10, 0, 0)`を取得したためPASS。試験後は正式な現行値3と`(8, 0, 0)`へ戻し、再Playで復元を確認した。

### 異常系Validation

`BROKEN_FORMATION`へId不一致、未定義EnemyId、不正SpawnCFrame、UnitCount 0、不正UnitSpacing、空PathId、欠落AttackStart.Kindを同時に与えた。Validatorは例外停止せず、7件すべてを次の形式で検出した。

`Formation BROKEN_FORMATION field <FieldName>: <Reason>`

結果: `Passed = false`、Errors 7件でPASS。試験用Clone ModuleScriptは検証直後にDestroyし、リポジトリおよびStudioツリーへ残していない。

### Play/Stopと回帰

- 最終状態でPlay Solo / Stopを3回連続実施: PASS。
- 追加の機体入力確認を1回実施: A/D入力でMoveVectorが`-1,0`、`1,0`へ変化し、解放後`0,0`へ復帰。
- 3回ともFormation全件Validation、Server/Client Bootstrap、COMBAT遷移が成功。
- 各StopでCharacterServiceのDestroyとFoundation destroyedを確認。
- Error、Warning、Infinite Yieldなし。
- VULCANを3発発射し、サーバーで3要求を受理、Target Drone撃破、`Kills = 1`、`Score = 100`を確認。
- Input、Weapon、Projectile、Damage、Hit feedback、Enemy destruction、Score、HUDの初期化・連携に回帰なし。

## 6. 静的検証結果

- 全対象Luauファイルの`--!strict`: PASS。
- `git diff --check`: PASS。
- `rojo build default.project.json`: PASS。
- `rojo sourcemap default.project.json`: PASS。
- Rojoマッピング上、FormationConfig、Validator、Studio runnerのClassと配置を確認: PASS。
- 循環参照なし: PASS。
- FormationConfigおよびDebug導線にInstance生成、Remote、Workspace依存なし: PASS。
- FormationConfigの全ネストテーブルと公開Moduleの変更可能性を制御: PASS。
- 不要な一時ログなし。Studio runnerのLogger出力は受入検証導線として意図的に保持。
- 専用のLuau CLI型解析ツールはリポジトリおよび同梱ランタイムに存在しない。Studioでstrict対象Moduleのロード、全API実行、Play Soloを行い、構文・ロード・実行エラーがないことを確認した。

## 7. Acceptance Criteria

| Criteria | 結果 | 根拠 |
| --- | --- | --- |
| FormationConfigがstrictで読み込める | PASS | `--!strict`維持、Studio require・Play成功 |
| 編隊変更がConfig編集のみで可能 | PASS | UnitCount/UnitSpacingの一時変更が自動ログへ反映 |
| 出現位置、台数、間隔、Path、攻撃開始条件を型安全に取得 | PASS | FormationDefinitionと全フィールド取得結果を確認 |
| 無効値・参照不整合をStudioで検出 | PASS | 7種類の異常をFormationId・field名付きで検出 |
| 公開環境でDebug機能が無効 | PASS | `IsStudio()` guardが全requireより前にreturn |
| Rojo build / 既定ビルド成功 | PASS | build・sourcemap成功 |
| Play Soloを3回実行してError、Warning、状態残留なし | PASS | 3回の初期化・停止・Destroyログを確認 |
| 既存の操作・戦闘試作が正常 | PASS | A/D、VULCAN 3発、命中、撃破、Kills/Score/HUD確認 |
| LUA-034へAPIと注意点を報告 | PASS | Section 10に記載 |

LUA-033は全Acceptance Criteriaを満たし、完了扱いとする。

## 8. 既存機能への影響

Part4はFormationConfigとStudio専用Validatorの責務整理だけであり、敵生成、移動、Wave、Stage、Boss、UI、Remote、保存データは変更していない。既存Combat PrototypeはStudio回帰試験に合格した。

## 9. 残課題・注意点

- `TARGET_DRONE_LINE`の座標・台数・間隔・PathIdはVertical Slice接続確認用の暫定値であり、PC版確定仕様との照合は別途必要。
- SpawnCFrameの座標基準とStageRootとの合成方法はLUA-034またはLUA-039で確定する。
- PathIdの実在確認はPath定義元が作成されるLUA-035で追加する。
- AttackStartの監視・時間計測・Path進行率評価はConfigの責務ではなく、LUA-034/035側で実装する。
- 現行TargetEnemyServiceは1体専用Combat Prototypeである。LUA-034導入時に、新EnemyServiceとの初期化順・共存・置換方針を決める。

上記は後続タスクの確定事項であり、LUA-033のAcceptance Criteriaを阻害する未完了項目ではない。

## 10. LUA-034 EnemyServiceへの引継ぎ事項

### 利用API

```luau
local FormationConfig = require(ReplicatedStorage.Modules.FormationConfig)

local definition = FormationConfig.Get(formationId)
if definition == nil then
	-- 未登録IDを安全に拒否する。
	return
end
```

- `Get(formationId): FormationDefinition?`: 未登録IDはnil。
- `Has(formationId): boolean`: 存在確認。
- `GetAllIds(): { FormationId }`: 辞書順の凍結済みID配列。

### FormationDefinitionの解釈

- Enemy種別は`EnemyConfig.Get(definition.EnemyId)`で解決し、nilなら生成しない。
- `SpawnCFrame`は先頭個体のステージ座標。
- indexは1始まりとし、直線編隊の候補位置は次で算出する。

```luau
local offset = definition.UnitSpacing * (index - 1)
local unitCFrame = definition.SpawnCFrame * CFrame.new(offset)
```

- `UnitCount`分だけ生成するが、生成・Parent設定・Model解決はEnemyServiceの責務。
- `PathId`はLUA-035のPath定義へ渡す識別子であり、FormationConfigで移動しない。
- `AttackStart`は`IMMEDIATE`、`AFTER_DELAY`、`PATH_PROGRESS`のdiscriminated union。条件の監視と攻撃可否切替は実行側の責務。
- Definitionは凍結済みなので変更しない。実行時状態はEnemyService側の別テーブルに保持する。
- 起動時の参照整合性を必要とする場合は、Studioでは`FormationConfigValidator.ValidateAll()`を利用できる。公開処理からDebug Moduleへ依存しない。

次の推奨作業はLUA-034 EnemyService作成である。
