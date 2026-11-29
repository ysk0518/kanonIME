# PCで実行する単体テスト

Node.js 18.20以上を使います。DevEco Studioに同梱されたNode.jsでも実行できます。
初回はこのディレクトリで依存を入れます。

```powershell
cd tests
npm ci --ignore-scripts --no-audit --no-fund
npm test
npm run test:mutations
```

依存の導入後は、プロジェクト直下からも実行できます。

```powershell
node tests/run.cjs
node tests/run.cjs --test-name-pattern "R02:"
node tests/run.cjs --test-name-pattern "P57:"
node tests/run.cjs --test-name-pattern "P58:"
node tests/run.cjs --test-name-pattern "P58b:"
node tests/run.cjs --test-name-pattern "P58c:"
node tests/run.cjs --test-name-pattern "P58d:"
node tests/run.cjs --test-name-pattern "P58e:"
node tests/run.cjs --test-name-pattern "P58f:"
node tests/run.cjs --test-name-pattern "P60:"
node tests/run.cjs --test-name-pattern "P61:"
node tests/run.cjs --test-name-pattern "P62:"
node tests/run.cjs --test-name-pattern "P63:"
node tests/mutations.cjs
```

P63 のログ形式、表示 1 回につき 1 件のフレーム記録、PowerShell のログ照合と統計を端末なしで検証します。 [P63 入力開始時の性能計測](../docs/PERFORMANCE.md)

## CI

[PC tests](../.github/workflows/unit-tests.yml) はPR、mainへのpush、手動実行で動きます。
Windows 2025／Ubuntu 24.04のNode.js 24と、Ubuntu上のDevEco互換Node.js 18.20.1で、
`npm ci --ignore-scripts --no-audit --no-fund` → `npm test` → `npm run test:mutations` を実行します。
正常版の合格に加え、意図的に戻した不具合が期待したアサーションで検出されることを確認します。
テストランナーはNodeの既定レポーターに依存せず、検出チェックで読むTAP形式を指定します。
レポーターの指定は [Node.js公式ドキュメント](https://nodejs.org/api/test.html#test-reporters)、
CIのNode導入・依存導入は [GitHub公式手順](https://docs.github.com/en/actions/tutorials/build-and-test-code/nodejs) に沿っています。

失敗時はGitHubのPRに表示されるチェック、またはActionsの `PC tests` を開き、
対象OS／Nodeの `Run regression tests`・`Verify mutation detection` のログを確認してください。
検出チェックが正常版で止まった場合は、先に通常テストの失敗を直します。

このCIはSDK・署名・ネイティブライブラリを読み込みません。HAPのビルド、ArkTSの製品型検査、
実Mozc・OS・実機の入力確認は別途行います。チェック名をブランチ保護に登録する作業も別です。
GitHub上での初回実行結果は、この変更をpushしてPRを作成した後に確認します。

## 実行対象

端末操作ツールの解析と操作ガードは、`device-tools.test.cjs` が PowerShell を起動し、`tests/fixtures/device` の見本で確認します。実行方法は [開発用の端末操作](../docs/DEVICE_TOOLS.md) を参照してください。

実Mozcのホスト試験は [結合確認](integration/README.md)、Harmony／Web／コンテナの固定入力手順は
[実機確認](device/README.md) を参照してください。通常のPCテストと結果を分けて記録します。
[製品ブリッジの実機結合確認](integration/NATIVE_BRIDGE.md) は専用ohosTest HAPで実行します。

製品の `.ets` ファイルを読み、TypeScript 5.9.3でCommonJSへ変換してNodeのテストランナーで実行します。
入力処理をテスト用に書き直したコピーは使いません。コンパイル結果はメモリ上だけに保持します。

| 対象 | 確認すること |
|---|---|
| `input-behavior.test.cjs` | Gboard基準の決定表と採用行の記載 |
| `emoji-suggestions.test.cjs` | 日本語の読みの完全一致と絵文字候補の上限 |
| `mozc-engine.test.cjs` / `ime-session.test.cjs` | 変換中のDelete、範囲調整後と部分確定後の読みに戻す動作、候補一覧の取消と復旧の違い、直接英語の強調解除と次のDelete |
| `grapheme-delete.test.cjs` / `ime-coordinator.test.cjs` / `english-input.test.cjs` | 複数コードポイントの書記素幅、国旗の末尾からの組み合わせ、本文と英語未確定の削除、読み取り失敗・入力先変更・選択範囲 |
| `composition-position.test.cjs` / `composition-preview.test.cjs` | 部分確定の起点とカーソルが不明な場合の表示更新の省略 |
| MozcEngine | 呼び出す操作・候補ID、部分確定と後続文字、Delete、濁点、UTF-16のカーソル情報 |
| ImeCoordinator | 未確定表示の更新、確定回数、古い入力先・候補、失敗時の保持 |
| CompositionPhase | 候補数から独立した入力中／変換中、日本語・英語のCoordinator状態 |
| MozcEditState | 履歴の再送可否、候補確定範囲、編集・部分確定・リセットによる更新 |
| InputEventTypes / EditorPort | 製品の型宣言をTypeScriptで検査し、必須payloadの欠落・未検証要求のEnginePort渡し・未実装previewCaret・数値方向を拒否 |
| ImeViewModel / ImeViewPublisher | 日本語・英語の表示、候補20件上限、既存の保存キーと更新順、本文を含まない診断メタデータ |
| CompositionPreview | 未確定範囲の起点・前回長、部分確定、取消、英語の復元、入力先・処理世代が変わった後の遅延応答 |
| CompositionCursorSync | 選択通知後の現在位置照合、未確定内のUTF-16位置、入力順・通知更新・入力先変更、Mozcの編集位置との接続 |
| PreviewSelectionReceipt | プレビューAPI応答と選択位置通知の順序、旧待機の取消、API期限切れと後続カーソル操作の抑止 |
| PreviewCaretPlacement | 未確定内のコードポイント移動と位置読み戻し、入力先変更・取消・API期限切れ後の後続移動の抑止 |
| InputEventContract / EditorDirectionMap | 必須データの実行時検証・複製、SDK定数との双方向変換、日本語の矢印の解釈 |
| DirectEnglishInput | プレビュー非対応欄の候補巡回・接頭辞の読み取り・補完、入力先／候補世代・選択状態の照合、成功時のみUndo記録 |
| EnglishCompletionLifecycle | 補完情報の捕捉と成功記録、明示／自動Undo、通常／直接の復元、入力先変更と保護解除、既存キューとの結合 |
| ImeLocalRequests | 配列の準備・言語循環・設定適用、フリック無効時のQWERTY、切替前の確定、貼り付け前確定、失敗・入力先変更・既存キューとの結合 |
| ImeRuntimeBindings / ImePresentation | 設定の既定値と正確な保存値照合、SDK定数を渡すパスワード予測制御、配列・カーソル表示の接続、候補元とrevision・診断情報の収集、実エンジンとの結合 |
| ImeSession | KanonImeの操作振り分け（受付前の入力先・処理世代・外部エディター・カーソル同期、ローカル要求・英語Undo・直接英語・通常経路）、例外時の表示反映、入力先変更・明示破棄・外部エディター空のリセット |
| InputOperationQueue | FIFO、非同期表示までの待機、入力先変更、失敗後の継続、操作の間引き・再送をしないこと |
| EditorOperationQueue | API待機のFIFO、完了時の入力先照合、3秒期限、成否不明の書き込み待機、古いタイマー／結果の破棄 |
| EnglishPrediction / EnglishEngine | 製品辞書と補完処理、Space・Enter・Delete、選択変更、Undo通知、Coordinatorへの接続 |
| EnglishSelectionPolicy | 選択通知の位置による判定、内部編集中の保護、Undoと補完の破棄条件。通知の発生源やOSの未確定終了は推測しない |
| KeyboardSettingsModel / KeyboardSettingsMigration | 既定値、検証、差分・合成、schema 1補完、保存JSON解析、旧設定の移行計算 |
| `settings-menu.test.cjs` | P55のカード構成・遷移先、言語と背景の要約、即時保存の差分、全体リセット、IMEとの同期 |
| `keyboard-settings.test.cjs` / `settings-menu.test.cjs` / `settings-sync.test.cjs` / `mozc-engine.test.cjs` / `ime-session.test.cjs` | P56のスマート入力の既定値・検証・旧データ補完、カードとリセット、IMEへの同期、設定を変更した後の絵文字候補・自動大文字・ピリオド入力 |
| `key-edge-correction.test.cjs` / `ime-session.test.cjs` / `keyboard-settings.test.cjs` / `settings-menu.test.cjs` | P65のローマ字規則、隣接キーと距離、中央・入力モード・入力欄・設定による除外、連打時のキュー内判定、設定の保存・同期・既定値・リセット。実機の横端と中央は [D41／D42](device/README.md) |
| `settings-subpages.test.cjs` | P57のショートカットの上下移動・削除・追加・端での無効判定、サイズからの高さの差分、テーマの未保存判定 |
| `photo-key-palette.test.cjs` | P62の静止画・GIF・ポスターのみ・画像なしの判定と、写真の有無と端末配色を組み合わせたダーク配色の選択 |
| `gaming-effect.test.cjs` | P58の7回タップと2秒境界、解放・設定同期・リセットと輪の上限。P58bの波の距離・経過時間・帯幅・半径・重なり・更新間の通過、5段階の周期と継続時間、速さの検証・移行・同期・リセット、選択名の要約。P58fの配色アンカーと循環補間、ライト／ダークの色表、単色の明るさ、従来の虹とフィーバーの色、保存値の補正・同期・リセット、無効表示の条件 |
| `pachinko.test.cjs` | P58cの日英の確定通知と失敗・重複・旧入力先の除外、ドパガキの設定。P58dの保留上限4、800ms待ちと先入れ先出し。P58eの通常／RUSHの抽選境界、信頼度、RUSHの回数と更新、台本の時間割・段階・停止図柄、保留変化とデバッグ台本 |
| `url-field-key.test.cjs` | P60のURL専用キー。選択肢・保存値の検証、旧データや不正値の補完、保存と再読込、IME同期とリセット、入力欄による表示判定、レイアウトのラジオと翻訳。mutationでは不正値の補完漏れ、URL欄以外への表示、リセット漏れを検出 |
| SettingsRecordPolicy / SettingsPersistence | 未同期差分の先頭・末尾、ACK、重複・古い版、書き込みとflushの順序・失敗 |
| SettingsReceiptState / SettingsRetryTimer / SettingsAckPolicy | 保存／適用の版、ACK待ちの期限、3回の再送、取消済みタイマー、発行済みACK範囲 |
| SettingsSyncCore | 正本／IMEの送受信、保存・適用・ACKの順序、各段階の失敗、適用待ちの再試行 |
| CompositionInput / KanaInput | 文字単位とかなの変更 |
| KeyboardLayout | 間隔、高さ、画面サイズ、フォントサイズによる寸法計算 |
| KeyboardPanelGeometry | パネルの高さ・回避領域・高さ調整中のキャンバス、縦横、フォント倍率、候補段数による初期寸法 |
| HardKeyInput | 物理キーの押下状態、Shift同時押し、特殊キー・未知のキー、機能キーの解放、送る操作 |
| AppStorageKeys | キー定数の一意性、デコレーター引数のキーとの照合、SDKなしの `kanon/` モジュールがAppStorageを参照しないこと |
| SpaceGesture | 仮想時計と指の座標によるタップ・長押し・取消・古い応答の扱い |
| CompositionPosition | 部分確定後の起点をUTF-16単位で進める計算 |

`support/fakes.cjs` の接続は、指定した操作順と固定応答を使う契約モデルです。
実際のMozcの応答を取得した記録ではありません。エディターの偽物もHarmonyOSの実装を再現したものではありません。
起点の計算はKanonImeから抽出した製品関数も実行します。Coordinatorと組み合わせた繰り返し部分確定の確認もありますが、
KanonImeのキュー・呼び出し分岐・AppStorageへの反映全体はまだ対象外です。

## 期待値の根拠

状態別のSpace／Enter／Delete／候補タップの期待結果と既存テストの対応は[入力動作の仕様](../docs/INPUT_BEHAVIOR.md)にまとめています。未採用の提案をテストの期待値として確定しません。

テストの合格は、決めた期待値と実装が一致することを示します。
一般的なIMEの操作として適切かどうかは、対象操作・入力例・比較対象のキーボードを決めて別途仕様確認します。
不具合を戻して失敗する確認も、期待値そのものの正しさを証明するものではありません。

- ユーザーと合意した動作: QWERTYのDelete、部分確定後の後続文字保持、Space長押しによる位置・範囲の変更。
- 整合性の契約: 二重確定しない、取消や入力先変更後に新しい操作へ古い結果を適用しない、文字単位を壊さない。
- Spaceドラッグの採用値は18vp、タップ許容は12vp、1イベントの上限は16移動です（CM-07）。長押し時点の座標を起点とする扱いは継続します。
- 部分確定の追跡起点とカーソルがともに不明の場合は、起点を不明のままにして表示更新を省略します（Q7）。

寸法・候補APIの呼び出し順・失敗時の表示など既存のテストにも実装上の判断が含まれます。
これらを一般的な仕様として承認済みとは扱いません。仕様変更時は根拠とテストの期待値を一緒に更新します。

ローダーはプラットフォームへのimport、動的import、既知のArkUIグローバルを検出した場合に停止します。
HarmonyOSのAPIを空の偽物に置き換えてテストを通すことはしません。
TypeScriptの `transpileModule` はArkTSの型検査・UI構文・製品ビルドの代わりにはなりません。
イベント型テストのみ、製品から取り出した宣言と固定fixtureをTypeScriptの型検査に通します。
アプリ全体の型検査ではありません。受付形UiEventをキュー内で検証・複製し、必須payloadを持つInputEventで内部処理とEnginePortへ渡します。製品全体のArkTS検査は別途リリースビルドで行います。
詳細は[TypeScriptのコンパイラーオプション](https://www.typescriptlang.org/docs/handbook/compiler-options.html)を参照してください。

## 不具合を検出する確認

`mutations.cjs` は通常のテストが通ることを確認した後、次の変更をコンパイラーへ渡す文字列にだけ加えます。
製品ファイルは変更せず、対応するテストのアサーションが失敗した場合のみ検出成功にします。
WindowsのCRLFとLinuxのLFは、対象ソースのメモリ上でLFに揃えてから置換します。
改行形式が異なっても同じ変異を適用し、対象の欠落・重複は引き続き失敗とします。
正常版は毎回全件を実行し、変異版は対応するテスト名のグループを含む全ファイルを実行します。
無関係のグループのロード・コンパイルを省きます。
Node 24以降のテストには30秒の期限を付け、故意に処理を壊して通知が来なくても無期限に待ちません。

| テスト | 故意に戻す不具合 |
|---|---|
| R02 | 未変換の部分予測を通常の全体確定経路へ流す |
| R06 | 部分確定後のかな変更を禁止する |
| R08 | 本文が同じでも未確定表示を再送する |
| R05 | 部分確定後の起点に確定文字数を加えない |
| R11 | 長押し・ドラッグ後の指離しでもSpaceを送る |
| R12 | 古いドラッグの失敗通知で新しい操作を取り消す |
| P02 | エンジンのphaseを無視して、候補数から変換中と判定する |
| P03 | 残り未確定がある部分確定で編集方針をリセットし、消費済みの履歴を再送可能にする |
| P05 | 表示候補の20件上限を外す |
| P06 | 未確定範囲の世代照合を外し、古い完了が復元後の範囲を更新する |
| P07 | Coordinatorの必須データ検証を外す／未確定なしでも矢印をエンジン内移動に変える |
| P08 | キューの入力先照合を外す／前の操作の完了を待たずに実行する |
| P09 | 英語のSpaceで候補を選択せず消す／候補選択中のDeleteで選択解除をせず文字を削る |
| P10 | 旧設定のキー間隔補完を外す／差分適用で未編集の設定を既定値へ戻す |
| P11 | 送信対象の先頭を後続編集で変更する／ACK済み差分を残す／flushを省略する |
| P12 | 未発行ACKを受け入れる／再送上限を増やす／完了済みACK待ちへ古いタイマーを適用する |
| P13 | 適用待ちだけの再試行を止める／適用完了を待たずACKする／適用中の新しい編集を照合しない |
| P16 | 未確定の取消で終了操作を省略する／入力先変更後に新しい欄を終了する |
| P17 | 完了時の入力先照合／完了済みタイマーの無視／成否不明の書き込み待機／新入力先のキュー開始を省略する |
| P18 | 内部編集中の選択保護を外す／範囲選択をカーソルだけの通知として扱う |
| P20 | カーソル同期の入力先照合・起点補正・通知更新確認を外す／プレビュー位置通知前に進む／別の位置を受領と扱う／Mozc位置を検証しない |
| P21 | 未確認のカーソル配置でも入力欄位置を取り込む／配置失敗を整合済みと扱う |
| P22 | カーソル移動後の位置読み戻しを検証しない／取消や入力先変更後も後続の移動を発行する |
| P23 | SDKの左右対応を逆にする／呼び出し元のpayloadをそのまま使う／不正な方向を通す／位置確認を範囲指定で代用する |
| P24 | 全単語を重ねて挿入／古いrevisionで照会／入力先変更後も本文を照会／失敗をUndoへ記録／Enterで先に送信／古い入力先や範囲選択から接頭辞を採用／読み取り後の候補照合を省略 |
| P25 | 明示UndoをDeleteへ流す／復元起点を単語末尾にする／入力先変更後も復元／Undo位置を接頭辞長で計算／表示復元の保護を省略・解除しない |
| P26 | 切替失敗・入力先変更を無視／保存後に旧欄へ表示／フリック無効の循環で旧配列を使う／貼り付け前確定を省略・失敗と入力先変更を無視 |
| P27 | パスワード種別を省略／古いカーソル照会で新欄を更新／既定値を保存済みと誤認／最終配列を固定／直接英語の候補元・revision・診断候補元を取り違える／古い入力先の候補表示を発行 |
| P28 | 配列切替後の未確定範囲リセットを省略し、次の入力へ古い起点を持ち越す |
| P34 | 合意済みの変換中Deleteを提案扱いへ戻す |
| P35 | 読みに戻した後も候補を強調する／入力中の「取消」でもBackspaceを送る |
| P36 | 直接英語の候補選択中Deleteを本文削除へ流す |
| P37 | 地域指示記号を1個ずつ削除する／本文や英語未確定の削除幅を1単位に固定する |
| P38 | 不明な起点を位置0で補う／起点が不明でも表示更新へ進む |
| P56 | 絵文字候補・自動大文字・スペース2回でのピリオド入力のオフ設定をそれぞれ無視する |
| P57 | 末尾のショートカットの下移動を許す、高さスライダーの値を無視する、テーマの横位置の変更を見落とす |
| P58 | タップ間隔がちょうど2秒のときに回数を維持する、リセットで再ロックする、未解放でメニューに表示する、上限で最新側の波紋を消す |
| P58b | 波の最大半径を無視する、重なった強い波を後続の弱い波で上書きする、速さによる周期の変化を無視する、リセットで速さを保持する |
| P58c | 大当たりをリーチにする、変換確定の通知を削除する |
| P58d | 保留を5つ受け付ける、大当たりの赤と金の比率を変える、799msでリールを始める、最後の保留を先に消化する、ハズレで左右がそろう |
| P58e | RUSHの残りを7に戻す、通常時に偶数でRUSHへ入る、3つ保留時のハズレを短縮しない、白からの保留変化を省く、9→1の折り返しを壊す、擬似連×3を追加しない |
| P58f | 最後のアンカーから最初の色へ戻らない、単色の明るさを固定する、不正な単色を白にする、リセットで配色を保持する、フィーバーのフラッシュに選択中の配色を適用する、フィーバー中に配色と速さの設定を有効にする |
| P62 | ポスターのみの背景を見落とす、写真があっても端末の配色に従う |

## 別に確認すること

P62はSDKに依存しない画像有無と配色の判定を確認します。実機では端末のライト／ダーク両方で、キー面の不透明度、各配列とプレビューの色、ドパガキの演出、画像の追加・解除時の切り替え、候補欄・ツールバー・パネルの配色を確認します。

HarmonyOS SDKによるリリースビルド、実際のMozcとの結合、ネイティブ・Web・コンテナへの入力、
表示・ArkUIのタッチ配送・Watchによる取消は別の確認が必要です。既存の `entry/src/ohosTest` もこのコマンドでは実行しません。
設定の実保存・通知・ACK配送、KanonIme全体の自動テスト、GitHubでのCI初回実行は未確認です。
P02の英語phaseは偽物のEnginePortで契約を確認し、P09は実際のEnglishPrediction・EnglishEngineを使います。
英語のUI通知は偽物のPortへ渡します。実際のAppStorage接続はEnglishRuntimeに限定し、PCテストから除外します。
P18は既存の英語選択方針を分離して実行します。編集中フラグ解除後に遅延した内部通知を受ける場合も、現状の位置不一致の扱いを確認します。
この通知をユーザー操作と証明するテストではありません。同位置の通知からOSプレビュー終了を判別することもできず、日本語への共通適用は未実施です。
P20の日本語同期は英語の破棄方針を共通適用せず、現在の入力欄位置を照会して未変換の未確定内だけを編集します。
P21は未確定表示とカーソル配置の成功を分け、配置失敗後の通知でエンジンの挿入位置を上書きしないことを確認します。
配置成功後の同期再開、古い通知の破棄、入力先変更・表示書き込み失敗も対象です。Web側のカーソル描画を模擬して保証するものではありません。
P22ではPreviewCaretPlacementをSDKなしで実行し、入力欄の既知の未確定範囲内だけを1コードポイントずつ移動します。
位置はUTF-16で検証し、APIエラーは保持して自動再送しません。APIキューの既存期限で取消し、遅い応答後の後続移動を発行しないことも確認します。
カーソル移動にも製品PreviewSelectionReceiptを接続し、通知とAPI応答のどちらが先でも両方を待つこと、別位置の通知では先へ進まず、既存期限で待機を取り消すことを確認します。
実EditorAdapterのタイムアウト通知・入力先変更への配線、各入力欄が実際に1コードポイント移動するかは実機確認と分けます。絵文字の単体試験を全入力先の実機検証と扱いません。
予測候補・確定効果・未確定表示の接続も製品MozcEngine／Coordinator／CompositionPreviewで確認しますが、実SDK接続全体の単体テストではありません。
通知待機は既存APIキューの期限・入力先変更で取消し、期限切れ後にカーソル操作を発行しません。純粋な通知待機モデルの合格と、各入力欄で実通知が配送される確認は区別します。
表示テストは純粋なモデルと偽物の表示Portで実行します。P27では表示入力の収集もImePresentationへ分離し、実英語／日本語エンジンとCoordinatorを接続して確認します。AppStorageへの実書き込みとArkUI描画、KanonIme全体の起動・通知の配線はPCテストの対象外です。候補上限や診断キーの扱いは既存挙動の維持を確認しています。
未確定範囲はCompositionPreviewを通す経路まで確認します。Coordinatorと組み合わせた部分確定のテストもありますが、
KanonIme全体・実EditorAdapter・OSの入力欄を通す確認ではありません。
`provisional` とした位置取得失敗時の0補完は、既存の暫定挙動の記録です。
必須データ検証では欠落、非整数、NaN、不正なモード・端指定を拒否します。
空文字や符号付き候補IDは既存経路に渡します。方向は4つの名前に制限し、端指定との同時指定を拒否します。SDK値との対応は供給する定数を変更して双方向に検査します。実SDKの呼び出し・通知配送と実エンジンの候補ID範囲の検査は別途行います。
直接英語の補完・ローカル要求の処理は、Coordinatorの入口テストだけでは保証しません。
P24では直接英語をDirectEnglishInputへ分離し、実EnglishPrediction・CoordinatorとEditorモデルを接続して実行します。
読み取り中の入力先変更・候補revision更新・範囲選択・予測禁止を制御し、古い候補の補完を拒否することを確認します。
P24時点ではSDKへの接続、属性取得、KanonImeの経路選択全体、Undoの受付・プレビュー復元、配列設定等のローカル要求は別の確認です。
P25ではUndo受付・プレビュー復元・通常英語の補完記録もEnglishCompletionLifecycleへ分離し、実Engine・Coordinator・CompositionPreviewと接続します。
P26はImeLocalRequestsへ配列と貼り付け前確定を分離し、実Coordinator・EnglishEngine・MozcEngine・CompositionPreview・既存入力キューへ接続します。Mozc応答・保存と表示のPortは固定モデルで、実Preferences／CommonEvent／KanonIme全体のPC試験ではありません。
失敗時の本文保持に加え、貼り付け要求自体を送らないことを確認します。下位のrecovery-holdだけで上位の判定漏れが隠れないようにするためです。設定保存の例外は自動再送せず、先に適用済みの配列を巻き戻す仕様は追加していません。
P27のImeRuntimeBindingsは記録用の読み書きPortを使い、ImeLocalRequests・実Coordinator・既存キューと接続します。SDKの入力種別は定数値を外から渡し、番号を仮定しません。AppStorageImeBindingsの実接続はArkTSビルドと固定欄の実機確認で扱います。古い入力先のカーソル結果を破棄するテストは、同じ欄でのあらゆる通知順の保証ではありません。
P28は分離した入力・補完・Undo・未確定範囲・設定接続・候補表示・既存キューを接続して連続操作を確認します。補完Undo→貼り付け、設定保存待ち→追加入力、直接入力→Undo→記号、かなと記号→貼り付け→次の入力、入力先変更、確定失敗を扱います。明示したシナリオのイベントを製品モジュールへ渡し、KanonImeのルーターをコピーしたり、SDK importを偽物へ置き換えたりしません。
テストの既定値と通常の操作仕様の違いは引き続き「期待値の根拠」で区別します。PC、製品ブリッジ、画面上のキー操作は別の確認です。GitHub上のCIはPR公開後の初回実行を確認します。
Editorモデルは新規プレビューによる選択範囲の置換を表現します。SDK全体や選択通知の配送を模擬するものではなく、固定欄の実機結果と区別します。
Spaceで本文を変更しない直接入力の操作、接頭辞40文字・位置4096上限は従来の方針であり、他IMEの一般的な仕様として承認済みとしません。
操作キューは単独のテストに加え、MozcEngine・Coordinator・CompositionPreviewとEditorモデルを接続し、
QWERTYのk→iが未確定表示の完了を待つことを確認しています。ネイティブ接続は固定応答です。
キュー単体は実行中の処理を中断せず、無応答の期限も管理しません。実行中の入力先照合とOS APIの失敗処理は別の責務です。
英語の候補8件上限・40文字制限・初期辞書・候補なしのSpaceの扱いは既存挙動の確認です。
一般的な他IMEとの比較を完了した仕様とは扱いません。補完を戻した後の最終的なOSプレビュー表示と、
KanonImeの直接英語経路・入力先通知全体は未確認です。
設定のテストは実PreferencesやPersistentStorageを使用せず、Modelと移行計算の製品ソースを実行します。
移行前のGSKV読み取り・書き込み・一次保存元の優先順位、移行後の再起動、背景画像の別保存・同期は対象外です。
設定範囲の数値やレコード構造は現在の製品契約を確認しており、設定UIの使いやすさの判断とは別です。
P11では製品のレコード更新計算と保存関数を、時計値・記録用StoragePortで確認します。
Preferences自体やRepository全体を動かすテストではありません。flush失敗時の実ストレージの残り方、
Repositoryのメモリ採用・AppStorage通知、通知の送信・再送・ACK待ちの時間制御は別途確認が必要です。
保存データの比較はJSON内容で行い、実行時のクラスのprototypeは永続化の契約に含めません。
P12は仮想時計と表示・ログの記録用PortでReceiptとRetryの製品コードを実行します。
P12単体では通知配送・送信元フィルター・送受信全体は対象外です。SDK不要の送受信処理はP13で接続して確認します。
再送は初回送信に加えて最大3回、間隔2秒という既存値を維持しています。保存済みはACK受領と同義ではありません。

P13は製品のSettingsSyncCoreを正本／IMEの2インスタンスで接続します。通知は明示的に配送し、
保存は製品のRecordPolicy・Persistenceを使う記録用Port、適用は制御できるコールバックを使います。
CommonEvent接続と実Preferences、KeyboardControllerの実適用・再起動は対象外です。
P12単体では対象外だった送信元フィルター・受信／保存キュー・送受信プロトコルの正常・失敗経路をここで確認します。
仮想時計と有限のPromiseチェーンの処理で同期し、実時間のsleepは使いません。

P15は固定Web入力ページの配信範囲と送信拒否を確認します。P16はPreviewLifecycleの「空への置換→終了」、失敗時の停止、入力先世代の照合を確認します。
Editorモデルでは空のプレビューもセッションを保持します。実機で発見した部分確定後の全削除・再入力は [D14](device/README.md) で別途確認します。

P17は製品EditorOperationQueueへ仮想時計・遅延Promise・固定クライアントを渡し、SDKを読み込みません。
APIを発行する前と完了した後の世代、書き込みの期限切れから遅い完了、エラーと空の読み取り、読み書きのFIFOを確認します。
PreviewLifecycleも接続し、古い欄のclear完了で新しい欄のfinishが呼ばれないことを確認します。
EditorAdapterのSDK呼び出し・選択通知・エラーコード取得の実接続、OSへ発行済みの処理の取消、描画結果はこの単体試験の対象外です。
3000msは現在の実装値を維持したテストであり、他IMEとの比較を完了した期限の推奨値ではありません。
