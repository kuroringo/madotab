<div align="center">
<img src="docs/icon.png" alt="" width="112">

# MadoTab（窓タブ）

⌘Tab で、アプリではなくウインドウを切り替える Mac 用アプリ

日本語 · English · 한국어 · 繁體中文 ほか
</div>

![⌘Tab を押すと、開いているウインドウが縮小画像で並ぶ](docs/switcher.png)

*English: MadoTab ("window tab") replaces Cmd+Tab on macOS so that it switches between windows instead of apps. Hold Command, pick a window with Tab, the arrow keys or the mouse, and let go. That is all it does. No network access, no automatic updates. It is a cut-down, modified version of [DockDoor](https://github.com/ejbills/DockDoor) and not an official one. Built for macOS 26 or later on Apple silicon; tested only on macOS 27. [GPL-3.0-or-later](LICENSE).*

*한국어: MadoTab은 ⌘Tab으로 앱이 아니라 윈도우를 전환하는 macOS용 앱입니다. 화면이 한국어로 표시됩니다.*

*繁體中文：MadoTab 讓 ⌘Tab 切換的是視窗，而不是 App。介面支援繁體中文。*

macOS の ⌘Tab は、同じアプリのウインドウが何枚あっても1つにまとめて表示します。
MadoTab は、開いているウインドウを1枚ずつ並べます。

シンプル、極力シンプルに。
キーボード操作で必要最小限のことだけができるアプリにしました。

## 入れ方

1. [Releases](https://github.com/kuroringo/madotab/releases) から zip をダウンロードして展開し、`MadoTab.app` を「アプリケーション」フォルダに入れます。
2. MadoTab を開くと設定が出るので、「権限」にある2つをどちらも許可します。

自分でビルドする方法は [CONTRIBUTING](CONTRIBUTING.md) にあります。

## 使い方

| 操作 | 動き |
|---|---|
| ⌘Tab | 一覧を開く。素早く1回押すと、直前のウインドウに切り替わる |
| ⌘ を押したまま Tab、⇧Tab、矢印キー | ウインドウを選ぶ（マウスでも選べる） |
| ⌘ を離す | 選んだウインドウに切り替える |
| Esc | 切り替えずに閉じる |

- 先頭はいつも現在のウインドウで、あとは最近使った順です。
- 多すぎて画面に入らないときは、入るまで画像が小さくなり、それでも入らなければスクロールします。
- ブラウザのタブは、ウインドウ1枚につき1つにまとまります。
  Finder やターミナルなど macOS 標準のタブは、1つずつ並びます。

## 設定

メニューバーの窓のアイコンから開きます。
アイコンを消した場合は、「アプリケーション」フォルダから MadoTab を開くと設定が出ます。

| 項目 | 選べるもの |
|---|---|
| ログイン時に起動 | オン、オフ |
| メニューバーのアイコン | 表示、非表示 |
| プレビューサイズ | 小さい、中くらい、大きい |
| 最大列数 | 自動、2〜6 |

画面の言語は、Mac の設定に合わせて選ばれます。
日本語、英語、韓国語、繁体字中国語のほか、DockDoor から受け継いだ約30の言語で表示できます。

## 必要なもの

macOS 26 以降の Apple Silicon の Mac と、次の2つの許可が必要です。

| 許可 | 使いみち |
|---|---|
| アクセシビリティ | ⌘Tab を受け取り、ウインドウを前に出す |
| 画面収録 | ウインドウの縮小画像を作る |

macOS の版によって、設定画面での名前が少し違います。

動作を確かめたのは macOS 27 だけです。

## プライバシー

- **通信しません。** 自動更新もありません。
- **普段の文字入力は届きません。** 文字キーを受け取るのは、⌘ を押している間だけです。
- **ウインドウの画像は保存しません。** メモリに置くだけです。
- **ウインドウの題名は、24時間で消します。** 並び順を覚えるために、この Mac の中にだけ保存します。

## 由来

MadoTab は、[ejbills](https://github.com/ejbills) さんの [DockDoor](https://github.com/ejbills/DockDoor) 1.42.7 を改変したアプリです。
どのアプリのウインドウも見つけて前に出す仕組みは、ejbills さんと [DockDoor に貢献された方々](https://github.com/ejbills/DockDoor/graphs/contributors)が作りました。
切り替え画面、キー操作、設定、アイコンは、MadoTab のために新しく作っています。
変更には Claude を使いました。

DockDoor の公式の版ではないので、MadoTab の不具合を DockDoor に報告しないでください。

## 応援

MadoTab は無料で、機能の制限もありません。
気に入ったら、まずは土台を作った [DockDoor](https://dockdoor.net/donate) への応援をお願いします。
MadoTab への応援は、[GitHub Sponsors](https://github.com/sponsors/kuroringo) で受け付けています。

## ライセンス

[GPL-3.0](LICENSE)（またはそれ以降の版）です。
著作権と、使っている部品のライセンスは [NOTICE](NOTICE) に、ビルドの方法と参加のしかたは [CONTRIBUTING](CONTRIBUTING.md) にあります。
