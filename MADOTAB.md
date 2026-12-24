# MadoTab

DockDoor 1.42.7 を土台にした、⌘Tab でウインドウを切り替えるだけの自分用アプリ。ライセンスは DockDoor と同じ GPL-3.0。

- 作り方: `scripts/build-private.sh` → `build/MadoTab.app`（Developer ID で署名するので、入れ替えても許可は残る）
- 本家の改良を取り込む: `git fetch upstream --tags && git merge <タグ>` のあと、消した機能が戻っていないかを確かめてビルドする
- 自動更新は無い。本家の更新が入ると、消した機能が戻るため

## 本家から変えたところ

- 削除: ジェスチャー、ウィジェット、Dock の固定、使用中アプリの印、設定画面の大半（1枚に作り直し）、音楽、カレンダー、AppleScript の窓口（ウインドウ画像を渡せた）、Sparkle、Pro の宣伝、本家への報告リンク
- ウインドウの題名をディスクに残すのは24時間まで（`WindowOrderPersistence.retention`。起動時・1時間ごと・スリープ復帰時に消す）
- 文字キーを受け取るのは、ショートカットの修飾キーを押している間と、切り替え画面が出ている間だけ（`KeybindHelper.updateKeyTap`）。それ以外は event tap を無効にするので、OS から渡されない
- Dock の機能がすべてオフなら、マウスのクリックも受け取らない（`DockObserver.needsEventTap`）
- 切り替え画面が出ている間は、関係のないキーを飲み込む（⌘Q が裏のアプリに届かないように）
- 待ち時間なしで開く。プレビューは小・中・大（`PreviewSize`）。ウインドウの画像は、撮った時点で表示サイズまで縮めて持つ
- 既定値: ⌘Tab に割り当て、Dock のプレビュー・演出・ウインドウ操作のボタンとキーはオフ
- 表示名は `scripts/rename-strings.py` がビルドの最後に差し替える。ソースの文言は本家のまま
