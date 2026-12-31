# font-size-beauty

![font-size-beauty](assets/ec.png)

> 日本語版: [README_ja.md](README_ja.md)

__font-size-beauty__ is an Emacs Lisp package that solves font alignment and sizing issues in graphical Emacs.

When you configure separate fonts for Latin (ASCII) and CJK text in Emacs, full-width and half-width character widths often fail to match, leaving tables and columns jagged as shown below. __font-size-beauty__ fits the widths automatically to your fonts, monitor, and scale (see [Requirements](#requirements) for the verified environments and [Limitations](doc/details.md#limitations) for the remaining differences).

![Before and after](assets/before_after.png)

In many font pairings, twice the width of a Latin character does not equal the width of a CJK character (two half-width characters do not match one full-width character). Fixing this manually requires tuning `face-font-rescale-alist` by trial and error, and because scaling varies by monitor DPI, OS, and environment, maintaining the configuration is tedious.

__font-size-beauty__ automates this. Even when multiple fonts (Latin, CJK, emoji, etc.) are mixed in graphical Emacs, it fits full-width characters and emoji to twice the width of an ASCII character (two cells) and lets you specify text sizes in CSS-like logical pixels.

For example, when combining Consolas for Latin text with BIZ UDGothic for Japanese without extra configuration, two half-width characters do not match the width of one full-width character, causing tables and indented columns to misalign. This package measures the actually rendered fonts and adjusts widths and sizes automatically across fonts, monitors, and HiDPI scales.


## Quick Start

Place `font-size-beauty.el` and `font-size-beauty-diag.el` (used for [diagnostics](#diagnostics)) in the same directory. Write the settings below in `init.el`.

```elisp
(add-to-list 'load-path "/path/to/font-size-beauty/")
(require 'font-size-beauty)
;; Load the diagnostics when the command runs
(autoload 'font-size-beauty-diag "font-size-beauty-diag" nil t)
```

List candidate font families for each character category (role: `ascii`, `japanese`, `emoji`, or any script name). The first installed font in each list is selected, so one configuration works across all operating systems.

For full-width characters and ambiguous-width symbols, you can choose between **Style A** (enlarge CJK fonts to fill two cells) and **Style B** (keep CJK glyphs at the default font size and pad their advance to two cells, like a terminal emulator). See [Choosing how CJK glyphs and symbols are drawn](#choosing-how-cjk-glyphs-and-symbols-are-drawn) for details.

```elisp
(setq font-size-beauty-fonts
      '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
        (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP" "MS Gothic")
        (hangul "Malgun Gothic" "Apple SD Gothic Neo" "Noto Sans CJK KR")
        (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji"))
      font-size-beauty-size 14
      font-size-beauty-min-physical-size 2.8
      ;; Style A
      font-size-beauty-wide-width t
      font-size-beauty-cjk-fit 'rescale
      ;; For Style B, comment out the two lines above and uncomment below:
      ;; font-size-beauty-wide-width nil
      ;; font-size-beauty-cjk-fit 'pad
      )
(font-size-beauty-mode 1)
```

One configuration gives the same logical text size without per-OS branches. `MS Gothic` comes last in `japanese` so that a font remains on Windows without the Japanese supplemental fonts. Note two effects:

- Style A also changes character widths in terminal frames of the same Emacs.
- `font-size-beauty-min-physical-size` draws text larger than `font-size-beauty-size` when it would be lower than the given millimeters on the screen. Leave it out if you do not need it.

If the result is not what you expect, see [Checking and Troubleshooting](#checking-and-troubleshooting).

With `use-package` (built into Emacs 29 and later), specify `:load-path`, set options in `:custom`, and enable the mode in `:config`:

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

With [leaf.el](https://github.com/conao3/leaf.el), set `load-path` first with the `add-to-list` form of the first example. `:custom` sets the variables, then `:global-minor-mode` calls `(font-size-beauty-mode 1)`:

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


## Overview

Setting `font-size-beauty-size` to `14` draws text at 14 logical pixels regardless of OS, monitor, or HiDPI scale (14 px at 100%, 21 px at 150%, 28 px at 200%).

There are two ways to use the package, both with `font-size-beauty-mode` enabled:

- Let the package set fonts and size (recommended): set candidate families in `font-size-beauty-fonts` and a logical pixel size (e.g., `14`) in `font-size-beauty-size`. The package manages the `:family` and `:height` of the `default` face as well as fontsets, absorbing OS and scale differences. Subsequent `set-face-attribute` calls on those attributes are overwritten.
- Configure fonts yourself with standard APIs: set fonts and height with `set-face-attribute` and `set-fontset-font`, and let the package handle width alignment only. `:height` keeps Emacs's native point-based meaning, so OS differences remain your responsibility.

The package measures the fonts actually drawn and performs the following adjustments:

- Determines rescale ratios (`face-font-rescale-alist`) for CJK and emoji fonts from real-size measurements.
- Corrects the glyph advance of emoji that miss two cells by 1–2 pixels due to integer pixel sizes (including ZWJ sequences, skin tones, and flags; see [Notes for Windows](#notes-for-windows) for the limits).
- Sets the `default` face `:height` per frame to match each display's scale (when `font-size-beauty-size` is set).
- Optionally makes East Asian Ambiguous symbols (`○`, `→`, `①`, etc.) two cells wide (off by default).

Re-adjustment runs automatically on:

- Creating a new frame, moving a frame to another monitor, or changing the monitor setup.
- Changing fonts via `set-face-attribute`, `set-fontset-font`, `set-frame-font`, themes, or major modes.
- Emacs recreating frame fonts after window system setting changes.
- Changing the language environment (`set-language-environment`) or an option.


If text looks heavier than in other applications on macOS, see [Notes for macOS](#notes-for-macos).


## Requirements

- Emacs 29.1 or later built with GUI support. Only graphical frames are adjusted, so nothing is adjusted in `emacs-nox`; the character widths of Style A reach terminal frames too.
- Targets Windows, Linux (X11), and macOS with no external command dependencies. Wayland (pgtk) is expected to work but is untested.
- Verified with diagnostics on real machines:
    - Windows 11 (Emacs 31.1, two monitors at 150% and 125% scaling)
    - Linux X11 (Emacs 31.1, 100% scaling)
    - macOS (Emacs 31.1, built-in Retina and external monitor)


### Notes for Windows

These notes come from running the tests on Windows 10.0.26300 with Emacs 31.1 (Japanese locale, 150% scaling, Segoe UI Emoji, MS Gothic, NSimSun).

- Flag emoji: Segoe UI Emoji has no flag glyphs, so Windows draws the two regional-indicator letters (about 0.6 cells wide). The emoji correction cannot widen them.
- ZWJ sequences and skin tones: at some sizes (a cell of 14 px at 150% scaling) these glyphs are 1 pixel narrower than two cells while the single emoji fit exactly. The correction takes its advance from the single emoji, so this pixel stays.
- Ambiguous-width symbols (`font-size-beauty-wide-width`): the quadrant blocks `▖▗▘▙▚▛▜▝▞▟` (U+2596 to U+259F) are not in MS Gothic or NSimSun, and Windows draws them about 1.5 cells wide. Add `Segoe UI Symbol` as a fallback and they become two cells wide:

```elisp
(setq font-size-beauty-wide-width t
      font-size-beauty-symbol-fallback-families '("Segoe UI Symbol"))
```


### Notes for macOS

Text in Emacs on macOS can look heavier than in other applications such as iTerm2, especially on dark themes (where the background is darker than the foreground). On macOS 14 (Apple Silicon, Retina) with Emacs 31.1 and Cascadia Code Regular, text looked heavier than in iTerm2 and equivalent to one step lighter (`semi-light`); on a light background both looked identical.

- Cause: macOS Core Graphics font smoothing thickens glyph outlines. iTerm2 disables it by default on Retina displays with dark backgrounds, whereas Emacs does not. This package does not make the weight heavier; section "10. Font weight" of `M-x font-size-beauty-diag` confirms that the drawn font is `regular`.
- Remedy 1 (Emacs only, no administrator rights): run `defaults write org.gnu.Emacs AppleFontSmoothing -int 0` in Terminal.app, quit Emacs completely, and restart it.
    - This writes to your user preferences (`~/Library/Preferences/org.gnu.Emacs.plist`) and does not affect other apps. Revert with `defaults delete org.gnu.Emacs AppleFontSmoothing`.
    - The value must be an integer (`-int`), and only `0` is reliable (Apple does not document values 1–3). Verified on macOS 14 with Emacs 31.1; results vary across macOS versions.
    - Because smoothing is disabled globally for Emacs, text on light backgrounds also becomes thinner.
    - If your Emacs `.app` bundle identifier is not `org.gnu.Emacs`, check it with `defaults read <path-to-Emacs.app>/Contents/Info CFBundleIdentifier`.
- Remedy 2: request a weight one step lighter with `font-size-beauty-weight` (see [Weight](doc/details.md#weight)). Combining Remedy 1 and Remedy 2 makes text overly thin.
- Ineffective setting: the Emacs variable `ns-use-thin-smoothing` had no effect on macOS 14. It has remained unchanged since 2017 and is only known to work on macOS 10.12.


## Usage

### Choosing how CJK glyphs and symbols are drawn

How full-width characters and ambiguous-width symbols (box drawing, `○`, `★`, etc.) are rendered is controlled by the pair `font-size-beauty-wide-width` (whether ambiguous-width symbols are made two cells wide) and `font-size-beauty-cjk-fit` (how full-width glyphs are fitted to two cells). There are three valid combinations: **Default**, **Style A**, and **Style B**.

- Default (both options unset): `font-size-beauty-wide-width` is `nil` and `font-size-beauty-cjk-fit` is `'rescale`. CJK fonts are enlarged to fill two cells, while ambiguous-width symbols present in the default font stay one cell wide (`char-width-table` is untouched).
- Style A (match drawing to Japanese-locale column widths): set `font-size-beauty-wide-width` to `t` and `font-size-beauty-cjk-fit` to `'rescale`. Ambiguous-width symbols are drawn two cells wide so `char-width`/`string-width` and visual widths agree (also affects terminal frames).
- Style B (terminal-emulator look): set `font-size-beauty-wide-width` to `nil` and `font-size-beauty-cjk-fit` to `'pad`. CJK fonts stay at the default font size with only their advance padded to two cells, and box-drawing characters in the default font remain one cell wide and continuous (increases rendering time).

The fourth combination (`font-size-beauty-wide-width` set to `t` with `font-size-beauty-cjk-fit` set to `'pad`) is disallowed because padded box-drawing lines break apart; enabling the mode signals a `user-error`, and `font-size-beauty-apply` reports `setup failed` without adjusting.

```elisp
;; Default (same as leaving both options unset)
(setq font-size-beauty-wide-width nil
      font-size-beauty-cjk-fit 'rescale)

;; Style A
(setq font-size-beauty-wide-width t
      font-size-beauty-cjk-fit 'rescale)

;; Style B
(setq font-size-beauty-wide-width nil
      font-size-beauty-cjk-fit 'pad)
```

Measured comparison on Linux (Xvfb, Emacs 29.3) with Liberation Mono (28 px) and IPAGothic (exact ratios and symbol coverage depend on your fonts):

| Aspect                                    | Default                 | Style A                 | Style B                |
|-------------------------------------------|-------------------------|-------------------------|------------------------|
| `font-size-beauty-wide-width`             | `nil` (default)         | `t`                     | `nil`                  |
| `font-size-beauty-cjk-fit`                | `'rescale` (default)    | `'rescale`              | `'pad`                 |
| Full-width (kana/kanji) width             | 2 cells                 | 2 cells                 | 2 cells                |
| Half-width katakana width                 | 1 cell                  | 1 cell                  | 1 cell                 |
| CJK glyph size                            | Enlarged (34 px, ~1.2x) | Enlarged (34 px, ~1.2x) | Not enlarged (28 px)   |
| Symbols in default font (○ → ─ │ □)  | 1 cell (small)          | 2 cells (large)         | 1 cell (small)         |
| Symbols absent from default (△ ★ ① ※) | 2 cells (large)         | 2 cells (large)         | 2 cells (not enlarged) |
| Box-drawing frame width                   | 1 cell per char         | 2x Default / Style B    | Same as Default        |
| Rendering time                            | Baseline                | Not measured            | Higher                 |

Rule of thumb:

- Style A: you use tables or box-drawing frames aligned by Japanese-locale `string-width`, or want symbols drawn as large two-cell glyphs.
- Style B: you do not want oversized CJK glyphs, prefer a terminal-emulator look, or want continuous 1-cell box-drawing lines.
- Default: you only need full-width characters aligned to two cells and are fine letting the default font decide symbol widths.

See [Detailed Comparison of Display Styles](doc/details.md#detailed-comparison-of-display-styles) for `string-width` discrepancies and pros/cons. See [Roles and Configuring Other Scripts](doc/details.md#roles-and-configuring-other-scripts) for `font-size-beauty-fonts` roles and other languages (Hangul, Chinese, etc.).


### Setting fonts yourself with standard APIs

Leave `font-size-beauty-fonts` and `font-size-beauty-size` as `nil` to keep your own fonts and height while letting the package adjust ratios and widths (`font-size-beauty-min-physical-size` still applies if set):

```elisp
(set-face-attribute 'default nil :family "Cascadia Code" :height 105)
(set-fontset-font t 'kana (font-spec :family "BIZ UDGothic"))
(set-fontset-font t 'han (font-spec :family "BIZ UDGothic"))
(set-fontset-font t 'emoji (font-spec :family "Segoe UI Emoji") nil 'prepend)
(font-size-beauty-mode 1)
```

Use `cond` in `init.el` if you vary fonts per OS. Because `:height` converts to pixels differently on each OS (see [How the Size Is Decided](doc/details.md#how-the-size-is-decided)), use `font-size-beauty-size` if you want uniform sizing across operating systems.


### Commands

- `M-x font-size-beauty-apply`: adjust the selected frame and report the result in the echo area.
- `M-x font-size-beauty-refresh`: clear cached measurements (both in memory and on disk) and re-adjust all frames.
- `M-x font-size-beauty-mode`: toggle automatic adjustment. Disabling the mode restores hooks, advice, rescale ratios, emoji/pad adjustments, `char-width-table`, frame heights, and the `default` face `:family` and `:weight` to their earlier state. Fontset assignments (roles other than `ascii`, and ambiguous-width symbols) remain; to clear them, remove the configuration and restart Emacs.


### Checking and Troubleshooting

- Check that it is applied: run `M-x font-size-beauty-apply`. A message of the form `font-size-beauty: <ASCII font> + <fitted fonts> height=<value>` means that it was applied. The text after `setup failed` is the error.
- The font is not the one you named: if `M-: (find-font (font-spec :family "NAME"))` returns `nil`, no font has that name. List the names with `M-: (font-family-list)`.
- Widths are off, a font was updated, or the font rendering settings changed: run `M-x font-size-beauty-refresh` to measure again.
- The cause is unclear: run the [diagnostics](#diagnostics).


### Updating and Removing

- Update: replace both `.el` files (delete or recompile any `.elc`) and restart Emacs.
- Remove: delete the configuration in `init.el`, both `.el` files, and the measurement cache (the file of `font-size-beauty-cache-file`, by default `~/.emacs.d/font-size-beauty-cache.eld`), then restart Emacs.


## Customization Options

Options can be changed via `M-x customize-group RET font-size-beauty RET` or `setq` in `init.el`. Changing an option while the mode is active (`setq`, `setopt`, or `customize`) triggers a full re-measurement and re-adjustment after `font-size-beauty-idle-delay` seconds (`let` bindings and buffer-local values are ignored). Changing `font-size-beauty-idle-delay`, `font-size-beauty-startup-delay`, or `font-size-beauty-cache-file` triggers no re-adjustment; the new value is used from the next one.

| Option                                      | Default                      | Description                                     |
|---------------------------------------------|------------------------------|-------------------------------------------------|
| `font-size-beauty-fonts`                    | `nil`                        | Font family or candidate list per role          |
| `font-size-beauty-size`                     | `nil`                        | Text size in logical pixels                     |
| `font-size-beauty-weight`                   | `nil`                        | Font weight per family or role                  |
| `font-size-beauty-scale`                    | `nil`                        | Override for the measured desktop scale         |
| `font-size-beauty-min-physical-size`        | `nil`                        | Minimum physical text height in millimeters     |
| `font-size-beauty-probe-strings`            | `("あ" "한" "中" "😀")`      | Sample glyphs whose fonts are fitted to 2 cells |
| `font-size-beauty-cell-tolerance`           | `0.03`                       | Maximum allowed relative width error            |
| `font-size-beauty-cjk-fit`                  | `rescale`                    | Method to fit full-width glyphs to 2 cells      |
| `font-size-beauty-emoji-adjust`             | `t`                          | Enable glyph-level emoji advance correction     |
| `font-size-beauty-emoji-adjust-limit`       | `2`                          | Maximum emoji advance correction in pixels      |
| `font-size-beauty-wide-width`               | `nil`                        | Make ambiguous-width symbols 2 cells wide       |
| `font-size-beauty-symbol-fallback-families` | `nil`                        | Fallback font families for symbols              |
| `font-size-beauty-extra-wide-ranges`        | `#x2580`–`#x259f`           | Extra character ranges treated as 2 cells wide  |
| `font-size-beauty-idle-delay`               | `0.3`                        | Delay in seconds before re-adjusting            |
| `font-size-beauty-startup-delay`            | `0.0`                        | Idle delay in seconds for first startup apply   |
| `font-size-beauty-cache-file`               | `font-size-beauty-cache.eld` | Persistent cache file path (`nil` to disable)   |

Detailed documentation for each option is in [doc/details.md](doc/details.md):

- `font-size-beauty-fonts`: [Roles and Configuring Other Scripts](doc/details.md#roles-and-configuring-other-scripts)
- `font-size-beauty-size`: [How the Size Is Decided](doc/details.md#how-the-size-is-decided)
- `font-size-beauty-weight`: [Weight](doc/details.md#weight)
- `font-size-beauty-scale`: [Overriding the Scale](doc/details.md#overriding-the-scale)
- `font-size-beauty-min-physical-size`: [Lower Limit on Physical Size](doc/details.md#lower-limit-on-physical-size)
- `font-size-beauty-probe-strings`, `font-size-beauty-cell-tolerance`: [Selecting Fonts to Fit to Two Cells](doc/details.md#selecting-fonts-to-fit-to-two-cells)
- `font-size-beauty-cjk-fit`: [CJK Glyph Sizing (`rescale` vs `pad`)](doc/details.md#cjk-glyph-sizing-rescale-vs-pad)
- `font-size-beauty-emoji-adjust`, `font-size-beauty-emoji-adjust-limit`: [Emoji Advance Correction](doc/details.md#emoji-advance-correction)
- `font-size-beauty-wide-width`, `font-size-beauty-symbol-fallback-families`, `font-size-beauty-extra-wide-ranges`: [Ambiguous-Width Symbols](doc/details.md#ambiguous-width-symbols)
- `font-size-beauty-idle-delay`, `font-size-beauty-startup-delay`: [Re-adjustment Idle Delay](doc/details.md#re-adjustment-idle-delay)
- `font-size-beauty-cache-file`: [Persistent Cache](doc/details.md#persistent-cache)


## Diagnostics

Run `M-x font-size-beauty-diag` to print the environment, monitors, available fonts, drawn widths, ambiguous-width symbols, active rescale ratios, glyph metrics, font weights, apply timings (startup timeline and per-stage durations), and rendered row widths into the `*font-size-beauty-diag*` buffer in English. No settings are modified.

If the command is not found, run `M-x load-library RET font-size-beauty-diag RET` first.

You can also inspect apply timings programmatically with `(font-size-beauty-timings)` (up to 20 most recent runs), `(font-size-beauty-last-timing)`, `(font-size-beauty-startup-timeline)`, and `(font-size-beauty-startup-applied-p)`.

Attach this buffer when reporting issues. Your home directory is shown as `~`; mask user names in paths outside it (the `user-init-file` and `loaded from` lines) first. `font-size-beauty-diag.el` is independent of `font-size-beauty.el`; place it in the same directory to compare `emacs -Q` against your configured setup.


## Tests

Run `make test` (headless) and `make gui-test` (using Xvfb), or run the following commands from the top directory of the repository. All of them need an Emacs built with GUI support (for example `emacs-gtk` on Debian and Ubuntu). The headless run skips the tests that need a display.

```sh
# Headless tests
emacs -Q --batch -L . -l test/font-size-beauty-tests.el -f ert-run-tests-batch-and-exit

# Graphical tests (Linux; uses Xvfb)
bash scripts/run-gui-tests.sh
```

On Windows, run the graphical tests with PowerShell. An Emacs window opens; leave it alone until they finish.

```powershell
powershell -ExecutionPolicy Bypass -File scripts\run-gui-tests.ps1
```

The script writes a log to `dist\logs\run-gui-tests_<yyyymmdd_hhmmss>.log` and a copy to `run-gui-tests_latest.log` (Git ignores `dist/`). The first and last lines start with `#` and hold the versions of Windows and Emacs and the exit code. Each test has one line of tab-separated `RESULT`, its name, `PASS`, `FAIL` or `SKIP`, and a finding. The log shows your home folder and the temporary folder as `%USERPROFILE%` and `%TEMP%`, and never holds the name of the machine: `-Tag win1` gives it a short name. `-Tests <regexp>` selects tests.

The graphical tests use these fonts:

| Use             | Linux                                              | Windows                                |
|-----------------|----------------------------------------------------|----------------------------------------|
| Required        | Liberation Mono, IPAGothic, Noto Color Emoji       | Courier New, MS Gothic, Segoe UI Emoji |
| Some tests only | WenQuanYi Zen Hei Mono, FreeMono, Noto Sans CJK JP | NSimSun, Malgun Gothic, Consolas       |

- All of them are skipped when a required font is missing. Without one of the others, only the tests that use it are skipped.
- On Windows, only fonts of the base installation are used; nothing has to be installed.
- The tests of each language and script (`...-language-font-...`) use the base fonts of the [Windows 11 font list](https://learn.microsoft.com/typography/fonts/windows_11_font_list). On Windows 10, those of Cascadia Code and Cascadia Mono are skipped.
- To run all of them on Linux, packages such as `fonts-noto-core`, `fonts-noto-cjk`, `fonts-hanazono`, `fonts-arphic-uming`, and `fonts-cascadia-code` (Ubuntu) are needed too. The table in the tests (`font-size-beauty-tests--define-font-tests`) names the fonts.
- The tests do not depend on each other, and their order does not matter. With any text in the environment variable `FONT_SIZE_BEAUTY_SEED`, they run in an order drawn from it.
- Both scripts warn about the number of skipped tests, and fail when no test passed.


## Further Documentation

- [doc/details.md](doc/details.md): problem background, `font-size-beauty-fonts` roles and other scripts, detailed display style comparison, option reference, how monitor and font information is collected, size/width/ratio calculation formulas, and limitations.
- [doc/design.md](doc/design.md): architectural design, considered alternatives, error handling, and open items (Japanese).


## License

The Emacs Lisp files (`font-size-beauty.el` and `font-size-beauty-diag.el`) are licensed under the GNU General Public License version 3 or later. See [LICENSE](LICENSE).


## HELLO!

![hello](assets/Aa-characters.png)
