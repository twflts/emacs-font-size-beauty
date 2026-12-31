# font-size-beauty Technical Reference and Details

> 日本語版: [details_ja.md](details_ja.md)

This document complements [README.md](../README.md) with problem background, detailed option specifications, how monitor and font information is collected, calculation formulas, and limitations. For installation and everyday usage see [README.md](../README.md); for architectural decisions and alternatives see [design.md](design.md) (Japanese).


## Problems This Package Solves

### Main Problem and Solution

Emacs specifies font size in points (`:height` is in 1/10 pt), and the resolution used to convert points to pixels varies by OS. Unlike browsers or terminals that take pixels and look roughly uniform everywhere, Emacs requires tuning `:height` separately for every OS and display scale.

- Problem: the same `:height` renders at different pixel sizes depending on the OS and scale (`:height` 105 gives 14 px on Windows at 100%, 10.5 px on macOS (calculated), and 21 px on Windows at 150%), forcing per-environment measurements and branches in `init.el`.
- Solution: specify a size in logical pixels (e.g., `14`) in `font-size-beauty-size`. The package measures the environment's scale and searches for the `:height` that produces `round(14 * scale)` pixels using one formula across all operating systems. Combined with candidate lists in `font-size-beauty-fonts`, `init.el` needs no OS branches or hardcoded measurements.
- Note: while `ascii` in `font-size-beauty-fonts` or `font-size-beauty-size` is set, the package owns the `:family` and `:height` of the `default` face. Changes made via `set-face-attribute` from `init.el` or other packages are overwritten on re-adjustment; modify the options instead. When both are `nil`, neither attribute is touched (see [Setting fonts yourself with standard APIs](../README.md#setting-fonts-yourself-with-standard-apis)).


### Other Problems

- Full-width and emoji width mismatch: differing glyph metrics break tables, box drawing, and aligned columns mixing CJK and ASCII text. Rather than finding `face-font-rescale-alist` multipliers by trial and error per font, OS, and size, the package fits ratios from real-size measurements.
- Residual 1 px error from integer pixel sizes: fonts only open at integer pixel sizes, so no rescale ratio may hit exactly two cells (e.g., a 23 px emoji against a 24 px two-cell grid). The package corrects glyph advance directly.
- Disagreement on ambiguous-width symbols: when symbols such as `○`, `→`, or `①` are counted as two columns by Emacs but drawn one cell wide (or vice versa), line endings shift. The package can align font rendering and `char-width-table` (optional).
- Lost per-frame settings: new daemon frames do not inherit frame-local settings, and `reconsider-frame-fonts` resets frame-local heights and fontsets on window system changes. The package re-adjusts automatically.
- Post-startup font changes: fonts changed via `set-fontset-font`, themes, or major modes invalidate earlier ratios; the package detects these changes and recalculates.


## Roles and Configuring Other Scripts

### Roles in `font-size-beauty-fonts`

See [Quick Start](../README.md#quick-start) for `setq`, `use-package`, and `leaf.el` examples.

`font-size-beauty-fonts` accepts four kinds of ROLE keys. Any omitted role leaves your existing configuration untouched.

- `ascii`: sets the `default` face `:family` (globally and per frame). Read via `(face-attribute 'default :family)`. Used for ASCII and characters not covered by other roles.
- `japanese`: configures fontsets (`set-fontset-font`) for scripts `kana`, `han`, and `cjk-misc`, plus charsets `japanese-jisx0208`, `japanese-jisx0212`, and `katakana-jisx0201`. The JIS charsets also hold Greek and Cyrillic letters and Latin-1 signs (such as `§` and `×`). Where their `char-width` is 1 (English, Russian, and similar language environments), they are left out and keep the default font. Enable `font-size-beauty-wide-width` to make them two cells wide. Entries are first added with `prepend`. If `あ` or `亜` is still not drawn with the chosen family (observed on Windows), the package replaces the CJK radical, symbol, kana, ideograph (including planes 2 and 3), and full-width ranges directly. This check runs on every adjustment.
- `emoji`: configures the `emoji` script fontset. If the representative character is not drawn with the chosen family, ranges are replaced just like script roles.
- Script names (`hangul`, `han`, `cyrillic`, etc.): configures the fontset for any script known to `char-script-table`. See the next section.

Limits and notes:

- Range replacement override: when `prepend` is ineffective for `japanese`, `emoji`, or a script role and range replacement runs, both the default fontset and the frame fontset are updated. Because the frame fontset takes precedence, subsequent `(set-fontset-font t RANGE FONT)` calls on those ranges will not take effect (verified by forcing replacement under Xvfb; untested on Windows). If you need different fonts for specific subranges (such as plane-2 kanji), omit that role and configure `set-fontset-font` manually.
- Restoring on disable: turning off the mode restores `:family` and `:height` to their prior values, whereas fontset assignments remain because Emacs does not support reverting them cleanly.


### Configuring Other Scripts (Hangul, Chinese, Cyrillic, etc.)

Add script names as roles in `font-size-beauty-fonts` with a family string or a list of candidate families:

```elisp
(setq font-size-beauty-fonts
      '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
        (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP" "MS Gothic")
        (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji")
        (hangul "Malgun Gothic" "Apple SD Gothic Neo" "Noto Sans CJK KR")))
```

Finding script names:

- Place point on a character and run `M-x describe-char`; check the `script` line.
- Evaluate `M-: (aref char-script-table ?한)` (returns `hangul`).
- List all valid scripts with `M-: (char-table-extra-slot char-script-table 0)`.

Behavior:

- The first installed candidate family is used. Unknown script names signal a `user-error` when enabling the mode.
- The font is added with `prepend`. If the script's representative character (first entry of `script-representative-chars`, such as `한` for `hangul`) is not drawn with that family, all non-ASCII ranges of the script are replaced (checked on each adjustment). ASCII ranges are never replaced: `latin` and scripts without a representative character (such as `mathematical`) only receive `prepend` (ASCII is controlled by the `ascii` role).
- Two-cell ratio fitting runs for fonts drawing the strings in `font-size-beauty-probe-strings` (default `("あ" "한" "中" "😀")`), so Hangul aligns automatically once assigned. Add a representative character to `font-size-beauty-probe-strings` for any other full-width script.
- A font has a single ratio. When one Noto Sans CJK font draws both Japanese and Hangul, `rescale` leaves one of them off two cells, because its Hangul advance (0.92 em) is narrower than its ideographs (1 em): `한` takes about 1.8 cells, and `font-size-beauty-apply` reports a warning. Assign another font to `hangul` (such as `NanumGothic`), or set `font-size-beauty-cjk-fit` to `pad`.
- Half-width scripts (Cyrillic, Greek, Thai, etc.) are not rescaled. They fit one cell only with a monospaced font whose advance, relative to the em, equals that of the default font. For Liberation Mono (0.6 em), `DejaVu Sans Mono` suits Cyrillic and `Tlwg Mono` suits Thai. Do not add their characters to `font-size-beauty-probe-strings`: that widens them to two cells.
- Scripts that rely on shaping or on varying advances, such as Arabic and Devanagari, do not align to cells.

Notes for Chinese:

- Ideographs share the `han` script across Japanese, Chinese, and Korean. Because `japanese` sets `han`, kanji default to the `japanese` font when both are used.
- To render ideographs with Chinese glyph shapes, add a `han` role (e.g., `(han "Noto Sans CJK SC")`). `han` is applied after `japanese` and draws all ideographs (per-buffer switching between Japanese and Chinese glyph variants is not supported).
- Bopomofo uses the `bopomofo` script. It fits two cells with the same font as `han` (e.g., `(bopomofo "Noto Sans CJK TC")`).
- Without a `han` role, simplified characters missing from the Japanese font (such as `汉`) are drawn with another font that Emacs picks, and may not fit two cells. Assign `han`, or add `"汉"` to `font-size-beauty-probe-strings`. Likewise, add an ideograph of plane 2 (such as `𠀀`) when a separate font draws it.
- Simplified vs. Traditional shapes depend on the chosen font rather than the script name.


## Detailed Comparison of Display Styles

See [Choosing how CJK glyphs and symbols are drawn](../README.md#choosing-how-cjk-glyphs-and-symbols-are-drawn) for configuration examples and the side-by-side comparison table.


### Visual Appearance and `string-width` Discrepancies

- Style A: symbols are drawn two cells wide with the CJK font, making `○` and `→` larger than Default. Box-drawing lines take two cells per character, doubling frame widths: tables aligned to Japanese-locale `string-width` line up, while frames built for ASCII column counts do not match on the right edge.
- Style B: CJK glyphs stay at the default font size centered inside two cells, looking smaller with wider inter-character spacing than Default or Style A.
- Default: CJK glyphs are enlarged, while symbols present in the default font render at one cell in that font.
- `string-width` vs. rendered width on ambiguous-width symbols:
    - Japanese locale (`char-width` is 2): Default and Style B draw symbols present in the default font (`○`, `→`, `─`, `│`, etc.) in 1 cell, causing a mismatch. Style A matches.
    - English locale (`char-width` is 1): Default and Style B draw symbols absent from the default font (`△`, `★`, `①`, `※`, etc.) in 2 cells. In Default, `string-width` is 1 too and disagrees. In Style B, `string-width` counts the composed glyph and returns 2, which agrees, while `char-width` stays 1 (checked on Emacs 29.3). Style A matches.


### Default: Pros and Cons

- Pros:
    - Requires no extra configuration.
    - Does not modify `char-width-table`, leaving terminal frames unaffected.
    - Does not install `pad` composition rules, keeping baseline rendering speed.
    - Box-drawing characters in the default font stay continuous at 1 cell, preserving ASCII-aligned boxes.
- Cons:
    - CJK glyphs are enlarged and look larger than expected for the chosen size (~1.2x).
    - `string-width` disagrees with rendered width for ambiguous-width symbols (`○`, `→`, `─`, `│` in Japanese locales; `△`, `★`, `①`, `※` in English locales).
    - Symbol sizes are inconsistent depending on whether the default font contains the glyph.


### Style A: Pros and Cons

- Pros:
    - `string-width` and rendered width match for ambiguous-width symbols in both Japanese and English locales, keeping tables, `align`, and line wrapping accurate.
    - Symbols render large at two cells, matching surrounding CJK text.
    - Tables and boxes built with 2-cell Japanese-locale line drawing align cleanly.
    - Avoids `pad` composition overhead (Style A rendering time itself is unmeasured).
- Cons:
    - Modifies `char-width-table` and `use-default-font-for-symbols`, affecting terminal frames in the same Emacs process.
    - Box-drawing characters take 2 cells, breaking frames designed around ASCII column widths.
    - CJK glyphs are enlarged (~1.2x).
    - Box-drawing appearance has not been verified on real Windows or macOS machines.


### Style B: Pros and Cons

- Pros:
    - Keeps CJK glyphs at the default font size without inflating line height, giving a look close to terminal emulators and other editors.
    - Symbols and box-drawing lines in the default font remain 1 cell wide and continuous, preserving ASCII-aligned boxes.
    - Leaves `char-width-table` untouched, so terminal frames are unaffected.
- Cons:
    - Increases rendering time (see [CJK Glyph Sizing (`rescale` vs `pad`)](#cjk-glyph-sizing-rescale-vs-pad) for benchmarks).
    - Glyphs appear smaller with wider spacing.
    - In Japanese locales, `string-width` disagrees with the rendered width for the same symbols as in Default. In English locales, only `char-width` disagrees.
    - Under `text-scale-mode` or faces with different `:height`, rounding can leave up to 1 px error per character (up to 2 px on Windows).
    - Untested on real macOS hardware, and cannot be combined with `font-size-beauty-wide-width` (`user-error`).


## Option Reference

### Weight

`font-size-beauty-weight` is an alist mapping a font family name or role (`ascii`, `japanese`, `emoji`, or script name, as in `font-size-beauty-fonts`) to a weight. With the default `nil`, weights are untouched and Emacs uses the `default` face `:weight` (`normal`, equivalent to `regular`).

Common weights are `thin`, `ultra-light`, `light`, `semi-light`, `regular`, `medium`, `semi-bold`, `bold`, `extra-bold`, and `black`. The other values that Emacs accepts for `:weight` (such as `normal`) work too.

```elisp
;; Set only Cascadia Code to semi-light (by family name)
(setq font-size-beauty-weight '(("Cascadia Code" . semi-light)))
;; Set the ascii role to semi-light (whichever candidate is chosen)
(setq font-size-beauty-weight '((ascii . semi-light)))
;; Set Cascadia Code to semi-light on macOS only
(setq font-size-beauty-weight
      (when (eq system-type 'darwin)
        '(("Cascadia Code" . semi-light))))
;; Use semi-light only on dark backgrounds (via a function)
(setq font-size-beauty-weight
      (list (cons "Cascadia Code"
                  (lambda ()
                    (if (font-size-beauty-dark-p) 'semi-light 'regular)))))
```

Details and behavior:

- Dynamic function values: a zero-argument function returning a weight or `nil` (leave unset) may be used instead of a static symbol. It is called on the adjusted frame on each run, including after theme changes. `font-size-beauty-dark-p` (optional frame argument) returns non-nil when the `default` face background is darker than its foreground. Note that in `leaf`'s `:custom`, an expression like `(font-size-beauty-weight . (when ...))` is parsed as multiple variable specs; define a named function with `defun` and pass its quoted symbol (`'(("Cascadia Code" . my-weight))`).
- Precedence: a family-name entry takes precedence over a role entry. A family-name entry does nothing on systems where another candidate (such as Menlo) is picked instead.
- `ascii` role: sets the `default` face `:weight`. While active, later `set-face-attribute` weight changes are overwritten on re-adjustment and restored when the mode is turned off. If the family lacks the requested weight, Emacs selects the numerically closest weight (`regular` = 80, `medium` = 100, `semi-bold` = 180, `bold` = 200).
- Non-`ascii` roles: attaches `:weight` to the fontset spec only if `find-font` confirms the family has that weight (requesting a missing weight in a fontset causes fallback to another family). This also holds for a role that shares its family with `ascii`, in every language environment. The symbols that `font-size-beauty-wide-width` draws with the `japanese` font use the weight of `japanese`.
- Unspecified roles: because the `default` face weight influences font selection for multi-weight fontset fonts, other roles in `font-size-beauty-fonts` are pinned to the original weight before `ascii` was modified. Manually configured `set-fontset-font` entries and fallback fonts still follow the `default` face weight.
- Weight reset right after startup: to handle a macOS issue where Emacs resets the weight shortly after startup, enabling the mode during `init.el` (`after-init-time` is `nil`) defers initial adjustment until `window-setup-hook`, and retries up to twice per frame if the weight still reverts, showing a message once if it continues to revert. Step-by-step weights appear under "10. Font weight" (`weight of the default face after each step`) in `M-x font-size-beauty-diag`.
- Diagnosing heavy text: check section "10. Font weight" in `M-x font-size-beauty-diag` for the actual weight and stroke ink measurements (`ink`). If the weight is `regular`, font selection is working as requested and the heaviness comes from rendering (see [Notes for macOS](../README.md#notes-for-macos)).


### Selecting Fonts to Fit to Two Cells

Each string in `font-size-beauty-probe-strings` represents a single glyph that should occupy two cells. The package finds which font draws each string (ignoring the default font's family) and fits its ratio in `face-font-rescale-alist`. Add representative characters for any other full-width scripts you want aligned (see [Configuring Other Scripts](#configuring-other-scripts-hangul-chinese-cyrillic-etc)).

If the residual width error exceeds `font-size-beauty-cell-tolerance`, `font-size-beauty-apply` reports a warning. When a font draws several of the strings, the largest error counts. It appears for manual runs such as `M-x font-size-beauty-apply`, not for automatic re-adjustments. See [How Widths and Ratios Are Calculated](#how-widths-and-ratios-are-calculated) for the algorithm.


#### Using Your Own `face-font-rescale-alist` Entries

The package only manages ratios for fonts drawing the strings in `font-size-beauty-probe-strings`:

- Unmanaged fonts (e.g., icon fonts): your entries are untouched and remain intact when the mode is turned off.
- Managed fonts: the package's entry takes precedence and your entry is ignored during measurement.

Example for an unmanaged font (`"Example Icons"` is a placeholder; keys may be a regexp or `font-spec`):

```elisp
(add-to-list 'face-font-rescale-alist '("Example Icons" . 0.9))
(font-size-beauty-mode 1)
```

To manage a font's ratio yourself, remove its probe string from `font-size-beauty-probe-strings` (example excluding Hangul; no 2-cell fitting or width warnings will run for it):

```elisp
(setq font-size-beauty-probe-strings '("あ" "中" "😀"))
(add-to-list 'face-font-rescale-alist '("Malgun Gothic" . 0.8))
```

The same rule applies when `font-size-beauty-cjk-fit` is `'pad`: managed fonts are pinned to ratio `1.0` and padded to two cells (or shrunk if wider than two cells), whereas excluded fonts use your own ratio and are not padded:

```elisp
(setq font-size-beauty-cjk-fit 'pad
      font-size-beauty-probe-strings '("あ" "中" "😀"))
(add-to-list 'face-font-rescale-alist '("Malgun Gothic" . 0.8))
```


### CJK Glyph Sizing (`rescale` vs `pad`)

`font-size-beauty-cjk-fit` chooses how full-width characters are fitted to two cells (see [Choosing how CJK glyphs and symbols are drawn](../README.md#choosing-how-cjk-glyphs-and-symbols-are-drawn) for pairing with `font-size-beauty-wide-width`).

- `rescale` (default): scales the CJK font so its glyphs fill two cells. With ASCII fonts whose advance is ~0.6 em (such as Cascadia Code), CJK glyphs become ~1.2x larger than expected and look bigger than in terminals or other editors.
- `pad`: keeps the CJK font at the default font's pixel size and widens only the glyph advance to two cells, centering the glyph in the 2-cell box without increasing line height.

```elisp
(setq font-size-beauty-cjk-fit 'pad)
```

Detailed behavior of `pad`:

- Installs rules in `composition-function-table` for characters that Emacs's base `char-width-table` gives width 2 (kana, kanji, Hangul, full-width forms, etc.). If a narrow ASCII font makes two cells narrower than the CJK glyph, it falls back to shrinking like `rescale`. Emoji are still handled via rescale plus `font-size-beauty-emoji-adjust`.
- Half-width forms (`U+FF61`–`U+FFDC`, `U+FFE8`–`U+FFEE`, such as half-width katakana) are widened to 1 cell (under `rescale`, the enlarged font already yields 1 cell).
- Combining sequences (dakuten/handakuten, Hangul jamo clusters, variation selectors, emoji presentation selectors, etc., including decomposed macOS filenames) are composed by Emacs and centered as a whole across two cells.
- Ambiguous-width symbols (`○`, `★`, box drawing, etc.) present in the default font are left unpadded at 1 cell so box-drawing lines remain continuous even in Japanese locales. Symbols absent from the default font are drawn with the CJK font and padded to 2 cells if wider than 1 cell (matching `rescale`). Cannot be combined with `font-size-beauty-wide-width` (see [Choosing how CJK glyphs and symbols are drawn](../README.md#choosing-how-cjk-glyphs-and-symbols-are-drawn)).

Caveats for `pad`:

- Tested environments: verified on Linux (Emacs 29.3 and 31.1) and Windows (Emacs 31.1 with Cascadia Code, BIZ UDGothic, and Segoe UI Emoji). Untested on real macOS hardware.
- Rendering cost: in a 60-scroll benchmark of all-CJK screens, rendering took ~1.4x–2.3x on Linux (~2.2 ms extra per screen) and ~1.4x–1.5x on Windows. Rarely noticeable in normal editing.
- Scaled faces: faces resized by `text-scale-mode` or a custom `:height` are padded proportionally to their pixel size, which may be off by up to 1 px per character due to rounding (up to 2 px on Windows; `rescale` is up to 1 px).
- Ideographic Variation Selectors (IVS): on Windows (Emacs 31.1, BIZ UDGothic), IVS kanji displayed an alternate glyph under both `rescale` and `pad`—an upstream Emacs behavior outside this package's scope.
- Combining dakuten: on Windows (BIZ UDGothic), some decomposed kana+dakuten sequences (such as macOS filenames) are not composed by Emacs and show a detached mark under both `rescale` and `pad`.


### Emoji Advance Correction

When `font-size-beauty-emoji-adjust` is `t`, emoji that miss two cells at an integer pixel size have their advance widened or narrowed to two cells per glyph. `font-size-beauty-emoji-adjust-limit` sets the maximum correction in pixels. The correction takes its advance from the single emoji, so a ZWJ sequence or a skin tone that is narrower than the single emoji keeps its width, and a flag without a glyph in the font cannot be widened (see [Notes for Windows](../README.md#notes-for-windows)).


### Ambiguous-Width Symbols

Setting `font-size-beauty-wide-width` to `t` makes ambiguous-width symbols (`○`, `→`, `①`, etc.) two cells wide. Because it modifies `char-width-table` and `use-default-font-for-symbols`, it also affects terminal frames in the same Emacs process; disabling the mode restores both. When you set the option back to `nil`, the next adjustment also restores the fonts of the symbols. Cannot be used with `font-size-beauty-cjk-fit` set to `'pad` (`user-error`).

- `font-size-beauty-symbol-fallback-families`: candidate fallback font families for symbols missing from the main CJK font (used when `font-size-beauty-wide-width` is enabled). On Windows, add `"Segoe UI Symbol"` for the quadrant blocks U+2596 to U+259F (see [Notes for Windows](../README.md#notes-for-windows)).
- `font-size-beauty-extra-wide-ranges`: additional character ranges treated as two cells wide.


### Re-adjustment Idle Delay

After detecting a font or environment change, the package waits `font-size-beauty-idle-delay` seconds (default `0.3`) before re-adjusting.

For the initial adjustment after Emacs finishes startup (`window-setup-hook`), `font-size-beauty-startup-delay` (default `0.0`) is used instead so fonts apply immediately once Emacs becomes idle. Setting `font-size-beauty-startup-delay` to `nil` falls back to `font-size-beauty-idle-delay`. Enabling the mode after startup adjusts immediately. Changing either delay takes effect without discarding cached measurements.


### Persistent Cache

Measured heights, rescale ratios, symbol plans, and wide-symbol width ranges are saved as plain Lisp data in `font-size-beauty-cache-file` (default `(locate-user-emacs-file "font-size-beauty-cache.eld")`) so subsequent Emacs startups skip redundant measurements.

- Set `font-size-beauty-cache-file` to `nil` to disable disk persistence (in-memory caching within the session remains active).
- The cache records the schema version, Emacs version, `system-type`, and `window-system`; files from another environment, unreadable or corrupted files, and values of the wrong type are ignored without an error and measured again.
- At most 500 entries are saved; beyond that, the oldest ones are left out.
- When a cached ratio misses two cells by more than `font-size-beauty-cell-tolerance`, it is measured again, once per session. Smaller differences and updates of the symbol fonts are not detected, so run `M-x font-size-beauty-refresh` after updating a font.
- Emacs versions or window systems that share the file overwrite each other's cache and measure more often. Give each its own `font-size-beauty-cache-file`.
- Run `M-x font-size-beauty-refresh` to clear both the in-memory and on-disk caches and re-measure from scratch.


## How Information Is Collected

This package uses only built-in Emacs APIs and invokes no external commands.


### Monitor Information

- Reads three attributes of the frame's monitor from `frame-monitor-attributes`:
    - `name`: matched against per-monitor alists in `font-size-beauty-scale` and `font-size-beauty-min-physical-size`.
    - `geometry` (width and height in pixels) and `mm-size` (physical width and height in millimeters): used to compute pixel density `d` and to detect monitor changes via the `(geometry mm-size)` key.
- Monitor moves and display configuration changes are detected via `move-frame-functions` and `display-monitors-changed-functions`.
- The desktop scale `S` is derived not from monitor attributes, but from Emacs's resolution `R` measured with a 100 pt font via `font-info` (with `S = 1.0` on macOS `ns`).


### Font Information

- Font and weight availability: uses `find-font` to pick the first installed family from `font-size-beauty-fonts` and to verify whether a requested weight exists for non-`ascii` roles.
- Identifying rendered fonts: uses `font-at` (calling `face-font` immediately beforehand, and on the macOS NS port settling any pending face-cache invalidation with a single `(redisplay t)`, to guard against upstream Emacs crash bugs; see [Emacs Bug Workarounds](emacs-bugs.md)) to obtain the actual font objects drawing `"a"` and each string in `font-size-beauty-probe-strings`.
- Frame default pixel size: calls `face-font` and `font-info` inside a dedicated temporary buffer so buffer-local remappings (`text-scale-mode`, `buffer-face-mode`) do not affect frame-level measurements. Reads `:family`, `:height`, and `:weight` with `face-attribute`.
- Rendered string widths: measures `"a"` (1 cell) and sample glyphs in pixels with `string-pixel-width`.
- Raw glyph metrics: for emoji correction and `pad`, queries the font's native glyph advance with `font-get-glyphs` and reads `:family` and `:size` with `font-get`.
- Resolution `R` (100 pt probe): temporarily binds `face-font-rescale-alist` to `nil` and calls `font-info` at 100 pt on the default family, `monospace`, `sans`, and `Courier New` in order until one succeeds.


## How the Size Is Decided

One formula is used across all operating systems. Unavoidable OS-specific differences are isolated under [OS Exceptions](#os-exceptions).


### Values

- `size`: target size in logical pixels (`font-size-beauty-size`).
- `R`: Emacs resolution in DPI (used to convert points to pixels), measured by opening a 100 pt font with `font-info`: `72 * pixels / 100` (error below 1%).
- `S`: desktop scale (Emacs pixels per logical pixel): `R / 96` rounded to increments of `0.05` (clamped to a minimum of `0.5`), or `font-size-beauty-scale` when set.
- `M`: optional lower limit on physical text height in mm (`font-size-beauty-min-physical-size`).
- `d`: Emacs pixels per inch on the monitor, computed from the diagonals of `geometry` and `mm-size` from `frame-monitor-attributes`: `25.4 * sqrt(width^2 + height^2) / sqrt(mm_width^2 + mm_height^2)`. Used only when `M` is set.


### Formula

1. `S` = `font-size-beauty-scale` if set, otherwise `R / 96` (rounded to 0.05, minimum `0.5`).
2. `E` (Emacs pixel height) = `round(size * S)` with halves rounding up (e.g., `15 * 1.5 = 22.5` gives `23`). When `font-size-beauty-size` is `nil`, `E` is not computed and the declared `:height` is kept.
3. If `M` is set, `E = max(E, round(M * d / 25.4))` (halves rounding up). Also applies when `font-size-beauty-size` is `nil`.
4. Searches for the `:height` (in 1/10 pt steps from an initial estimate, capped at 80 iterations, picking the closest match) that renders at `E` pixels on the frame. Because `:height`-to-pixel mapping differs per OS, searching replaces a fixed formula.


### Examples (`size = 14`)

| Environment                         | R   | S               | E   |
|-------------------------------------|-----|-----------------|-----|
| Windows, 100% scale                 | 96  | 1.0             | 14  |
| Windows, 150% scale                 | 144 | 1.5             | 21  |
| Windows, system 150% / monitor 125% | 144 | 1.5             | 21  |
| Linux (X11), `Xft.dpi` 96           | 96  | 1.0             | 14  |
| Linux (X11), `Xft.dpi` 192          | 192 | 2.0             | 28  |
| macOS                               | 72  | 1.0 (exception) | 14  |

- Linux (X11) `Xft.dpi` 96, 144, and 192 were verified on Xvfb; Windows `R = 144` was verified via diagnostics (`font-info` returned 24 px at 12 pt).
- On Windows with system 150% and a 125% secondary monitor, Emacs is system-DPI-aware only and Windows scales the frame down by 1/1.2 on the 125% monitor, producing 14 logical pixels (17.5 device pixels) automatically (both monitors reported `R = 144` in diagnostics).
- On macOS, Emacs counts logical pixels, so Retina displays still yield `E = 14`.


### OS Exceptions

- macOS: Emacs's 72 DPI resolution is a convention rather than a scale factor and Emacs pixels are already logical pixels, so `S = 1.0` when `window-system` is `ns`.
- Unmeasurable resolution (none of the probe fonts return `font-info`): `S = 1.0`.
- System-DPI-aware Windows builds: Windows stretches or shrinks frames on secondary monitors with different scales, so `S` stays tied to system DPI with no per-monitor adjustment.


### Overriding the Scale

If the measured scale `S` does not match reality (e.g., misreported DPI or unusual display setup), override it with `font-size-beauty-scale`:

```elisp
;; Use 1.5 on all frames
(setq font-size-beauty-scale 1.5)
;; Specify per monitor (names appear in M-x font-size-beauty-diag output)
(setq font-size-beauty-scale '(("eDP-1" . 1.25) (t . 1.0)))
```


### Lower Limit on Physical Size

By default, no physical-size (mm) adjustment is applied—like CSS pixels, equal logical pixels mean equal sizes, assuming OS display scaling absorbs physical monitor differences.

When OS scaling does not match panel density (such as a 135 DPI Linux laptop left at `Xft.dpi` 96), text becomes small. Set a minimum physical height in millimeters with `font-size-beauty-min-physical-size`:

```elisp
;; Keep text at least 3.0 mm tall on every monitor
(setq font-size-beauty-min-physical-size 3.0)
;; Specify per monitor (names appear in M-x font-size-beauty-diag output)
(setq font-size-beauty-min-physical-size '(("eDP-1" . 3.0) (t . 2.8)))
```

Whenever `round(M * d / 25.4)` exceeds `E`, the physical height is below `M` mm and `E` is raised. Real-machine diagnostic examples (`size = 14`):

| Environment                            | d     | Scale S | E (no limit) | Size    | M = 2.8 | M = 3.0 | M = 3.2 |
|----------------------------------------|-------|---------|--------------|---------|---------|---------|---------|
| Linux laptop (X11, 1366x768)           | 135.5 | 1.0     | 14           | 2.62 mm | 15      | 16      | 17      |
| macOS built-in Retina                  | 127.6 | 1.0     | 14           | 2.79 mm | 14      | 15      | 16      |
| Windows monitor 1 (4K, 150%)           | 139.7 | 1.5     | 21           | 3.82 mm | 21      | 21      | 21      |
| Windows monitor 2 (2560x1440, 125%)    | 130.7 | 1.5     | 21           | 4.08 mm | 21      | 21      | 21      |
| macOS external (4K, logical 2560x1440) | 93.0  | 1.0     | 14           | 3.82 mm | 14      | 14      | 14      |

- `geometry` is in Emacs pixels on Windows, macOS, and X11 alike, so the same formula works across all operating systems without scale conversion.
- Monitors with missing or zero `mm-size`, or a computed `d` outside 50–400, receive no limit (protecting against bad EDID data or VM dummy values).
- Reference values: desktop monitors at 100–150% typically render at 3.8–4.1 mm. Setting `2.8` mm on a 135 DPI / 100% Linux laptop raises 14 px to 15 px (2.81 mm).
- Works even when `font-size-beauty-size` is `nil`, raising any frame height that falls below the limit.


### Difference from Specifying `:height` (Points)

Specifying `:height` in points does not yield the same visual size across operating systems. Emacs converts points via `px = pt * R / 72`, where `R` is a window-system resolution rather than physical screen density.

For example, `:height` 105 (10.5 pt) renders at 10, 14, 17, 21, and 28 px at `Xft.dpi` 72, 96, 120, 144, and 192 (verified on Xvfb), 21 px on Windows at 150% (`R = 144`), and 10.5 px on macOS where `R = 72` by convention (this specific macOS value is unverified on hardware). Thus point-based sizing requires different `:height` values per OS (e.g., 105 on Windows vs. 140 on macOS).

`font-size-beauty-size` unifies this conversion through scale `S`. There is no mode to force identical physical millimeters across screens: perceived size depends on viewing distance and OS scaling preferences, which logical pixels naturally inherit.


## How Widths and Ratios Are Calculated

### Rescale Ratio Calculation (`face-font-rescale-alist`)

For each font drawing a string in `font-size-beauty-probe-strings` (excluding the default font's family), the ratio is computed in two stages. For a character without a configured font, Emacs can choose another font at the first recalculation after the default font changes, so the package looks up the drawing fonts after a recalculation.

1. Initial estimate (at 8x size): to minimize integer-pixel rounding error, `"a"` (`cell8`) and the sample string (`width`) are measured with `string-pixel-width` at `:height 8.0`, giving `estimate = (2 * cell8) / width`.
2. Real-size search: starting from `estimate`, the package steps up and down in increments equivalent to 0.5 px (`±k * (0.5 / base)`, where `base` is the default font's pixel size), measuring real-size `string-pixel-width` to minimize `|width - 2 * cell|` (`cell` is the real-size width of `"a"`).
    - Because width increases monotonically with ratio, each direction stops as soon as the error grows.
    - For emoji fonts with emoji advance correction enabled, the narrower width is preferred on ties, so that the correction adds space.
3. Error check and caching: if the absolute relative error `|(width / (2 * cell)) - 1.0|` exceeds `font-size-beauty-cell-tolerance`, `font-size-beauty-apply` emits a warning. Both estimates and fitted ratios are cached to skip re-measurement under identical conditions.


### Emoji Advance Correction Calculation

When integer pixel sizes leave a 1–2 px gap after rescaling and `font-size-beauty-emoji-adjust` is enabled:

1. Reads the emoji glyph's native advance `advance` directly from the font via `font-get-glyphs` (unaffected by prior visual corrections).
2. Computes `delta = (2 * cell) - advance`.
3. If `0 < |delta| <= font-size-beauty-emoji-adjust-limit`, replaces the glyph advance with `advance + delta` (`2 * cell`) via `composition-function-table`.


### `pad` Decision and Centering Calculation

When `font-size-beauty-cjk-fit` is `'pad`, non-emoji target fonts are handled as follows:

1. If the 8x estimate is `>= 1.0` and `< 2.0` (two cells are at least as wide as the CJK glyph), the rescale ratio is fixed at `1.0` (skipping the real-size search) and only the glyph advance is widened to 2 cells (1 cell for half-width forms).
2. Given `missing = target_width - glyph_width`, all glyphs in the cluster are shifted right by `missing / 2` (integer division) to center them, and `missing` is added to the last glyph's advance (when `missing` is odd, the left margin is 1 px narrower).
3. If the 8x estimate is `< 1.0` (two cells are narrower than the CJK glyph), padding would overlap neighboring cells, so the package shrinks the font via the same ratio search as `rescale`.


## Limitations

- Child frames (such as completion pop-ups) are not adjusted; they inherit their parent frame's font and global rescale ratios.
- Faces using a different family from the `default` face (`buffer-face-mode`, `face-remap-add-relative`) are not measured and reuse the ratios fitted to the default font. Buffer-local display changes (`text-scale-mode`, `buffer-face-mode`) do not interfere with frame height adjustment.
- Packages that overwrite the `default` face height or family after every adjustment cannot be combined with `font-size-beauty-size` or `font-size-beauty-fonts`. Once 5 automatic adjustments have run within 10 seconds, the next adjustment is delayed by 10 seconds and a warning is displayed once.
- Under `font-size-beauty-cjk-fit` set to `'pad`, padded targets are tracked by `(family . pixel-size)` pairs so frames of different sizes maintain separate padding widths.
- Because `face-font-rescale-alist` is global per font family, frames displaying the same family at different pixel sizes may differ by 1 px.
- Emoji sequences with ZWJ or variation selectors render as one glyph, while `string-width` counts individual code points.
- Variation-selector characters (such as `❤️`) rendered by a text font rather than an emoji font are not adjusted as emoji.
- Ambiguous-width symbol classification follows the Japanese (`ja_JP`) width table.
- Upstream Emacs `font-at` crash bugs and mitigations (see [Emacs Bug Workarounds](emacs-bugs.md) for C-level causes, reproduction conditions, and upstream status):
    - Passing a string to `font-at` when the selected frame lacks a realized default face crashes Emacs (observed on Emacs 29.3 and 31.1, including during new-frame adjustment on macOS 31.1). When more than 10 fonts are open, `set-fontset-font` or `clear-face-cache` frees realized faces on all frames, leaving no default face until the next redisplay.
    - This package calls `face-font` immediately before `font-at` to realize the default face (< 1 microsecond per call). Additionally, on the macOS NS port (Emacs 31.1), calling `font-at` while `face_change` invalidations from `set-fontset-font`, `set-face-attribute`, or `clear-composition-cache` are still pending can trigger a use-after-free crash; on graphical NS frames only, the package tracks pending invalidations per frame, verifies `inhibit-redisplay` is `nil` and the frame is visible before settling once with `(redisplay t)` ahead of `font-at` (and after fontset refresh), blocks reentry while preserving external triggers, and defers invisible NS frames until they become visible. External code calling `font-at` with a string under the same conditions can still crash Emacs.
