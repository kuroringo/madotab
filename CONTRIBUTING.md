# 手を入れる方へ

MadoTab は、機能の多さよりシンプルさを優先します。
個人で作っているため、報告や提案への対応はお約束できません。

## 方針

- 切り替えの速さ、正確さ、見やすさにつながる変更を歓迎します。
- それ以外の機能は、原則として足しません。
- 設定を増やす前に、設定がなくても済む方法を考えます。

## 不具合の報告

macOS の版、何をしたか、どうなったか、どうなるはずだったかを書いてください。
決まったアプリでだけ起きる場合は、そのアプリの名前もお願いします。

## ビルドとテスト

Xcode 27 以降が必要です。

```sh
git clone --depth 1 https://github.com/kuroringo/madotab.git
cd madotab
scripts/build.sh    # build/MadoTab.app ができる
xcodebuild test -project MadoTab.xcodeproj -scheme MadoTab
```

`build.sh` は、キーチェーンにある Developer ID で署名します。
なければ、その Mac だけで動く簡易な署名になります。
同じ証明書で署名し続ければ、作り直しても macOS の許可は引き継がれます。
簡易な署名では、作り直すたびに許可をやり直す必要があります。

テストを動かすときは、Xcode の「Signing & Capabilities」で、チームをご自分のものに変えてください。

配布版は、次のコマンドで作ります。Apple の公証まで受けるので、Apple Developer Program のチーム ID が要ります。

```sh
TEAM_ID=… scripts/release.sh
```

文字キーの受け取り口が閉じていることは、次のコマンドで外から確かめられます。

```sh
swift scripts/list-taps.swift 60
```

README の画面の見本は、テストで描いています。

```sh
TEST_RUNNER_MADOTAB_RENDER=/書き出し先 xcodebuild test -project MadoTab.xcodeproj -scheme MadoTab
```

## つくり

| 場所 | 役割 |
|---|---|
| `Switcher/KeyMonitor` | キーを受け取る。⌘ を押していない間は、文字キーの受け取り口を閉じる |
| `Switcher/KeyInterpreter` | 押されたキーの意味を決める |
| `Switcher/SwitcherController` | 一覧を開く、選ぶ、切り替える |
| `Switcher/SwitcherState` | 並んでいるウインドウと、選ばれているもの |
| `Switcher/SwitcherLayout` | 並べ方と、矢印キーで動く先の計算 |
| `Switcher/SwitcherView` | 見た目 |
| `Utilities/Window Management` | 開いているウインドウを探して覚え、前に出す（DockDoor から受け継いだ部分） |

一覧が出ている間は、関係のないキーを裏のアプリに渡しません。
⌘Q で裏のアプリが終了するのを防ぐためです。

裏に隠れたタブは番号を順に試して探しますが、試す数に上限があります。
長く起動し続けたアプリでは、見つからないことがあります。

## DockDoor の修正を取り込む

構成が違うので、そのままでは取り込めません。
ウインドウの見つけ方と前に出し方に関わる修正だけを、読んで移します。

```sh
git remote add upstream https://github.com/ejbills/DockDoor.git
git fetch upstream
git log 70ecc70..upstream/main -- "DockDoor/Utilities/Window Management"
```

逆に、ここで直したものが DockDoor にも役立つ場合は、あちらにも提案してください。

## ライセンス

変更は、GPL-3.0（またはそれ以降の版）で公開されることに同意いただいたものとして扱います。
AI を使って書いた場合は、その旨を書いてください。
