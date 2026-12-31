# font-size-beauty 設計書

font-size-beauty は、描画されるフォントの実際の幅を測って文字幅を調整し、文字の大きさを、CSS の px と同じ意味（論理 px）で指定できるようにする Emacs のパッケージである。フォントは、利用者が標準の `set-face-attribute` と `set-fontset-font` で指定するか、オプション `font-size-beauty-fonts` と `font-size-beauty-size` で指定する。有効化は、グローバルマイナーモード `font-size-beauty-mode` で行い、ファイルを読み込むだけでは何も変えない。


## 範囲

対象:

- 全角文字・絵文字のフォントの倍率の調整
- 絵文字の送り幅の補正
- 全角文字の字形を拡大せず、送り幅だけを 2 セルに広げる補正（任意。`font-size-beauty-cjk-fit` が `pad` のとき）
- 拡大率（デスクトップのスケール）による、デフォルトフェイスの高さの設定
- オプションで指定したフォントと大きさ（論理ピクセル）の設定（`font-size-beauty-fonts`・`font-size-beauty-size`・`font-size-beauty-weight`・`font-size-beauty-min-physical-size`）
- 曖昧幅の記号を 2 セルにそろえる機能（任意）
- 新しいフレーム、モニタの移動、フォントの変更、メジャーモードの切り替え、ウィンドウシステムの設定変更の後の、再調整
- Emacs 29.1 以上。Windows（W32）・macOS（NS）・Linux（X11 の GTK・Lucid、Wayland の pgtk）。Wayland（pgtk）での動作は、未検証である。外部のコマンドは、使わない

対象外:

- 既定のフォント名（パッケージは、フォント名を持たない。候補は、利用者がオプションに書く）
- テーマのフェイス、フレームの桁数・行数
- デフォルトフェイスと異なるファミリのフェイス（`buffer-face-mode`、`face-remap-add-relative`）の測定
- Emacs 30 以降の機能の使用
- 画面の実寸（mm、pt）をそろえる大きさの指定（「検討した代替案」を参照）。下限だけ、`font-size-beauty-min-physical-size` で指定できる


## 設計

### 責務の分担

フォントと大きさの指定は、次の 2 通りである。どちらも、`font-size-beauty-mode` を有効にして使う。

- 標準の API: 利用者が、`set-face-attribute` と `set-fontset-font` で書く。パッケージは、読み取って調整する。`:height` は、Emacs の意味のまま使う
- オプション: 利用者が、`font-size-beauty-fonts`（役割ごとのフォントの候補）と `font-size-beauty-size`（論理ピクセル）を書く。パッケージが、デフォルトフェイスの `:family` と `:height`、フォントセットを設定する

`font-size-beauty-fonts` の役割（ROLE）と、参照する値は、次のとおりである。

- `ascii`: デフォルトフェイスの `:family`（`(face-attribute 'default :family)`）
- `japanese`: `set-fontset-font` のスクリプト `kana`・`han`・`cjk-misc` と、文字集合 `japanese-jisx0208`・`japanese-jisx0212`・`katakana-jisx0201`。JIS X 0208・0212 のギリシャ文字・キリル文字・ラテン文字と記号のうち、`char-width` が 1 の文字は除く（`font-size-beauty--narrow-letters`）。日本語フォントは、これらを 2 セルで描画し、桁とずれるためである。`font-size-beauty-wide-width` の文字は、この役割ではなく、フレームのフォントセットに設定する。確認と置き換えの対象の範囲は、`font-size-beauty--japanese-ranges`
- `emoji`: スクリプト `emoji`。確認と置き換えは、スクリプト名と同じ方法で行う
- スクリプト名: `char-script-table` に載っているスクリプト（`font-size-beauty--role-p`）。ハングル（`hangul`）・タイ語（`thai`）・キリル文字（`cyrillic`）などである。置き換えの範囲は、`char-script-table` から求め、ASCII の範囲は含めない（デフォルトフェイスが描画する ASCII に、フォントセットの範囲が及ぶと、フェイスのフォントを置き換えてしまうため。`font-size-beauty--script-ranges`）。確認の文字は、`script-representative-chars` の最初の文字（ベクタの場合は最初の要素）である。代表の文字が無いスクリプトと、ASCII の文字（`latin`）は、確認と置き換えを行わず、`prepend` の追加だけを行う

設定の順は、`ascii`・`japanese`・`emoji`、続いて、スクリプト名（書いた順）である。同じ文字に複数の役割が当たる場合（`han` を `japanese` の後に書く）は、後のものが優先される。中国語の字形のフォントは、役割 `han` で指定する。言語（文書）ごとの字形の切り替えは、行わない

オプションを設定している間は、パッケージが、デフォルトフェイスの `:family` と `:height` の管理者になる。後からの `set-face-attribute` は、再調整で上書きされる。

標準の API の場合、パッケージは、次の情報を、標準の API から読み取る。

- フレームの基準の高さ: フレームが最初に持っていた高さを、フレームのパラメータ `font-size-beauty-base-height` に記録して使う（`font-size-beauty--frame-base-height`）。次の場合は、その時点の高さを、新しい基準にする。（1）フレームのフォントの大きさが、このパッケージが最後に設定した大きさ（`font-size-beauty-applied-size`）と異なる（テーマ・`set-frame-font`・Emacs 自身が変えた）。（2）全フレームの宣言（`(face-attribute 'default :height t)`）が、基準を記録したときと異なる。（2）だけの場合は、宣言の値（整数のとき）を基準にする。フレームの高さは、まだこのパッケージが設定した値だからである。高さではなく大きさを比べる理由は、2 つある。Emacs は、大きさを変えずに、フレームの高さをフォントから計算し直す（105 が 108 になる）。また、下限で上げた高さを、基準と取り違えてはならない
- デフォルトのフォント: `(font-at 0 nil "a")`
- 全角・絵文字のフォント: `font-size-beauty-probe-strings` の各文字列について、`font-at` で、実際に描画に使われるフォントを得る。デフォルトのフォントと同じファミリは対象から外し、同じファミリは 1 回だけ処理する


### 適用の流れ

`font-size-beauty-apply` は、1 つのグラフィカルなフレームに対して、次の順に実行する。

1. `font-size-beauty-fonts` の役割ごとに、最初に存在するフォントを設定する（`ascii` はデフォルトフェイスの `:family`、`japanese` と `emoji` はフォントセット）。次に、高さをフレーム単位で設定する（次節）。`font-size-beauty-size` が無い場合は、フレームの基準の高さのままにし、下限だけを適用する
2. 対象のフォントごとに、倍率を決める。対象のフォントは、フレームのフォントセットを設定し直した後に調べる（フォントの指定がない文字では、デフォルトのフォントを変えた後の最初の設定で、Emacs が選ぶフォントが変わることがあるため）。まず、8 倍の大きさで測った幅から見積もる（他のコードが `face-font-rescale-alist` に置いた、対象のフォントに一致する倍率は、測定の間だけ外す。このパッケージの倍率が、それより先に一致するため）。次に、実際の大きさで、見積もりから上下に 0.5 px 刻みの倍率を試して、幅が 2 セルに最も近いものを選ぶ。幅は倍率とともに増えるため、各方向で、誤差が増えた時点で打ち切る。誤差が同じ場合は、絵文字の補正を行うとき（広げる補正で済ませるため）は狭い方、次に見積もりに近いもの、上の方向を優先する。倍率は `face-font-rescale-alist` に設定し、反映は、描画に使われない文字（U+10FFFE・U+10FFFF）に対するフレームのフォントセットの設定で行う。`font-size-beauty-cjk-fit` が `pad` のとき、絵文字以外の対象のフォントは、見積もりの倍率が 1.0 以上（2 セルが、全角のグリフの幅以上）なら、倍率を 1.0 とし、探索しない。1.0 未満（2 セルが、グリフより狭い）なら、上の探索で縮小する
3. 絵文字のフォントは、倍率で残った誤差を、グリフの送り幅の補正で 0 にする。`pad` で倍率を 1.0 にしたフォントは、全角文字のグリフの送り幅を、2 セルまで広げる（字形は、2 セルの中央に置く）。補正の対象は、フォントのファミリと大きさ（ピクセル）の組で、調整したフレームのセルの幅の 2 倍を持つ
4. `font-size-beauty-wide-width` が有効なときは、曖昧幅の記号を 2 セルにする
5. 測定結果を、フレームのパラメータ `font-size-beauty-result` と、`font-size-beauty-last-result` に残す

測定結果はメモリとディスクの両方でキャッシュする。8 倍の大きさでの見積もりのキーは、デフォルトのフォントのファミリ・対象のファミリ・探査文字列・ウェイトである。実際の大きさでの倍率のキーは、対象のファミリ・探査文字列・デフォルトのフォントのピクセルサイズ・セルの幅・ウェイト・狭い方を優先するか、である。全ての対象の倍率がキャッシュにある場合は、測定せずに倍率をまとめて設定する。曖昧幅の記号の文字幅の表は、フォントの組・文字の範囲（`font-size-beauty-extra-wide-ranges`）・大きさ・倍率ごとに 1 つ作ってキャッシュし、ディスクには `(FROM . TO)` の幅 2 範囲（`width-ranges`）として保存する。大きさの違うフレームが交互に調整されても、測り直さない。


#### 永続キャッシュと初回適用の高速化

- 永続キャッシュ（`font-size-beauty-cache-file`、既定 `(locate-user-emacs-file "font-size-beauty-cache.eld")`、`nil` で無効）: 純粋な Lisp データとして表現できる 6 種のキー（`height`・`ratio`・`fit`・`pad`・`symbols`・`width-ranges`）のみを保存する。最大 500 件とし、超えた分は古いものから除く。読込は `read-circle` を `nil` にした `read` のみを使い（`load` / `eval` 禁止）、スキーマ版・`emacs-version`・`system-type`・`window-system` の一致と、値の型を検証する（`font-size-beauty--cache-entry-p`）。キーにはフォントの版が無いため、キャッシュの倍率で誤差が `font-size-beauty-cell-tolerance` を超えたときは、その倍率を捨てて測り直す（`font-size-beauty--drop-stale-ratios`。誤差を縮められないフォントもあるため、セッションごとに 1 回）。`symbols` のキーには、実在するフォールバックのファミリを含め、後から導入したフォントを使えるようにする。`pad` では、`rescale` で保存した倍率を、広げる対象のフォントに使わない（`font-size-beauty--cached-ratio`）。変更時のみ一時ファイル経由の `rename-file` で書き込み、`font-size-beauty-refresh` でメモリ・ディスクの両方を削除する
- 起動直後の待ち時間（`font-size-beauty-startup-delay`、既定 `0.0`、`nil` で `font-size-beauty-idle-delay` にフォールバック）: `window-setup-hook` 経由の初回 `'startup` 予約のみこの遅延を使う（バースト減速中は通常どおりバースト遅延を使う）
- フォールバック有無に応じた記号探索の高速化（`font-size-beauty--symbol-plan`・`font-size-beauty--font-covered-chars`・`font-size-beauty--collect-wide-chars`）: 対象文字は Unicode 範囲内（`<= #x10FFFF`）に絞り、`japanese-jisx0208` 等の未割当内部符号位置（`#x140000` 台）を除外する。`font-size-beauty-symbol-fallback-families` にメイン以外で実在するファミリが 1 つもない場合は走査自体を省略して直接メインへ割り当てる。実在するフォールバックがある場合も、メインのカバー判定は実現済みフォントに対する `font-get-glyphs` 1 回の一括呼び出しで行い、メインに欠ける文字だけをフォールバック候補で走査する
- グリフ幅の一括測定（`font-size-beauty--measure-wide-ranges`）: 記号計画の各フォントについて `font-get-glyphs` を 1 回の呼び出しで全文字まとめて取得して幅を判定し、フォントにグリフが存在しない文字（要素が `nil`）のみ `string-pixel-width` へフォールバックする
- 高さ探索の初期値シード（`font-size-beauty--set-pixel-size`）: ファミリ・ウェイト・目標 px・モニタキーに対応する前回の `:height` がキャッシュにあれば、その値を初期値として 1 回目で目標 px に到達させる（環境変化でずれた場合は通常の探索へ移行して更新する）

調整の対象は、子フレーム（補完の候補などのポップアップ）を除く、グラフィカルなフレームである。倍率は、全フレームで共通の設定のため、複数のフレームを調整するときは、選択中のフレームを最後に調整する


### 適用時間の計測と公開インタフェース

Windows での計測には `scripts/measure-windows.ps1` を使う。隔離した設定で Emacs を繰り返し起動し、各回の適用時間を `scripts/measure-apply-timings.el` で記録する。設定は、Windows 10・11 に標準で含まれるフォント（Consolas・MS Gothic・Malgun Gothic・Segoe UI Emoji）を使う固定のものとする。環境の間で結果を比べるためである。自分の設定を計測する場合は、`-InitDir` で指定する。

`init.el` 読込中の有効化は `window-setup-hook` 経由のアイドルタイマーへ遅延するため、`emacs-init-time` などの起動時間計測に適用時間は含まれない。利用者と外部ツール（起動計測スクリプト等）が適用時間と起動後の遅延を把握できるよう、次の記録と公開関数を備える。


#### 記録内容と起動タイムライン

- 適用 1 回ごとの記録（直近 20 件、`font-size-beauty--timings`、最新が先頭）:
    - `:started-at`: 開始時刻（`float-time`）
    - `:total-ms`: 合計所要時間（ミリ秒）
    - `:steps`: 段階別所要時間（ミリ秒）の plist（`:check-options`・`:apply-fonts`・`:set-height`・`:take-over`・`:rescale`・`:wide-symbols`・`:pad-targets`）
    - `:reason`: きっかけを表すシンボル（`startup`・`option`・`monitor`・`theme`・`manual`・`new-frame`・`retry`・`font-change`・`visibility`・`refresh`・`enable`）。複数のきっかけがアイドルタイマーへ合流した場合は `startup` を優先する
    - `:error`: 成功時は `nil`、失敗時はエラー文字列（`unwind-protect` により途中失敗時も記録を壊さず残す）
- 起動タイムライン（`font-size-beauty--startup-timeline`）:
    - `:enabled-at`（モード有効化時刻）・`:scheduled-at`（`window-setup-hook` での予約時刻）・`:first-start-at`（初回適用開始時刻）・`:first-end-at`（初回適用終了時刻）・`:startup-runs`（起動後に連続実行された適用回数、`retry` を含む）
    - `font-size-beauty--enable` の追加処理は `:enabled-at` 初期化の 1 代入のみとし、記録のオーバーヘッドは 1 回の適用あたり約 0.016 ms（5,000 回反復のバッチ実測）に抑える


#### 公開関数と診断表示

- 公開関数:
    - `font-size-beauty-timings`: 直近最大 20 件の記録リスト（コピー）を返す
    - `font-size-beauty-last-timing`: 直近 1 件の記録 plist（未実行時は `nil`）を返す
    - `font-size-beauty-startup-timeline`: 起動タイムライン plist のコピーを返す（モード無効時は `nil`）
    - `font-size-beauty-startup-applied-p`: 有効化後の初回適用が完了していれば `t`（失敗終了も含み、成否は `:error` で判定）、未完了なら `nil` を返す
- 診断表示（`font-size-beauty-diag`）: 「11. Apply timings」節で起動タイムライン（予約から開始までのアイドル待ちと初回適用所要時間を分離）と直近の記録・段階別時間を出力する。`font-size-beauty.el` 未読込時は `boundp` で安全に `(none)` を表示する


### 高さの決め方

目的は、全ての環境（OS・モニタ・拡大率 100%・125%・150%・200% など）で、`font-size-beauty-size` が 14 なら、14 論理 px（CSS の px と同じ意味）の大きさにすることである。他のソフトウェアは、px で指定でき、見え方がほぼ一定であり、Emacs は、pt で指定する点が特殊なだけである。

方針は、必要な値を集め、全ての環境で同じ計算式で、Emacs の設定（`:height`）を算出することである。OS の違いで、やむを得ないものだけ、例外とする。


#### 必要な値

- size: 指定する大きさ（論理 px）。オプション `font-size-beauty-size`
- R: Emacs の解像度（DPI）。Emacs が、pt を px に換算するときの値で、ウィンドウシステムが決める（X11 は `Xft.dpi`、Windows はシステムまたはモニタの DPI、Wayland は GTK の設定、macOS は慣習の 72）。`font-info` で、100 pt のフォントを開き、ピクセル数 s から `72 × s ÷ 100` で求める（`font-size-beauty--resolution`）。誤差は 1% 未満である。測定の間は、`face-font-rescale-alist` を空にする（倍率が、フォントの大きさを変えるため）。フォントは、デフォルトフェイスのファミリ、`monospace`、`sans`、`Courier New` の順に試す
- S: 拡大率。Emacs が、1 論理 px に描画する px の数。R ÷ 96 を、0.05 刻みに丸める。オプション `font-size-beauty-scale` があれば、それを使う（`font-size-beauty--scale`）
- M: 文字の物理的な大きさの下限（mm）。オプション `font-size-beauty-min-physical-size`（既定は `nil`）。数値、またはモニタ名ごとの連想リスト
- d: Emacs の px で数えた、1 インチあたりの数。フレームのモニタの属性 `geometry`（幅と高さ）と `mm-size`（物理的な幅と高さ）から、対角線の比で求める（`font-size-beauty--pixels-per-inch`）。`d = 25.4 × √(幅² + 高さ²) ÷ √(物理的な幅² + 物理的な高さ²)`。`geometry` は、Windows・macOS・X11 のどれでも、Emacs の px と同じ単位である（実機の診断で、5 台のモニタを確認した）。そのため、拡大率や `frame-scale-factor` で換算しない。`mm-size` が無い、または d が 50〜400 の範囲外の場合は、値を使わない（EDID の誤りや、仮想マシンの固定値の対策）


#### 計算式

E は、`font-size-beauty-size` から、`size × S` で求める（`font-size-beauty--size-pixels`）。四捨五入し、0.5 は切り上げる（15 × 1.5 = 22.5 は 23）。Emacs の `round` は偶数に丸めるため、`floor(x + 0.5)` で計算する（`font-size-beauty--round-half-up`）。`font-size-beauty-size` が無い場合は、E を決めず、フレームの基準の高さのままにする。

1. S = `font-size-beauty-scale`（指定があれば）、または R ÷ 96
2. E = `size × S`（`font-size-beauty--size-pixels`）
3. M を指定した場合は、E = `max(E, round(M × d ÷ 25.4))`（`font-size-beauty--target-pixels`）。右辺の第 2 項が、E を上回る場合が、下限の効く異常（文字の物理的な大きさが M mm 未満）である。`font-size-beauty-size` が無い場合も効く
4. E px になる `:height` を探索する（`font-size-beauty--set-pixel-size`）。推定値は、現在の `:height` と px の比から求め、1/10 pt 刻みで調整し、最大 80 回で打ち切る。`:height` と px の対応は、OS ごとに違い、丸めもあるため、式で求めず、実際のフォントのピクセル数を見て決める。結果は、フレームのパラメータ `font-size-beauty-height-cache` に、次回の推定値として残す

`font-size-beauty-size` が無い場合は、フレームの基準の高さ（「責務の分担」の節）を、そのまま使う。`set-frame-font` で変えた大きさも、基準になる。下限だけを適用する。


#### 例外（OS の違いで、やむを得ないもの）

- macOS: 解像度は、慣習で 72 DPI であり、拡大率ではない。Emacs の px は、論理 px のため、S は 1.0 とする（`window-system` が `ns`）。Retina でも 14 になる
- 測定できない場合（候補のフォントのどれも `font-info` が値を返さない）: S は 1.0 とする
- Windows で、Emacs がシステムの DPI だけに対応する場合（Windows 11・Emacs 31.1 の実機で確認した）: システムの拡大率（プライマリ）と異なる拡大率のモニタでは、Windows が、フレームを引き伸ばす。Emacs の解像度 R は、どのモニタでも、システムの DPI のままで、S も同じである。引き伸ばしの結果が、そのモニタの拡大率での論理 px になる。システム 150%、モニタ 125% で、E は 21、実際の表示は 17.5 デバイス px（125% での 14 論理 px）である。モニタごとの補正は、要らない。実機の診断で、2 枚のモニタの `font-info`（12 pt）が、どちらも 24 px（R = 144）だった
- Linux（X11）: `Xft.dpi` が拡大率を表し、Emacs の px はデバイス px である。R が `Xft.dpi` になるため、例外は無い（`Xft.dpi` 192 で S = 2.0、E = 28。Xvfb で確認した）
- Wayland（pgtk）: Emacs の px は論理 px で、GTK が拡大する。R は GTK の設定（通常 96）で、S = 1.0 になる。GNOME のテキスト拡大率（`gtk-xft-dpi`）が 96 以外の場合は、S がそれに従う。未検証である
- Emacs が、モニタごとの DPI に対応する場合: R が、フレームのモニタの DPI になると想定する。未検証である。違う場合は、`font-size-beauty-scale` で上書きする


#### 上書き（申告と実際が違う場合）

`font-size-beauty-scale` は、測定した S が実際と違う場合の例外である。数値は全フレーム、`((モニタ名 . 数値) ... (t . 数値))` は、モニタごとに指定する。モニタ名は、`frame-monitor-attributes` の `name` で、`font-size-beauty-diag` の出力にある。


#### 物理的な大きさ

物理的な大きさ（mm）による補正は、`font-size-beauty-size` では行わない。CSS の px と同じく、論理 px が同じなら、同じ大きさとする。物理的な大きさの違い（デスクトップの 27 インチと、ノート PC の 13 インチなど）は、OS の拡大率の設定が、吸収する。画面上の実寸をそろえる指定（pt）は、設けない（「検討した代替案」の節）。

OS の拡大率が、画面の密度に合っていない場合（Linux のノート PC で `Xft.dpi` が 96 のまま、パネルが 135 DPI など）は、文字が小さくなる。`font-size-beauty-size`（px）で運用する場合は、`font-size-beauty-min-physical-size` で、文字の物理的な大きさに下限を設けて補う（例外）。物理的な大きさは、`E ÷ d × 25.4`（mm）で、実機の診断の例（size 14）は、次のとおりである。

| 環境                                  | d     | E   | 文字の大きさ |
|---------------------------------------|-------|-----|--------------|
| Linux のノート PC（X11、拡大率 100%） | 135.5 | 14  | 2.62 mm      |
| macOS の内蔵 Retina                   | 127.6 | 14  | 2.79 mm      |
| Windows のモニタ 1（拡大率 150%）     | 139.7 | 21  | 3.82 mm      |
| Windows のモニタ 2（拡大率 125%）     | 130.7 | 21  | 4.08 mm      |
| macOS の外付け（4K、論理 2560x1440）  | 93.0  | 14  | 3.82 mm      |


## 決定と理由

### 大きさ

- 描画されるフォントを測る: パッケージは、既定のフォント名を持たないため、どの言語・フォントにも使える。利用者は、標準の API か、オプション（候補のリスト）で、フォントを指定する
- `:height` の意味を変えない: `:height` を論理 px として読み替えると、Emacs 本体の設定の意図を壊し、他のパッケージ（`text-scale`、テーマなど）の期待と食い違う。OS 間で同じ見た目の大きさが必要な場合の別の入口として、`font-size-beauty-size`（px 単位）を設ける。利用者の要求（OS・モニタに依らない同じ見た目の大きさ）と、Emacs の意図の両方を満たすためである
- 大きさを、論理 px（CSS の px と同じ意味）で指定し、拡大率だけを掛ける: 全ての環境で、14 は 14 px の大きさになり、他のソフトウェアの慣習に合う。計算式が OS で変わらず、OS ごとの参照値も要らない
- 拡大率を、Emacs の解像度から測る: Windows・X11・Wayland で、同じ手段（`font-info` で 100 pt のフォントを開く）で求まる。モニタごとの拡大率・引き伸ばし・デバイス名の照合が要らない（システムの DPI だけに対応する Emacs では、`font-info` の値が、そのまま答えになるため）。外部のコマンドも使わない
- 下限を、物理的な大きさ（mm）で指定する（既定は無効）: OS の拡大率が密度に合わない画面で、文字が小さくなるのを補う例外である。モニタの `geometry` と `mm-size` から d を求めるため、全ての OS で同じ式になり、`frame-scale-factor` の換算も要らない。検知は、数式で表せる（`round(M × d ÷ 25.4)` が E を上回る）。論理 px で運用する利用者のために、どの大きさの指定とも併用できる
- オプションを設定している間、パッケージが `:family` と `:height` を管理する: 大きさを、フレームごとに探索して決めるため、利用者の `set-face-attribute` と両立しない。この上書きを、README に明記する


### 公開パッケージとしての方針

- マイナーモードで有効にする: MELPA のパッケージは、読み込むだけで Emacs の動作を変えない。無効にして、元に戻せる
- 曖昧幅の記号を、既定で無効にする: `char-width-table` は、プロセス全体の設定で、ターミナルのフレームにも影響する。日本語の環境で必要な利用者が、有効にする
- 探査文字列の既定に、日本語・韓国語・中国語・絵文字を含める: どの言語の利用者も、設定なしで使える。フォントが同じ場合は、1 回だけ処理する


### 調整の実装方式

- 子フレームを調整しない: ポップアップは、作成のたびに調整すると、メッセージが出て、表示も遅れる。ポップアップは、親のフレームと同じフォントと、全フレーム共通の倍率で描画される
- 選択中のフレームを最後に調整する: 倍率は、全フレームで共通である。最後に調整したフレームの倍率が残るため、利用者が見ているフレームを優先する
- 倍率の反映に、描画されない 2 文字へのフォントセットの設定を使う: `set-fontset-font` は、実現済みのフォントセットを破棄させ、倍率の変更を反映させる。利用者のフォントセットの設定には、触れない。`clear-face-cache` は、全フレームの実現済みのフェイスを解放し、作り直さない。Emacs 29.3 で、これを使うと、Emacs が SIGSEGV で終了したため、採用しなかった。当時は、「全てのフォントを閉じるため、Lisp が保持するフォントのオブジェクトの解放で問題が起きた」と推測していた。Emacs 31.1 のソース（`clear_font_cache`）は、どのフレームも使っていないフォントのキャッシュだけを閉じる。終了の原因は、既定のフェイスが無い状態での `font-at`（下の `font-size-beauty--font-at` の項目）だった可能性が高い（当時の記録が無く、未確認）。ただし、`set-fontset-font` も、実現済みのフォントセットがあれば、開いているフォントが 10 個を超えると、内部で同じ解放を行う（`free_realized_fontsets`）ため、`clear-face-cache` を避けても、同じ状態になりうる。この状態は、`font-size-beauty--font-at` が防ぐ。加えて、macOS の NS ポート（Emacs 31.1）では、`set-fontset-font`・`set-face-attribute`・`clear-composition-cache` により未消化のフェイスキャッシュ無効化（`face_change`）を残したまま `font-at` を実行すると、`face_for_char` 内で解放済みフェイス参照（Use-After-Free）により終了する Emacs 本体のバグを実機で確認した。このため、NS ポートに限ってダーティフラグ（`font-size-beauty--ns-face-dirty`）で無効化を追跡し、`font-size-beauty--refresh` 末尾および `font-size-beauty--font-at` 先頭の `font-size-beauty--settle-ns-faces` で `(redisplay t)` を 1 回だけ呼び、フェイスキャッシュの再構築を済ませてから `font-at` へ進む（C 実装上の要因と切り分け結果は [emacs-bugs_ja.md](emacs-bugs_ja.md) を参照）
- 合成のキャッシュを消す `clear-composition-cache` は、Emacs 本体（`composite.c`）の中で、`(clear-face-cache t)` を呼ぶ: 全フレームの実現済みのフェイスを解放するため、直後の `font-at`（文字列）は、保護のない呼び出しでは、Emacs が終了する（`font-size-beauty--font-at` の項目）。このパッケージは、すべての呼び出しを `font-size-beauty--clear-composition-cache` へ集約して NS ダーティフラグも立て、絵文字の補正の変更・解除時、`pad` の対象や規則の範囲が変わったとき・解除時、および `pad` で測定する調整の始めに呼び、`font-at` は保護された入口だけを通す。`pad` の調整で測定せず、対象も範囲も変わらない場合は、呼ばない
- 絵文字の補正に `composition-function-table` を使う: 倍率は、整数のピクセルサイズに制約される。送り幅そのものを置き換えるには、合成の関数が、標準の手段である
- 全角文字の補正（`pad`）を、オプション `font-size-beauty-cjk-fit` で選ぶ（既定は `rescale`）: 倍率の方式は、全角のフォントの大きさそのものを拡大するため、ASCII の送り幅が em の約 0.6 倍のフォントでは、字形が約 1.2 倍になり、端末エミュレータや他のエディタより大きく見える。Emacs には、横方向だけの倍率が無い。`pad` は、字形を拡大せず（フォントは、デフォルトのフォントと同じピクセルサイズ）、グリフの送り幅だけを 2 セルにする。端末エミュレータと同じ見た目である。倍率の方式は、整数のピクセルサイズへの丸めで 2 セルに届かない場合がある（実測で、Liberation Mono のセル 10 px・IPAGothic で、倍率 1.176 は 19 px になり、2 セルは 20 px）が、`pad` は、幅を直接指定するため、丸めの影響を受けない。既定を `rescale` にする理由は、`pad` が、macOS の実機で未確認であり、画面のスクロールの処理時間も増える（全角文字だけの画面の 60 回のスクロールで、2 通りの試験で約 1.4 倍と約 2.3 倍。1 画面あたり最大で約 2.2 ms の増加）ためである
- `font-size-beauty-wide-width` と `pad` の併用を、`user-error` で拒否する（`font-size-beauty--check-options`）: `wide-width` は曖昧幅の記号を 2 セルにし、`pad` は、そのフォントの記号を 2 セルに広げる。広げた罫線は、隣と連続しないため、途切れて表示される。組み合わせは、`wide-width` と `rescale`（日本語環境の文字幅に描画をそろえる）と、`wide-width` なしの `pad`（端末エミュレータと同じ見た目）の 2 通りで、ほかに、どちらも設定しない既定がある
- `pad` の補正は、字形をセルの中央に置く（`lglyph-set-adjustment` の XOFF を、余白の半分にする）: 余白が奇数のとき、左が 1 px 狭くなる。左寄せは、字形と日本語の句読点の間隔が、左右で偏るため、採用しなかった
- `pad` で、2 セルがグリフの幅より狭い場合（ASCII が em の 0.5 倍未満のフォント）は、倍率で縮小する: 広げる補正は、狭くすることができない（狭くすると、字形が隣のセルに重なる）
- `pad` の規則の対象となる文字は、親のテーブルをたどった最後の、Emacs 自身の `char-width-table` で幅が 2 の文字とする。登録のときに、文字ごとに、現在の表で幅が 2 かを確かめる: 日本語環境（`use-cjk-char-width-table` の ja_JP）の表は、親のテーブルを持ち、`map-char-table` が、親と同じ値の文字（「中」「亜」など、JIS X 0208 の多くの漢字）を、子の分として返さないため、子の表を読むと、これらの漢字に規則が登録されない（Windows 実機で、「中」だけ補正されなかった）。ja_JP の表が 2 にする曖昧幅の記号（罫線・`○`・`★` など）は、この対象にせず、次の項目の規則を載せる
- `pad` は、曖昧幅の記号（`font-size-beauty--wide-chars`）のうち、デフォルトのフォントに無い記号にだけ、記号の規則（`font-size-beauty--compose-pad-symbol`）を載せる。この規則は、全角のフォントが 1 セルより広く描画する記号を 2 セルにし、1 セル以下の記号は送り幅のまま残す: デフォルトのフォントに無い記号（`★`・`①`・`※` など）は、全角のフォントで描画される。`pad` はそのフォントを拡大しないため、規則が無いと 1.67 セル（Linux、セル 9 px で 15 px）になり、その後ろの桁がずれる。`rescale` は、拡大したフォントで 2 セルにするため、`pad` でも 2 セルにそろえる。デフォルトのフォントにある記号（罫線・`○`・`→` など）には、規則を載せない。合成の規則を持つ文字は、`use-default-font-for-symbols` が `t` でも、フォントセットのフォント（全角のフォント）で描画されるためである（Linux で、規則を載せた `─│○→` が Liberation Mono から IPAGothic に替わり、2 セルになった。Windows 実機で、`pad` の罫線が点線のようになり、幅が 2 倍になった）。デフォルトのフォントの有無は、規則の登録のときに、調整したフレームのデフォルトのフォントで `font-has-char-p` を使って判定する。フォントのオブジェクトは、判定の後に保持しない（Emacs は、Lisp の知らないうちにフォントを閉じうるため。ソースの `font-size-beauty--symbol-plan` の docstring を参照）。デフォルトのフォントのファミリが変わると、範囲が変わり、規則を登録し直す。`use-default-font-for-symbols` が `nil` のときは、全ての記号に規則を載せる
- `pad` の規則は、幅が 2 の文字に、他の規則が無い場合だけ登録する: ハングルの字母（U+1100 台）など、Emacs が合成の規則を持つ文字を、壊さないため。漢字には、異体字セレクタ（IVS）の規則（`compose-gstring-for-variation-glyph`）を先に試す規則を足す。異体字の規則を持つのは、VS の側であり、基底の文字に単独の規則を登録すると、VS が合成されなくなりうるためである（Windows 実機で、異体字は `rescale` でも別の字形で表示された。Emacs 本体の挙動である）
- `pad` は、幅が 1 の半角形（U+FF61〜FFDC・U+FFE8〜FFEE）にも規則を載せ、送り幅を 1 セル（2 セルの半分）にする: `rescale` は、拡大したフォントで半角のグリフ（フォントの大きさの半分）が 1 セルになるが、`pad` はフォントを拡大しないため、半角のグリフが 1 セルに満たず、半角カナが 1 文字あたり 1 px ずつずれる（Windows 実機の報告）。Linux（IPAGothic）で、幅が 1 でセルと異なる送り幅の文字は、半角カナ（U+FF61〜FF9F）だけだった。他のフォントの半角形も、同じブロックにあるため、ブロック全体を対象にする
- `pad` の規則は、結合文字（カテゴリ `^`。濁点・半濁点・異体字セレクタ・絵文字表示のセレクタを含む）が続く場合の規則（正規表現 `.\c^+`）を、単独の規則より先に、幅が 2 の全ての文字に載せる: 基底の文字に単独の規則があると、結合文字の側の規則（前の文字をさかのぼる）が遮られる。Emacs が合成した結果（`compose-gstring-for-graphic`。字形の変種が要る漢字は `compose-gstring-for-variation-glyph`）の全体の幅を 2 セルにする。全てのグリフを足りない幅の半分だけ右へ動かし（単独の文字と同じく、2 セルの中央に置く）、足りない幅を最後のグリフの送り幅に足す（結合文字の位置を保つため、グリフごとには広げない）。パッドしないフォントでも、合成は Emacs の既定と同じ関数で行う（これらの規則は Emacs の規則を遮るため、規則が nil を返すと、結合文字が単独で描画される）。ハングルの字母の並びは、Emacs の規則の関数（`font-shape-gstring`）を、`pad` の関数に差し替え、解除で元に戻す。実測（Linux）で、これらの幅と合成が `rescale` と一致する
- `pad` の 1 文字の合成で、`font-shape-gstring` を使わず、フォントのグリフ（`font-get-glyphs` のコードと寸法）を、そのまま使う: Windows（Emacs 31.1、BIZ UDGothic）で、`font-shape-gstring` を通した漢字が、別の文字のグリフで描画された（かな・ハングル・絵文字は正常）。1 文字には、整形が要らない。通常の描画（合成なし）と同じコードと寸法を使うため、Linux では結果が変わらない。原因は、Windows の整形（Uniscribe または HarfBuzz）の挙動と推測するが、確定していない。異体字セレクタつきの 2 文字は、Emacs の `compose-gstring-for-variation-glyph` を使う
- `pad` の補正の対象を、フォントのファミリと大きさの組で持ち、組が無い大きさは、同じファミリの組から、大きさに比例して求める: 合成の関数が、描画するフォントの大きさを知る手段は、その組だけである。調整したフレームの組は、2 セルの幅を持つ（大きさの違うフレームの組は、積み重ねる）。`text-scale` や `:height` を変えたフェイスは、別の大きさのフォントで描画されるため、比例で求めて補正する（丸めのため、1 文字あたり最大 1 px ずれる。実測は、Emacs 29.3・31.1 で、4 段階の `text-scale` のうち 3 段階が一致し、1 段階が 1 px のずれ。倍率の方式でも、同じずれがある）。ファミリが対象でないフォント（フォールバックなど）は、補正しない
- 高さをフレーム単位で設定する: モニタごとに高さが異なるため。この副作用として、`reconsider-frame-fonts` で失われるため、advice で再調整する
- 曖昧幅の記号のフォントセットの割り当てを、追加ではなく置き換えにする: 再実行しても、エントリが増えない
- `font-size-beauty-wide-width` を無効にしたとき、記号の割り当てを、存在しないファミリに置き換える（`font-size-beauty--unassign`）: フォントセットのエントリは削除できない。Emacs は、一致するフォントがないエントリの次に、既定のフォントセットを調べる。このため、後から変えた役割にも従う。フォントセットは、フォントと大きさごとに残るため、設定した文字をフォントセットの名前ごとに記録し、そのフォントセットを次に使う調整で置き換える
- 言語環境の変更で `japanese` の対象から外れた文字は、対象にする前の先頭のフォントを、既定のフォントセットの先頭に加えて戻す（`font-size-beauty--given-letters`）: 利用者が設定したフォントを保つ。先頭のフォントは `fontset-info` で調べる。`fontset-font` は、ファミリだけを指定したエントリを返さない
- フォントの大きさを、専用のバッファで調べる（`font-size-beauty--default-pixel-size`）: `face-font` は、現在のバッファの表示の変更（`text-scale-mode`、`buffer-face-mode` の `face-remapping-alist`）に従う。選択中のウィンドウのバッファが拡大表示中のとき、調整が、そのバッファのフォントを、フレームのフォントと取り違える（修正前は、15 px のフレームが 9 px に縮んだ）
- 他のパッケージとの繰り返しを、頻度の制限で止める: 他のパッケージが、調整のたびに、デフォルトフェイスを設定し直すと、調整と設定の繰り返しが、止まらない（修正前は、5 秒に 25 回）。10 秒間に 5 回に達すると、次の調整を 10 秒後に延ばす。繰り返しの原因（他のパッケージ）は、検出できず、直せないため、頻度を抑える
- 新しいフレームは、`after-make-frame-functions` だけで調整する: Emacs は、フレームの作成中に、デフォルトフェイスの属性を設定する（`default-frame-alist` の `font` など）。その呼び出しで再調整を予約すると、作成の直後の調整と重複する。調整済みでないフレームへの設定は、予約しない
- ウェイトは、フォントごとに指定し、既定は触れない（`font-size-beauty-weight` は、ファミリ名または役割と、ウェイトの連想リスト。`nil`）: 大きさは全てのフォントで一定にするが、ウェイトは、フォントごとに変えてよい（Cascadia Code だけ semi-light にする、など）。Emacs の既定（`normal` = `regular` = 80）が、最も近いウェイトのフォントを選ぶため、パッケージは既定を決めない。ファミリ名は、役割より優先する（ファミリ名なら、候補から別のフォントが選ばれた環境では、設定されない。例: Cascadia Code が無い環境の Menlo）。`ascii` のフォントは、デフォルトフェイスの `:weight` で、設定している間は管理し、無効にすると戻す（`font-size-beauty--apply-weight`・`font-size-beauty--restore-weight`）。他の役割は、フォントセットの指定にウェイトを加える（`font-size-beauty--role-spec`）。実測（Emacs 29.3・fontconfig）で、次の 2 点を確認した。（1）フォントセットの指定のウェイトは、フィルタである。ファミリに、そのウェイトのフォントが無いと、そのフォントは使われず、別のファミリで描画される（IPAGothic に bold を指定すると Unifont-JP になった）。そのため、`find-font` で存在を確かめ、無ければ指定しない（`font-size-beauty--spec-weight`）。（2）デフォルトフェイスのウェイトは、フォントセットのフォントの選択の優先指定にもなる（ウェイトが複数あるフォントは、フェイスのウェイトに引きずられる）。そのため、指定の無い役割は、`ascii` を設定する前のウェイト（`font-size-beauty--original-weight`）に固定する。自分で書いたフォントセットのフォントと、フォールバックのフォントは、固定できず、デフォルトフェイスに従う。倍率の測定のキャッシュには、ウェイトを含める（ウェイトで、選ばれるフォントが変わるため）
- ウェイトの値に、関数を許す（`font-size-beauty--weight-value`）: 暗い背景のときだけ細くする、のように、環境で変えるため。関数は、調整のたびに、調整するフレームで呼ぶ。テーマの切り替え（`enable-theme-functions`・`disable-theme-functions`）が再調整を予約するため、関数は、切り替え後の背景を見る。背景の判定は、フレームのパラメータ `background-mode` ではなく、デフォルトフェイスの背景と前景の明るさの比較（`font-size-beauty-dark-p`）にする（iTerm2 の基準「背景が文字より暗い」と同じで、テーマの読み込みの順序に依存しない）。関数が返した値が不正な場合は、`user-error` にする（調整が、`setup failed` と表示する）
- 診断で、ウェイトを調べる: macOS で「Regular のはずが Semi Bold に見える」場合に、選択（描画されているフォントのウェイト）と描画（輪郭の太さ）を切り分けられる。ウェイトごとの輪郭の太さ（H の幅、縦棒の幅、ハイフンの厚み）を、100 px で測る。選択が正しくても、macOS の描画（フォントスムージング）が太く見えることがある
- オプションの変更で、再調整する（`font-size-beauty--options` の変数を、変数の監視（`add-variable-watcher`）で見る）: `setq`・`setopt`・`customize` のどれでも、同じ経路になる。監視は、値の保存の前に呼ばれるため、調整は、アイドルタイマー（`font-size-beauty--schedule`）に任せ、タイマーまたは次回の `font-size-beauty-apply` で、測定を破棄してから調整する。`let` による束縛（操作が `let`）・バッファローカルな値・`font-size-beauty-idle-delay`・`font-size-beauty-startup-delay`・`font-size-beauty-cache-file` の変更は、キャッシュの破棄と再調整の対象外とする（`font-size-beauty-cache-file` は読込済みパスだけリセットして次回適用時に新しいファイルを読む）。監視は、モードの有効化で付け、無効化で外す
- 倍率の正規表現のキーを、XLFD 名の先頭の `-FOUNDRY-` に続く、ファミリの欄全体に一致させる: Emacs は、正規表現を、大文字と小文字を区別せずに、XLFD 名と照合する。部分一致では、名前が対象のファミリを含むファミリ（`HackGen` に対する `HackGen Console`）も拡大され、それがデフォルトのフォントなら、セルの幅が変わる。ファミリの欄は、ハイフンを含みうるため、後ろの 12 欄を除いて求める


### Emacs 本体の不具合に対する回避仕様

Lisp 側から公開 API（`set-fontset-font`・`clear-face-cache`・`font-at`）のみを呼ぶ正常な操作で Emacs 本体（C 側）が異常終了する不具合が 2 件確認されているため、本パッケージは以下の 2 点を仕様として組み込んでいる（各不具合の C 実装上の構造的要因・再現条件・上流状況の詳細は [emacs-bugs_ja.md](emacs-bugs_ja.md) を参照）。

- macOS NS ポート限定のフレーム単位ダーティ制御と状態確認ベース再入防止（`font-size-beauty--mark-ns-face-dirty`・`font-size-beauty--settle-ns-faces`・`font-size-beauty--reapply-pending`）: `set-fontset-font`・`set-face-attribute`・`clear-composition-cache` により未消化の `face_change` を残したまま `font-at` を実行すると、`Ffont_at` → `face_for_char` 内で解放済み `struct face *` 参照（Use-After-Free）が起きる Emacs 31.1 のバグを回避するため、NS グラフィカルフレームに限って無効化をフレーム単位（全フレーム無効化は `t`）で記録し、`inhibit-redisplay` が `nil` かつ可視フレームのときのみ `(redisplay t)` を 1 回呼ぶ（非可視フレームのダーティ状態は維持し、再描画できない状態や再描画中のフレーム削除時は `font-at` をスキップし、フォーカス移動時は元フレームへ戻す）。あわせて、`font-size-beauty-apply` の再入拒否、調整中の外部イベント保留（`font-size-beauty--reapply-pending`）、非可視 NS フレームの `window-state-change-functions` 待機、`init.el` 中（`after-init-time` が `nil`）の即時適用を省いて `window-setup-hook` へ遅延する制御、および `font-size-beauty-diag` 開始時の NS 事前再描画を備える
- 文字列 `font-at` 直前の `(face-font 'default)` ガード（`font-size-beauty--font-at`・`font-size-beauty-diag--font-at`）: 開いているフォントが 10 個を超えた後の `set-fontset-font` / `clear-face-cache` で他フレームの既定フェイスが未実現のまま残り、`face_at_string_position` が NULL 参照で SIGSEGV する Emacs 本体のバグを回避するため、文字列を渡す `font-at` を専用関数へ集約して直前に既定フェイスを実現させる


## 検討した代替案

- `:height` を、OS に依らない値として読み替える: Emacs 本体の意図を壊すため、却下した
- モニタの物理 DPI と参照 DPI で、大きさを補正する: 密度が高い画面ほど px を小さくする式が、物理的な大きさを保つ向きと逆で、OS ごとの参照 DPI も要る。計算式が環境で変わる。却下した
- 画面の実寸の pt で指定する（`P × d ÷ 72`）: 5 台のモニタで、10.5 pt の実寸は 3.64〜3.81 mm に収まる（論理 px 14 は 2.62〜4.08 mm）。しかし、実機で、実寸がほぼ同じ（3.8〜3.9 mm）でも、Windows のモニタ 2 は小さく、Linux のノート PC は非常に大きく感じられた。見え方は、実寸ではなく、視距離と OS の拡大率の設定（利用者の好みを反映する）で決まり、好みに一致したのは、拡大率に従う論理 px だけだった。却下した
- 文字の物理的な大きさの下限を、デバイス px で指定する: Retina の換算に `frame-scale-factor` が要り、画面の密度の違いを表せない。却下した
- 既定のフォント名をパッケージに持つ: 個人の好みが公開物に残る。フォントの候補は、利用者が `font-size-beauty-fonts` に書く。却下した（候補リストの機能そのものは、採用した）
- 全角文字の幅を、横方向だけの倍率で合わせる: Emacs に、その機能が無い（`face-font-rescale-alist` は、大きさの倍率）。却下した
- `set-fontset-font` の `:size` で、大きさを固定する: 送り幅を変えない。却下した
- `char-width-table` を変える: `string-width` と桁の計算だけを変え、描画の幅を変えない。却下した
- `pad` で、全ての曖昧幅の記号に規則を載せ、合成の関数の中で、デフォルトのフォントの有無を判定する: 関数が `nil` を返した結果は、Emacs が合成のキャッシュに保存しないため、デフォルトのフォントの記号ごとに、再描画のたびに関数が呼ばれる。罫線の多い画面のスクロールで、約 2.7 倍（0.53 s と 0.20 s。3 回のスクロールで約 10 万回の呼び出し）になった。規則の登録のときに判定する方式は、規則の無い場合と変わらない（0.19 s）。却下した
- 文字ごとに `display` プロパティで幅を指定する: 編集で崩れ、全文字にプロパティが要る。却下した
- メジャーモードごとに、バッファローカルな測定を行う: Emacs 29 の `string-pixel-width` は、バッファのフェイスの再割り当てを反映しない。倍率が、ファミリごとの大域の設定であるため、同じフォントを異なるセルに合わせることもできない。却下した


## 異常系

### 入力と環境の異常

- 探査文字列を描画できるフォントが無い: その文字列を、対象から外す。メッセージは出さない
- モニタの `mm-size` が無い、0、または d が 50〜400 の範囲外: 下限を適用しない。メッセージは出さない。`font-size-beauty-diag` の出力で、値が見える
- 拡大率を測れない（候補のフォントが、どれも `font-info` で開けない）: S は 1.0 とする。デフォルトフェイスのファミリが `:` か `,` を含む場合は、名前の別の欄と解釈されるため、そのファミリを試さない。ハイフンは、エスケープしない（`Unifont\-JP-100` は開けず、`Unifont-JP-100` は開ける）。メッセージは出さない。`font-size-beauty-diag` の出力で、測定値が見える
- `font-size-beauty-scale`・`font-size-beauty-size`・`font-size-beauty-weight`・`font-size-beauty-min-physical-size`・`font-size-beauty-fonts`・`font-size-beauty-probe-strings`・`font-size-beauty-symbol-fallback-families`・`font-size-beauty-extra-wide-ranges`・`font-size-beauty-cell-tolerance`・`font-size-beauty-emoji-adjust-limit`・`font-size-beauty-idle-delay`・`font-size-beauty-startup-delay`・`font-size-beauty-cache-file`・`font-size-beauty-cjk-fit`（`rescale` と `pad` 以外）の指定が不正、または `font-size-beauty-wide-width` が有効で `font-size-beauty-cjk-fit` が `pad`: モードの有効化時に `user-error` にし、モードは無効のままにする。有効化の後に不正な値にした場合は、調整のたびに検査し、`setup failed` として表示する。失敗したフレームにも、フォントの組（`font-size-beauty-signature`）を記録し、メジャーモードの切り替えのたびに、同じ失敗を繰り返さない
- 永続キャッシュファイル（`font-size-beauty-cache-file`）の読込失敗・破損・環境不一致・書込失敗: エラーを上位へ投げず安全に無視し、通常の再測定で継続する（書込途中の失敗時は一時ファイルを削除する）
- モードが有効なまま、不正な値で再び有効にする: `user-error` にし、前回の有効化で付けたフック・advice・倍率なども取り消して、モードを無効にする
- `font-size-beauty-idle-delay` が、有効化の後に不正な値になった: タイマーには 0.3 秒を使う。タイマーは `set-face-attribute` の advice から作るため、エラーを、利用者の呼び出し元に伝えない
- `font-size-beauty-fonts` の役割が、`ascii`・`japanese`・`emoji` でも、`char-script-table` のスクリプトでもない: モードの有効化時に `user-error` にする
- `font-size-beauty-fonts` の候補が、全て存在しない: その役割は設定せず、利用者の設定のままにする。有効なまま `ascii` を外した場合は、`:family` を、設定する前の値に戻す


### 実行時の異常

- `font-shape-gstring` が `nil` を返す、補正量が上限を超える: 補正せず、従来の描画に任せる
- `pad` で、補正の対象でないフォント（フォールバックのフォント、ファミリと大きさの組が無いフォント）が描画する: 補正せず、従来の描画に任せる。グリフの幅が 2 セル以上のときも、補正しない。曖昧幅の記号は、グリフの幅が 1 セル以下のときも、補正しない
- 適用中のエラー: 境界の関数で受け、`setup failed` として表示する。Emacs の起動を止めない
- 高さの探索が、目標のピクセル数に届かない: 最も近いサイズを採用する（80 回で打ち切る）。フォントが得られない高さは、最初の高さだけを仮の結果とし、フォントが得られた高さがあれば、そちらに置き換える
- デーモンの起動で、グラフィカルなフレームが無い: 有効化の時点では何もせず、フレームの作成（`after-make-frame-functions`）で調整する
- `japanese` の役割が、`prepend` で効かない（Windows 実機で確認。かな・漢字の範囲が `MS Gothic` で描画される）: 高さの設定の後に、`あ`・`亜` が指定のファミリで描画されるかを、`font-at` で確かめる（`font-size-beauty--draws-p`）。描画されない場合は、`font-size-beauty--japanese-ranges`（CJK の部首・記号・かな・漢字（面 2・面 3 を含む）・全角形）を、既定のフォントセットと、フレームのフォントセットに、置き換えで設定する。確認と設定は、調整のたびに行う（高さが変わると、フレームのフォントセットが作り直され、フレーム側の設定が失われるため）。置き換えた範囲には、利用者の `set-fontset-font` の設定が効かない（フレームのフォントセットが先に参照されるため）。この制限は details に記載し、範囲ごとのフォントが必要な利用者は、標準の API を使う。`japanese` の役割を確実に効かせることを優先し、範囲を残す方式は採用しない
- 役割のファミリは正しいが、ウェイトが指定と異なる（`ascii` と同じファミリを指定した役割で、言語環境を設定した後に起きる）: Emacs は、デフォルトフェイスのフォントに一致するエントリを前へ並べ替える（`fontset.c` の `reorder_font_vector`）。このため、同じファミリでウェイトが異なるエントリが後になる。代表の文字のウェイトを `font-at` で確かめ、異なるときだけ、役割の範囲を既定のフォントセットに置き換えで設定し、フレームのフォントセットは存在しないファミリに置き換える（`font-size-beauty--take-over-weight`）。比較の相手は、指定の値ではなく、`find-font` が返すフォントのウェイトとする（Windows の `find-font` は、近いウェイトのフォントも返すため）
- 選択中のウィンドウのバッファが、表示の変更（`text-scale-mode`、`buffer-face-mode`）の中にある: フレームのフォントの大きさは、専用のバッファで調べるため、影響しない
- 他のパッケージが、調整のたびに、デフォルトフェイスを設定し直す: 10 秒間に 5 回の調整の後は、次の調整を 10 秒後にし、メッセージを 1 回表示する。10 秒間の調整が 5 回未満に戻れば、元の待ち時間に戻る
- `font-size-beauty-weight` が不正（連想リストでない・キーがファミリ名でも役割でもない・`unspecified` や存在しないウェイト）: モードの有効化時に `user-error` にする
- 設定したウェイトが、別のウェイトに戻る（macOS の実機で、起動直後に確認された。原因は未特定）: Emacs は、`init.el` の後に `frame-notice-user-settings` でフレームの設定を整える。`init.el` 読込中（`after-init-time` が `nil`）のモード有効化では即時適用せず、`window-setup-hook`（`font-size-beauty--after-startup`）で起動完了後に初回調整を行う。調整の終わりに、フェイスのウェイトを確かめ、戻っていれば（ファミリに、そのウェイトのフォントがある場合だけ）、調整をもう一度、予約する。フレームごとに 2 回までで、3 回目は、メッセージを 1 回だけ表示して、やめる（`font-size-beauty--weight-lost-p`）。調整の各段階（フォントの設定・高さの設定・終了）の後のウェイトを、結果（`:weight-trace`）と診断に残す
- ファミリに、指定したウェイトのフォントが無い: `ascii` は、最も近いウェイトのフォントが描画される。他の役割は、ウェイトを指定せず、そのファミリが描画される。Emacs は、フェイスのウェイトを、選ばれたフォントのウェイトに書き換えるため、調整のたびに設定し直すが、フォントは変わらない
- 文字列を渡した `font-at` は、全て `font-size-beauty--font-at` を経由し、直前に `(face-font 'default)` を呼ぶ: Emacs 本体の不具合（`face_at_string_position` が、既定のフェイスが無いフレームで NULL を参照する）で、Emacs が SIGSEGV で終了するため。開いているフォントが 10 個を超えると、`set-fontset-font`（`free_realized_fontsets`）と `clear-face-cache` が、全フレームの実現済みのフェイスを解放し、基本フェイスを作り直すのは、`set-fontset-font` では最も古い 1 フレームだけ、`clear-face-cache` では 0 フレームである。macOS の Emacs 31.1 で、2 枚目の新しいフレームの調整中に終了した。パッケージを使わない最小の手順で、Linux（Emacs 29.3・31.1）でも終了を再現した（出典: Emacs 31.1 の `fontset.c`・`xfaces.c`、診断用に関数を足した Emacs の出力）。`face-font` は、内部の `lookup_named_face` が、既定のフェイスが無ければ作り直すため（`xfaces.c`）、再描画せずに、終了を防ぐ。`face-font` が `nil` を返す（既定のフェイスを作れない）場合は、`font-at` を呼ばず、`nil` を返す（呼び出し元は `nil` を扱える）。診断（`font-size-beauty-diag.el`）は、本体なしで動く必要があるため、同じ処理の関数（`font-size-beauty-diag--font-at`）を、自分で持つ（本体の関数を呼ぶと、本体なしの使い方で `void-function` になった）。時間は、1 回約 0.5 μs で、調整は 140 ms のまま変わらない（Xvfb。再描画では、約 150 ms 増えた）。この副作用は、Emacs のドキュメントに無いため、GUI テスト（開いているフォントを 30 個にして、`clear-face-cache` の後に呼ぶ）で確かめる。`font-at` 呼び出しごとの無条件な再描画（`(redisplay t)`）と、オプションでの切り替えは、時間の増加と、保守の増加のため、採用しなかった（なお、macOS NS ポートでの未消化 `face_change` に対する Use-After-Free 対策としてのダーティフラグ制御による 1 回限りの `(redisplay t)` は、上の「Emacs 本体の不具合に対する回避仕様」および [emacs-bugs_ja.md](emacs-bugs_ja.md) を参照）
- ターミナルのフレーム: 何もしない
- `desktop-save-mode` などが、フレームのパラメータを保存する: 高さやファミリの記録は、そのセッションだけの値のため、`frameset-filter-alist` で保存と復元から除く
- 言語環境の変更（`set-language-environment`）で、`char-width-table` が置き換わる: `set-language-environment-hook` で再調整を予約し、曖昧幅の記号の表を載せ直す
- 無効化: 対象は、調整の対象のフレーム（子フレームを除く）である。倍率・補正（絵文字と `pad`）・合成の規則（他のパッケージが変えた文字を除く）・フック・advice・文字幅の表・高さ・`:family` を、有効化する前の状態に戻す。戻さない項目は、`ascii` 以外の役割と、曖昧幅の記号のフォントセットの設定である（フォントセットに残る）


## 未決事項

- macOS・Wayland（pgtk）での見え方の確認
- Emacs がモニタごとの DPI に対応した場合の、R の挙動（想定は「例外」の節）
- 3 枚以上のモニタを持つ Windows 環境での確認
- `pad` の、macOS 実機での見え方（Linux と Windows は確認済み）、`text-scale` と `:height` を変えたフェイスでのずれ（Linux で 4 段階中 1 段階が 1 px、Windows で最大 2 px）、日本語入力の未確定文字列の表示


## 参照

- Emacs 本体の不具合と回避仕様: [emacs-bugs_ja.md](emacs-bugs_ja.md)
- MELPA の規約: <https://github.com/melpa/melpa/blob/master/CONTRIBUTING.org>
