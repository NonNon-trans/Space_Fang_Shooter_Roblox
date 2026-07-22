# LUA-063 Stage Selection System 実装レポート

- 実施日: 2026-07-22
- 対象: Product Foundation Stage Selection不足分
- 判定: PASS

## 1. 実装概要

Stage Selection UI、Controller、Service、静的Database、UnlockProviderを追加し、Difficulty → PlayMode → Aircraft → Stage Selection → Combatの選択フローへ統合した。

- `STAGE_01`のみUnlocked
- `STAGE_02`、`STAGE_03`はLOCK表示・入力不可・Confirm不可
- Aircraft決定後は`STAGE_SELECT`へ遷移
- ConfirmはStateMachine経由で`COMBAT`へ遷移
- BackはStateMachine経由で`AIRCRAFT_SELECT`へ遷移
- COMBAT到達時に機体未生成なら、既存PlayerSpawnControllerが選択機体を安全に生成
- LUA-061追加後はUnlockProviderがSaveDataServiceへ委譲し、解放状態を画面表示のたびに再取得

## 2. 変更ファイル一覧

### 新規

- `src/ReplicatedStorage/Modules/StageDatabase.luau`
- `src/ReplicatedStorage/Modules/UnlockProvider.luau`
- `src/ReplicatedStorage/Modules/StageSelectionService.luau`
- `src/StarterPlayer/StarterPlayerScripts/Controllers/UI/StageSelectionView.luau`
- `src/StarterPlayer/StarterPlayerScripts/Controllers/UI/StageSelectionController.luau`

### 変更

- `src/ReplicatedStorage/Modules/GameConfig.luau`
- `src/ReplicatedStorage/Modules/PlayerSpawnController.luau`
- `src/StarterPlayer/StarterPlayerScripts/Controllers/UI/PlayModeSelectionController.luau`
- `src/StarterPlayer/StarterPlayerScripts/Controllers/UI/AircraftSelectionController.luau`
- `src/StarterPlayer/StarterPlayerScripts/Bootstrap.client.luau`
- `src/StarterPlayer/StarterPlayerScripts/BootstrapLifecycle.client.luau`
- `docs/LUA-064_Product_Foundation_Acceptance_Report.md`

## 3. 公開API

### StageDatabase

- `GetStage(stageId)`
- `GetAllStages()`
- `IsValidStage(stageId)`

### UnlockProvider

- `Initialize(resolver?)`
- `SetResolver(resolver?)`
- `IsStageUnlocked(stageId)`
- `Reset()`
- `Destroy()`

### StageSelectionService

- `Initialize(stateMachine)`
- `Enable()`
- `Disable()`
- `Update(deltaTime)`
- `SelectStage(stageId)`
- `GetSelectedStage()`
- `IsUnlocked(stageId)`
- `Reset()`
- `GetSnapshot()`
- `Destroy()`

### StageSelectionController

- `Initialize(stateMachine)`
- `Enable()`
- `Disable()`
- `Update(deltaTime)`
- `SelectStage(stageId)`
- `Confirm()`
- `Back()`
- `GetSelectedStage()`
- `IsUnlocked(stageId)`
- `Reset()`
- `OnStageSelected(listener)`
- `OnTransitionRequested(listener)`
- `GetSnapshot()`
- `Destroy()`

## 4. Defensive Programming

- 重複Initialize、Enable、Disable、Destroyを安全に処理
- nil、空文字、未知StageIdをWarningで拒否
- Locked StageをWarningで拒否
- Confirm／Back処理中は追加入力を遮断
- 同一Stageの再選択は冪等
- NaN、Infinity、範囲外deltaTimeを拒否
- Destroy時にStateMachine購読と全Button接続を解除
- Destroy後APIはWarningまたは安全な既定値で終了
- Databaseの一覧・各定義を`table.freeze`で不変化
- Unlock resolverの例外・非boolean戻り値を安全側のLockedとして処理

## 5. Studio検証結果

| 分類 | 項目 | 結果 |
|---|---|---:|
| Bootstrap | Stage Selection初期化・初期化順序 | PASS |
| Bootstrap | 逆順Destroy | PASS |
| UI | Stage一覧3件 | PASS |
| UI | Stage1選択ハイライト | PASS |
| UI | Stage2／3 LOCK状態 | PASS |
| UI | Confirm有効／無効更新 | PASS |
| Unlock | Stage1選択可能 | PASS |
| Unlock | Stage2／3選択拒否 | PASS |
| State | AIRCRAFT_SELECT → STAGE_SELECT | PASS |
| State | STAGE_SELECT → COMBAT | PASS |
| State | STAGE_SELECT → AIRCRAFT_SELECT | PASS |
| Lifecycle | Initialize／Enable／Disable／Reset／Destroy | PASS |
| Defensive | nil／空文字／未知Stage／Locked／NaN | PASS |
| Defensive | Stage／Confirm／Back連打 | PASS |
| Defensive | Destroy後API | PASS |
| Gameplay | COMBAT到達時の選択機体スポーン | PASS |
| Regression | Projectile → Hit → Damage → Destruction | PASS |
| Regression | Result → MAIN_MENU | PASS |
| Static | Rojo build | PASS |
| Static | `git diff --check` | PASS |

- 自動検証: 56 PASS / 0 FAIL
- Play/Stop: 3回連続PASS
- 重大Runtime Error: 0件
- Connection/Eventの重複通知: 検出なし
- Stop後のFoundation Destroy: 正常

## 6. 既知課題

1. FoundationではMock Repositoryを利用するため、Stage UnlockはPlay/Stopや再接続をまたいで永続化されない。
2. Stage2／3は選択UI用の静的情報のみであり、Combat用StageConfigは未実装。
3. 実機モバイル／ゲームパッドの最終操作確認は未実施。Roblox UIのActivated／Selectableを利用してデバイス非依存化している。
4. 長時間Memory計測は未実施。Play/Stop 3回でConnection／Event重複は検出されなかった。
5. 既知のFANG PrimaryPart WarningとStudioのGuiServiceフォーカスWarningは本実装の対象外。

## 7. 完了判定

Stage Selection Systemの実装、Stage1のみのUnlock、LOCK表示・拒否、Confirm／Back遷移、Bootstrap統合、Lifecycle、回帰試験を満たしたため、本LUAは完了と判定する。
