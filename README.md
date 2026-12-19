<div align="center">

<img src="docs/images/icon.png" width="128" alt="Seseragi のアイコン。紺から青緑の地に、3 本の水の流れ">

# Seseragi

X のタイムラインを、軽くて詰まった表示で読む Mac アプリ。

[![CI](https://github.com/ninjin0802/seseragi/actions/workflows/ci.yml/badge.svg)](https://github.com/ninjin0802/seseragi/actions/workflows/ci.yml)
[![リリース](https://img.shields.io/github/v/release/ninjin0802/seseragi?label=release&color=127a96)](https://github.com/ninjin0802/seseragi/releases)
![macOS 27 以降](https://img.shields.io/badge/macOS-27%2B-12506a)

[ダウンロード](https://github.com/ninjin0802/seseragi/releases/latest) ・ [入れ方](#入れ方) ・ [仕組み](#仕組み) ・ [使う前に](#使う前に)

<img src="docs/images/window.svg" alt="画面の図。左に小さなドック、右にホーム・通知・トレンドの 3 列が並ぶ">

<sub>画面の図です。投稿と名前はすべて作り物です。</sub>

</div>

## できること

| | |
|---|---|
| **列を並べる** | ホーム、通知、検索、トレンド、プロフィール、リストを、1〜10 列まで横に並べます。順番も幅も、引いて変えられます |
| **静かに読む** | 広告とおすすめユーザーを隠します。言葉や正規表現でのミュートは、期限も付けられます |
| **流れていく** | 10〜120 秒ごとに新しい投稿を取り、いちばん上を見ているときだけ、静かに流します |
| **その場で書く** | 投稿も返信も、一覧の上に開く小さな欄で書けます。画面は切り替わりません |
| **ちらっと見る** | アイコンにマウスを置くか、トラックパッドを押し込むと、その人の最近の 3 件が出ます |
| **切り替える** | 複数のアカウント、ライトとダーク、文字の大きさ |

### 指とキー

| 操作 | 動き |
|---|---|
| 2 本指で横に払う | 列を送る（1 列のときは戻る） |
| 2 本指で 2 回たたく | その列で戻る |
| 下に引っ張る | 更新する |
| 投稿をクリック | 選ぶ。もう一度で開く |
| 右クリック | 投稿のメニュー |
| <kbd>⌘</kbd><kbd>N</kbd> / <kbd>R</kbd> | 新しい投稿 / 選んだ投稿に返信 |
| <kbd>⌘</kbd><kbd>1</kbd> 〜 <kbd>6</kbd> | 画面を移る |
| <kbd>⇧</kbd><kbd>⌘</kbd><kbd>P</kbd> | X のもとの表示と切り替える |

## 仕組み

中身は本物の x.com です。アプリは X の API を呼ばず、届いたページの見た目だけを、手元で組み直します。

```mermaid
flowchart LR
    X["x.com"]

    subgraph Mac["あなたの Mac"]
        direction LR
        subgraph Web["WKWebView（列ごとに 1 枚）"]
            Page["X のページ<br>ログイン・通信・投稿"]
            Script["差し込み Web/<br>印を付ける・隠す・並べ直す"]
        end
        Shell["外枠 App/<br>ドック・列・設定<br>Swift + SwiftUI"]
    end

    X <-->|"通信はページだけ"| Page
    Page -->|"届いた画面"| Script
    Script -->|"手元の見た目だけ"| Page
    Script <-->|"画面の種類・件数など"| Shell
```

新しい投稿が届いてから、画面に出るまで：

```mermaid
sequenceDiagram
    participant A as アプリ
    participant P as X のページ
    participant S as 差し込み
    A->>S: 決めた間隔がたった
    S->>P: 画面を切り替えて戻る
    P->>P: 新着を X から受け取る
    S->>S: 広告とミュートを隠し、並べ直す
    S-->>A: 隠した件数だけを知らせる
    S->>P: いちばん上へ静かに流す
```

守っていること：

- **パスワード、Cookie、トークンには触りません。** ログインは x.com のページで行い、状態は WebKit が保管します
- **いいね、リポスト、返信、投稿、フォローは、あなたが押したときだけ。** ページの本物のボタンを通します
- **投稿の中身を集めません。** 保存も、外への送信もしません。解析の仕組みも入れていません
- **X の画面が変わっても、読めなくはなりません。** 目印が見つからなければ、その機能だけを止めて、もとの表示で続けます

くわしくは[仕様書](docs/specs/app-spec.md)にあります。

## 入れ方

**必要なもの：** macOS 27 以降、Apple シリコンの Mac

1. [リリースページ](https://github.com/ninjin0802/seseragi/releases/latest)から `Seseragi-x.y.z.zip` を落として開き、`Seseragi.app` を「アプリケーション」へ移します
2. 開くと警告が出ます。Apple の公証（有料の開発者登録が要ります）を受けていないためです
3. 「システム設定」の「プライバシーとセキュリティ」を下へ送り、「[このまま開く](https://support.apple.com/ja-jp/102445)」を押します
4. x.com のログイン画面が出るので、ログインします

気になる方は、自分で組み立ててください。Xcode 27 があれば 1 行です。

```sh
git clone https://github.com/ninjin0802/seseragi.git && cd seseragi && ./build.sh && open build/Seseragi.app
```

## 使う前に

- **個人が作った非公式のアプリです。** X Corp. とは関係がなく、承認も受けていません
- **X の規約に触れると判断され、アカウントが制限される可能性がないとは言えません。** 考えたことは[仕様書の 13 章](docs/specs/app-spec.md#13-規約とアカウント停止のリスク)に書きました。納得できる方だけ、自分の責任で使ってください
- X の画面は予告なく変わります。表示が崩れたら、<kbd>⇧</kbd><kbd>⌘</kbd><kbd>P</kbd> でもとの表示に切り替えられます

## 開発

```sh
swift test     # 作り物のページで 110 件。X には通信しません
./build.sh     # build/Seseragi.app
```

main へは、かならずこの順で入れます。

```mermaid
flowchart LR
    B["ブランチ"] --> PR["PR"] --> R["レビュー"] --> C{"CI<br>テスト・脆弱性・秘密情報"}
    C -->|緑| M["main"]
    C -->|赤| B
    M -->|"版を上げたとき"| T["タグとリリースを<br>自動で作る"]
```

| 場所 | 中身 |
|---|---|
| `App/` | 窓、列、ドック、設定（Swift） |
| `Web/` | ページに差し込むもの。X の要素の見つけ方は `markers.js`、新しい版の X の組み直しは `modern.js` |
| `Tests/` | 手書きの見本ページと、画面ごと・動きごとのテスト |
| `docs/specs/` | 仕様書。振る舞いは、先にここを直します |

版ごとの違いは[変更履歴](CHANGELOG.md)へ。

## クレジット

作った人：[ninjin](https://github.com/ninjin0802)

名前、アイコン、絵はオリジナルです。「X」は X Corp. の商標です。
