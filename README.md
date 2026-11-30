# kanonIME

HarmonyOS向けの日本語・英語キーボード。Mozcによる日本語変換と、12キーフリック・QWERTYに対応しています。キー配置や操作は Samsung キーボードを基準にしています。

最新版は [1.3.1](https://github.com/ysk0518/kanonIME/releases/tag/v1.3.1) です。変更点は[変更履歴](CHANGELOG.md)を参照してください。

## キーボード

| 12キー | QWERTY |
| --- | --- |
| <img src="docs/media/keyboard-flick.png" alt="kanonIMEの日本語12キー配列" width="360"> | <img src="docs/media/keyboard-qwerty.png" alt="kanonIMEの日本語QWERTY配列" width="360"> |

入力 → 変換 → 確定の操作例です。確定すると、次に続く語の予測が出ます。

<img src="docs/media/conversion.gif" alt="日本語QWERTYで「きょう」を入力し、スペースで「今日」に変換して確定すると、次の語の予測候補が出る操作" width="520">

## 主な機能

- 日本語・英語の12キーフリック／QWERTY、ケータイ入力、数字・記号・絵文字の入力
- 日本語の予測変換と、確定後に次の語を出す予測。予測候補に絵文字も出します
- 英語の単語補完、文頭の自動大文字、スペース2回でピリオド
- 日本語のローマ字入力で、押し間違いの補正（キーの境目の押し間違いと、打ち間違いへの正しい語の候補）
- 候補の長押しで学習を削除、文節範囲・入力位置の調整
- クリップボード履歴・ピン留め、テキスト編集
- 端末設定に追従するライト／ダーク配色、画像・GIFの背景
- キーボードの高さ・キー間隔・候補の文字サイズと段数・振動・キー音・ツールバーのカスタマイズ

12キーの「あA1」で日本語・英語・数字、QWERTYの「あA」で日本語・英語、🌐で12キー／QWERTYを切り替えます。詳しい操作は[使い方](docs/USAGE.md)を参照してください。

## 導入

1. DevEco Studioでリポジトリのルートを開き、依存関係を同期します。
2. 自分の端末向けの署名を設定し、**release**モードでビルド・インストールします。
3. 端末の入力方式でkanonを選択します。

開発環境はWindows・DevEco Studio 6.1系・HarmonyOS SDK 6.1.1（API 24）・arm64です。署名・コマンド・FULLモードの注意点は[開発ガイド](docs/DEVELOPMENT.md)にまとめています。

開発中です。入力欄によって未確定表示などの対応が異なります。[検証記録](docs/KANON_VALIDATION.md)と[実機確認](tests/device/README.md)を参照してください。

## 資料

- [変更履歴](CHANGELOG.md)
- [使い方・設定](docs/USAGE.md)
- [ビルド・実機導入・開発](docs/DEVELOPMENT.md)
- [テストの実行方法](tests/README.md)・[実機操作の道具](docs/DEVICE_TOOLS.md)・[速さの計測](docs/PERFORMANCE.md)
- [入力動作の仕様](docs/INPUT_BEHAVIOR.md)・[実装仕様](docs/KANON_SPEC.md)

## ライセンス

独自部分は[MIT License](LICENSE)。OpenHarmonyの元サンプルに由来するコードはApache-2.0の表記を保持しています。
Mozc・辞書・依存ライブラリのライセンスは[使用OSS一覧](third_party/README.md)と[NOTICE](NOTICE)を参照してください。
