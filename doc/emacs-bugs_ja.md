# Emacs 本体の不具合と回避仕様（macOS・`font-at`・フォントの情報）

> English version: [emacs-bugs.md](emacs-bugs.md)

本ドキュメントは、`font-size-beauty` が回避処理を組み込んでいる GNU Emacs 本体側の不具合とみられる事象（macOS NS ポートで顕在化した事象と、Linux で確認した事象）について、C 実装上の構造的要因とパッケージ側の調整仕様をまとめる。通常の使い方は [details_ja.md](details_ja.md)、設計全体の判断は [design.md](design.md) を参照する。

注記: 不具合 1 と 2 は、Emacs Lisp から `set-fontset-font` / `clear-face-cache` と `font-at` を再描画なしで直接呼び出した状況で観測した事象である。不具合 3 と 4 は、テストが実行順によって失敗する原因の調査で見つけた。4 件とも、現時点では上流（`bug-gnu-emacs`）へ未報告であり、再現情報やデバッグ情報の整理ができ次第、上流への報告を検討している。


## 回避仕様の一覧

- 不具合 1（`Ffont_at` / `FACE_FOR_CHAR` の Use-After-Free とみられる事象、macOS NS ポート Emacs 31.1 / ARM64）: `set-fontset-font`・`set-face-attribute`・`clear-composition-cache` 等で未消化のフェイスキャッシュ無効化（`face_change`）が残った状態で再描画なしに `font-at` を呼ぶと `EXC_BAD_ACCESS` で終了する。回避仕様として、NS ポートに限ってダーティフラグ（`font-size-beauty--ns-face-dirty`）で無効化を追跡し、`font-size-beauty--font-at` 直前および `font-size-beauty--refresh` 内で `(redisplay t)` を 1 回だけ呼んで消化する。あわせて再描画中のアイドルタイマー再入を防ぐ
- 不具合 2（`face_at_string_position` の NULL 参照、macOS Emacs 31.1・Linux Emacs 29.3 / 31.1）: 開いているフォントが 10 個超の状態で `set-fontset-font` / `clear-face-cache` 直後に `font-at` を呼ぶと SIGSEGV（`NULL + 0xa0`）で終了する。回避仕様として、文字列引数の `font-at` を `font-size-beauty--font-at`（診断側は `font-size-beauty-diag--font-at`）へ集約し、直前に `(face-font 'default)` を呼ぶ
- 不具合 3（`font-info` が別のフォントの情報を返す、Linux Emacs 29.3）: フレームのフォントセットに ASCII を含む範囲を設定すると、`font-info` がデフォルトフォントの名前に対して別のフォントの情報を返す。回避仕様はない
- 不具合 4（`font-shape-gstring` が別の大きさの送り幅を返す、Linux Emacs 29.3・cairo 1.18.0）: 1 つの書体を 2 つの大きさで使い、ほかの書体を多数使うと、結合文字を伴う文字の幅が誤る。回避仕様はない


## 不具合 1: `Ffont_at` / `FACE_FOR_CHAR` 実行中の `struct face *` Use-After-Free（macOS NS ポート）

### 症状と再現条件

- 環境: macOS GUI 版 Emacs 31.1（NS ポート・ARM64・native-comp 有効）。`launchd` 経由（`open -n -W -a /Applications/Emacs.app` や Dock 起動）で発生した。
- 発火経路:
    - `font-size-beauty-wide-width` 有効時の起動時に、`font-size-beauty--symbol-plan` が `set-fontset-font` を実行した後、再描画を挟まず `font-size-beauty--drawn-with` から `font-at` を 1,000 文字以上連続呼び出しする経路。
    - `font-size-beauty--set-height`（`set-face-attribute`）の後に `font-size-beauty--refresh` を通らず `font-size-beauty--targets` から `font-at` を呼ぶ経路（`japanese` ロールが既に描画済みで `--take-over-japanese` が `--refresh` を呼ばない場合など。2026-12-07 に `face_for_font + 44` で再発を確認）。
    - 副次経路として、`font-size-beauty-apply` 実行中の `(redisplay t)` の最中にアイドルタイマー（`font-size-beauty--check-fonts` 等）が割り込み、`font-size-beauty--signature` 経由で未消化状態の `font-at` を呼ぶ経路。
- 観測されたクラッシュ: 複数のクラッシュレポートがいずれも `Ffont_at + 836`（`FACE_FOR_CHAR`）で解放済みの `struct face *` を参照して `EXC_BAD_ACCESS` を起こした。
    - `font_find_for_lface + 276`（`src/font.c`）: `face->lface` の参照時に解放後に別データで上書きされたヒープ領域を読んだ。
    - `face_for_font + 44`（`src/xfaces.c`）: `base_face = base_face->ascii_face` が `NULL` になり、オフセット `0x08`（`LFACE_FAMILY_INDEX`）を読んで停止した。
- 切り分け結果: macOS 実機での 9 ケース切り分け試験では、`launchd` 起動・無改変の条件で 2 回中 2 回クラッシュした一方、`font-size-beauty--refresh` 直後に `(redisplay t)` を 1 回挟むことでクラッシュせず完走した（`font-size-beauty-apply` の所要時間は約 1 秒）。その後、`--refresh` を経由しない `--set-height` → `--targets` 経路でも同一の `face_for_font + 44`（`0x0000000000000008`）クラッシュが確認されたため、全フェイス無効化操作を対象としたダーティ制御へ拡張した。


### C 実装上の構造的要因（GNU Emacs 31.1）

1. `set-fontset-font` が呼ぶ `free_realized_fontsets`（`src/fontset.c` 1340〜1349 行目）は、`Fclear_face_cache (Qt)`（`face_change = true`）および `recompute_basic_faces (f)`（非基本フェイスがキャッシュ済みなら `f->face_change = true`）を設定する。 [^1] [^2]
2. `recompute_basic_faces`（`src/xfaces.c` 740〜746 行目）のコメントにも「キャッシュ内の非 ASCII フェイスが無効になり、もはや `Vfontset_table` に存在しないフォントセットを参照し得るため、全フレームフェイスの完全な再生成が必要」と明記されている。 [^2]
3. しかし `font_at`（`src/font.c` 3877〜3882 行目）は `face_change` や `f->face_change` を検査せず、`FACE_FROM_ID (f, face_id)` で得た生ポインタ `struct face *face` をそのまま `FACE_FOR_CHAR` へ渡す。 [^3]
4. `face_for_char`（`src/fontset.c` 919〜1031 行目）もフォント解決（`fontset_font` → `fontset_find_font` → `font_find_for_lface` / `font_open_for_lface`）の後に生ポインタ `face` を再取得せず `face_for_font (f, font_object, face)` へ渡し続ける。 [^1]
5. `font-at` の直前に `(redisplay t)` を実行すると、`init_iterator`（`src/xdisp.c` 3269〜3281 行目）が保留中の `face_change`（`free_all_realized_faces`）を先に消化するためクラッシュが解消する。 [^4]


### 上流の状況と未確定点

- タグ `emacs-31.1`（2026-08-24）以降の `emacs-31` および `master` ブランチを確認した範囲では、本経路を直接修正するコミットは確認できていない（周辺の関連コミット `bc3b33c8bc`・`4587e776a0` は別箇所の修正である）。 [^5] [^6]
- 公開 API（`set-fontset-font` と `font-at`）の組み合わせで終了するため Emacs 本体の不具合とみているが、`struct face *` を実際に解放している直接の C 呼び出し元（および `-Q` 最小構成や端末起動ではなく `launchd` + フル `init.el` で再現する正確な条件）は、AddressSanitizer（ASan）または `--enable-checking` 有効の macOS デバッグビルドでの採取が未実施のため未確定であり、上流への報告も未実施である。


### `font-size-beauty` 側の回避仕様

`set-fontset-font` だけでなく `set-face-attribute`・`clear-composition-cache`・外部コード（テーマや `init.el`）も NS ポート上で保留中の `face_change` を残すため、NS グラフィカルフレーム限定のダーティ状態 `font-size-beauty--ns-face-dirty`（`nil`・全フレーム対象 `t`・対象フレームのリスト）と状態確認ベースの制御を導入した。

1. `font-size-beauty-apply` 開始時、およびパッケージ内の `set-face-attribute`・`set-fontset-font`・`font-size-beauty--clear-composition-cache`（全 `clear-composition-cache` 呼び出しを集約）の実行後に、`font-size-beauty--mark-ns-face-dirty` でフレーム単位または全フレームのダーティ状態を記録する。
2. `font-size-beauty--font-at` の先頭および `font-size-beauty--refresh` の末尾で `font-size-beauty--settle-ns-faces` を呼ぶ。NS ポートでは `inhibit-redisplay` が `nil` かつ対象フレームが可視（`(eq (frame-visible-p frame) t)`）であることを確認してから、可視フレーム分のダーティ状態を先に解除し（非可視の NS フレームはダーティのまま残す）、`(redisplay t)` を 1 回実行する。再描画できない状態や再描画中にフレームが削除された場合は `font-at` を呼ばず `nil` を返し、再描画中にフォーカスが別フレームへ移った場合は `select-frame` で戻す。
3. 再入・イベント取りこぼし・起動途中の不完全状態を状態確認で防ぐ。
    - `init.el` 読込中（`after-init-time` が `nil`）にモードを有効化した場合は即時適用せず `window-setup-hook` 経由で起動完了後に適用する。
    - `font-size-beauty-apply` は `font-size-beauty--applying` が非 `nil` の再入を拒否して保留フラグ `font-size-beauty--reapply-pending` へ集約し、NS ポートで非可視のフレームは `window-state-change-functions` での可視化待ちにし、`inhibit-redisplay` 中は再予約する。
    - `font-size-beauty-apply` 開始時に保留中の `font-size-beauty--check-timer` をキャンセルし、`font-size-beauty--check-fonts` は `font-size-beauty--applying` 中や NS 非可視・`inhibit-redisplay` 中はスキップする。`font-size-beauty--reapply-all` や外部イベント（設定変更・モニタ変更・テーマ変更・フレーム移動等）が調整中に届いた場合も `font-size-beauty--reapply-pending` へ記録し、調整終了時にまとめて 1 回再予約する。
4. 診断コマンド `font-size-beauty-diag` も、NS の可視グラフィカルフレームかつ `inhibit-redisplay` が `nil` の場合に限り `font-at` 群の実行前に `(redisplay t)` を 1 回呼ぶ。

これにより、Linux や Windows に再描画コストを増やさず、macOS NS ポートでも 1,000 文字超の連続 `font-at` のたびに再描画せず、フェイス無効化後の最初の `font-at` 前でのみ 1 回 `face_change` を消化する。


## 不具合 2: `set-fontset-font` / `clear-face-cache` 後の `face_at_string_position` NULL 参照

### 症状と再現条件

- 当初は macOS 版 Emacs 31.1（NS ポート）で 3 枚目のフレームを開いた際（`C-x 5 2`）に発生した。`face_at_string_position` ← `Ffont_at` で `EXC_BAD_ACCESS`（`0x00000000000000a0`、SIGSEGV）により終了する。
- その後、`font-size-beauty` を使わない最小手順（`open-font` で 10 個を超えるフォントを開き、別フレームを選択して `(set-fontset-font nil '(#x10fffe . #x10ffff) nil)` の直後に `(font-at 0 nil "a")` を実行）で、Linux（Emacs 29.3・31.1）でも同一の SIGSEGV を再現した。
- `clear-face-cache` の直後では、フレームが 1 つでも発生する。Linux（Emacs 29.3、`emacs -Q`）で、次の手順により SIGSEGV を確認した。

  ```elisp
  (let ((count 0))
    (dolist (font (list-fonts (font-spec :spacing 100) nil 40))
      (when (< count 14)
        (ignore-errors (open-font font 15) (setq count (1+ count)))))
    (clear-face-cache t)
    (font-at 0 nil "a"))
  ```


### C 実装上の構造的要因（GNU Emacs 31.1）

1. 開いているフォント数が 10（`CLEAR_FONT_TABLE_NFONTS`）を超えると、`free_realized_fontsets`（`src/fontset.c` 1336〜1350 行目）は `Fclear_face_cache (Qt)` で全フレームの realized face を解放した後、`Vfontset_table` で最初に見つかった 1 フレームだけに `recompute_basic_faces` を呼んでループを終了する（`clear-face-cache` 単体では 0 フレーム）。 [^1]
2. その結果、他フレームでは次の再描画まで `DEFAULT_FACE_ID` が `NULL` のまま残る。
3. `face_at_buffer_position`（`src/xfaces.c` 6961〜6962 行目）と異なり、文字列引数の `font-at` が呼ぶ `face_at_string_position`（`src/xfaces.c` 7144〜7156 行目）には `FRAME_FACE_CACHE (f)->used == 0` の再構築防御がなく、`base_face->lface` の参照で NULL 逆参照を起こす。 [^2]


### `font-size-beauty` 側の回避仕様

- 文字列を渡す `font-at` をすべて `font-size-beauty--font-at`（および単体動作が必要な `font-size-beauty-diag.el` 内の独立コピー `font-size-beauty-diag--font-at`）へ集約した。
- グラフィカルなフレームでは `font-at` の直前に `(face-font 'default)` を呼ぶ。`face-font` は内部の `lookup_named_face` で既定フェイスが未実現なら再描画なしで作り直す（実現済みなら 1 回 1 μs 未満）。`face-font` が `nil` を返す場合は `font-at` を呼ばずに `nil` を返す。
- 開いているフォントを 30 個にして `clear-face-cache` 直後に `font-size-beauty--font-at` を呼ぶ GUI テストで動作を検証している。


## 不具合 3: `font-info` が別のフォントの情報を返す

### 症状と再現条件

- フレームのフォントセットに、ASCII を含む範囲（`latin` など）を、書体を指定しないフォント指定で設定すると、`font-info` が別のフォントの情報を返す。画面の表示は変わらない。
- 確認した環境: Linux（X11）の Emacs 29.3、`emacs -Q`。次の手順は `(15 17)` を返した。どちらも、`-PfEd-DejaVu Sans Mono-…-15-…` という同じ名前に対する大きさである。2 回目の結果は、`Noto Sans CJK KR` の 17 px の情報だった。`query-font` は、設定の後も 15 を返す。

  ```elisp
  (let ((name (face-font 'default)))
    (list (aref (font-info name) 2)
          (progn (set-fontset-font nil 'latin (font-spec :registry "iso10646-1"))
                 (aref (font-info name) 2))))
  ```


### C 実装上の構造的要因

1. Emacs は、デフォルトフォントから自動で作るフォントセットに、そのフォントの名前を別名として登録する（`src/fontset.c` の `fontset_from_font`）。 [^7]
2. `set-fontset-font` で ASCII を含む範囲を設定すると、フォントセットの ASCII 用のフォント名が、指定した内容に置き換わる（同 `Fset_fontset_font`）。 [^7]
3. `font-info` は、渡された名前のフォントセットを先に探し、見つかれば、その ASCII 用のフォント名でフォントを開く（`src/font.c` の `Ffont_info`）。フォントの名前が別名として一致するため、書体のない指定に合う別のフォントが選ばれる。 [^8]

2 と 3 の処理は、2026-12-30 時点の `master` ブランチでも同じである。


### `font-size-beauty` への影響

`font-size-beauty--default-pixel-size` は `font-info` の値を使う。`init.el` がフレームのフォントセットに `latin` を設定した状態で、`font-size-beauty-size` に 15 と 24 を指定して調べた範囲では、影響はなかった。高さを変えると、Emacs が別のフォントセットを使うためとみられる。

`font-size-beauty-size` を指定しない場合は影響がある。`pad` では、`あ` の幅が 2 セル分の 18 px ではなく 15 px になった。`rescale` の幅は正しかった。回避するには、フレームのフォントセットに `latin` を設定しないか、`font-size-beauty-size` を指定する。


## 不具合 4: `font-shape-gstring` が別の大きさの送り幅を返す

### 症状と再現条件

- 1 つの書体を 2 つの大きさで開き、ほかの書体を多数使った後、結合文字を伴う文字（濁点を分けて書いたかななど）を整形すると、送り幅が、もう一方の大きさの値になる。
- 確認した環境: Linux（X11）の Emacs 29.3、cairo 1.18.0、HarfBuzz 8.3.0、`emacs -Q`。次の手順の結果は、正しければすべて 15 である。3 回の実行のうち 3 回で、途中から 24 が混ざった。

  ```elisp
  (let* ((entity (find-font (font-spec :family "IPAGothic")))
         (small (open-font entity 15))
         (large (open-font entity 24))
         (advance (lambda (font char)
                    (let* ((g (composition-get-gstring
                               0 2 font (string char #x3099)))
                           (l (lgstring-glyph (font-shape-gstring g nil) 0)))
                      (if (lglyph-adjustment l)
                          (aref (lglyph-adjustment l) 2)
                        (lglyph-width l)))))
         (char #x4e00)
         result)
    (dolist (family (seq-take (delete-dups (font-family-list)) 40))
      (when-let ((other (find-font (font-spec :family family))))
        (ignore-errors (funcall advance (open-font other 15) ?a)))
      (push (funcall advance small (setq char (1+ char))) result)
      (funcall advance large (setq char (1+ char))))
    (nreverse result))
  ```

- 一度整形した文字は、正しい値のままである。`font-get-glyphs` の送り幅も正しい。結合文字のない文字は、この経路を通らない。


### 構造的要因（推定）

1. Emacs は、HarfBuzz のフォントを、最初に使った時点の `FT_Face` から作り、以後も使い続ける（`src/ftfont.c` の `fthbfont_begin_hb_font`）。 [^9]
2. cairo は、同時に開く `FT_Face` を 10 個までに制限し、超えると、使用中でないものを無作為に選んで閉じる（`src/cairo-ft-font.c` の `MAX_OPEN_FACES`）。 [^10]
3. 閉じられた書体を再び使うと、cairo は新しい `FT_Face` を開く。大きさの設定は新しい方に対して行われ、Emacs の HarfBuzz のフォントが参照する古い `FT_Face` には、最後に使った大きさが残る。

3 は、1 と 2 からの推定である。ほかの書体を多数使った後に限って発生すること、発生する時期が実行ごとに変わることと合う。C のデバッガでは確認していない。1 の処理は、2026-12-30 時点の `master` ブランチでも同じである。


### `font-size-beauty` への影響

`rescale` と `pad` のどちらでも、結合文字を伴う文字の幅がずれる可能性がある。Emacs の内部の状態を Lisp から直す方法は見つかっていないため、回避仕様はない。`clear-font-cache` と `clear-composition-cache` では、直らない場合があった。テストは、この状態の文字列を検査から除く（`font-size-beauty-tests--cluster-p`）。


## 関連する macOS 上の事象（上流原因未特定）

- **起動直後にデフォルトフェイスのウェイトが戻る事象**: macOS 実機で起動直後に設定した `:weight` が元へ戻る現象を確認している（原因未特定）。回避策として `window-setup-hook` で起動完了後に再調整を行い、戻っていればフレームごとに最大 2 回まで再試行する（`font-size-beauty--weight-lost-p`）。


## 参考文献

[^1]: GNU Emacs 31.1 ソースコード `src/fontset.c`（919〜1031、1302〜1352 行目）、<https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/fontset.c>（アクセス日: 2026-11-27）
[^2]: GNU Emacs 31.1 ソースコード `src/xfaces.c`（731〜803、5108〜5135、6955〜6966、7144〜7156 行目）、<https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/xfaces.c>（アクセス日: 2026-11-27）
[^3]: GNU Emacs 31.1 ソースコード `src/font.c`（3219〜3360、3823〜3889 行目）、<https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/font.c>（アクセス日: 2026-11-27）
[^4]: GNU Emacs 31.1 ソースコード `src/xdisp.c`（3269〜3285 行目）、<https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/xdisp.c>（アクセス日: 2026-11-27）
[^5]: GNU Emacs コミット `bc3b33c8bc`、`Prevent reuse of closed font objects (bug#82201) (bug#82057)`（2026-11-10）、<https://github.com/emacs-mirror/emacs/commit/bc3b33c8bc>（アクセス日: 2026-11-27）
[^6]: GNU Emacs コミット `4587e776a0`、`Make redisplay safer in NS while resizing and dragging (bug#81619)`（2026-11-10）、<https://github.com/emacs-mirror/emacs/commit/4587e776a0>（アクセス日: 2026-11-27）
[^7]: GNU Emacs 29.3 ソースコード `src/fontset.c`（`Fset_fontset_font`・`fontset_from_font`）、<https://github.com/emacs-mirror/emacs/blob/emacs-29.3/src/fontset.c>（アクセス日: 2026-12-30）
[^8]: GNU Emacs 29.3 ソースコード `src/font.c`（`Ffont_info`）、<https://github.com/emacs-mirror/emacs/blob/emacs-29.3/src/font.c>（アクセス日: 2026-12-30）
[^9]: GNU Emacs 29.3 ソースコード `src/ftfont.c`（`fthbfont_begin_hb_font`）、<https://github.com/emacs-mirror/emacs/blob/emacs-29.3/src/ftfont.c>（アクセス日: 2026-12-30）
[^10]: cairo 1.18.0 ソースコード `src/cairo-ft-font.c`（114、736〜752 行目）、<https://cairographics.org/releases/cairo-1.18.0.tar.xz>（アクセス日: 2026-12-30）
