# LUA-061 Save Data System 実装レポート

- 実施日: 2026-07-22
- 対象: Product Foundation Save Data System
- 判定: PASS（Foundation Mock Repository範囲）

## 1. 実装概要

Version 1の進行データを単一の`SaveDataService`で所有し、Repository、Serializer、Validator、Migration、Defaultsへ責務を分離した。FoundationではMemory Storageを既定ProviderとするMock Repositoryを使用し、DataStore通信をRepository層の外へ漏らしていない。

- 初期状態は`STAGE_01`のみUnlocked
- `STAGE_01`〜`STAGE_03`ごとにEASY／NORMAL／HARDのクリア状態を保持
- 保存前および読込後にVersion・Stage・Difficulty・型を検証
- 不正データはVersion 1のDefault SaveDataへ安全に復旧
- Snapshotは再帰コピー後に再帰`table.freeze`して返却
- UnlockProviderはSaveDataServiceへ委譲し、Stage Selectionの既存APIを維持
- Result表示通知をBootstrapの統合層で購読し、`SetCleared`→次Stageの`UnlockStage`→`Save`の順で処理
- BootstrapはStateMachine直後にInitialize／Loadし、Difficultyより前の読込完了を保証

## 2. 実装ファイル一覧

### 新規

- `src/ReplicatedStorage/Modules/Save/SaveDataService.luau`
- `src/ReplicatedStorage/Modules/Save/SaveDataRepository.luau`
- `src/ReplicatedStorage/Modules/Save/SaveDataSerializer.luau`
- `src/ReplicatedStorage/Modules/Save/SaveDataValidator.luau`
- `src/ReplicatedStorage/Modules/Save/SaveDataMigration.luau`
- `src/ReplicatedStorage/Modules/Save/SaveDataDefaults.luau`
- `src/ReplicatedStorage/Modules/Save/SaveDataResultBridge.luau`
- `src/ServerScriptService/Debug/SaveDataSystemValidator.luau`
- `docs/LUA-061_Save_Data_System_Implementation_Report.md`

### 変更

- `src/ReplicatedStorage/Modules/UnlockProvider.luau`
- `src/ReplicatedStorage/Modules/StageSelectionService.luau`
- `src/StarterPlayer/StarterPlayerScripts/Controllers/UI/StageSelectionView.luau`
- `src/StarterPlayer/StarterPlayerScripts/Controllers/UI/StageSelectionController.luau`
- `src/StarterPlayer/StarterPlayerScripts/Bootstrap.client.luau`
- `src/StarterPlayer/StarterPlayerScripts/BootstrapLifecycle.client.luau`
- `docs/LUA-063_Stage_Selection_Implementation_Report.md`
- `docs/LUA-064_Product_Foundation_Acceptance_Report.md`

## 3. 公開API一覧

### SaveDataService

- `Initialize(provider?)`
- `Load()`
- `Save()`
- `Reset()`
- `GetSnapshot()`
- `IsStageUnlocked(stageId)`
- `UnlockStage(stageId)`
- `IsCleared(stageId, difficulty)`
- `SetCleared(stageId, difficulty)`
- `IsInitialized()`
- `GetStatus()`
- `Destroy()`

### SaveDataRepository

- `Initialize(provider?)`
- `Save(key, value)`
- `Load(key)`
- `Delete(key)`
- `Exists(key)`
- `Destroy()`

### SaveDataSerializer／Validator／Migration／Defaults

- `SaveDataSerializer.Serialize(value)`／`Deserialize(value)`
- `SaveDataValidator.Validate(value)`／`IsValidDifficulty(value)`
- `SaveDataMigration.Migrate(value, targetVersion)`
- `SaveDataDefaults.Create()`
- `SaveDataDefaults.CURRENT_VERSION`

## 4. Defensive Programming

- Initialize／Load／Save／Destroyの重複・再入を安全に拒否または冪等処理
- Destroy後APIをWarningと安全な戻り値で終了
- nil、空文字、未知Stage、未知Difficulty、型不一致、Version不一致を拒否
- Repository Provider呼出し、JSON変換、Unlock resolverを`pcall`境界で保護
- 保存前Validationを通過したデータのみRepositoryへ渡す
- Load失敗・Deserialize失敗・Validation失敗時はDefaultへ復旧
- Reset中または保存・読込中の競合を拒否
- Stage Selection表示開始時にUnlock状態を再取得し、解放後のボタン状態を更新

## 5. Studio検証結果

| 分類 | 項目 | 結果 |
|---|---|---:|
| Bootstrap | SaveDataService Initialize→Load→Difficulty順 | PASS |
| SaveData | Default生成／Version 1 | PASS |
| SaveData | Save→変更→Load一致 | PASS |
| SaveData | Reset | PASS |
| Snapshot | 外部変更不可・内部状態非破壊 | PASS |
| Unlock | Stage1初期解放／Stage2・3初期LOCK | PASS |
| Unlock | UnlockStage／UnlockProvider同期 | PASS |
| Clear | EASY／NORMAL／HARD登録・取得 | PASS |
| Result | SetCleared→次Stage Unlock→Save | PASS |
| Validation | nil／空Table／Version／Stage／Difficulty／型 | PASS |
| Defensive | 重複Initialize／Load／Save／Destroy | PASS |
| Defensive | Destroy後API | PASS |
| Lifecycle | Reset／Destroy／再初期化境界 | PASS |
| Regression | Difficulty→PlayMode→Aircraft→Stage→Combat | PASS |
| Static | Rojo build | PASS |
| Static | `git diff --check` | PASS |

- Save Data自動検証: **40 PASS / 0 FAIL**
- Studio Play/Stop: **4回連続でBootstrap→COMBAT到達、重大Runtime Error 0件**
- SaveDataの直接Destroyおよび重複Destroy: PASS
- Event／Connection重複: 検出なし
- 長時間Memoryの定量計測: 未実施

## 6. Warning分類

| Warning | 分類 | 影響 |
|---|---|---|
| 不正Stage／Difficulty、重複Initialize／Load／Save／Destroy | Validatorが意図的に発生 | 防御設計の期待動作。Runtime Errorなし |
| FANG PrimaryPart未設定 | 既知のアセット不足 | Save Dataへ影響なし |
| GuiService.SelectedObject警告 | 既知のStudio UIフォーカス警告 | 保存・画面遷移へ影響なし |

## 7. 既知課題・残課題

1. FoundationのRepositoryはMemory Storageであり、Play/Stop、再接続、別Serverをまたぐ永続化は行わない。DataStoreまたはProfileStore対応時はStorage Provider／Repository層を差し替える。
2. MigrationはVersion 1の空実装である。Version 2以降で具体的な変換処理を追加する。
3. Stage2／3のCombat用StageConfigは別工程であり、本実装は解放・選択データのみを管理する。
4. 長時間PlayのMemory／Connection推移はMicroProfiler等で別途定量確認する。

## 8. 完了判定

Mock RepositoryによるSave／Load／Reset、Stage Unlock、難易度別Clear、Snapshot不変性、UnlockProvider・Result・Bootstrap統合、異常系、Play/Stop反復を満たした。Roblox DataStore通信を実装対象外として、LUA-061 Foundation Save Data Systemは完了と判定する。
