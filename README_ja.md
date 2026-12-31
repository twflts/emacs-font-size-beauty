# font-size-beauty

![アイキャッチ](assets/ec.png)

> English version: [README.md](README.md)

__font-size-beauty__ は、GUI 版 Emacs のフォントと表示の課題を解決する Emacs Lisp パッケージである。

英語と日本語のフォントを別々に指定すると、全角と半角の幅が合わず、次の図のように表や桁がずれる。__font-size-beauty__ は、フォント・モニタ・拡大率に合わせて、この幅を自動でそろえる（確認済みの環境は[動作環境](#動作環境)、残るずれは[制限事項](doc/details_ja.md#制限)を参照）。

![before_after](assets/before_after.png)

英語と日本語を別々のフォント指定にするとき、英語のフォント幅の 2 倍は日本語のフォント幅と一緒にならない場合が多い（半角 2 文字分が全角 1 文字の幅と揃わない）。そのため `face-font-rescale-alist` を使用しフォントの大きさや幅などを確認しながらスケーリングを手動で設定する必要があるが、モニターの DPI や OS・環境によって差異が生まれるため、環境ごとに調整が必要になる。

それを __font-size-beauty__ は解決する。GUI 版 Emacs で複数のフォント（英数字・日本語・絵文字など）が混在しても、全角文字と絵文字を半角の 2 倍の幅（2 セル）にそろえ、文字サイズを CSS の px と同じ意味（論理 px）で指定できる。

たとえば英数字に Consolas、日本語に BIZ UDGothic を指定すると、無設定のままでは半角 2 文字と全角 1 文字の幅が合わず、表やインデントの表示がずれる。本パッケージは、使用するフォント・モニタ・HiDPI 拡大率を問わず、実寸の測定に基づいて文字幅と大きさを自動調整する。


## Quick Start

`font-size-beauty.el` と `font-size-beauty-diag.el`（[診断](#診断)で使う）を同じディレクトリに置く。以下の設定は `init.el` に書く。

```elisp
(add-to-list 'load-path "/path/to/font-size-beauty/")
(require 'font-size-beauty)
;; 診断のコマンドは、実行したときに読み込む
(autoload 'font-size-beauty-diag "font-size-beauty-diag" nil t)
```

文字種（`ascii`・`japanese`・`emoji` や各種スクリプト名）ごとにフォント名の候補リストを配列で指定する。各リストの先頭から探索して最初に存在するフォントが使われるため、1 つの設定で全ての OS に対応できる。

全角文字と記号の表示には、全角フォントを拡大して 2 セル幅にそろえる「方式 A」と、端末エミュレータのように字形を拡大せず送り幅だけを 2 セルにする「方式 B」がある（違いは[全角文字と記号の表示方式の選び方](#全角文字と記号の表示方式の選び方)を参照）。

```elisp
(setq font-size-beauty-fonts
      '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
        (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP" "MS Gothic")
        (hangul "Malgun Gothic" "Apple SD Gothic Neo" "Noto Sans CJK KR")
        (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji"))
      font-size-beauty-size 14
      font-size-beauty-min-physical-size 2.8
      ;; 表示方式 A
      font-size-beauty-wide-width t
      font-size-beauty-cjk-fit 'rescale
      ;; 表示方式 B を使う場合は上の 2 行をコメントアウトして以下を有効にする
      ;; font-size-beauty-wide-width nil
      ;; font-size-beauty-cjk-fit 'pad
      )
(font-size-beauty-mode 1)
```

OS ごとの分岐を書かずに、同じ論理 px の大きさで表示できる。`japanese` の最後の `MS Gothic` は、日本語の追加フォントがない Windows でも候補が残るように指定している。次の 2 点に注意する。

- 方式 A は、同じ Emacs のターミナルのフレームの文字幅も変える
- `font-size-beauty-min-physical-size` は、画面上の文字の高さが指定した mm を下回るとき、`font-size-beauty-size` より大きく表示する。不要なら指定しない

期待どおりに表示されない場合は、[確認と対処](#確認と対処)を参照する。

Emacs 29 以降に標準で組み込まれている `use-package` を使う場合は次のように書く。`:load-path` で配置ディレクトリを指定し、`:custom` で各オプションを設定したあと `:config` でモードを有効化する。

```elisp
(use-package font-size-beauty
  :load-path "/path/to/font-size-beauty/"
  :custom
  (font-size-beauty-fonts
   '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
     (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP" "MS Gothic")
     (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji")))
  (font-size-beauty-size 14)
  (font-size-beauty-min-physical-size 2.8)
  (font-size-beauty-wide-width t)
  (font-size-beauty-cjk-fit 'rescale)
  :config
  (font-size-beauty-mode 1))
```

[leaf.el](https://github.com/conao3/leaf.el) を使う場合は次のように書く。`load-path` は、最初の例の `add-to-list` で先に設定する。`:custom` で変数を設定した後、`:global-minor-mode` が `(font-size-beauty-mode 1)` を実行する。

```elisp
(leaf font-size-beauty
  :custom
  (font-size-beauty-fonts
   . '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
       (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP" "MS Gothic")
       (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji")))
  (font-size-beauty-size . 14)
  (font-size-beauty-min-physical-size . 2.8)
  (font-size-beauty-wide-width . t)
  (font-size-beauty-cjk-fit . 'rescale)
  :global-minor-mode font-size-beauty-mode)
```


## 概要

`font-size-beauty-size` に `14` と書けば、OS・モニタ・HiDPI 拡大率（125%・150%・200% など）に依らず、その環境における 14 論理 px（拡大率 100% で 14 px、150% で 21 px、200% で 28 px）で描画される。

使い方は 2 通りあり、いずれも `font-size-beauty-mode` を有効にして使用する。

- パッケージにフォントと大きさを任せる（推奨）: `font-size-beauty-fonts` と `font-size-beauty-size` にフォント候補と論理 px（例: 14）を指定する。デフォルトフェイスの `:family`・`:height` とフォントセットはパッケージが設定し、OS・拡大率の違いを吸収する。`set-face-attribute` で書いた値は上書きされる
- 標準の API で自分で指定する: `set-face-attribute` と `set-fontset-font` でフォントと高さを指定し、パッケージには幅の調整だけを任せる。`:height` は Emacs 本来の意味のまま扱われるため、OS ごとの違いは利用者が吸収する

本パッケージは実際に描画されるフォントを測定し、次の調整を行う。

- 全角文字・絵文字のフォント倍率（`face-font-rescale-alist`）を実寸測定で自動決定する
- 整数ピクセルサイズの制約で 2 セルから 1〜2 px ずれる絵文字の送り幅を、グリフ単位で補正する（ZWJ・肌色・国旗の列を含む。限界は、[Windows での注意](#windows-での注意)を参照）
- フレームごとの拡大率に合わせて文字サイズを `:height` として設定する（`font-size-beauty-size` 指定時）
- 曖昧幅の記号（`○`・`→`・`①` など）を 2 セル幅にそろえる（既定は無効）

以下の契機で自動的に再調整を実行する。

- 新しいフレームの作成、別モニタへの移動、モニタの構成の変更
- `set-face-attribute`・`set-fontset-font`・`set-frame-font`・テーマ・メジャーモードによるフォント変更
- ウィンドウシステムの設定変更に伴う Emacs 側のフォント再作成
- 言語環境（`set-language-environment`）とオプションの変更


macOS で文字が他のアプリケーションより太く見える場合は、[macOS での注意](#macos-での注意)を参照する。


## 動作環境

- GUI 対応でビルドした Emacs 29.1 以上。調整の対象はグラフィカルなフレームで、`emacs-nox` では何も調整しない。方式 A の文字幅だけは、ターミナルのフレームにも及ぶ
- 対象は Windows・Linux（X11）・macOS で、外部コマンドへの依存はない。Wayland（pgtk）は、動作を想定するが未確認である
- 診断を取得して実機確認済みの環境:
    - Windows 11（Emacs 31.1、2 モニタ、拡大率 150% と 125%）
    - Linux X11（Emacs 31.1、拡大率 100%）
    - macOS（Emacs 31.1、内蔵と外付けの 2 モニタ）


### Windows での注意

次の内容は、Windows 10.0.26300・Emacs 31.1（日本語ロケール、拡大率 150%、Segoe UI Emoji・MS Gothic・NSimSun）でテストを実行して得たものである。

- 国旗の絵文字: Segoe UI Emoji には国旗の字形がなく、Windows は 2 文字の地域指示記号を描画する（幅は約 0.6 セル）。絵文字の補正では、2 セルに広げられない
- ZWJ の列と肌色の絵文字: 一部のサイズ（拡大率 150% でセルが 14 px のとき）で、単独の絵文字は 2 セルに合うが、列は 1 px 狭くなる。補正は単独の絵文字の送り幅から求めるため、この 1 px は残る
- 曖昧幅の記号（`font-size-beauty-wide-width`）: 四分割ブロック `▖▗▘▙▚▛▜▝▞▟`（U+2596〜U+259F）は MS Gothic にも NSimSun にもなく、Windows は約 1.5 セル幅で描画する。フォールバックに `Segoe UI Symbol` を加えると、2 セル幅になる

```elisp
(setq font-size-beauty-wide-width t
      font-size-beauty-symbol-fallback-families '("Segoe UI Symbol"))
```


### macOS での注意

macOS の Emacs では、特に暗い背景（背景が文字より暗いテーマ）で、iTerm2 などの他アプリより文字が太く見えることがある。macOS 14（Apple Silicon、Retina）・Emacs 31.1 の Cascadia Code Regular では、iTerm2 より太く 1 段階細いウェイト（`semi-light`）と同等に見えた例がある（明るい背景では差がなかった）。

- 原因: macOS（Core Graphics）のフォントスムージングが輪郭を太らせるためである。iTerm2 は Retina の暗い背景で既定オフにするが、Emacs は切らない。本パッケージがウェイトを太くしているわけではない。実際に描画されているフォントが `regular` であることは、`M-x font-size-beauty-diag` の「10. Font weight」で確認できる
- 対処 1（Emacs 限定、管理者権限不要）: Terminal.app で `defaults write org.gnu.Emacs AppleFontSmoothing -int 0` を実行し、Emacs を完全終了して再起動する
    - ユーザ領域（`~/Library/Preferences/org.gnu.Emacs.plist`）への設定であり、他アプリには影響しない。元に戻すには `defaults delete org.gnu.Emacs AppleFontSmoothing` を実行する
    - 値は整数（`-int`）で指定し、効果が確実なのは 0 のみである（1〜3 の仕様は Apple の公式文書がない）。macOS 14 の Emacs 31.1 で効果を確認済みだが、macOS のバージョンによって効否の報告が分かれる
    - スムージングが全体に無効になるため、明るい背景の文字も細くなる
    - Emacs `.app` のバンドル識別子が `org.gnu.Emacs` 以外の場合は、`defaults read <Emacs.app のパス>/Contents/Info CFBundleIdentifier` で調べる
- 対処 2: `font-size-beauty-weight` で 1 段階細いウェイトを指定する（[ウェイト](doc/details_ja.md#ウェイト)を参照）。対処 1 と併用すると細くなりすぎる
- 効果がない設定: Emacs の変数 `ns-use-thin-smoothing` は macOS 14 で効果がなかった。2017 年の追加以来変更されておらず、効果が確認されているのは macOS 10.12 のみである


## 使い方

### 全角文字と記号の表示方式の選び方

全角文字と曖昧幅の記号（罫線・`○`・`★` など）の表示方式は、`font-size-beauty-wide-width`（曖昧幅記号を 2 セルにするか）と `font-size-beauty-cjk-fit`（全角文字を 2 セルにそろえる方式）の組で決める。使える組み合わせは次の「既定」「方式 A」「方式 B」の 3 通りである。

- 既定（両オプションを未設定にした状態）: `font-size-beauty-wide-width` は `nil`、`font-size-beauty-cjk-fit` は `'rescale`。全角フォントを拡大して 2 セルにし、デフォルトフォントにある曖昧幅記号はそのまま 1 セルで描画する（`char-width-table` は変更しない）
- 方式 A（日本語環境の文字幅に描画をそろえる）: `font-size-beauty-wide-width` を `t`、`font-size-beauty-cjk-fit` を `'rescale` にする。曖昧幅の記号も 2 セルで描画し、`char-width`・`string-width` の計算幅と見た目を一致させる（ターミナルのフレームにも影響する）
- 方式 B（端末エミュレータと同じ見た目にする）: `font-size-beauty-wide-width` を `nil`、`font-size-beauty-cjk-fit` を `'pad` にする。全角フォントは拡大せず送り幅だけを 2 セルにし、デフォルトフォントにある罫線は 1 セルのまま連続させる（描画の処理時間が増える）

残る 1 通り（`font-size-beauty-wide-width` を `t`、`font-size-beauty-cjk-fit` を `'pad`）は罫線が途切れるため使用できない。モードの有効化は `user-error` になり、`font-size-beauty-apply` は `setup failed` と表示して調整しない。

```elisp
;; 既定（両オプションを未設定にした場合と同じ）
(setq font-size-beauty-wide-width nil
      font-size-beauty-cjk-fit 'rescale)

;; 方式 A
(setq font-size-beauty-wide-width t
      font-size-beauty-cjk-fit 'rescale)

;; 方式 B
(setq font-size-beauty-wide-width nil
      font-size-beauty-cjk-fit 'pad)
```

Linux（Xvfb、Emacs 29.3）でデフォルトフォントを Liberation Mono（28 px）、全角フォントを IPAGothic として実測した比較は次のとおりである（使用するフォントで拡大比や記号の有無は変わる）。

| 項目                                           | 既定                     | 方式 A                   | 方式 B               |
|------------------------------------------------|--------------------------|--------------------------|----------------------|
| `font-size-beauty-wide-width`                  | `nil`（既定）            | `t`                      | `nil`                |
| `font-size-beauty-cjk-fit`                     | `'rescale`（既定）       | `'rescale`               | `'pad`               |
| 全角文字（かな・漢字）の幅                     | 2 セル                   | 2 セル                   | 2 セル               |
| 半角カナの幅                                   | 1 セル                   | 1 セル                   | 1 セル               |
| 全角文字の字形                                 | 拡大（34 px・約 1.2 倍） | 拡大（34 px・約 1.2 倍） | 拡大しない（28 px）  |
| デフォルトフォントにある記号（○ → ─ │ □） | 1 セル（小さい）         | 2 セル（大きい）         | 1 セル（小さい）     |
| デフォルトフォントにない記号（△ ★ ① ※）    | 2 セル（大きい）         | 2 セル（大きい）         | 2 セル（拡大しない） |
| 罫線で作った枠の幅                             | 1 セルの並び             | 既定・方式 B の 2 倍     | 既定と同じ           |
| 描画の処理時間                                 | 基準                     | 未測定                   | 増える               |

選び方の目安:

- 方式 A: 日本語環境の `string-width` で桁をそろえた表や罫線を使う場合、または記号を全角文字と同じ 2 セルサイズにしたい場合
- 方式 B: 全角字形を大きくせず端末エミュレータや他エディタに近い見た目にしたい場合、または罫線を 1 セルのまま連続させたい場合
- 既定: 全角文字を 2 セルにそろえるだけで十分で、記号の扱いはデフォルトフォントに任せてよい場合

`string-width` の食い違いや各方式のメリット・デメリットの詳細は[表示方式の詳細比較](doc/details_ja.md#表示方式の詳細比較)を参照する。ROLE の仕様や他言語（ハングル・中国語など）の指定方法は[ROLE と他言語フォントの指定](doc/details_ja.md#role-と他言語フォントの指定)を参照する。


### 標準の API で自分で指定する

`font-size-beauty-fonts` と `font-size-beauty-size` を `nil` のままにすると、パッケージはフォントと高さを変更せず、倍率・幅の調整のみを行う（`font-size-beauty-min-physical-size` を指定した場合は下限のみ適用する）。

```elisp
(set-face-attribute 'default nil :family "Cascadia Code" :height 105)
(set-fontset-font t 'kana (font-spec :family "BIZ UDGothic"))
(set-fontset-font t 'han (font-spec :family "BIZ UDGothic"))
(set-fontset-font t 'emoji (font-spec :family "Segoe UI Emoji") nil 'prepend)
(font-size-beauty-mode 1)
```

OS ごとにフォントを変える場合は `init.el` 内で `cond` を使って分岐する。`:height` の px 換算は OS ごとに異なるため（[大きさの決め方](doc/details_ja.md#大きさの決め方)を参照）、OS 間で同じ見た目にしたい場合は `font-size-beauty-size` を使う。


### コマンド

- `M-x font-size-beauty-apply`: 選択中のフレームに調整を実行し、結果をエコー領域に表示する
- `M-x font-size-beauty-refresh`: メモリおよびディスク上の測定キャッシュを破棄して、全フレームを再調整する
- `M-x font-size-beauty-mode`: 調整の有効・無効を切り替える。無効にするとフック・advice・倍率・絵文字補正・文字幅テーブル・フレーム高さ・`font-size-beauty-fonts` で変更したデフォルトフェイスの `:family`・`:weight` を有効化前の状態に戻す。フォントセットの設定（`ascii` 以外の役割と曖昧幅の記号）は戻らないため、完全に戻すには、設定を消して Emacs を再起動する


### 確認と対処

- 適用の確認: `M-x font-size-beauty-apply` を実行する。エコー領域に `font-size-beauty: <英字フォント> + <対象フォント> height=<値>` と表示されれば、適用されている。`setup failed` に続く文は、エラーの内容である
- 指定したフォントにならない: `M-: (find-font (font-spec :family "フォント名"))` が `nil` なら、その名前のフォントはない。名前の一覧は `M-: (font-family-list)` で得る
- 幅がずれる、フォントを更新した、フォントの描画の設定を変えた: `M-x font-size-beauty-refresh` を実行して測り直す
- 原因が分からない: [診断](#診断)を実行する


### 更新と削除

- 更新: 2 つの `.el` を置き換え（`.elc` があれば削除するか、コンパイルし直す）、Emacs を再起動する
- 削除: `init.el` の設定、2 つの `.el`、測定キャッシュ（`font-size-beauty-cache-file` のファイル。既定では `~/.emacs.d/font-size-beauty-cache.eld`）を消し、Emacs を再起動する


## 設定項目

設定は `M-x customize-group RET font-size-beauty RET` または `init.el` の `setq` で変更できる。モード有効化後に値が変わった場合（`setq`・`setopt`・`customize`）、`font-size-beauty-idle-delay` 秒後に測定をやり直して全フレームを再調整する（`let` 束縛とバッファローカルな値は対象外）。`font-size-beauty-idle-delay`・`font-size-beauty-startup-delay`・`font-size-beauty-cache-file` の変更では再調整せず、次回の調整から使う。

| オプション                                  | 既定                         | 内容                                           |
|---------------------------------------------|------------------------------|------------------------------------------------|
| `font-size-beauty-fonts`                    | `nil`                        | 役割ごとのフォント名、または候補のリスト       |
| `font-size-beauty-size`                     | `nil`                        | 文字の大きさ（論理 px）                        |
| `font-size-beauty-weight`                   | `nil`                        | 役割またはファミリごとのウェイト               |
| `font-size-beauty-scale`                    | `nil`                        | 拡大率の上書き                                 |
| `font-size-beauty-min-physical-size`        | `nil`                        | 文字の物理的な大きさの下限（mm）               |
| `font-size-beauty-probe-strings`            | `("あ" "한" "中" "😀")`      | 2 セルにそろえるフォントを決める文字列         |
| `font-size-beauty-cell-tolerance`           | `0.03`                       | 倍率の調整後に許容する幅の誤差                 |
| `font-size-beauty-cjk-fit`                  | `rescale`                    | 全角文字を 2 セルにそろえる方式                |
| `font-size-beauty-emoji-adjust`             | `t`                          | 絵文字の送り幅の補正                           |
| `font-size-beauty-emoji-adjust-limit`       | `2`                          | 補正する送り幅の上限（px）                     |
| `font-size-beauty-wide-width`               | `nil`                        | 曖昧幅の記号を 2 セルにする                    |
| `font-size-beauty-symbol-fallback-families` | `nil`                        | 記号を描画するフォントの候補                   |
| `font-size-beauty-extra-wide-ranges`        | `#x2580`〜`#x259f`           | 2 セルにする文字範囲の追加分                   |
| `font-size-beauty-idle-delay`               | `0.3`                        | 調整を再実行するまでの待ち時間（秒）           |
| `font-size-beauty-startup-delay`            | `0.0`                        | 起動直後の初回調整までの待ち時間（秒）         |
| `font-size-beauty-cache-file`               | `font-size-beauty-cache.eld` | 測定キャッシュの保存先ファイル（`nil` で無効） |

各オプションの詳細仕様は [doc/details_ja.md](doc/details_ja.md) を参照する。

- `font-size-beauty-fonts`: [ROLE と他言語フォントの指定](doc/details_ja.md#role-と他言語フォントの指定)
- `font-size-beauty-size`: [大きさの決め方](doc/details_ja.md#大きさの決め方)
- `font-size-beauty-weight`: [ウェイト](doc/details_ja.md#ウェイト)
- `font-size-beauty-scale`: [拡大率の上書き](doc/details_ja.md#拡大率の上書き)
- `font-size-beauty-min-physical-size`: [物理的な大きさの下限](doc/details_ja.md#物理的な大きさの下限)
- `font-size-beauty-probe-strings`・`font-size-beauty-cell-tolerance`: [2 セルにそろえるフォントの選び方](doc/details_ja.md#2-セルにそろえるフォントの選び方)
- `font-size-beauty-cjk-fit`: [全角文字の字形の大きさ](doc/details_ja.md#全角文字の字形の大きさ)
- `font-size-beauty-emoji-adjust`・`font-size-beauty-emoji-adjust-limit`: [絵文字の送り幅の補正](doc/details_ja.md#絵文字の送り幅の補正)
- `font-size-beauty-wide-width`・`font-size-beauty-symbol-fallback-families`・`font-size-beauty-extra-wide-ranges`: [曖昧幅の記号](doc/details_ja.md#曖昧幅の記号)
- `font-size-beauty-idle-delay`・`font-size-beauty-startup-delay`: [再調整の待ち時間](doc/details_ja.md#再調整の待ち時間)
- `font-size-beauty-cache-file`: [永続キャッシュ](doc/details_ja.md#永続キャッシュ)


## 診断

`M-x font-size-beauty-diag` を実行すると、環境・モニタ・フォントの実在・実際の表示幅・曖昧幅記号・倍率適用状況・グリフ寸法・フォントウェイト・適用時間（起動タイムラインと段階ごとの所要時間）・行幅を英語でバッファ `*font-size-beauty-diag*` に出力する。設定は一切変更しない。

コマンドが見つからない場合は、`M-x load-library RET font-size-beauty-diag RET` を先に実行する。

適用時間と起動タイムラインは Lisp からも参照できる（直近の最大 20 件の `(font-size-beauty-timings)`・`(font-size-beauty-last-timing)`・`(font-size-beauty-startup-timeline)`・`(font-size-beauty-startup-applied-p)`）。

不具合を報告する際は、このバッファの内容を添付する。ホームディレクトリは `~` と表示する。ホームディレクトリの外のパス（`user-init-file` と `loaded from` の行）にユーザ名などが含まれる場合は、伏せてから添付する。`font-size-beauty-diag.el` は `font-size-beauty.el` から独立したライブラリであり、同じディレクトリに置いて `emacs -Q` で単体読み込みすれば、無設定状態との比較にも使える。


## テスト

`make test`（画面不要）と `make gui-test`（Xvfb 使用）で実行できる。直接コマンドで実行する場合は、リポジトリの最上位のディレクトリで、次のコマンドを実行する。どちらにも GUI 対応でビルドした Emacs（Debian・Ubuntu では `emacs-gtk` など）を使う。画面なしの実行では、画面が必要なテストをスキップする。

```sh
# 画面が不要なテスト
emacs -Q --batch -L . -l test/font-size-beauty-tests.el -f ert-run-tests-batch-and-exit

# 画面が必要なテスト（Linux。Xvfb を使う）
bash scripts/run-gui-tests.sh
```

Windows では、画面が必要なテストを PowerShell で実行する。Emacs のウィンドウが開くため、終わるまで操作しない。

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run-gui-tests.ps1
```

スクリプトは、ログを `dist\logs\run-gui-tests_<yyyymmdd_hhmmss>.log` に書き、同じ内容を `run-gui-tests_latest.log` に複製する（`dist/` は Git の管理から外している）。先頭と末尾の行は `#` で始まり、Windows と Emacs の版、終了コードを書く。各テストは、タブ区切りの `RESULT`・テストの名前・`PASS`、`FAIL`、`SKIP` のいずれか・所見を 1 行で書く。ログでは、ホームフォルダを `%USERPROFILE%`、一時フォルダを `%TEMP%` と表示し、機器の名前は書かない。`-Tag win1` で短い名前を付けられる。`-Tests <正規表現>` でテストを選べる。

画面が必要なテストは、次のフォントを使う。

| 用途             | Linux                                              | Windows                                |
|------------------|----------------------------------------------------|----------------------------------------|
| 必須             | Liberation Mono・IPAGothic・Noto Color Emoji       | Courier New・MS Gothic・Segoe UI Emoji |
| 一部のテストだけ | WenQuanYi Zen Hei Mono・FreeMono・Noto Sans CJK JP | NSimSun・Malgun Gothic・Consolas       |

- 必須のフォントがない環境では、全てスキップする。そのほかのフォントがない場合は、使うテストだけをスキップする
- Windows のフォントは、標準で含まれるものだけを使う。追加の導入は不要である
- 言語と文字ごとのテスト（名前に `language-font-` を含む）は、[Windows 11 のフォント一覧](https://learn.microsoft.com/typography/fonts/windows_11_font_list)の基本フォントを使う。Windows 10 では、Cascadia Code と Cascadia Mono のテストをスキップする
- Linux で言語と文字ごとのテストをすべて実行するには、Ubuntu の `fonts-noto-core`・`fonts-noto-cjk`・`fonts-hanazono`・`fonts-arphic-uming`・`fonts-cascadia-code` なども必要である。使うフォントは、テストの表（`font-size-beauty-tests--define-font-tests`）に示す
- テストは互いに独立しており、順序によらず同じ結果になる。環境変数 `FONT_SIZE_BEAUTY_SEED` に任意の文字列を指定すると、その文字列で決まる順序で実行する
- どちらのスクリプトも、スキップの件数を警告として表示し、成功したテストが 1 件もなければ失敗とする


## 詳細ドキュメント

- [doc/details_ja.md](doc/details_ja.md): 解決する課題、ROLE と他言語フォントの指定、表示方式の詳細比較、各オプションの詳細仕様、モニター・フォント情報の取得方法、大きさ・文字幅・倍率の計算方法、および制限事項
- [doc/design.md](doc/design.md): 設計方針、検討した代替案、異常系の扱い、および未決事項


## ライセンス

Emacs Lisp ファイル（`font-size-beauty.el`・`font-size-beauty-diag.el`）は GNU General Public License バージョン 3 以降で提供する。詳細は [LICENSE](LICENSE) を参照する。


## HELLO!

![hello](assets/Aa-characters.png)
