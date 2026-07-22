# LUA-064 Product Foundation Acceptance Test Report

- 実施日: 2026-07-22
- 対象: LUA-049〜063 Product Foundation
- 判定: **PASS（Foundation Mock Repository範囲）**

## 1. 結論

実装済み範囲の統合試験は、Studio自動検証69項目を3回連続で全件PASSした。Bootstrap、入力抽象化、Difficulty／PlayMode／Aircraft選択、Projectile→Hit→Damage→Destruction、Result演出、異常入力・重複入力・重複初期化、Play/Stop終了処理に重大なRuntime Errorは確認されなかった。

当初未実装だったStage Selection Systemに続き、LUA-061 Save Data SystemをMock Repositoryで実装した。Save／Load／Reset、Stage Unlock、難易度別クリア記録、Snapshot不変性、UnlockProvider・Result・Bootstrap統合はStudio自動検証40/40をPASSした。DataStoreを使う再接続永続化はLUA-061の明示的な実装対象外であり、Foundation範囲の承認ブロッカーは解消した。

## 2. 変更ファイル一覧

- `docs/LUA-064_Product_Foundation_Acceptance_Report.md`
  - 本受入試験結果を追加。

Runtimeコードの恒久変更はない。Studio検証に使用した一時LocalScriptは検証後に削除した。

## 3. 受入試験結果

| 分類 | 試験項目 | 結果 | 証跡・補足 |
|---|---|---:|---|
| Build | Rojo build | PASS | `rojo build default.project.json` 成功 |
| Static | `git diff --check` | PASS | 空白エラーなし |
| Bootstrap | Server／Client初期化 | PASS | 全初期化ステップ完了、COMBAT到達 |
| Bootstrap | 初期化順序 | PASS | StateMachine→Input/UI→Spawn/Movement/Roll→Weapon/Projectile/Hit/Damage/Destruction→Camera の順で完了 |
| Bootstrap | 重複Initialize | PASS | Input、Projectile、Hit Detection、Damage、Destructionが安全に既存初期化を維持 |
| Input | PC入力抽象化 | PASS | Move／Look／PRIMARY_FIREを取得 |
| Input | Gamepad入力抽象化 | PASS | Move／CONFIRMを取得 |
| Input | Touch入力抽象化 | PASS | Move／Look／PRIMARY_FIREを取得 |
| Input | 無効デバイス・Action | PASS | Warning出力、入力拒否、安全な既定値 |
| Input | NaN・異常deltaTime | PASS | Warning出力、処理拒否、例外なし |
| Difficulty | UI表示・NORMAL選択 | PASS | 状態保持、PLAY_MODE_SELECT遷移 |
| Difficulty | 不正値・二重クリック | PASS | 不正値拒否、同値は冪等、別値の二重入力を遮断 |
| PlayMode | CAMPAIGN選択 | PASS | AIRCRAFT_SELECT遷移 |
| PlayMode | 不正値・二重クリック | PASS | 不正値拒否、重複入力を安全に処理 |
| Aircraft | UI表示・FANG選択・決定 | PASS | 状態保持、PLAYER_SPAWN遷移 |
| Aircraft | 不正値・二重決定 | PASS | 不正値拒否、重複決定は冪等 |
| Lifecycle | UI Controller Destroy | PASS | Difficulty／PlayMode／Aircraftの初期化状態解除を確認 |
| Combat | Projectile生成 | PASS | COMBAT中に生成、ID・初速度を保持 |
| Combat | Hit Detection | PASS | Raycast命中、HitDetectedを1回通知 |
| Combat | Damage | PASS | 10 damage、HPを0にクランプ、DamageApplied／DestroyRequestedを各1回通知 |
| Combat | Destruction | PASS | DestroyResult保持、DestroyCompletedを1回通知、重複撃破を拒否 |
| Result | ResultData=nil | PASS | Warning出力、安全に拒否 |
| Result | RewardData=nil | PASS | Result表示、Stage Clear、Fade、MAIN_MENU遷移まで完了 |
| Result | 二重表示・二重Transition | PASS | 2件目を拒否、各イベント1回のみ |
| Repeat | Play/Stop 3回反復 | PASS | 3回とも自動検証69/69 PASS、終了時Foundation destroyed |
| Stage Selection | STAGE_SELECT画面 | PASS（後続対応） | StageSelectionController／Viewを追加、56件の自動検証を3回PASS |
| Stage Selection | 未解放ステージ拒否 | PASS（後続対応） | Stage1のみUnlocked、Stage2／3をLOCK表示・選択拒否 |
| Save Data | Mock保存・復元 | PASS（後続対応） | Save→変更→Load一致、Reset、Version 1、Snapshot不変性を40件の自動検証で確認 |
| Save Data | Stage Unlock／難易度別Clear | PASS（後続対応） | UnlockProvider同期、EASY／NORMAL／HARD、Result後の次Stage解放を確認 |
| Save Data | 再接続永続化 | N/A | FoundationではMock Repository指定。DataStore／ProfileStore Providerへの差し替えは後続工程 |
| E2E | 戦闘開始からResult | PASS（実装済み範囲） | COMBAT→Projectile→Hit→Damage→Destruction→Result→MAIN_MENUを確認。Stage Selectと保存は経路外 |

## 4. Studio検証結果

- 初回Studio自動検証: **69 PASS / 0 FAIL / 2 blockers**
- Stage Selection後続検証: **56 PASS / 0 FAIL、3回連続PASS**
- Save Data後続検証: **40 PASS / 0 FAIL**
- 現在の受入ブロッカー: **0件（Foundation Mock範囲）**
- Save Data統合後の実行回数: 4回
- Bootstrap起動・終了: PASS
- Outputの重大Runtime Error: なし
- Server終了ログ: `Foundation destroyed.` を各回確認
- PC／Gamepad／Touch: InputServiceのデバイス状態注入による統合確認。実機モバイル端末では未実施
- Rojo Build: PASS
- `git diff --check`: PASS

### Warning分類

| Warning | 分類 | 影響 |
|---|---|---|
| `FANGのPrimaryPartが設定されていないため、発射演出を初期化できません` | 既知のアセット設定不足 | WeaponPresentationの発射演出が初期化されない。Projectile／Hit／Damage基盤の試験には影響なし |
| `Setting GuiService.SelectedObject to invalid GuiObject` | Studio UIフォーカス警告 | 遷移と入力継続に異常なし。UI破棄時のフォーカス解放改善余地あり |
| 重複Initialize／不正入力Warning | 試験で意図的に発生 | 防御設計が期待どおり動作した証跡 |

## 5. 修正内容要約

後続LUA-063でStage Selection、LUA-061でSave Dataを実装した。Save DataはRepository抽象化、JSON Serializer、Version／Stage／Difficulty Validator、空Migration、Default生成、UnlockProvider委譲、Result保存フロー、Bootstrap Initialize／Load／Destroyを追加した。既存ResultPresentationの通知責務は変更していない。

## 6. 既知課題・残課題

### 承認ブロッカー

なし（Foundation Mock Repository範囲）。

### 非ブロッカーだが追加確認が必要

1. FANGモデルへ有効なPrimaryPartを設定し、WeaponPresentationのWarningと発射演出を再確認する。
2. 実機モバイル端末でタッチ操作、画面比率、入力遅延を確認する。
3. DataStore／ProfileStore Provider実装後、公開環境で再接続E2Eを実施する。
4. 長時間PlayによるMemory／Connection増加をMicroProfiler等で定量確認する。
5. UI遷移時のGuiService.SelectedObject警告を必要に応じて解消する。

## 7. 完了条件に対する判定

| 完了条件 | 判定 |
|---|---:|
| 主要受入項目PASS | PASS（Mock Repository範囲） |
| 回帰不具合なし | PASS |
| 重大障害なし | PASS |
| Foundation完了承認可能 | **YES（Mock Repository範囲）** |

DataStore永続化と実機モバイル・長時間Memory計測は後続課題として分離し、Product FoundationはMock Repository前提で完了承認可能と判定する。
