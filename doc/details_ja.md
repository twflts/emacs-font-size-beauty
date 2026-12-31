# font-size-beauty 技術・詳細解説

> English version: [details.md](details.md)

本ドキュメントは [README_ja.md](../README_ja.md) の補足として、背景となる課題、各オプションの詳細仕様、モニター・フォント情報の取得方法、計算式、および制限事項をまとめる。基本的な導入と使い方は [README_ja.md](../README_ja.md)、設計判断と代替案は [design.md](design.md) を参照する。


## 解決する課題

### 中心となる課題と解決

Emacs はフォントサイズを pt 単位（`:height` は 1/10 pt）で指定するが、pt から px への換算解像度は OS ごとに異なる。px 指定でほぼ一定の見た目になるブラウザやターミナルとは異なり、Emacs では OS や拡大率ごとに `:height` を個別調整する必要がある。

- 課題: 同じ `:height` でも OS や拡大率によって大きさが変わる（`:height` 105 は Windows 100% で 14 px、macOS で 10.5 px（計算値）、Windows 150% で 21 px）。環境ごとに実測し、`init.el` に条件分岐を書く手間がかかる
- 解決: `font-size-beauty-size` に論理 px（例: 14）を指定する。パッケージが環境の拡大率を測定し、`round(14 × 拡大率)` px に一致する `:height` を探索して設定する。計算式は全環境で共通であり、`font-size-beauty-fonts` の候補リストと組み合わせれば `init.el` の OS 分岐や測定値は不要になる
- 注意: `font-size-beauty-fonts` の `ascii` や `font-size-beauty-size` を設定している間、デフォルトフェイスの `:family` と `:height` はパッケージが管理する。`init.el` や他のパッケージが `set-face-attribute` で変更しても再調整時に上書きされるため、変更時はオプション側を書き換える。両オプションが `nil` ならパッケージは `:family` と `:height` に触れない（[標準の API で自分で指定する](../README_ja.md#標準の-api-で自分で指定する)を参照）


### 副次的な課題

あわせて次の課題も解決する。

- 全角文字と絵文字の幅ずれ: フォントごとに幅が異なるため、日本語と英数字が混ざる表・罫線・桁ぞろえが崩れる。従来はフォント・OS・サイズごとに `face-font-rescale-alist` を試行錯誤する必要があったが、実寸測定で倍率を自動決定する
- 倍率調整だけでは残る 1 px の誤差: フォントは整数ピクセルサイズでしか開けないため、2 セル幅に合う倍率が存在しない場合がある（2 セル 24 px に対して絵文字 23 px など）。グリフの送り幅を直接補正して解消する
- 曖昧幅記号の幅と描画の食い違い: `○`・`→`・`①` などを Emacs が 2 桁と数えているのに 1 セルで描画する（またはその逆）と行末がずれる。描画フォントと `char-width-table` を一致させる機能を提供する（任意）
- フレーム設定の消失: デーモンで作成した新フレームにフレーム単位の設定が届かない問題や、ウィンドウシステム設定変更時の `reconsider-frame-fonts` で高さとフォントセットが初期化される問題に対し、自動で再調整する
- 起動後のフォント変更への追従: `set-fontset-font`・テーマ・メジャーモードによる変更を検出し、倍率を再計算する


## ROLE と他言語フォントの指定

### パッケージにフォントと大きさを任せる場合の ROLE

基本的な設定例（`setq`・`use-package`・`leaf.el`）は [Quick Start](../README_ja.md#quick-start) を参照する。

`font-size-beauty-fonts` に指定できる ROLE（役割）は 4 種類ある。省略した役割は利用者の既存設定のまま維持される。

- `ascii`: デフォルトフェイスの `:family`（グローバルと各フレーム）。参照値は `(face-attribute 'default :family)`。半角英数字と、他の ROLE が受け持たない文字に使われる
- `japanese`: かな・漢字・CJK 記号のフォントセット（`set-fontset-font`）。対象はスクリプト `kana`・`han`・`cjk-misc` と文字集合 `japanese-jisx0208`・`japanese-jisx0212`・`katakana-jisx0201`。JIS の文字集合に含まれるギリシャ文字・キリル文字・Latin-1 の記号（`§`・`×` など）は、`char-width` が 1 の言語環境（英語・ロシア語など）では対象から除き、デフォルトフォントのままにする（2 セルにするには `font-size-beauty-wide-width` を有効にする）。まず `prepend` で追加し、`あ`・`亜` が指定フォントで描画されない場合（Windows 実機で確認）は、CJK の部首・記号・かな・漢字（面 2・面 3 を含む）・全角形の範囲を置き換えで設定する。この確認は調整のたびに行う
- `emoji`: スクリプト `emoji` のフォントセット。代表文字が指定フォントで描画されない場合は、スクリプト名の役割と同様に範囲を置き換える
- スクリプト名（`hangul`・`han`・`cyrillic` など）: そのスクリプトのフォントセット。参照元は `char-script-table`。詳細は次節を参照する

制限と注意:

- 範囲置き換え時の制限: `japanese`・`emoji`・スクリプト名で `prepend` が効かず範囲置き換えが発動した場合、既定フォントセットとフレームフォントセットの両方が書き換わる。フレーム側が優先されるため、その後 `(set-fontset-font t 範囲 フォント)` を書いても効かなくなる（Xvfb で強制検証済み、Windows 実機は未確認）。面 2 の漢字だけ別フォントにするなど範囲ごとの指定が必要な場合は、その ROLE を使わず標準の `set-fontset-font` で指定する
- 無効化時の復元: モードを無効にすると `:family` と `:height` は有効化前の値に戻るが、フォントセットの設定は元に戻せないため残る


### 他の言語のフォントを指定する（ハングル・中国語・キリル文字など）

`font-size-beauty-fonts` に ROLE としてスクリプト名を追加する。値の形式は `ascii` などと同様に、フォント名または候補リストである。

```elisp
(setq font-size-beauty-fonts
      '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
        (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP" "MS Gothic")
        (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji")
        (hangul "Malgun Gothic" "Apple SD Gothic Neo" "Noto Sans CJK KR")))
```

スクリプト名の調べ方:

- 文字の上で `M-x describe-char` を実行し、`script` 行を確認する
- `M-: (aref char-script-table ?한)` を評価する（結果は `hangul`）
- 指定可能なスクリプト一覧は `M-: (char-table-extra-slot char-script-table 0)` で確認できる

動作仕様:

- 候補のうち最初に存在するフォントを使う。存在しないスクリプト名を指定するとモード有効化時に `user-error` になる
- 対象スクリプトのフォントセットへ `prepend` で追加し、代表文字（`hangul` なら `한`、`script-representative-chars` の先頭文字）が指定フォントで描画されない場合はそのスクリプト全範囲を置き換える（`japanese` と同様に調整のたび確認）。ASCII 範囲は置き換え対象外であり、`latin` や代表文字を持たないスクリプト（`mathematical` など）は `prepend` 追加のみ行う（ASCII のフォントは役割 `ascii` で決まる）
- 2 セル幅への倍率調整は `font-size-beauty-probe-strings` の文字を描画するフォントに対して行う。既定が `あ`・`한`・`中`・`😀` のため、ハングルはフォント指定だけで 2 セルにそろう。他の全角スクリプトも 2 セルにそろえたい場合は代表文字を `font-size-beauty-probe-strings` に加える
- 1 フォントの倍率は 1 つである。日本語とハングルを同じ Noto Sans CJK 系のフォントで描画すると、ハングルの送り幅（0.92 em）が漢字（1 em）より狭いため、`rescale` では片方が 2 セルからずれる（`한` が約 1.8 セル。`font-size-beauty-apply` が警告を表示する）。ハングルに別のフォント（`NanumGothic` など）を指定するか、`font-size-beauty-cjk-fit` を `pad` にする
- 半角幅のスクリプト（キリル文字・ギリシャ文字・タイ語など）は倍率を調整しない。1 セルにそろうのは、デフォルトフォントと送り幅の比（em に対する比）が同じ等幅フォントを指定した場合である。例えば Liberation Mono（0.6 em）には、キリル文字の `DejaVu Sans Mono`、タイ語の `Tlwg Mono` が合う。代表文字を `font-size-beauty-probe-strings` に加えると 2 セルに広がるため、加えない
- アラビア文字・デーヴァナーガリーなど、字形の合成や文字ごとに異なる送り幅を前提とするスクリプトは、セルにそろわない

中国語に関する注意:

- 漢字のスクリプト `han` は日本語・中国語・韓国語で共通であり、`japanese` が `han` も設定するため既定では日本語フォントで描画される
- 中国語字形のフォントを使う場合は ROLE `han` を書き足す（例: `(han "Noto Sans CJK SC")`）。`han` は `japanese` の後に適用され、全ての漢字がそのフォントで描画される（日本語文書と中国語文書での字形切り替えはできない）
- 注音符号のスクリプトは `bopomofo` である。`han` と同じフォントを指定すると 2 セルにそろう（例: `(bopomofo "Noto Sans CJK TC")`）
- `han` を指定しない場合、日本語フォントにない簡体字（`汉` など）は Emacs が選ぶ別のフォントで描画され、2 セルにそろわないことがある。`han` を指定するか、`font-size-beauty-probe-strings` に `"汉"` を加える。面 2 の漢字（`𠀀` など）を別のフォントで描画する場合も同様に、その文字を加える
- 簡体字と繁体字の区別はフォント字形に依存し、スクリプトでは分けられない


## 表示方式の詳細比較

既定・方式 A・方式 B の設定例と比較テーブルは [全角文字と記号の表示方式の選び方](../README_ja.md#全角文字と記号の表示方式の選び方) を参照する。


### 見え方の説明と `string-width` の食い違い

- 方式 A: 記号を全角フォントで 2 セル描画するため、`○` や `→` が既定より大きくなる。罫線も 1 文字 2 セルになり枠の幅が 2 倍になるため、日本語環境の `string-width` 基準の枠はそろう一方、ASCII 桁前提の枠は右辺が合わない
- 方式 B: 全角字形がデフォルトフォントと同寸のまま 2 セル中央に配置されるため、既定・方式 A より小さく字間が広く見える
- 既定: 全角字形を拡大し、デフォルトフォントにある記号はそのフォントで 1 セル描画する
- 曖昧幅記号における `string-width` と描画幅の食い違い:
    - 日本語環境（`char-width` が 2）: 既定と方式 B ではデフォルトフォントにある記号（`○`・`→`・`─`・`│` など）が 1 セル描画となり食い違う。方式 A は一致する
    - 英語環境（`char-width` が 1）: デフォルトフォントにない記号（`△`・`★`・`①`・`※` など）は、既定と方式 B では 2 セルで描画される。既定では `string-width` も 1 で食い違う。方式 B では、`string-width` は合成後の幅を数えて 2 になり一致するが、`char-width` は 1 のままである（Emacs 29.3 で確認）。方式 A は一致する


### 既定のメリットとデメリット

- メリット:
    - 追加設定が不要である
    - `char-width-table` を変えないためターミナルのフレームに影響しない
    - `pad` の合成規則を使わないため描画処理時間が基準のまま保たれる
    - デフォルトフォントにある罫線が 1 セルで連続し、ASCII 桁で組んだ枠が崩れない
- デメリット:
    - 全角字形が拡大され、指定サイズから想定するより大きく見える（約 1.2 倍）
    - 曖昧幅記号の `string-width` と描画幅が食い違う（日本語環境は `○`・`→`・`─`・`│` など、英語環境は `△`・`★`・`①`・`※` など）
    - デフォルトフォントにある記号は小さく、ない記号は大きく描画され、大きさがそろわない


### 方式 A のメリットとデメリット

- メリット:
    - 日本語環境・英語環境とも曖昧幅記号の `string-width` と描画幅が一致し、表・`align`・折り返しがずれない
    - 記号が全角文字と同じ 2 セルで大きく描画され、文章中で小さく浮かない
    - 日本語環境で罫線を 2 セル前提で組んだ表や枠がそのままそろう
    - `pad` の合成規則を使わないため、`pad` のような処理時間増加がない（方式 A の処理時間は未測定）
- デメリット:
    - `char-width-table` と `use-default-font-for-symbols` を変更するため、ターミナルのフレームにも影響する
    - 罫線が 1 文字 2 セルになり、ASCII 桁で組んだ枠の右辺が合わない
    - 全角字形が拡大されて大きく見える（約 1.2 倍）
    - 罫線の見え方は Windows・macOS 実機で未確認である


### 方式 B のメリットとデメリット

- メリット:
    - 全角字形を拡大せずデフォルトフォントと同じ大きさに保つため、端末エミュレータや他エディタに近い見た目になる。行の高さも拡大されない
    - デフォルトフォントにある記号と罫線が 1 セルのまま連続し、ASCII 桁で組んだ枠が崩れない
    - `char-width-table` を変えないためターミナルのフレームに影響しない
- デメリット:
    - 描画処理時間が増える（測定値は[全角文字の字形の大きさ](#全角文字の字形の大きさ)の `pad` の注意を参照）
    - 字形が小さく、字間が広く見える
    - 日本語環境では、既定と同じ範囲の曖昧幅記号の `string-width` と描画幅が食い違う。英語環境では、`char-width` だけが食い違う
    - `text-scale-mode` などで大きさを変えると、丸めにより 1 文字あたり最大 1 px（Windows では最大 2 px）ずれる場合がある
    - macOS 実機では未確認である。また `font-size-beauty-wide-width` 有効時とは併用できない（`user-error`）


## オプションの詳細仕様

### ウェイト

`font-size-beauty-weight` は、フォントファミリ名または役割（`ascii`・`japanese`・`emoji`・スクリプト名など `font-size-beauty-fonts` と同じ指定）とウェイトの連想リストである。既定の `nil` ではウェイトを変更せず、デフォルトフェイスの `:weight`（Emacs 既定は `normal`、`regular` と同義）をそのまま使う。

主なウェイトは `thin`・`ultra-light`・`light`・`semi-light`・`regular`・`medium`・`semi-bold`・`bold`・`extra-bold`・`black` である。ほかに、Emacs が `:weight` に認める値（`normal` など）も使える。

```elisp
;; Cascadia Code だけを semi-light にする（ファミリ名で指定）
(setq font-size-beauty-weight '(("Cascadia Code" . semi-light)))
;; ascii 役割のフォントを semi-light にする（どの候補が選ばれても適用）
(setq font-size-beauty-weight '((ascii . semi-light)))
;; macOS だけで Cascadia Code を semi-light にする
(setq font-size-beauty-weight
      (when (eq system-type 'darwin)
        '(("Cascadia Code" . semi-light))))
;; 暗い背景のときだけ semi-light にする（関数で指定）
(setq font-size-beauty-weight
      (list (cons "Cascadia Code"
                  (lambda ()
                    (if (font-size-beauty-dark-p) 'semi-light 'regular)))))
```

主な仕様と挙動:

- 関数による動的指定: ウェイト値の代わりに引数なしの関数を指定できる。調整のたびに対象フレームで呼ばれ、`nil` を返した場合はウェイトを設定しない。テーマ切替時にも再調整が走るため、背景の明暗に応じて切り替えられる。`font-size-beauty-dark-p`（フレーム省略可）は、デフォルトフェイスの背景が前景より暗いときに真を返す。`leaf` の `:custom` では `(font-size-beauty-weight . (when ...))` のような式が複数変数の指定と誤認されるため、関数を `defun` で定義し `'(("Cascadia Code" . my-weight))` のようにシンボルを引用して渡す
- 優先順位: ファミリ名と役割の両方がある場合はファミリ名が優先する。ファミリ名指定は、候補から別のフォントが選ばれた環境（Cascadia Code がない環境の Menlo など）には適用されない
- `ascii` のフォント: デフォルトフェイスの `:weight` に設定する。設定中は `set-face-attribute` で変更しても再調整時に上書きされ、モード無効化で元のウェイトに戻る。ファミリに指定ウェイトがない場合は、Emacs が数値比較で最も近いウェイトを選ぶ（`regular` は 80、`medium` は 100、`semi-bold` は 180、`bold` は 200）
- `ascii` 以外のフォント: フォントセットのウェイトとして設定する。ファミリに指定ウェイトがない場合は、別ファミリへのフォールバックを防ぐため指定を省略する。`ascii` と同じファミリを指定した役割にも、言語環境によらず適用する。`font-size-beauty-wide-width` で 2 セルにする記号のうち、`japanese` のフォントで描画するものは、`japanese` のウェイトに従う
- 指定のないフォント: `ascii` にウェイトを指定すると、他の複数ウェイト対応フォントの選択にも影響が波及する。これを防ぐため、`font-size-beauty-fonts` の他の役割は `ascii` 変更前のウェイトに固定する。ただし手動の `set-fontset-font` やフォールバックフォントはデフォルトフェイスのウェイトに従う
- 起動直後にウェイトが戻る現象への対策: macOS 起動直後に確認された事象に対し、`init.el` 読込中（`after-init-time` が `nil`）の有効化では即時適用せず Emacs 起動完了後（`window-setup-hook`）に初回調整を行い、ウェイトが戻っていれば最大 2 回までやり直す。それでも戻る場合はメッセージを 1 回表示する。各段階のウェイト推移は `M-x font-size-beauty-diag` の「10. Font weight」（`weight of the default face after each step`）で確認できる
- 見た目の切り分け: 文字が太く見える場合は `M-x font-size-beauty-diag` の「10. Font weight」で描画フォントのウェイトと輪郭の太さ（`ink`）を確認する。ウェイトが `regular` であればフォント選択は正常であり、描画側の影響である（macOS の場合は[macOS での注意](../README_ja.md#macos-での注意)を参照）


### 2 セルにそろえるフォントの選び方

`font-size-beauty-probe-strings` の各文字列は、2 セルで描画されるべき 1 グリフを表す。パッケージは各文字列を描画するフォントを調べて `face-font-rescale-alist` の倍率を調整する（デフォルトフェイスと同じフォントは対象外）。他言語のフォントも 2 セルにそろえる場合は代表文字を追加する（[他の言語のフォントを指定する](#他の言語のフォントを指定するハングル中国語キリル文字など)を参照）。

倍率調整後の幅誤差が `font-size-beauty-cell-tolerance` を超える場合、`font-size-beauty-apply` が警告を表示する。1 つのフォントが複数の文字列を描画するときは、最も大きい誤差を使う。警告は、`M-x font-size-beauty-apply` などの手動の実行で表示し、自動の再調整では表示しない。計算手順の詳細は[文字幅と倍率の決め方](#文字幅と倍率の決め方)を参照する。


#### `face-font-rescale-alist` を自分で設定する場合

パッケージが倍率を制御するのは、`font-size-beauty-probe-strings` の文字列を描画するフォントのみである。

- 対象外のフォント（アイコンフォントなど）: 利用者が設定した倍率をパッケージは変更せず、モード無効化後も残る
- 対象のフォント: パッケージの倍率が先に一致し、測定にも使われないため、利用者の倍率は効かない

対象外フォントに倍率を指定する例（`"Example Icons"` は仮名。キーはフォント名の正規表現または `font-spec`）:

```elisp
(add-to-list 'face-font-rescale-alist '("Example Icons" . 0.9))
(font-size-beauty-mode 1)
```

対象フォントに独自の倍率を使いたい場合は、該当文字を `font-size-beauty-probe-strings` から除外する（以下はハングルを除外する例）。除外されたフォントは 2 セル調整されず、幅の警告も出ない。

```elisp
(setq font-size-beauty-probe-strings '("あ" "中" "😀"))
(add-to-list 'face-font-rescale-alist '("Malgun Gothic" . 0.8))
```

`font-size-beauty-cjk-fit` が `pad` の場合も区別は同じである。対象フォントは倍率を 1.0 にして送り幅を 2 セルへ広げる（2 セルが全角グリフより狭い場合は縮小）ため独自の倍率は効かないが、対象から除外すれば独自の倍率が効き `pad` の対象外になる。

```elisp
(setq font-size-beauty-cjk-fit 'pad
      font-size-beauty-probe-strings '("あ" "中" "😀"))
(add-to-list 'face-font-rescale-alist '("Malgun Gothic" . 0.8))
```


### 全角文字の字形の大きさ

`font-size-beauty-cjk-fit` は全角文字を 2 セルにそろえる方式を選ぶ（`font-size-beauty-wide-width` との組み合わせは[全角文字と記号の表示方式の選び方](../README_ja.md#全角文字と記号の表示方式の選び方)を参照）。

- `rescale`（既定）: 全角フォントを拡大して字形ごと 2 セルにする。ASCII の送り幅がフォントサイズの約 0.6 倍のフォント（Cascadia Code など）では全角字形が約 1.2 倍になり、端末エミュレータや他エディタより大きく見える
- `pad`: 全角フォントを拡大せずデフォルトフォントと同じ大きさのまま、グリフの送り幅だけを 2 セルに広げる。字形は 2 セルの中央に配置され、行の高さも拡大されず、端末エミュレータに近い見た目になる

```elisp
(setq font-size-beauty-cjk-fit 'pad)
```

`pad` の詳細な挙動:

- `composition-function-table` を用い、Emacs の表で幅 2 の文字（かな・漢字・ハングル・全角形など）の送り幅を置き換える。ASCII が狭く 2 セル幅が全角グリフより狭いフォントは、`rescale` と同様に縮小する。絵文字は `pad` でも倍率と `font-size-beauty-emoji-adjust` で調整する
- 半角カナなどの半角形（U+FF61〜FFDC・U+FFE8〜FFEE）はフォントサイズの半分の幅のため、`pad` では 1 セルへ広げる（`rescale` では拡大フォントで 1 セルになる）
- かなやハングルに結合文字（濁点・半濁点、ハングル字母の並び、異体字セレクタ、絵文字表示セレクタなど）が続く場合は、Emacs が合成した全体を 2 セル中央にそろえる（macOS のファイル名分解形などが該当）
- 曖昧幅の記号（罫線・`○`・`★` など）がデフォルトフォントにある場合は、罫線途切れを防ぐため日本語環境で `char-width` が 2 でも広げず 1 セル描画とする。デフォルトフォントにない記号は全角フォントで描画し、1 セルより広い場合は桁ずれを防ぐため 2 セルへ広げる（`rescale` と同じ幅）。`font-size-beauty-wide-width` とは併用できない（[全角文字と記号の表示方式の選び方](../README_ja.md#全角文字と記号の表示方式の選び方)を参照）

`pad` の注意:

- 動作確認環境: Linux（Emacs 29.3・31.1）と Windows（Emacs 31.1、Cascadia Code・BIZ UDGothic・Segoe UI Emoji）で確認済み。macOS 実機は未確認である
- 描画コスト: 全角文字のみの画面を 60 回スクロールする試験では、Linux で約 1.4 倍〜約 2.3 倍（1 画面あたり約 2.2 ms 増）、Windows で約 1.4〜1.5 倍になった。通常の編集では体感しにくい
- 拡大・縮小フェイス: `text-scale-mode` や `:height` を変えたフェイスでもサイズに比例して補正するが、丸めにより 1 文字あたり最大 1 px（Windows では最大 2 px。`rescale` は最大 1 px）ずれる場合がある
- 異体字セレクタ（IVS）: Windows（Emacs 31.1、BIZ UDGothic）で IVS つき漢字が別字形で表示されたが、`rescale`・`pad` 共通の Emacs 本体の挙動であり本パッケージの範囲外である
- 結合濁点: Windows（BIZ UDGothic）では、かなに結合濁点が続く形（macOS のファイル名分解形）の一部が合成されず濁点が離れて表示される。`rescale` でも同様である


### 絵文字の送り幅の補正

`font-size-beauty-emoji-adjust` が `t` のとき、整数ピクセルサイズでは 2 セルからずれる絵文字の送り幅を、グリフ単位で 2 セルに広げる、または狭める。`font-size-beauty-emoji-adjust-limit` で補正量の上限（px）を指定する。補正は単独の絵文字の送り幅から求めるため、単独の絵文字より狭い ZWJ の列・肌色の絵文字は、その幅のままになり、フォントに字形がない国旗は広げられない（[Windows での注意](../README_ja.md#windows-での注意)を参照）。


### 曖昧幅の記号

`font-size-beauty-wide-width` を有効にすると、曖昧幅の記号（`○`・`→`・`①` など）を 2 セル幅にする。`char-width-table` と `use-default-font-for-symbols` を変更するためターミナルのフレームにも影響し、無効化すると元に戻る。オプションを `nil` に戻すと、次の調整で、記号のフォントも元に戻る。`font-size-beauty-cjk-fit` が `pad` のときは使用できない（`user-error`）。

- `font-size-beauty-symbol-fallback-families`: メインフォントにない記号を描画するフォント候補（`font-size-beauty-wide-width` 有効時に使用）。Windows では、四分割ブロック U+2596〜U+259F のために `"Segoe UI Symbol"` を加える（[Windows での注意](../README_ja.md#windows-での注意)を参照）
- `font-size-beauty-extra-wide-ranges`: 2 セル幅にする文字範囲の追加分


### 再調整の待ち時間

フォント変更などを検出してから再調整を実行するまで、`font-size-beauty-idle-delay` 秒（既定 `0.3`）待つ。

起動完了後（`window-setup-hook`）の初回調整には、代わりに `font-size-beauty-startup-delay` 秒（既定 `0.0`）を使う。既定では起動完了後にアイドルになり次第すぐ調整を実行する。`nil` を指定すると `font-size-beauty-idle-delay` を使う。起動後に有効化したときは、待たずに調整する。どちらの変更もキャッシュを破棄しない。


### 永続キャッシュ

探索した高さ・倍率・記号の割り当て計画・曖昧幅記号の幅範囲は、`font-size-beauty-cache-file`（既定 `(locate-user-emacs-file "font-size-beauty-cache.eld")`）に純粋な Lisp データとして保存し、次回以降の起動で再測定を省略する。

- `font-size-beauty-cache-file` を `nil` にするとディスク保存を無効化できる（セッション内のメモリキャッシュは維持される）
- キャッシュにはスキーマ版・Emacs バージョン・`system-type`・`window-system` を記録し、異なる環境のファイル・破損したファイル・型の合わない値は、エラーを出さず無視して再測定する
- 保存は最大 500 件で、超えた分は古いものから除く
- キャッシュの倍率で 2 セルから `font-size-beauty-cell-tolerance` を超えてずれるときは、セッションごとに 1 回だけ測り直す。それ以下のずれと、記号のフォントの更新は検出しないため、フォントを更新したときは `M-x font-size-beauty-refresh` を実行する
- Emacs のバージョンやウィンドウシステムが違う環境で同じファイルを使うと、互いに上書きして測り直しが増える。環境ごとに `font-size-beauty-cache-file` を分ける
- `M-x font-size-beauty-refresh` を実行するとメモリとディスク上の両方のキャッシュを破棄して測り直す


## 情報の取得方法

本パッケージは外部コマンドを使わず、Emacs 標準の API のみでモニタとフォントの情報を取得する。


### モニター情報の取得

- `frame-monitor-attributes` から、対象フレームが属するモニタの 3 属性を取得する
    - `name`: モニタごとの上書き設定（`font-size-beauty-scale`・`font-size-beauty-min-physical-size`）の照合に使う
    - `geometry`（px 単位の幅・高さ）と `mm-size`（mm 単位の物理的な幅・高さ）: 物理密度 `d` の算出と、モニタ移動時の同一モニタ判定（キーは `(geometry mm-size)`）に使う
- モニタ移動およびディスプレイ構成の変更は `move-frame-functions` と `display-monitors-changed-functions` で検知する
- デスクトップの拡大率 `S` はモニタ属性からではなく、次節の 100 pt フォント計測（`font-info`）から求めた Emacs の解像度 `R` を基に算出する（macOS の `ns` は例外で `1.0`）


### フォント情報の取得

- 候補フォントとウェイトの実在確認: `find-font` を使い、`font-size-beauty-fonts` の候補リストを先頭から調べて最初に存在するファミリを採用する。`ascii` 以外のウェイト指定でも、該当ウェイトがファミリに存在するかを `find-font` で確認する
- 描画フォントの特定: `font-at`（Emacs 本体の不具合回避のため直前に `face-font` を呼び、macOS NS ポートでは未消化のフェイスキャッシュ無効化がある場合に限り `(redisplay t)` を 1 回挟む。詳細は[Emacs 本体の不具合と回避仕様](emacs-bugs_ja.md)を参照）で、`font-size-beauty-probe-strings` の各文字列および `"a"` を実際に描画しているフォントオブジェクトを取得する
- フレームのデフォルトフォント実サイズ: `text-scale-mode` や `buffer-face-mode` といったバッファローカルな表示変更の影響を受けないよう、専用の一時バッファ上で `face-font` と `font-info` を呼び、フレームのピクセルサイズを取得する。`:family`・`:height`・`:weight` の参照には `face-attribute` を使う
- 文字の実描画幅: `string-pixel-width` で `"a"`（半角 1 セル幅）と対象文字の描画幅（px）を測定する
- グリフ本来の寸法: 絵文字補正および `pad` では `font-get-glyphs` でフォント本来のグリフ送り幅（`advance`）を取得し、`font-get` でフォントオブジェクトの `:family` と `:size` を得る
- 解像度 `R` 測定用の 100 pt 計測: `face-font-rescale-alist` を一時的に `nil` にした状態で、デフォルトファミリ → `monospace` → `sans` → `Courier New` の順に 100 pt のフォントを `font-info` で開き、ピクセル数を取得する


## 大きさの決め方

計算式は全ての OS で共通である。OS の仕様上やむを得ない差分のみ「例外」にまとめる。


### 必要な値

- `size`: 指定する大きさ（論理 px）。`font-size-beauty-size` から取得する
- `R`: Emacs の解像度（DPI）。pt を px に換算する値であり、100 pt のフォントを `font-info` で開いたピクセル数から `72 × ピクセル数 ÷ 100` で測る（誤差 1% 未満）
- `S`: 拡大率（Emacs が 1 論理 px に描画する px 数）。`R ÷ 96` を 0.05 刻みに丸める（下限は `0.5`）。`font-size-beauty-scale` があればそちらを使う
- `M`: 文字の物理的な大きさの下限（mm、省略可）。`font-size-beauty-min-physical-size` から取得する
- `d`: Emacs の px 単位での 1 インチあたりの数。`frame-monitor-attributes` の `geometry` と `mm-size` の対角線比 `25.4 × √(幅² + 高さ²) ÷ √(物理幅² + 物理高さ²)` で求める。`M` を指定したときのみ使う


### 計算式

1. `S` = `font-size-beauty-scale`（指定があれば）、または `R ÷ 96`（0.05 刻み、下限 `0.5`）
2. `E`（Emacs が描画する px）= `round(size × S)`（0.5 は切り上げ。例: `15 × 1.5 = 22.5` は `23`）。`font-size-beauty-size` がない場合は `E` を決めず、宣言済みの `:height` を維持する
3. `M` 指定時は `E = max(E, round(M × d ÷ 25.4))`（0.5 は切り上げ）。`font-size-beauty-size` が `nil` の場合にも効く
4. 実際のフォントサイズを測りながら、`E` px になる `:height` を推定値から 1/10 pt 刻みで探索し（最大 80 回で打ち切り、最も近いサイズを採用）、フレームに設定する（`:height` と px の対応は OS ごとに異なるため計算式ではなく探索で決める）


### 例（size = 14）

| 環境                                | R   | S           | E   |
|-------------------------------------|-----|-------------|-----|
| Windows、拡大率 100%                | 96  | 1.0         | 14  |
| Windows、拡大率 150%                | 144 | 1.5         | 21  |
| Windows、システム 150%、モニタ 125% | 144 | 1.5         | 21  |
| Linux（X11）、`Xft.dpi` 96          | 96  | 1.0         | 14  |
| Linux（X11）、`Xft.dpi` 192         | 192 | 2.0         | 28  |
| macOS                               | 72  | 1.0（例外） | 14  |

- Linux（X11）の `Xft.dpi` 96・144・192 は Xvfb で、Windows の `R = 144` は実機診断（`font-info` で 12 pt が 24 px）で確認済みである
- Windows でシステム 150%・モニタ 125% の場合、Emacs はシステム DPI のみに対応し、125% モニタ上では Windows 側がフレームを 1/1.2 倍に縮小する。結果として 125% における 14 論理 px（17.5 デバイス px）になる（実機診断で 2 モニタとも `R = 144` を確認済み）
- macOS では Emacs の px が論理 px のため、Retina でも `E = 14` になる


### 例外（OS の違いで、やむを得ないもの）

- macOS: 解像度は慣習で 72 DPI であり拡大率を表さない。Emacs の px が論理 px のため、`window-system` が `ns` のときは `S = 1.0` とする
- 解像度が測定できない場合（候補フォントのいずれも `font-info` が値を返さない場合）: `S = 1.0` とする
- Windows で Emacs がシステム DPI のみに対応する場合: 拡大率の異なるモニタでは Windows がフレームを拡縮するため、`S` はシステム DPI から決まる値のままモニタごとの補正をしない


### 拡大率の上書き

モニタの DPI 申告誤りや特殊な環境で測定値 `S` が実態と合わない場合は、`font-size-beauty-scale` で上書きする。

```elisp
;; 全てのフレームを 1.5 にする
(setq font-size-beauty-scale 1.5)
;; モニタごとに指定する（名前は M-x font-size-beauty-diag の出力にある）
(setq font-size-beauty-scale '(("eDP-1" . 1.25) (t . 1.0)))
```


### 物理的な大きさの下限

既定では、ブラウザの px と同じく論理 px を基準とし、物理サイズ（mm）による補正は行わない。モニタごとの物理的な差は OS の拡大率設定が吸収する前提である。

ただし、Linux ノート PC でパネル密度が 135 DPI なのに `Xft.dpi` が 96 のままになっているなど、OS の拡大率が画面密度と合っていない環境では文字が小さくなる。この場合は `font-size-beauty-min-physical-size` で文字の物理的な高さの下限（mm）を指定する。

```elisp
;; 全てのモニタで文字の高さを 3.0 mm 以上にする
(setq font-size-beauty-min-physical-size 3.0)
;; モニタごとに指定する（名前は M-x font-size-beauty-diag の出力にある）
(setq font-size-beauty-min-physical-size '(("eDP-1" . 3.0) (t . 2.8)))
```

`round(M × d ÷ 25.4)` が `E` を上回るとき、物理サイズが `M` mm 未満と判定され `E` が引き上げられる。実機診断（`size = 14`）での例は次のとおりである。

| 環境                                  | d     | 拡大率 S | E（下限なし） | 大きさ  | M = 2.8 | M = 3.0 | M = 3.2 |
|---------------------------------------|-------|----------|---------------|---------|---------|---------|---------|
| Linux のノート PC（X11、1366x768）    | 135.5 | 1.0      | 14            | 2.62 mm | 15      | 16      | 17      |
| macOS の内蔵 Retina                   | 127.6 | 1.0      | 14            | 2.79 mm | 14      | 15      | 16      |
| Windows のモニタ 1（4K、150%）        | 139.7 | 1.5      | 21            | 3.82 mm | 21      | 21      | 21      |
| Windows のモニタ 2（2560x1440、125%） | 130.7 | 1.5      | 21            | 4.08 mm | 21      | 21      | 21      |
| macOS の外付け（4K、論理 2560x1440）  | 93.0  | 1.0      | 14            | 3.82 mm | 14      | 14      | 14      |

- `geometry` は Windows・macOS・X11 のいずれでも Emacs の px と同じ単位のため、全 OS で同一の式を使い、拡大率での換算は行わない
- `mm-size` がない・0 である・`d` が 50〜400 の範囲外であるモニタには、EDID 誤りや仮想マシン固定値への対策として下限を適用しない
- 値の目安: デスクトップモニタ（拡大率 100〜150%）では 3.8〜4.1 mm になる。Linux ノート PC（135 DPI・100%）で `2.8` mm を指定すると 15 px（2.81 mm）へ引き上げられる
- `font-size-beauty-size` が `nil` でも有効であり、フレームの高さが下限に満たない場合に引き上げる


### `:height`（pt）で指定した場合との違い

`:height`（pt）で指定しても、OS を超えて同じ見た目にはならない。Emacs は pt を `px = pt × R ÷ 72` で換算するが、`R` は画面の物理密度ではなくウィンドウシステムが決める解像度である。

たとえば `:height` 105（10.5 pt）は、`Xft.dpi` 72・96・120・144・192 でそれぞれ 10・14・17・21・28 px になる（Xvfb で確認済み）。Windows 150%（`R = 144`）では 21 px だが、慣習上 `R = 72` の macOS では 10.5 px になる（macOS のこの値は実機未確認）。そのため pt 指定では OS ごとに別の `:height`（Windows は 105、macOS は 140 など）が必要になる。

`font-size-beauty-size` はこの換算を拡大率 `S` に統一する。画面上の実寸（mm や pt）をそろえる指定は設けていない。見え方は実寸ではなく視距離と OS の拡大率設定（利用者の好み）で決まるため、論理 px によって OS の設定を引き継ぐ設計としている。


## 文字幅と倍率の決め方

### 倍率の計算（`face-font-rescale-alist`）

`font-size-beauty-probe-strings` の各文字を描画するフォント（デフォルトフォントと同じファミリは除外）ごとに、次の 2 段階で倍率を決める。フォントを指定していない文字では、Emacs が選ぶフォントが、デフォルトフォントを変えた後の最初の再計算で変わることがある。そのため、描画するフォントは、再計算の後に調べる。

1. 初期見積もり（8 倍サイズ計測）: 整数ピクセル丸めの誤差を抑えるため、`:height 8.0`（8 倍サイズ）で `"a"` の幅 `cell8` と対象文字の幅 `width` を `string-pixel-width` で測り、`見積もり倍率 = (2 × cell8) ÷ width` を算出する
2. 実サイズでの探索: 見積もり倍率を起点に、上下それぞれ 0.5 px 相当刻み（`±k × (0.5 ÷ base)`、`base` はデフォルトフォントのピクセルサイズ）で実サイズの `string-pixel-width` を測定し、目標幅 `2 × cell`（`cell` は実サイズでの `"a"` の幅）との差が最小の倍率を選ぶ
    - 幅は倍率に対して単調増加するため、各方向で誤差が増えた時点で探索を打ち切る
    - 絵文字補正が有効な絵文字フォントでは、同じ誤差であれば狭い側の倍率を優先する（広げる補正で済ませるため）
3. 誤差判定とキャッシュ: 調整後の相対誤差 `(width ÷ (2 × cell)) - 1.0` の絶対値が `font-size-beauty-cell-tolerance` を超える場合、`font-size-beauty-apply` が警告を出す。見積もりおよび実サイズの探索結果はキャッシュされ、同一条件では再測定を省略する


### 絵文字の送り幅補正の計算

倍率調整だけでは整数ピクセルサイズの制約により 1〜2 px の誤差が残ることがある。`font-size-beauty-emoji-adjust` が有効な場合は、次の計算でグリフ単位の送り幅を補正する。

1. 対象絵文字を描画するフォントから `font-get-glyphs` でグリフ本来の送り幅 `advance` を取得する（画面描画済みの値ではなくフォント自身の値を使うため、過去の補正に影響されない）
2. 目標幅との差 `delta = (2 × cell) - advance` を計算する
3. `0 < |delta| <= font-size-beauty-emoji-adjust-limit` を満たす場合、`composition-function-table` を介してグリフの送り幅を `advance + delta`（すなわち `2 × cell`）に置き換える


### `pad` 方式の判定と中央配置の計算

`font-size-beauty-cjk-fit` が `pad` の場合、絵文字以外の対象フォントは次の手順で幅をそろえる。

1. 8 倍サイズの見積もり倍率が `1.0` 以上 `2.0` 未満（2 セル幅が全角グリフ幅以上）なら倍率を `1.0` に固定して実サイズ探索を省略し、グリフの送り幅だけを 2 セル（半角形は 1 セル）へ広げる
2. 不足幅 `missing = 目標幅 - グリフ幅` に対し、全グリフを `missing ÷ 2`（整数除算）だけ右へずらして中央に配置し、末尾のグリフの送り幅に `missing` を加える（余白が奇数のときは左側が 1 px 狭くなる）
3. 見積もり倍率が `1.0` 未満（2 セル幅が全角グリフより狭い）場合は、広げる補正では隣のセルと重なるため、`rescale` と同様に縮小倍率を探索する


## 制限

- 子フレーム（補完候補などのポップアップ）は調整しない。親フレームと同じフォントと、全フレーム共通の倍率で描画される
- デフォルトフェイスと異なるファミリのフェイス（`buffer-face-mode`・`face-remap-add-relative`）は測定せず、デフォルトフォント向けの倍率がそのまま使われる。バッファ単位の表示変更（`text-scale-mode`・`buffer-face-mode`）はフレーム高さの調整に影響しない
- 調整のたびにデフォルトフェイスの高さやフォントを書き戻す他パッケージとは併用できない（`font-size-beauty-size` または `font-size-beauty-fonts` の設定中は本パッケージが `:family` と `:height` を管理するため）。10 秒間の調整が 5 回に達した場合は、次の調整を 10 秒後に遅延しメッセージを 1 回表示する
- `font-size-beauty-cjk-fit` が `pad` のとき、補正対象フォントはファミリと大きさの組で管理され、フレームごとの大きさの違いを保つ
- 倍率は `face-font-rescale-alist` にフォントファミリ単位で 1 つ設定するため、同じファミリを異なるピクセルサイズの複数フレームで使うと 1 px ずれる場合がある
- ZWJ や異体字選択子を含む絵文字列は 1 グリフとして描画されるが、`string-width` はコードポイント単位で数える
- 異体字選択子つきの文字（`❤️` など）が絵文字フォントではなくテキストフォントで描画される場合、絵文字補正の対象外となる
- 曖昧幅記号の判定は日本語ロケール（`ja_JP`）の表に基づく
- Emacs 本体の `font-at` 不具合に関する制限と対策（C 実装上の原因・再現条件・上流状況の詳細は[Emacs 本体の不具合と回避仕様](emacs-bugs_ja.md)を参照）:
    - 選択フレームに実現済みの既定フェイスがない状態で文字列を `font-at` に渡すと、Emacs 本体の不具合により異常終了する（Emacs 29.3・31.1。macOS 31.1 の新フレーム調整中に発生）。開いているフォントが 10 個を超えると `set-fontset-font` や `clear-face-cache` が全フレームの実現済みフェイスを解放し、次の再描画まで既定フェイスが欠落するためである
    - 本パッケージは `font-at` の直前に `face-font` を呼んで既定フェイスを実現させる（1 回 1 μs 未満）。加えて macOS の NS ポート（Emacs 31.1）では、`set-fontset-font`・`set-face-attribute`・`clear-composition-cache` 後に未消化の `face_change` を残したまま `font-at` を実行すると解放済みフェイス参照で終了する事象があるため、NS ポートに限ってフェイス無効化をフレーム単位のダーティ状態で記録し、`inhibit-redisplay` が `nil` かつ可視フレームのときのみ最初の `font-at` 直前およびフォントセット反映直後に `(redisplay t)` を 1 回だけ実行する（あわせて再入・調整中の外部イベント取りこぼし・非可視 NS フレームでの未消化実行を防ぐ）。パッケージ外のコードが同条件で `font-at` を呼ぶ場合は異常終了し得る
