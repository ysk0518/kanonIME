# READMEの画面素材

2026-11-29にkanonIME v1.2.0を実機で撮影しました（ダーク・背景画像なし）。

| ファイル | 内容 |
| --- | --- |
| `keyboard-flick.png` | 日本語12キー |
| `keyboard-qwerty.png` | 日本語QWERTY |
| `conversion.gif` | `k → y → o → u → Space → Enter`で「きょう」を「今日」に変換・確定し、確定後に次の語の予測が出るまで |

キーボード部分（GIFは確認用入力欄も）を切り抜き、幅720pxに縮小しています。画面上部や通知は含めていません。
撮影は `uitest screenCap`（PNG）で行いました。`snapshot_display` はJPEGで保存するため、GIFの差分圧縮が効かず数MBになります。
GIFは全コマ共通の128色のパレットで作り、2コマ目以降は変わった範囲だけを書き込んでいます（Pillow）。

原寸の画像・撮影用の一時ファイルはGit管理外の`.local/readme-media`に保存しています。
