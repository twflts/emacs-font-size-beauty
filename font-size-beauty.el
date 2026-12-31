;;; font-size-beauty.el --- Fit fonts to the grid  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  twofaults

;; Author: twofaults <twofaults@users.noreply.github.com>
;; Assisted-by: Claude Code:claude-sonnet-5-5
;; Maintainer: twofaults <twofaults@users.noreply.github.com>
;; URL: https://github.com/twflts/emacs-font-size-beauty
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: faces, i18n, convenience

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; font-size-beauty makes CJK and emoji glyphs exactly two cells wide
;; and makes a text size in pixels mean the same on every system,
;; monitor and scale, like a CSS pixel.  It can work in two ways.
;;
;; 1. You set the fonts and the height with the standard functions
;;    (`set-face-attribute' and `set-fontset-font') and the package only
;;    adjusts them.  The height keeps the meaning that Emacs gives it on
;;    the system.
;;
;; 2. You name the fonts and the size in the options
;;    `font-size-beauty-fonts' and `font-size-beauty-size', and the
;;    package sets the default face, the fontsets and the height for you.
;;    While these options are set, the package owns the family and the
;;    height of the default face: a later `set-face-attribute' on them
;;    is undone.
;;
;; How the size is decided.  `font-size-beauty-size' is in logical
;; pixels, like a CSS pixel:
;;
;;   pixels = round (SIZE * SCALE)
;;
;; SCALE is the number of pixels that Emacs draws for one logical pixel:
;; the scale of the desktop (100% is 1.0, 150% is 1.5).  It is the
;; resolution of Emacs divided by 96, measured by opening a font of 100
;; points, so Windows, X (`Xft.dpi') and Wayland are covered by one
;; rule.  The exception is macOS, where Emacs counts logical pixels and
;; SCALE is 1.  `font-size-beauty-scale' replaces the measurement when it
;; is wrong.  Then the `:height' that gives exactly that many pixels is
;; searched on the frame, because each system turns `:height' (1/10
;; point) into pixels in its own way.  When the scale of the desktop
;; does not fit the density of the screen (a laptop panel of 135 DPI at
;; 100%), `font-size-beauty-min-physical-size' sets a lower limit in
;; millimeters for the size of the text.  See the README for the
;; values and the formula.
;;
;; The mode also measures what is drawn and adjusts it:
;;
;; - Fonts of the characters in `font-size-beauty-probe-strings' (by
;;   default Japanese, Chinese, Korean and emoji) are rescaled so that
;;   each glyph is exactly two cells wide.  The ratios are stored in
;;   `face-font-rescale-alist'.
;; - A font opens at whole pixel sizes only, so an emoji can still miss
;;   two cells by a pixel.  Its advance is then corrected through
;;   `composition-function-table' (`font-size-beauty-emoji-adjust').
;; - With `font-size-beauty-cjk-fit' set to `pad', the CJK fonts are not
;;   enlarged.  Their glyphs keep the size of the default font and only
;;   the advance is widened to two cells, as a terminal emulator does.
;; - Optionally, ambiguous-width symbols are made two cells wide
;;   (`font-size-beauty-wide-width').
;;
;; The adjustment runs again for a new frame, after a frame moved to
;; another monitor, and after the fonts changed: with
;; `set-face-attribute' on the default face, `set-fontset-font',
;; `set-frame-font', a theme change, a major mode that brings other
;; fonts, or Emacs recreating the fonts after a change of the window
;; system settings.  Child frames (pop-ups such as completion candidates)
;; are left alone.
;;
;; Example:
;;
;;   (setq font-size-beauty-fonts
;;         '((ascii "Cascadia Code" "Menlo" "DejaVu Sans Mono")
;;           (japanese "BIZ UDGothic" "Hiragino Sans" "Noto Sans CJK JP"
;;                     "MS Gothic")
;;           (emoji "Segoe UI Emoji" "Apple Color Emoji" "Noto Color Emoji"))
;;         font-size-beauty-size 14)
;;   (font-size-beauty-mode 1)
;;
;; Limits: faces whose font is another family than the default face
;; (`buffer-face-mode', `face-remap-add-relative') are not measured;
;; they use the ratios fitted to the default font.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

;; Defined in C only when Emacs is built with a window system; declare
;; them so byte-compilation on `emacs-nox' keeps dynamic binding.
(defvar use-default-font-for-symbols)
(defvar frameset-filter-alist)
(declare-function font-info "font.c" (name &optional frame))
(declare-function fontset-info "fontset.c" (fontset &optional frame))
(declare-function set-fontset-font "fontset.c"
                  (name target font-spec &optional frame add))

(defgroup font-size-beauty nil
  "Fit CJK and emoji fonts to the character grid."
  :group 'faces
  :prefix "font-size-beauty-")

(defcustom font-size-beauty-fonts nil
  "Fonts to set, by role, or nil to leave the fonts to you.
The value is an alist of (ROLE . FAMILIES).  FAMILIES is a family name
or a list of them; the first that exists is used, so one list serves
every system.  A role that is not in the alist, or none of whose
families exists, is left alone.  ROLE is one of:

`ascii': the family of the default face (`set-face-attribute').
`japanese': kana, han (kanji), CJK symbols and the JIS X 0208, JIS X
  0212 and JIS X 0201 charsets, which `set-fontset-font' sets.
`emoji': the `emoji' script of the fontset.
A script name: any script that `char-script-table' knows, such as
  `hangul', `thai', `cyrillic', `greek' or `arabic'.  It is set with
  `set-fontset-font' for that script.  `(aref char-script-table CHAR)'
  gives the script of a character, as does `describe-char'.

While this option is set, the package sets the family of the default
face and the fontsets, and a later change of the family by
`set-face-attribute' is undone.  Turning the mode off restores the
family of the default face; the fontsets keep what was set."
  :type '(alist :key-type (choice (const :tag "Default face" ascii)
                                  (const :tag "Japanese" japanese)
                                  (const :tag "Emoji" emoji)
                                  (symbol :tag "Script"))
                :value-type (choice (string :tag "Family")
                                    (repeat :tag "Families" string)))
  :group 'font-size-beauty)

;; The options of the size.

(defcustom font-size-beauty-size nil
  "Size of the text in logical pixels, or nil.
A logical pixel is the pixel of a desktop at a scale of 100%, as in a
CSS pixel.  Emacs draws this many pixels times the scale of the
desktop, which `font-size-beauty-scale' can set: 14 is 14 pixels at
100%, and 21 at 150%.  The package sets the `:height' of the default
face on each frame so that it gets exactly that many pixels, so
`:height' declared elsewhere is ignored.  With nil, the height declared
for the default face is used as Emacs defines it."
  :type '(choice (const :tag "Use the declared :height" nil)
                 (number :tag "Logical pixels"))
  :group 'font-size-beauty)

(defcustom font-size-beauty-weight nil
  "Weights of the fonts, or nil to leave the weights alone.
An alist of (KEY . WEIGHT).  KEY is a family name, as a string, or a
role of `font-size-beauty-fonts': `ascii', `japanese', `emoji' or a
script.  A family name decides the weight of that font wherever it is
used, and wins over the role: `((\"Cascadia Code\" . semi-light))'
changes that font alone, and does nothing when another font is chosen
from the candidates.  WEIGHT is a symbol as `set-face-attribute' takes
it: `light', `semi-light', `regular', `semi-bold' and so on, or a
function of no arguments that returns one, or nil for no weight.  The
function is called at each adjustment, on the frame that is adjusted,
and a change of theme brings an adjustment.  With `font-size-beauty-dark-p'
it can give a lighter weight to a dark background only (see the README).  A font
that is not in the list keeps the weight that Emacs gives it: `normal',
the same as `regular'.  The sizes of the fonts are the same for all
fonts, but their weights need not be.

The weight of the font of `ascii' is the `:weight' of the default face.
The other fonts are set in the fontsets, and only when the family has a
font of that weight (a font that is asked for by weight and has none is
not used at all).  So that the weight of `ascii' does not also change the
fonts of the other roles of `font-size-beauty-fonts', they keep the
weight that the default face had before.  Fonts that you put in the
fontsets yourself, and fallback fonts, follow the default face.

While it is set, a weight written with `set-face-attribute' for the
default face is undone, as for the family; turning the mode off gives the
default face the weight it had."
  :type '(alist :key-type (choice (string :tag "Family")
                                  (const :tag "Default face" ascii)
                                  (const :tag "Japanese" japanese)
                                  (const :tag "Emoji" emoji)
                                  (symbol :tag "Script"))
                :value-type (choice (const thin) (const ultra-light)
                                    (const light) (const semi-light)
                                    (const regular) (const medium)
                                    (const semi-bold) (const bold)
                                    (const extra-bold) (const black)
                                    (function :tag "Function")))
  :group 'font-size-beauty)

(defcustom font-size-beauty-scale nil
  "The scale of the desktop, if the measured one is wrong, or nil.
The scale is the number of pixels that Emacs draws for one logical
pixel.  Nil measures it (the resolution of Emacs over 96; 1 on macOS).
A number replaces it on every frame.  An alist of (MONITOR . NUMBER)
replaces it on the monitor with that name, as `frame-monitor-attributes'
gives it (the name is in the output of `font-size-beauty-diag'); the key
t stands for the other monitors, and a monitor that is not in the list
keeps its measured scale."
  :type '(choice (const :tag "Measure it" nil)
                 (number :tag "Scale for every frame")
                 (alist :tag "Scale for each monitor"
                        :key-type (choice (string :tag "Monitor name")
                                          (const :tag "Other monitors" t))
                        :value-type number))
  :group 'font-size-beauty)

(defcustom font-size-beauty-min-physical-size nil
  "Smallest physical size of the text in millimeters, or nil for no limit.
The size is the height of the font in pixels over the pixels per inch
of the monitor, from its `geometry' and `mm-size' (the diagonal of the
one over the diagonal of the other), times 25.4.  A size below this is
raised to it.  It makes up for a desktop whose scale does not fit the
density of the screen: 14 logical pixels are 2.6 mm on a 135 DPI panel
at 100%, and 3.8 mm on a 4K monitor at 150%.  This is an exception to the
rule that a size means the same everywhere, so it is off by default.
A number applies to every monitor.  An alist of (MONITOR . NUMBER) applies
to the monitor with that name, as `frame-monitor-attributes' gives it (the
name is in the output of `font-size-beauty-diag'); the key t stands for
the other monitors.  A monitor that reports no usable size (`mm-size'
missing, or a density outside 50 to 400 pixels per inch) has no limit."
  :type '(choice (const :tag "No limit" nil)
                 (number :tag "Millimeters for every monitor")
                 (alist :tag "Millimeters for each monitor"
                        :key-type (choice (string :tag "Monitor name")
                                          (const :tag "Other monitors" t))
                        :value-type number))
  :group 'font-size-beauty)

(defcustom font-size-beauty-probe-strings '("あ" "한" "中" "😀")
  "Strings that tell which fonts to fit to the grid.
Each string is one glyph that should be two cells wide.  The font
that draws it, as the fontset and the default face give it, is
rescaled.  Strings drawn by the font of the default face are
skipped.  A string of the `emoji' script also gets the advance
correction of `font-size-beauty-emoji-adjust'."
  :type '(repeat string)
  :group 'font-size-beauty)

(defcustom font-size-beauty-cell-tolerance 0.03
  "Allowed relative width error of a fitted glyph.
A larger error is reported by `font-size-beauty-apply'."
  :type 'number
  :group 'font-size-beauty)

(defcustom font-size-beauty-emoji-adjust t
  "Non-nil means correct the advance of emoji to exactly two cells.
Fonts open at whole pixel sizes only, so rescaling can leave an
emoji a pixel short (23 px against 24 px, for example).  The
advance of the glyph itself is then set through
`composition-function-table'."
  :type 'boolean
  :group 'font-size-beauty)

(defcustom font-size-beauty-emoji-adjust-limit 2
  "Largest advance correction of an emoji, in pixels.
A larger gap means that the font does not fit; it is left alone."
  :type 'integer
  :group 'font-size-beauty)

(defcustom font-size-beauty-cjk-fit 'rescale
  "How the fonts of CJK glyphs are fitted to two cells.
`rescale' enlarges the font until its glyphs are two cells wide.  When
the ASCII advance is 0.6 em, the glyphs end up 1.2 times larger than
the font size says.
`pad' keeps the size of the font and widens only the advance of the
glyphs to two cells, the way a terminal emulator does.  A glyph is put
in the middle of the two cells.  A font whose glyphs are wider than two
cells is still scaled down.  Emoji are not affected: they keep the
rescaling and `font-size-beauty-emoji-adjust'.  Padding works through
`composition-function-table' and makes drawing CJK text slower (1.4 to
2.3 times in two scrolling tests).  The ambiguous-width symbols (line
drawing, `○', `★' ...) that the default font has keep its glyph; the
ones that a CJK font draws wider than one cell get two cells, as with
`rescale'.  `pad' cannot be used with `font-size-beauty-wide-width'."
  :type '(choice (const :tag "Enlarge the font" rescale)
                 (const :tag "Widen the advance only" pad))
  :group 'font-size-beauty)

(defcustom font-size-beauty-wide-width nil
  "Non-nil means make ambiguous-width symbols two cells wide.
The symbols are those of `font-size-beauty-extra-wide-ranges' and the
symbol rows of the ja_JP table in `cjk-char-width-table-list'.  The
fonts of these characters are replaced by the font of the first
probe string that is not an emoji, or by a family of
`font-size-beauty-symbol-fallback-families' when that font lacks the
glyph.  This also changes `char-width-table' and sets
`use-default-font-for-symbols' to nil, so it affects terminal frames
of the same Emacs process.  It cannot be used with `pad' of
`font-size-beauty-cjk-fit'."
  :type 'boolean
  :group 'font-size-beauty)

(defcustom font-size-beauty-extra-wide-ranges '((#x2580 . #x259f))
  "Character ranges made two cells wide besides the ja_JP symbols.
The default is the block elements, which JIS X 0208 does not contain.
Used when `font-size-beauty-wide-width' is non-nil."
  :type '(repeat (cons integer integer))
  :group 'font-size-beauty)

(defcustom font-size-beauty-symbol-fallback-families nil
  "Font families tried, in order, for symbols that the main font lacks.
Used when `font-size-beauty-wide-width' is non-nil.  Only families
that exist and draw the symbols two cells wide are used."
  :type '(repeat string)
  :group 'font-size-beauty)

(defcustom font-size-beauty-idle-delay 0.3
  "Seconds of idle time before the adjustment runs after a change."
  :type 'number
  :group 'font-size-beauty)

(defcustom font-size-beauty-startup-delay 0.0
  "Seconds of idle time before the first adjustment after startup.
When nil, `font-size-beauty-idle-delay' is used instead.  A value of 0.0
applies fonts as soon as Emacs becomes idle after `window-setup-hook'."
  :type '(choice (const :tag "Use `font-size-beauty-idle-delay'" nil)
                 (number :tag "Seconds"))
  :group 'font-size-beauty)

(defcustom font-size-beauty-cache-file
  (locate-user-emacs-file "font-size-beauty-cache.eld")
  "File where measured heights, rescale ratios, and symbol plans are saved.
Set to nil to disable persistent caching across Emacs sessions.
`font-size-beauty-refresh' clears both the in-memory and on-disk caches."
  :type '(choice (const :tag "Do not save cache to disk" nil)
                 (file :tag "Cache file path"))
  :group 'font-size-beauty)

(defvar font-size-beauty--applied-fonts nil
  "The families set from `font-size-beauty-fonts', as ((ROLE . FAMILY)).")

(defvar font-size-beauty--applied-letters nil
  "The ranges that the `japanese' role left out when it was set.
See `font-size-beauty--narrow-letters'.")

(defvar font-size-beauty--given-letters nil
  "The letters that the `japanese' role has now, as (CHAR . PATTERN).
PATTERN is the first font pattern that the default fontset had for CHAR
before.")

(defvar font-size-beauty--assigned (make-hash-table :test #'equal)
  "The characters that `font-size-beauty--assign' has set, by fontset name.")

(defvar font-size-beauty--applied-weights nil
  "The weights set in the fontsets by role, as ((ROLE . WEIGHT)).")

(defvar font-size-beauty--saved-weight 'unset
  "Weight of the default face for new frames before this library set it.
The symbol `unset' means that this library has not set the weight.")

(defvar font-size-beauty--saved-family 'unset
  "The family of the default face before this library set it.
The symbol `unset' means that this library has not changed it.")

(defvar font-size-beauty--cache (make-hash-table :test #'equal)
  "Cache of measured rescale ratios and symbol plans.")

(defconst font-size-beauty--cache-version 2
  "Schema version for `font-size-beauty-cache-file'.")

(defconst font-size-beauty--persistent-cache-keys
  '(height ratio fit pad symbols width-ranges)
  "Cache key prefixes saved to `font-size-beauty-cache-file'.")

(defconst font-size-beauty--max-disk-cache-entries 500
  "Maximum number of entries persisted to `font-size-beauty-cache-file'.")

(defvar font-size-beauty--cache-loaded-file nil
  "Cache file path already loaded into `font-size-beauty--cache', or nil.")

(defvar font-size-beauty--cache-dirty nil
  "Non-nil when `font-size-beauty--cache' has unsaved persistent entries.")

(defvar font-size-beauty--remeasured nil
  "Keys of the fitted ratios that were measured again in this session.
See `font-size-beauty--drop-stale-ratios'.")

(defvar font-size-beauty--rescale-keys nil
  "Keys this library has put into `face-font-rescale-alist'.")

(defvar font-size-beauty--width-table nil
  "The `char-width-table' installed by this library.")

(defvar font-size-beauty--width-table-key nil
  "What the entries of `font-size-beauty--width-table' were measured for.")

(defvar font-size-beauty--saved-symbol-font 'unset
  "Value of `use-default-font-for-symbols' before this library set it.
The symbol `unset' means that this library has not changed it.")

(defvar font-size-beauty--emoji-adjust nil
  "Advance corrections of emoji, as ((FAMILY . SIZE) ADVANCE . DELTA).
FAMILY and SIZE (in pixels) identify the font object, ADVANCE is the
advance of its emoji glyph and DELTA the pixels added to it.")

(defvar font-size-beauty--emoji-composition-installed nil
  "Non-nil once the emoji rules are in `composition-function-table'.")

(defvar font-size-beauty--saved-composition nil
  "The rules of `composition-function-table' replaced.
Each element is (CHAR OLD . NEW): the rules before and the ones set.")

(defvar font-size-beauty--pad-targets nil
  "Advances of the glyphs that `pad' widens, as (((FAMILY . SIZE) . ADVANCE)).
FAMILY and SIZE (in pixels) identify the font and ADVANCE is the width
in pixels of the two cells that its glyphs are widened to.")

(defvar font-size-beauty--pad-paused nil
  "Non-nil while the glyphs are measured as the fonts draw them.
The pad rules then leave the glyphs alone.")

(defvar font-size-beauty--pad-ranges nil
  "The character ranges that hold the pad rules, as ((FROM . TO)).")

(defvar font-size-beauty--pad-saved-rules nil
  "The rules of the Hangul jamo that `pad' replaced, as ((CHAR OLD . NEW)).")

(defvar font-size-beauty--applying nil
  "Non-nil while this library changes fonts, to ignore its own changes.")

(defvar font-size-beauty--reapply-pending nil
  "Non-nil when an external change arrived while `font-size-beauty--applying'.
Consumed when the outermost `font-size-beauty-apply' finishes.")

(defvar font-size-beauty--ns-face-dirty nil
  "Pending NS face-cache invalidation state awaiting a redisplay.
Nil means clean, t means all NS frames are dirty, and a list of frames
means only those NS frames are dirty.  On the NS port (macOS),
`set-face-attribute', `set-fontset-font', and `clear-composition-cache'
leave pending `face_change' state that can crash `font-at' until a
redisplay settles it.")

(defvar font-size-beauty--timer nil
  "Idle timer that applies the adjustment after a change.")

(defvar font-size-beauty--check-timer nil
  "Idle timer that checks the fonts after a major mode change.")

(defconst font-size-beauty--frame-parameters
  '(font-size-beauty-base-height
    font-size-beauty-base-declared
    font-size-beauty-applied-size
    font-size-beauty-height-cache
    font-size-beauty-monitor-key
    font-size-beauty-signature
    font-size-beauty-result
    font-size-beauty-saved-family
    font-size-beauty-saved-weight
    font-size-beauty-weight-retries
    font-size-beauty-pending-visible)
  "The frame parameters that hold the state of this library.")

(defconst font-size-beauty--options
  '(font-size-beauty-fonts font-size-beauty-size font-size-beauty-weight
    font-size-beauty-scale font-size-beauty-min-physical-size
    font-size-beauty-probe-strings font-size-beauty-cell-tolerance
    font-size-beauty-emoji-adjust font-size-beauty-emoji-adjust-limit
    font-size-beauty-cjk-fit font-size-beauty-wide-width
    font-size-beauty-symbol-fallback-families
    font-size-beauty-extra-wide-ranges font-size-beauty-idle-delay
    font-size-beauty-startup-delay font-size-beauty-cache-file)
  "The options that are watched by this mode.")

(defvar font-size-beauty--options-changed nil
  "Non-nil when an option was set since the last adjustment.
The measurements are discarded before the next one.")

(defvar font-size-beauty--run-times nil
  "Times of the latest automatic adjustments, newest first.")

(defvar font-size-beauty--slowed nil
  "Non-nil while the automatic adjustment waits longer after a burst.")

(defvar font-size-beauty-last-result nil
  "Plist describing the last adjustment, for debugging.")

(defvar font-size-beauty--last-error nil
  "Message of the last error of an adjustment, or nil.")

(defconst font-size-beauty--max-timings 20
  "Maximum number of timing entries kept in `font-size-beauty--timings'.")

(defvar font-size-beauty--timings nil
  "Timing records of recent `font-size-beauty-apply' runs, newest first.
Each entry is a plist with keys `:started-at', `:total-ms', `:steps',
`:reason', and `:error'.  At most `font-size-beauty--max-timings' entries
are kept.")

(defvar font-size-beauty--startup-timeline nil
  "Plist recording startup adjustment milestones.
Keys are `:enabled-at', `:scheduled-at', `:first-start-at',
`:first-end-at', and `:startup-runs'.")

(defvar font-size-beauty--startup-phase nil
  "Non-nil while startup retries are still counted in `:startup-runs'.")

(defvar font-size-beauty--scheduled-reason nil
  "Trigger reason recorded for the pending idle timer adjustment.")

(defvar font-size-beauty--pending-reason nil
  "Trigger reason recorded while `font-size-beauty--applying' is non-nil.")

(defvar font-size-beauty--current-reason nil
  "Dynamically bound trigger reason for an in-progress adjustment.")

(defun font-size-beauty--elapsed-ms (start end)
  "Return elapsed time in milliseconds between START and END."
  (* 1000.0 (- end start)))

(defun font-size-beauty--merge-reason (existing incoming)
  "Return the trigger reason to keep given EXISTING and INCOMING.
`startup' takes precedence so stray hooks during startup do not hide it."
  (if (eq existing 'startup)
      'startup
    (or incoming existing)))

(defun font-size-beauty--record-timing (started-at finished-at steps reason err
                                                   &optional will-retry)
  "Record one timing entry for `font-size-beauty-apply'.
STARTED-AT and FINISHED-AT are `float-time' values, STEPS is a plist of
per-stage durations in milliseconds, REASON is a trigger symbol, and ERR
is nil on success or the error message string on failure.  When
WILL-RETRY is non-nil, keep the startup sequence open so consecutive
retries are counted in `:startup-runs'."
  (let ((entry (list :started-at started-at
                     :total-ms (font-size-beauty--elapsed-ms
                                started-at finished-at)
                     :steps steps
                     :reason reason
                     :error err)))
    (setq font-size-beauty--timings (cons entry font-size-beauty--timings))
    (let ((tail (nthcdr (1- font-size-beauty--max-timings)
                        font-size-beauty--timings)))
      (when tail
        (setcdr tail nil)))
    (when font-size-beauty--startup-timeline
      (cond
       ((null (plist-get font-size-beauty--startup-timeline :first-start-at))
        (setq font-size-beauty--startup-timeline
              (plist-put
               (plist-put
                (plist-put font-size-beauty--startup-timeline
                           :first-start-at started-at)
                :first-end-at finished-at)
               :startup-runs 1))
        (setq font-size-beauty--startup-phase
              (and (or will-retry (eq reason 'startup)) t)))
       ((or (eq reason 'startup)
            (and font-size-beauty--startup-phase (eq reason 'retry)))
        (setq font-size-beauty--startup-timeline
              (plist-put font-size-beauty--startup-timeline
                         :startup-runs
                         (1+ (or (plist-get font-size-beauty--startup-timeline
                                            :startup-runs)
                                 0))))
        (setq font-size-beauty--startup-phase
              (and (or will-retry (eq reason 'startup)) t)))
       (t
        (setq font-size-beauty--startup-phase nil))))
    entry))

(defun font-size-beauty-timings ()
  "Return timing records of recent adjustments, newest first.
At most `font-size-beauty--max-timings' entries are kept.  Each entry is
a plist with keys `:started-at', `:total-ms', `:steps', `:reason', and
`:error'."
  (copy-sequence font-size-beauty--timings))

(defun font-size-beauty-last-timing ()
  "Return the timing plist of the most recent adjustment, or nil.
The plist contains `:started-at', `:total-ms', `:steps', `:reason', and
`:error'."
  (car font-size-beauty--timings))

(defun font-size-beauty-startup-timeline ()
  "Return the startup timeline plist, or nil if the mode is not active.
Keys are `:enabled-at', `:scheduled-at', `:first-start-at',
`:first-end-at', and `:startup-runs'."
  (copy-sequence font-size-beauty--startup-timeline))

(defun font-size-beauty-startup-applied-p ()
  "Return non-nil if the first adjustment after enabling has finished.
Returns t once the first adjustment completes (whether it succeeded or
recorded an error); inspect `:error' in `font-size-beauty-last-timing'
for the outcome."
  (and (plist-get font-size-beauty--startup-timeline :first-end-at) t))

(defun font-size-beauty--ns-face-dirty-p (&optional frame)
  "Return non-nil if NS face-cache invalidation is pending on FRAME.
FRAME defaults to the selected frame."
  (let ((target (or frame (selected-frame))))
    (or (eq font-size-beauty--ns-face-dirty t)
        (and (consp font-size-beauty--ns-face-dirty)
             (memq target font-size-beauty--ns-face-dirty)
             t))))

(defun font-size-beauty--mark-ns-face-dirty (&optional frame)
  "Record that NS face-cache invalidations are pending on FRAME.
When FRAME is t, mark all NS frames dirty (for global invalidations).
Otherwise mark FRAME (default: the selected frame) dirty."
  (if (eq frame t)
      (when (or (and (eq (window-system) 'ns) (display-graphic-p))
                (cl-some (lambda (f)
                           (and (frame-live-p f)
                                (eq (window-system f) 'ns)
                                (display-graphic-p f)))
                         (frame-list)))
        (setq font-size-beauty--ns-face-dirty t))
    (let ((target (or frame (selected-frame))))
      (when (and (eq (window-system target) 'ns)
                 (display-graphic-p target))
        (unless (eq font-size-beauty--ns-face-dirty t)
          (setq font-size-beauty--ns-face-dirty
                (cons target (delq target font-size-beauty--ns-face-dirty))))))))

(defun font-size-beauty--can-redisplay-p (&optional frame)
  "Return non-nil if `redisplay' will actually update FRAME.
FRAME defaults to the selected frame.  Emacs skips redisplay when
`inhibit-redisplay' is non-nil or when FRAME is not visible."
  (let ((target (or frame (selected-frame))))
    (and (not inhibit-redisplay)
         (frame-live-p target)
         (eq (frame-visible-p target) t))))

(defun font-size-beauty--remaining-ns-dirty (settled-frame)
  "Return the NS dirty state left after SETTLED-FRAME is redisplayed.
Visible NS frames are redisplayed together; invisible NS frames stay dirty."
  (cond
   ((eq font-size-beauty--ns-face-dirty t)
    (cl-remove-if-not
     (lambda (f)
       (and (not (eq f settled-frame))
            (frame-live-p f)
            (eq (window-system f) 'ns)
            (display-graphic-p f)
            (not (eq (frame-visible-p f) t))))
     (frame-list)))
   ((consp font-size-beauty--ns-face-dirty)
    (cl-remove-if
     (lambda (f)
       (or (eq f settled-frame)
           (not (frame-live-p f))
           (eq (frame-visible-p f) t)))
     font-size-beauty--ns-face-dirty))
   (t nil)))

(defun font-size-beauty--settle-ns-faces ()
  "Run one forced redisplay on NS when face-cache invalidation is pending.
Return non-nil when the selected frame is safe for `font-at', or nil if
pending NS invalidations cannot be settled right now (for example when
`inhibit-redisplay' is non-nil, the frame is not visible, or the frame
is deleted during `redisplay').  The dirty state is updated before
`redisplay' so any reentry cannot loop, and the selected frame is
restored if `redisplay' switches focus."
  (let ((frame (selected-frame)))
    (cond
     ((not (and (eq (window-system frame) 'ns)
                (display-graphic-p frame)))
      t)
     ((not (font-size-beauty--ns-face-dirty-p frame))
      t)
     ((not (font-size-beauty--can-redisplay-p frame))
      nil)
     (t
      (setq font-size-beauty--ns-face-dirty
            (font-size-beauty--remaining-ns-dirty frame))
      (redisplay t)
      (cond
       ((not (frame-live-p frame))
        nil)
       ((not (eq (selected-frame) frame))
        (select-frame frame t)
        t)
       (t t))))))

(defun font-size-beauty--clear-composition-cache ()
  "Clear the composition cache and mark NS face-cache invalidation pending.
`clear-composition-cache' calls `clear-face-cache' internally."
  (clear-composition-cache)
  (font-size-beauty--mark-ns-face-dirty t))

;;; Persistent cache

(defun font-size-beauty--cache-put (key value)
  "Store VALUE under KEY in `font-size-beauty--cache' and return VALUE.
Mark `font-size-beauty--cache-dirty' if KEY is persistent and VALUE changed."
  (let ((old (gethash key font-size-beauty--cache 'font-size-beauty--miss)))
    (puthash key value font-size-beauty--cache)
    (when (and (memq (car-safe key) font-size-beauty--persistent-cache-keys)
               (not (equal old value)))
      (setq font-size-beauty--cache-dirty t)))
  value)

(defun font-size-beauty--cache-entry-p (entry)
  "Return non-nil if ENTRY, read from the cache file, can be used.
ENTRY is (KEY . VALUE).  The value is used without another check, so one
of the wrong type would break the fonts of every later session."
  (pcase entry
    (`((height . ,_) . ,value) (natnump value))
    (`((,(or 'ratio 'fit 'pad) . ,_) . ,value)
     (and (numberp value) (< 0 value 10)))
    (`((symbols . ,_) . ,value)
     (and (consp value) (proper-list-p value)
          (cl-every (lambda (font)
                      (and (proper-list-p font) (stringp (car font))
                           (or (null (nth 1 font)) (numberp (nth 1 font)))
                           (cl-every #'characterp (cddr font))))
                    value)))
    (`((width-ranges . ,_) . ,value)
     (and (proper-list-p value)
          (cl-every (lambda (range)
                      (and (consp range) (characterp (car range))
                           (characterp (cdr range))))
                    value)))))

(defun font-size-beauty--load-disk-cache ()
  "Load persistent cache entries from `font-size-beauty-cache-file' once.
Ignores missing, unreadable, corrupted, or mismatched-environment files."
  (when (and (stringp font-size-beauty-cache-file)
             (not (string-empty-p font-size-beauty-cache-file))
             (not (equal font-size-beauty--cache-loaded-file
                         font-size-beauty-cache-file)))
    (setq font-size-beauty--cache-loaded-file font-size-beauty-cache-file)
    (when (file-readable-p font-size-beauty-cache-file)
      (ignore-errors
        (let ((data (with-temp-buffer
                      (let ((coding-system-for-read 'utf-8-unix))
                        (insert-file-contents font-size-beauty-cache-file))
                      (goto-char (point-min))
                      (let ((read-circle nil))
                        (read (current-buffer))))))
          (when (and (listp data)
                     (eql (plist-get data :version)
                          font-size-beauty--cache-version)
                     (equal (plist-get data :emacs) emacs-version)
                     (eq (plist-get data :system) system-type)
                     (eq (plist-get data :window-system) (window-system)))
            (dolist (pair (plist-get data :entries))
              (when (and (font-size-beauty--cache-entry-p pair)
                         (eq (gethash (car pair) font-size-beauty--cache
                                      'font-size-beauty--miss)
                             'font-size-beauty--miss))
                (puthash (car pair) (cdr pair) font-size-beauty--cache)))))))))

(defun font-size-beauty--save-disk-cache ()
  "Save persistent entries of `font-size-beauty--cache' when modified.
Does nothing if `font-size-beauty-cache-file' is nil or unchanged.
Beyond `font-size-beauty--max-disk-cache-entries' the oldest entries are
left out, or the measurements of this session would never be saved."
  (when (and font-size-beauty--cache-dirty
             (stringp font-size-beauty-cache-file)
             (not (string-empty-p font-size-beauty-cache-file)))
    (setq font-size-beauty--cache-dirty nil)
    (let (entries)
      (maphash (lambda (k v)
                 (when (memq (car-safe k)
                             font-size-beauty--persistent-cache-keys)
                   (push (cons k v) entries)))
               font-size-beauty--cache)
      ;; `maphash' goes from the oldest to the newest; the file keeps that
      ;; order, so that the next session can tell them apart too.
      (setq entries (nreverse
                     (take font-size-beauty--max-disk-cache-entries entries)))
      (ignore-errors
        (let* ((file (expand-file-name font-size-beauty-cache-file))
               (dir (file-name-directory file))
               (tmp (make-temp-name (concat file ".tmp-")))
               (payload (list :version font-size-beauty--cache-version
                              :emacs emacs-version
                              :system system-type
                              :window-system (window-system)
                              :entries entries)))
          (when dir
            (make-directory dir t))
          (let ((coding-system-for-write 'utf-8-unix)
                (print-level nil)
                (print-length nil)
                (print-circle nil)
                (renamed nil))
            (unwind-protect
                (progn
                  (with-temp-file tmp
                    (insert ";; font-size-beauty persistent cache -- do not edit.\n")
                    (prin1 payload (current-buffer))
                    (insert "\n"))
                  (rename-file tmp file t)
                  (setq renamed t))
              (when (and (not renamed) (file-exists-p tmp))
                (ignore-errors (delete-file tmp))))))))))

(defun font-size-beauty--delete-disk-cache ()
  "Delete `font-size-beauty-cache-file' if it exists and reset cache flags."
  (setq font-size-beauty--cache-loaded-file nil
        font-size-beauty--cache-dirty nil)
  (when (and (stringp font-size-beauty-cache-file)
             (not (string-empty-p font-size-beauty-cache-file))
             (file-exists-p font-size-beauty-cache-file))
    (ignore-errors (delete-file font-size-beauty-cache-file))))

;;; The scale and the height

(defun font-size-beauty--monitor-key (frame)
  "Return a value identifying the monitor of FRAME."
  (let ((attrs (frame-monitor-attributes frame)))
    (list (cdr (assq 'geometry attrs)) (cdr (assq 'mm-size attrs)))))

(defun font-size-beauty--resolution (frame)
  "Return the resolution of Emacs on FRAME in DPI, or nil.
Emacs turns a size in points into pixels with a resolution that the
window system gives it: `Xft.dpi' on X, the DPI of the system or of the
monitor on Windows, the setting of GTK on Wayland.  A font opened at 100
points is 100 times this resolution over 72 pixels tall, which gives it
with an error of less than 1%.  The families tried are the one of the
default face and generic ones; a rescale ratio would change the size,
so none is in effect while the font is opened."
  (let* ((family (face-attribute 'default :family frame))
         ;; A hyphen in the family needs no escape: "Unifont-JP-100"
         ;; opens Unifont-JP at 100 points, and "Unifont\-JP-100" opens
         ;; nothing.  A colon or a comma would start other fields.
         (names (append
                 (and (stringp family)
                      (not (string-match-p "[:,]" family))
                      (list (concat family "-100")))
                 '("monospace-100" "sans-100" "Courier New-100")))
         (size (cl-some
                (lambda (name)
                  (let ((info (ignore-errors
                                (let ((face-font-rescale-alist nil))
                                  (font-info name frame)))))
                    (and (vectorp info) (numberp (aref info 2))
                         (> (aref info 2) 1) (aref info 2))))
                names)))
    (and size (/ (* 72.0 size) 100))))

(defun font-size-beauty--for-monitor (value frame)
  "Return the member of VALUE for the monitor of FRAME.
VALUE is nil, a number, or an alist of (MONITOR . NUMBER) in which MONITOR
is a monitor name or t for the other monitors.  A number and nil are
returned as they are."
  (if (consp value)
      (let ((name (cdr (assq 'name (frame-monitor-attributes frame)))))
        (or (and (stringp name) (cdr (assoc name value)))
            (cdr (assq t value))))
    value))

(defun font-size-beauty--valid-by-monitor-p (value)
  "Return non-nil if VALUE is nil, a positive number or a valid alist.
The alist holds (MONITOR . NUMBER), MONITOR being a string or t."
  (or (null value)
      (and (numberp value) (> value 0))
      (and (consp value)
           (cl-every (lambda (entry)
                       (and (consp entry)
                            (or (stringp (car entry)) (eq (car entry) t))
                            (numberp (cdr entry)) (> (cdr entry) 0)))
                     value))))

(defun font-size-beauty--scale-override (frame)
  "Return the scale that `font-size-beauty-scale' gives FRAME, or nil."
  (font-size-beauty--for-monitor font-size-beauty-scale frame))

(defun font-size-beauty--scale (frame)
  "Return the pixels that Emacs draws for one logical pixel on FRAME.
This is the scale of the desktop: 1.0 at 100%, 1.5 at 150%.  The value
of `font-size-beauty-scale' wins.  Otherwise it is the resolution of
Emacs over 96, rounded to 0.05; on macOS it is 1.0, because Emacs counts
logical pixels there and the resolution is 72 by convention.  It is 1.0
too when the resolution cannot be measured."
  (or (font-size-beauty--scale-override frame)
      (if (eq (window-system frame) 'ns)
          1.0
        (let ((resolution (font-size-beauty--resolution frame)))
          (if resolution
              (max 0.5 (/ (round (* 20 (/ resolution 96.0))) 20.0))
            1.0)))))

(defun font-size-beauty--frame-base-height (frame)
  "Return the height that FRAME has without this library.
It is the height FRAME had when this library first saw it.  The current
height becomes the new base when the font size of FRAME differs from the
one this library set last (a theme, `set-frame-font' or Emacs itself
changed it), or when the height declared for all frames changed.  The
size is compared, not the height: Emacs can rewrite the height of a
frame from its font without a change of size, and a height raised by
this library must not be taken for the base.  When only the declared
height changed, the declared height is the new base, since the height
of the frame is then still the one this library set."
  (let* ((base (frame-parameter frame 'font-size-beauty-base-height))
         (declared (face-attribute 'default :height t))
         (same-size (eql (frame-parameter frame 'font-size-beauty-applied-size)
                         (font-size-beauty--default-pixel-size)))
         (same-declared (equal declared
                               (frame-parameter
                                frame 'font-size-beauty-base-declared))))
    (if (and base same-size same-declared)
        base
      (let ((new (if (and base same-size (integerp declared))
                     declared
                   (face-attribute 'default :height frame))))
        (set-frame-parameter frame 'font-size-beauty-base-height new)
        (set-frame-parameter frame 'font-size-beauty-base-declared declared)
        new))))

(defun font-size-beauty--height-cache-key (frame pixels)
  "Return the persistent cache key for the default height of FRAME at PIXELS."
  (list 'height
        (face-attribute 'default :family frame)
        (face-attribute 'default :weight frame)
        pixels
        (font-size-beauty--monitor-key frame)))

(defun font-size-beauty--set-pixel-size (frame pixels)
  "Set the height of the default face of FRAME so that it is PIXELS tall.
FRAME must be the selected frame.  Return the height.  The pixel size
that Emacs draws for a height depends on the system and the monitor, so
the height is searched: from an estimate, in steps of 1/10 point.  The
size grows with the height, so the search stops at the first height that
gives PIXELS, or at the closest size around it.  The result is kept in
the frame and in `font-size-beauty--cache' for the next run."
  (let* ((cache (frame-parameter frame 'font-size-beauty-height-cache))
         (disk-key (font-size-beauty--height-cache-key frame pixels))
         (disk-height (gethash disk-key font-size-beauty--cache))
         (current (face-attribute 'default :height frame))
         (current-pixels (font-size-beauty--default-pixel-size))
         (per-tenth (if (and (integerp current) (> current 0)
                             current-pixels (> current-pixels 0))
                        (/ (float current-pixels) current)
                      0.1))
         (height (cond
                  ((and cache (equal (car cache) pixels))
                   (cdr cache))
                  ((and (integerp disk-height) (>= disk-height 10))
                   disk-height)
                  (t (max 10 (round (/ pixels per-tenth))))))
         (seen nil)
         (best nil)
         (done nil)
         (steps 0))
    (while (and (not done) (< steps 80))
      (set-face-attribute 'default frame :height height)
      (let ((got (font-size-beauty--default-pixel-size)))
        (setq steps (1+ steps))
        (when (or (null best)
                  (and got
                       (or (null (cdr best))
                           (< (abs (- got pixels)) (abs (- (cdr best) pixels)))
                           (and (= (abs (- got pixels))
                                   (abs (- (cdr best) pixels)))
                                (> got (cdr best))))))
          (setq best (cons height got)))
        (push height seen)
        (cond
         ((or (null got) (= got pixels)) (setq done t))
         (t (let ((next (if (< got pixels)
                            (max (1+ height)
                                 (round (+ height (/ (- pixels got)
                                                     per-tenth))))
                          (max 10
                               (min (1- height)
                                    (round (- height (/ (- got pixels)
                                                        per-tenth))))))))
              ;; Once the target lies between two heights already tried,
              ;; step by one.
              (when (memq next seen)
                (setq next (if (< got pixels)
                               (1+ height)
                             (max 10 (1- height)))))
              (if (memq next seen)
                  (setq done t)
                (setq height next)))))))
    (unless (equal height (car best))
      (set-face-attribute 'default frame :height (car best)))
    (font-size-beauty--mark-ns-face-dirty frame)
    (set-frame-parameter frame 'font-size-beauty-height-cache
                         (cons pixels (car best)))
    (when (and (integerp (car best)) (cdr best))
      (font-size-beauty--cache-put disk-key (car best)))
    (car best)))

(defun font-size-beauty--pixels-per-inch (frame)
  "Return the pixels of Emacs in one inch on the monitor of FRAME, or nil.
The `geometry' of a monitor is counted in the pixels of Emacs on every
system (the logical pixels on macOS, the pixels of the desktop scale on
Windows and X), and `mm-size' is its physical size, so the diagonal of
the one over the diagonal of the other, times 25.4, needs no scale.  The
value is nil when either is missing or the result is outside 50 to 400."
  (let* ((attrs (frame-monitor-attributes frame))
         (geometry (cdr (assq 'geometry attrs)))
         (mm (cdr (assq 'mm-size attrs)))
         (width (and (consp geometry) (nth 2 geometry)))
         (height (and (consp geometry) (nth 3 geometry)))
         (mm-width (and (consp mm) (car mm)))
         (mm-height (and (consp mm)
                         (if (consp (cdr mm)) (cadr mm) (cdr mm)))))
    (when (and (numberp width) (numberp height)
               (numberp mm-width) (numberp mm-height)
               (> width 0) (> height 0) (> mm-width 0) (> mm-height 0))
      (let ((density (* 25.4 (/ (sqrt (+ (* 1.0 width width)
                                         (* 1.0 height height)))
                                (sqrt (+ (* 1.0 mm-width mm-width)
                                         (* 1.0 mm-height mm-height)))))))
        (and (<= 50 density 400) density)))))

(defun font-size-beauty--min-pixels (frame)
  "Return the smallest pixel size of the text on FRAME, or nil.
It is the limit of `font-size-beauty-min-physical-size' on the monitor of
FRAME in millimeters times the pixels per inch over 25.4, rounded with
a half going up.  Nil when there is no limit or the monitor reports no
usable size."
  (let ((millimeters (font-size-beauty--for-monitor
                      font-size-beauty-min-physical-size frame))
        (density (and font-size-beauty-min-physical-size
                      (font-size-beauty--pixels-per-inch frame))))
    (when (and (numberp millimeters) density)
      (font-size-beauty--round-half-up (/ (* millimeters density) 25.4)))))

;; How the pixels of the text are decided.  Each step has its own function:
;;
;;   --size-pixels    `font-size-beauty-size': SIZE * SCALE (nil without it)
;;   --target-pixels  --size-pixels, raised to the lower limit
;;
;; Without `font-size-beauty-size' the height is kept.

(defun font-size-beauty--round-half-up (number)
  "Round NUMBER to an integer, a half going up.
`round' goes to the even number: 22.5 would be 22, not 23."
  (floor (+ number 0.5)))

(defun font-size-beauty--size-pixels (frame)
  "Return the pixels for `font-size-beauty-size' on FRAME, or nil.
The size is in logical pixels, so it is multiplied by the scale of the
desktop."
  (when font-size-beauty-size
    (font-size-beauty--round-half-up
     (* font-size-beauty-size (font-size-beauty--scale frame)))))

(defun font-size-beauty--target-pixels (frame)
  "Return the pixel size that the text of FRAME should have, or nil.
It is the pixels that `font-size-beauty-size' asks for, and at least the
lower limit.  Without a size the height is left as it is, and only the
lower limit applies."
  (let ((minimum (font-size-beauty--min-pixels frame))
        (pixels (font-size-beauty--size-pixels frame)))
    (if pixels
        (max pixels (or minimum 1))
      minimum)))

(defun font-size-beauty--set-height (frame)
  "Set the default face height of FRAME and return it.
FRAME must be the selected frame.  With `font-size-beauty-size', the
height is the one that gives exactly `font-size-beauty--target-pixels'.
Without it the height that the frame
has without this library is kept
\(see `font-size-beauty--frame-base-height'), and raised only if the
lower limit asks for it."
  (let* ((target (font-size-beauty--target-pixels frame))
         ;; The base is looked at first: it remembers the original height.
         (base (font-size-beauty--frame-base-height frame))
         height)
    (if font-size-beauty-size
        (setq height (font-size-beauty--set-pixel-size frame target))
      ;; The base, not the height declared for all frames: it follows
      ;; `set-frame-font' and the other changes of this frame alone.
      (setq height base)
      ;; The height is set even when it equals the base: an explicit
      ;; height makes sure that a rescale ratio takes effect.
      (set-face-attribute 'default frame :height height)
      (font-size-beauty--mark-ns-face-dirty frame)
      (let ((current (font-size-beauty--default-pixel-size)))
        (when (and target current (< current target))
          (setq height (font-size-beauty--set-pixel-size frame target)))))
    (set-frame-parameter frame 'font-size-beauty-applied-size
                         (font-size-beauty--default-pixel-size))
    height))

;;; Setting the fonts

(defconst font-size-beauty--japanese-targets
  '(kana han cjk-misc katakana-jisx0201)
  "Scripts and charsets set as a whole for the `japanese' role.
The letters and symbols of the JIS charsets are set too, except those of
`font-size-beauty--narrow-letters'.  The font of the whole range above
#x80 is not replaced, so the fonts you set for symbols or icons are
kept.")

(defun font-size-beauty--japanese-other-chars ()
  "Return the characters of the JIS charsets that no script target covers.
Those are the letters and symbols of `japanese-jisx0208' and
`japanese-jisx0212'.  The list is kept until the cache is cleared."
  (or (gethash 'japanese-other-chars font-size-beauty--cache)
      (let (chars)
        (dolist (charset '(japanese-jisx0208 japanese-jisx0212))
          (map-charset-chars
           (lambda (range _arg)
             (let ((char (car range)))
               ;; Slots of the charset without a Unicode character come
               ;; after #x10ffff.
               (while (<= char (min (cdr range) #x10ffff))
                 (unless (memq (aref char-script-table char)
                               font-size-beauty--japanese-targets)
                   (push char chars))
                 (setq char (1+ char)))))
           charset))
        (puthash 'japanese-other-chars (delete-dups chars)
                 font-size-beauty--cache))))

(defun font-size-beauty--narrow-letters ()
  "Return the letters that the `japanese' role must leave alone, as ranges.
The JIS charsets hold Greek and Cyrillic letters and signs of Latin-1,
and a Japanese font draws them two cells wide.  That is right only
where they count as two columns: in a Japanese, Chinese or Korean
language environment.  The width table of `font-size-beauty-wide-width'
does not count: that option sets its characters in the fontset of the
frame."
  (let ((char-width-table
         (if (and font-size-beauty--width-table
                  (eq char-width-table font-size-beauty--width-table))
             (char-table-parent char-width-table)
           char-width-table)))
    (font-size-beauty--ranges
     (cl-remove-if-not
      (lambda (char)
        (and (font-size-beauty--letter-p char)
             (eql (char-width char) 1)))
      (font-size-beauty--japanese-other-chars)))))

(defun font-size-beauty--letter-p (char)
  "Return non-nil if CHAR is of a script that one-cell fonts have too."
  (memq (aref char-script-table char) '(latin greek cyrillic)))

(defun font-size-beauty--set-japanese (spec letters)
  "Set the fontset targets of the `japanese' role to SPEC.
LETTERS are the ranges to leave out.  Those of them that the role had
until now get their former font back, in front of the role: an entry
of a fontset cannot be removed."
  (cl-flet ((left-out-p (char)
              (cl-some (lambda (range) (<= (car range) char (cdr range)))
                       letters)))
    (let ((chars (cl-remove-if #'left-out-p
                               (font-size-beauty--japanese-other-chars)))
          (info (fontset-info t))
          kept)
      (dolist (entry font-size-beauty--given-letters)
        (if (left-out-p (car entry))
            (set-fontset-font t (car entry) (font-spec :name (cdr entry))
                              nil 'prepend)
          (push entry kept)))
      (dolist (char chars)
        (when (and (font-size-beauty--letter-p char) (not (assq char kept)))
          (push (cons char (or (caar (aref info char))
                               "-*-*-*-*-*-*-*-*-*-*-*-*-iso10646-1"))
                kept)))
      (setq font-size-beauty--given-letters kept)
      (dolist (target (append font-size-beauty--japanese-targets
                              (font-size-beauty--ranges chars)))
        (set-fontset-font t target spec nil 'prepend)))))

(defconst font-size-beauty--japanese-ranges
  '((#x2e80 . #x2fdf) (#x3000 . #x30ff) (#x31f0 . #x31ff)
    (#x3200 . #x33ff) (#x3400 . #x4dbf) (#x4e00 . #x9fff)
    (#xf900 . #xfaff) (#xff00 . #xffef) (#x20000 . #x3134f))
  "Character ranges that the `japanese' role takes over if it must.
CJK radicals and symbols, kana, enclosed and compatibility forms, the
ideographs of all planes, and the full-width forms.")

(defconst font-size-beauty--japanese-probes '(?あ ?亜)
  "Characters that tell whether the `japanese' role is in effect.")

(defconst font-size-beauty--no-font
  (font-spec :family "font-size-beauty-none")
  "A font that does not exist, for the fontset of a frame.
Emacs goes on from it to the default fontset.")

(defun font-size-beauty--font-at (string)
  "Return the font that draws the first character of STRING.
The selected window decides.  All calls of `font-at' with a string go
through here.

`font-at' with a string ends Emacs (29.3 and 31.1 tested) with a
segmentation fault when the default face of the selected frame is not
realized.  That happens when more than 10 fonts are open: then
`set-fontset-font' and `clear-face-cache' free the realized faces of
every frame, and the next redisplay realizes them again.  `face-font'
realizes the default face of the frame at once, without a redisplay,
and costs less than a microsecond when it is realized already.  When
the face cannot be realized (`face-font' returns nil), `font-at' is not
called, and the value is nil.

On the NS port (macOS), pending face-cache invalidations from
`set-face-attribute', `set-fontset-font', or `clear-composition-cache'
can also crash `font-at' in `face_for_font' or `font_find_for_lface'
before a redisplay settles them.  `font-size-beauty--settle-ns-faces'
runs one forced redisplay when `font-size-beauty--ns-face-dirty' is set.

The diagnostics library has its own copy of this function, because it
runs without this library."
  (and (font-size-beauty--settle-ns-faces)
       (or (not (display-graphic-p))
           (face-font 'default))
       (font-at 0 nil string)))

(defun font-size-beauty--drawn-with (family chars)
  "Return the members of CHARS that the selected frame draws with FAMILY.
The font that draws a character is the one `font-at' returns, which is
what the display uses.  A family that does not exist draws nothing.
This also tells whether a font has a glyph without opening the font in
Lisp: a character assigned to a font that lacks it is drawn with
another font."
  (let* ((entity (find-font (font-spec :family family)))
         (wanted (and entity (font-get entity :family))))
    (and wanted
         (cl-remove-if-not
          (lambda (c)
            (let ((font (font-size-beauty--font-at (string c))))
              ;; The names are compared as strings: on Windows the entity
              ;; and the opened font of a family with a localized name
              ;; (MS Gothic) hold two symbols of the same name, which
              ;; `equal' tells apart.
              (and font (string= (font-get font :family) wanted))))
          chars))))

(defun font-size-beauty--draws-p (family chars)
  "Return non-nil if the selected frame draws all CHARS with FAMILY."
  (let ((drawn (font-size-beauty--drawn-with family chars)))
    (and drawn (= (length drawn) (length chars)))))

(defun font-size-beauty--take-over-japanese (family)
  "Make sure that the selected frame draws the CJK ranges with FAMILY.
Added entries can lose to an entry that the system keeps in front of
them (on Windows, the one for the registry of JIS X 0208).  So when the
probe characters are not drawn with FAMILY, the ranges are set outright
in the default fontset and in the fontset of the frame, which comes
first.  This is done on each adjustment, after the height is set,
because Emacs makes a new fontset for a frame when the font of the
frame changes."
  (unless (font-size-beauty--draws-p family font-size-beauty--japanese-probes)
    (let ((spec (font-size-beauty--role-spec 'japanese family)))
      (dolist (range font-size-beauty--japanese-ranges)
        (set-fontset-font t range spec)
        (set-fontset-font nil range spec))
      (font-size-beauty--mark-ns-face-dirty t)
      (font-size-beauty--refresh)))
  (font-size-beauty--take-over-weight 'japanese family
                                      font-size-beauty--japanese-probes
                                      font-size-beauty--japanese-ranges))

(defun font-size-beauty--take-over-weight (role family chars ranges)
  "Make sure that the selected frame draws CHARS with the weight of ROLE.
FAMILY draws them already.  After the language environment is set, Emacs
moves the entries that match the font of the default face to the front.
An entry of the same family with another weight loses to them then, so
it is made the only one of RANGES in the default fontset, and the
fontset of the frame gets out of its way."
  (let* ((weight (font-size-beauty--spec-weight role family))
         ;; On Windows Emacs also finds a font of a near weight, so the
         ;; font found tells which weight to expect.
         (wanted (and weight
                      (font-get (find-font (font-spec :family family
                                                      :weight weight))
                                :weight))))
    (when (and weight
               (cl-notevery
                (lambda (char)
                  (let ((font (font-size-beauty--font-at (string char))))
                    (or (null font)
                        (font-size-beauty--weight-equal-p
                         wanted (font-get font :weight)))))
                chars))
      (dolist (range ranges)
        (set-fontset-font t range (font-spec :family family :weight weight))
        (set-fontset-font nil range font-size-beauty--no-font))
      (font-size-beauty--mark-ns-face-dirty t)
      (font-size-beauty--refresh))))

(defun font-size-beauty--script-ranges (script)
  "Return the character ranges of SCRIPT as a list of (FROM . TO)."
  (let ((key (list 'script-ranges script)))
    (or (gethash key font-size-beauty--cache)
        (let (ranges)
          ;; ASCII is left out: the default face draws it, and a range
          ;; set in the fontset would replace the font of the face.
          (map-char-table
           (lambda (key value)
             (when (eq value script)
               (let ((from (max #x80 (if (consp key) (car key) key)))
                     (to (if (consp key) (cdr key) key)))
                 (when (<= from to)
                   (push (cons from to) ranges)))))
           char-script-table)
          (puthash key (nreverse ranges) font-size-beauty--cache)))))

(defun font-size-beauty--take-over-script (script family)
  "Make sure that the selected frame draws SCRIPT with FAMILY.
The check and the remedy are those of `font-size-beauty--take-over-japanese',
for the representative character of SCRIPT and the ranges of SCRIPT."
  (let* ((chars (cdr (assq script script-representative-chars)))
         ;; A vector lists characters of which any one will do.
         (char (if (vectorp chars)
                   (and (> (length chars) 0) (aref chars 0))
                 (car-safe chars))))
    ;; An ASCII character (`latin') is drawn with the default face: the
    ;; role `ascii' decides it.
    (when (and (characterp char) (>= char #x80))
      (unless (font-size-beauty--draws-p family (list char))
        (let ((spec (font-size-beauty--role-spec script family)))
          (dolist (range (font-size-beauty--script-ranges script))
            (set-fontset-font t range spec)
            (set-fontset-font nil range spec))
          (font-size-beauty--mark-ns-face-dirty t)
          (font-size-beauty--refresh)))
      (font-size-beauty--take-over-weight
       script family (list char) (font-size-beauty--script-ranges script)))))

(defun font-size-beauty--families (role)
  "Return the list of the families that `font-size-beauty-fonts' gives ROLE."
  (let ((value (cdr (assq role font-size-beauty-fonts))))
    (if (stringp value) (list value) value)))

(defun font-size-beauty--first-family (role)
  "Return the first family of ROLE that exists on the selected frame, or nil."
  (cl-find-if (lambda (family) (find-font (font-spec :family family)))
              (font-size-beauty--families role)))

(defun font-size-beauty--original-weight ()
  "Return the weight that the default face of the selected frame had.
That is the weight before this library set the weight of `ascii'.  The
weight for new frames is often `unspecified', and the font of the frame
decides then, so `regular' stands for it."
  (let ((weight (cond
                 ((frame-parameter nil 'font-size-beauty-saved-weight))
                 ((eq font-size-beauty--saved-weight 'unset)
                  (face-attribute 'default :weight))
                 (t font-size-beauty--saved-weight))))
    (if (eq weight 'unspecified) 'regular weight)))

(defun font-size-beauty-dark-p (&optional frame)
  "Return non-nil if the text of FRAME is lighter than its background.
That is the case of a dark theme.  The default face of FRAME (default:
the selected frame) is looked at: the background must be darker than
the foreground.  The value is nil on a terminal and when a color is
not known."
  (let ((background (face-background 'default frame))
        (foreground (face-foreground 'default frame)))
    (cl-flet ((brightness (color)
                (let ((values (and (stringp color)
                                   (not (string-prefix-p "unspecified" color))
                                   (color-values color frame))))
                  (and values
                       (+ (* 0.299 (nth 0 values))
                          (* 0.587 (nth 1 values))
                          (* 0.114 (nth 2 values)))))))
      (let ((dark (brightness background))
            (light (brightness foreground)))
        (and dark light (< dark light))))))

(defun font-size-beauty--weight-equal-p (a b)
  "Return non-nil if weights A and B mean the same weight.
Emacs normalizes `normal' to `regular' when realizing a face."
  (eq (if (eq a 'normal) 'regular a)
      (if (eq b 'normal) 'regular b)))

(defun font-size-beauty--weight-value (value)
  "Return the weight that VALUE of `font-size-beauty-weight' stands for.
VALUE is a weight, or a function that returns one or nil."
  (cond
   ((null value) nil)
   ((font-size-beauty--weight-p value) value)
   ((functionp value)
    (let ((weight (funcall value)))
      (unless (or (null weight) (font-size-beauty--weight-p weight))
        (user-error (concat "Invalid weight from a function of "
                            "`font-size-beauty-weight': %S")
                    weight))
      weight))))

(defun font-size-beauty--weight-of (role family)
  "Return the weight that `font-size-beauty-weight' gives FAMILY of ROLE.
The name of the family comes before the role.  The value is nil when
neither is in the list, or when the function of the entry gives none."
  (font-size-beauty--weight-value
   (or (cl-loop for (key . weight) in font-size-beauty-weight
                when (and (stringp key) (equal key family))
                return weight)
       (cdr (assq role font-size-beauty-weight)))))

(defun font-size-beauty--spec-weight (role family)
  "Return the weight to pin the fonts of ROLE with FAMILY to, or nil.
It is the weight that `font-size-beauty-weight' gives ROLE or, when
the role is not in the list, the weight that the default face had before
this library set one, so that the weight of `ascii' does not reach it.
It is nil when no weight is set, and when FAMILY has no font of the
weight: a fontset entry with a weight that FAMILY lacks would match no
font at all, and the glyphs would go to another family."
  (when font-size-beauty-weight
    (let ((weight (or (font-size-beauty--weight-of role family)
                      (font-size-beauty--original-weight))))
      (and weight
           (find-font (font-spec :family family :weight weight))
           weight))))

(defun font-size-beauty--role-spec (role family &optional weight)
  "Return the font spec for FAMILY of ROLE, with WEIGHT or its option weight."
  (let ((resolved (or weight (font-size-beauty--spec-weight role family))))
    (if resolved
        (font-spec :family family :weight resolved)
      (font-spec :family family))))

(defun font-size-beauty--set-role (role family)
  "Set the fonts of ROLE to FAMILY, unless that is already done.
The fontsets are set for all frames (the default fontset), which also
covers the frames made later.  Setting the same family again would add
the same entry to the fontset once more, so what was set is remembered.  The
family of the default face is looked at instead: a theme or a call of
`set-face-attribute' can change it behind this library."
  (let ((weight nil)
        ;; They change with the language environment.
        (letters (and (eq role 'japanese)
                      (font-size-beauty--narrow-letters))))
    (if (eq role 'ascii)
        (let ((frame (selected-frame)))
          (unless (equal family (face-attribute 'default :family t))
            (when (eq font-size-beauty--saved-family 'unset)
              ;; The family for new frames is often `unspecified' (then
              ;; the font of the frame decides), so each frame keeps its
              ;; own family too, before the call below changes them all.
              (setq font-size-beauty--saved-family
                    (face-attribute 'default :family t))
              (dolist (each (frame-list))
                (when (font-size-beauty--adjusted-frame-p each)
                  (set-frame-parameter
                   each 'font-size-beauty-saved-family
                   (face-attribute 'default :family each)))))
            ;; Set only for new frames; each adjusted frame is updated
            ;; individually so child frames keep their own family.
            (set-face-attribute 'default t :family family)
            (font-size-beauty--mark-ns-face-dirty t))
          ;; A theme can give the frame a family of its own.
          (unless (equal family (face-attribute 'default :family frame))
            (set-face-attribute 'default frame :family family)
            (font-size-beauty--mark-ns-face-dirty frame)))
      (setq weight (font-size-beauty--spec-weight role family))
      (unless (and (equal family
                          (cdr (assq role font-size-beauty--applied-fonts)))
                   (equal weight
                          (cdr (assq role font-size-beauty--applied-weights)))
                   (or (not (eq role 'japanese))
                       (equal letters font-size-beauty--applied-letters)))
        (let ((spec (if weight
                        (font-spec :family family :weight weight)
                      (font-spec :family family))))
          (if (eq role 'japanese)
              (progn
                (font-size-beauty--set-japanese spec letters)
                (setq font-size-beauty--applied-letters letters))
            ;; `emoji' and the scripts are targets of `set-fontset-font'.
            (set-fontset-font t role spec nil 'prepend))
          ;; The fonts that frames have already realized from the old
          ;; entries must not be measured.
          (font-size-beauty--mark-ns-face-dirty t)
          (font-size-beauty--refresh))))
    (setf (alist-get role font-size-beauty--applied-fonts) family)
    (setf (alist-get role font-size-beauty--applied-weights) weight)))

(defun font-size-beauty--ascii-family (frame)
  "Return the family that draws ASCII on FRAME, as `ascii' of the options.
That is the first family of `ascii' in `font-size-beauty-fonts' that
exists or, without one, the family of the default face of FRAME."
  (or (and (assq 'ascii font-size-beauty-fonts)
           (font-size-beauty--first-family 'ascii))
      (face-attribute 'default :family frame)))

(defvar font-size-beauty--weight-trace nil
  "The weight of the default face after the steps of the last adjustment.
A list of (STEP . WEIGHT), the latest first.  It tells which step gave the
weight back to the font that is drawn, when the weight does not stay.")

(defun font-size-beauty--trace-weight (step frame)
  "Remember the weight of the default face of FRAME after STEP."
  (push (cons step (face-attribute 'default :weight frame))
        font-size-beauty--weight-trace)
  nil)

(defun font-size-beauty--weight-lost-p (frame)
  "Return non-nil if the weight asked for did not stay on FRAME.
That is when the face of FRAME has another weight than the one asked for
and the family has a font of it.  A family without one gives the nearest
font, or none: its weight is not lost.  It is counted for the frame, so
that three failures in a row are given up, with a message."
  (let* ((family (font-size-beauty--ascii-family frame))
         (weight (font-size-beauty--weight-of 'ascii family))
         (retries (or (frame-parameter frame 'font-size-beauty-weight-retries)
                      0)))
    (cond
     ((or (null weight)
          (font-size-beauty--weight-equal-p
           weight (face-attribute 'default :weight frame))
          ;; On Windows `find-font' returns the nearest weight of a family
          ;; that lacks the one asked for, and that is what the face has.
          (let ((found (find-font (font-spec :family family :weight weight)
                                  frame)))
            (or (null found)
                (font-size-beauty--weight-equal-p
                 (font-get found :weight)
                 (face-attribute 'default :weight frame)))))
      (set-frame-parameter frame 'font-size-beauty-weight-retries 0)
      nil)
     ((< retries 2)
      (set-frame-parameter frame 'font-size-beauty-weight-retries
                           (1+ retries))
      t)
     (t
      (when (= retries 2)
        (set-frame-parameter frame 'font-size-beauty-weight-retries 3)
        (message "font-size-beauty: the weight %s does not stay (now %s)"
                 weight (face-attribute 'default :weight frame)))
      nil))))

(defun font-size-beauty--apply-weight ()
  "Set the weight of the default face on the selected frame.
That is the weight that `font-size-beauty-weight' gives the font of
`ascii', by the name of its family or by the role.  Without it nothing is
changed, and a weight set earlier is given back."
  (let* ((frame (selected-frame))
         (family (font-size-beauty--ascii-family frame))
         (weight (font-size-beauty--weight-of 'ascii family)))
    (cond
     (weight
      (unless (font-size-beauty--weight-equal-p
               weight (face-attribute 'default :weight t))
        (when (eq font-size-beauty--saved-weight 'unset)
          ;; Each frame keeps its own weight too, before the call below
          ;; changes them all.
          (setq font-size-beauty--saved-weight
                (face-attribute 'default :weight t))
          (dolist (each (frame-list))
            (when (font-size-beauty--adjusted-frame-p each)
              (set-frame-parameter
               each 'font-size-beauty-saved-weight
               (face-attribute 'default :weight each)))))
        (set-face-attribute 'default t :weight weight)
        (font-size-beauty--mark-ns-face-dirty t))
      ;; A theme can give the frame a weight of its own.  When the family
      ;; has no font of the weight, Emacs gives the face the weight of
      ;; the font it found, and the weight is set again each time; that
      ;; changes no font.
      (unless (font-size-beauty--weight-equal-p
               weight (face-attribute 'default :weight frame))
        (set-face-attribute 'default frame :weight weight)
        (font-size-beauty--mark-ns-face-dirty frame)))
     ((not (eq font-size-beauty--saved-weight 'unset))
      (font-size-beauty--restore-weight)))))

(defun font-size-beauty--restore-weight ()
  "Give the default face the weight it had before this library set it."
  (unless (eq font-size-beauty--saved-weight 'unset)
    (let ((fallback (or (cl-some (lambda (frame)
                                   (frame-parameter
                                    frame 'font-size-beauty-saved-weight))
                                 (frame-list))
                        'regular)))
      (set-face-attribute 'default t :weight font-size-beauty--saved-weight)
      (font-size-beauty--mark-ns-face-dirty t)
      (dolist (frame (frame-list))
        (when (font-size-beauty--adjusted-frame-p frame)
          ;; A frame made while the weight was set has none of its own.  It
          ;; gets the one for new frames, or that of an older frame: Emacs
          ;; takes an unspecified weight from the font, which is ours.
          (set-face-attribute
           'default frame :weight
           (or (frame-parameter frame 'font-size-beauty-saved-weight)
               (and (not (eq font-size-beauty--saved-weight 'unspecified))
                    font-size-beauty--saved-weight)
               fallback))
          (font-size-beauty--mark-ns-face-dirty frame))
        (set-frame-parameter frame 'font-size-beauty-saved-weight nil))))
  (setq font-size-beauty--saved-weight 'unset))

(defun font-size-beauty--apply-fonts ()
  "Set the fonts that `font-size-beauty-fonts' names, on the selected frame.
Return the families used, as ((ROLE . FAMILY)).  A role with no family
that exists is left alone."
  (font-size-beauty--apply-weight)
  (unless (font-size-beauty--first-family 'ascii)
    (font-size-beauty--restore-family))
  (let (used)
    (dolist (role (append '(ascii japanese emoji)
                          (cl-remove-if (lambda (role)
                                          (memq role '(ascii japanese emoji)))
                                        (mapcar #'car font-size-beauty-fonts))))
      (let ((family (and (assq role font-size-beauty-fonts)
                         (font-size-beauty--first-family role))))
        (when family
          (font-size-beauty--set-role role family)
          (push (cons role family) used))))
    (nreverse used)))

(defun font-size-beauty--restore-family ()
  "Give the default face the family it had before this library set it."
  (unless (eq font-size-beauty--saved-family 'unset)
    (let ((fallback (cl-some (lambda (frame)
                               (frame-parameter
                                frame 'font-size-beauty-saved-family))
                             (frame-list))))
      ;; New frames get the saved family, `unspecified' included.
      (set-face-attribute 'default t :family font-size-beauty--saved-family)
      (font-size-beauty--mark-ns-face-dirty t)
      (dolist (frame (frame-list))
        (when (font-size-beauty--adjusted-frame-p frame)
          ;; A frame made while the family was set had none of its own;
          ;; it gets the one for new frames, or that of an older frame.
          (let ((family (or (frame-parameter
                             frame 'font-size-beauty-saved-family)
                            (and (stringp font-size-beauty--saved-family)
                                 font-size-beauty--saved-family)
                            fallback)))
            (when (stringp family)
              (set-face-attribute 'default frame :family family)
              (font-size-beauty--mark-ns-face-dirty frame))))
        (set-frame-parameter frame 'font-size-beauty-saved-family nil))))
  (setq font-size-beauty--saved-family 'unset))

;;; Fonts

(defun font-size-beauty--refresh ()
  "Make Emacs open the fonts again with the current rescale ratios.
Changing the fontset of the selected frame makes Emacs drop the fonts
it realized from it.  The range is two noncharacters that are never
drawn.  `clear-face-cache' would also do, but it frees the realized
faces of every frame without realizing them again, and Emacs 29.3 ended
with it (not traced; see `font-size-beauty--font-at' for a cause that
fits).  On the NS port (macOS), pending face-cache invalidations are
settled immediately via `font-size-beauty--settle-ns-faces'."
  (when (display-graphic-p)
    (set-fontset-font nil '(#x10fffe . #x10ffff) nil)
    (font-size-beauty--mark-ns-face-dirty)
    (font-size-beauty--settle-ns-faces)))

(defun font-size-beauty--font-family (font)
  "Return the family name of FONT as a string, or nil."
  (and font (format "%s" (font-get font :family))))

(defun font-size-beauty--rescale-keys-for (font)
  "Return the `face-font-rescale-alist' keys that match FONT.
The keys are a regexp and a font spec.  A font can be registered
under a localized name (on Windows, for example) that may contain raw
bytes.  The regexp lists the family and the family field of the XLFD
name, which is what Emacs matches against, ignoring case.  It matches
the whole family field, so that a family whose name contains this one
\(\"HackGen Console\" for \"HackGen\") is not rescaled with it: that
could be the font of the default face.  The font spec holds the
family."
  (let* ((actual (font-get font :family))
         (names (list (format "%s" actual)))
         ;; -FOUNDRY-FAMILY- and 12 fields; the family can hold hyphens.
         (fields (split-string (or (font-xlfd-name font) "") "-"))
         (xlfd-family (and (> (length fields) 14)
                           (string-join
                            (cl-subseq fields 2 (- (length fields) 12))
                            "-"))))
    (when (and (stringp xlfd-family) (> (length xlfd-family) 0))
      (push xlfd-family names))
    (list (concat "\\`-[^-]*-" (regexp-opt (delete-dups names)) "-")
          (font-spec :family actual))))

(defun font-size-beauty--set-ratio (keys ratio)
  "Make the fonts matched by KEYS be rescaled by RATIO.
Replace the entries of KEYS in `face-font-rescale-alist'.  The change
takes effect after `font-size-beauty--refresh'."
  (setq face-font-rescale-alist
        (append (mapcar (lambda (key) (cons key ratio)) keys)
                (cl-remove-if (lambda (entry) (member (car entry) keys))
                              face-font-rescale-alist)))
  (dolist (key keys)
    (cl-pushnew key font-size-beauty--rescale-keys :test #'equal)))

(defun font-size-beauty--own-ratios ()
  "Return the entries this library has put into `face-font-rescale-alist'."
  (cl-remove-if-not (lambda (entry)
                      (member (car entry) font-size-beauty--rescale-keys))
                    face-font-rescale-alist))

(defun font-size-beauty--clear-own-ratios ()
  "Remove this library's entries from `face-font-rescale-alist', keeping order."
  (when font-size-beauty--rescale-keys
    (setq face-font-rescale-alist
          (cl-remove-if (lambda (entry)
                          (member (car entry) font-size-beauty--rescale-keys))
                        face-font-rescale-alist)
          font-size-beauty--rescale-keys nil)))

(defun font-size-beauty--entry-matches-p (entry font)
  "Return non-nil if ENTRY of `face-font-rescale-alist' matches FONT.
The key of an entry is a regexp, matched ignoring case against the
name of the font, or a font spec."
  (let ((key (car entry)))
    (cond
     ((stringp key)
      (let ((case-fold-search t))
        (and (or (string-match-p key (or (font-xlfd-name font) ""))
                 (string-match-p key (format "%s" (font-get font :family))))
             t)))
     ((fontp key) (font-match-p key font)))))

(defun font-size-beauty--foreign-ratios (targets)
  "Return the ratios that other code set for the fonts of TARGETS.
They are the entries of `face-font-rescale-alist' that are not this
library's, and apply to a font of TARGETS but not to the default font."
  (let ((default (font-size-beauty--font-at "a")))
    (cl-remove-if-not
     (lambda (entry)
       (and (not (member (car entry) font-size-beauty--rescale-keys))
            (not (and default
                      (font-size-beauty--entry-matches-p entry default)))
            (cl-some (lambda (target)
                       (let ((font (font-size-beauty--font-at (nth 2 target))))
                         (and font
                              (font-size-beauty--entry-matches-p
                               entry font))))
                     targets)))
     face-font-rescale-alist)))

(defun font-size-beauty--width (string)
  "Return the width of STRING in pixels at eight times the default size.
The large size keeps the pixel rounding error small."
  (string-pixel-width (propertize string 'face '(:height 8.0))))

(defun font-size-beauty--default-pixel-size ()
  "Return the pixel size of the default font of the selected frame.
It is looked up in a buffer of its own: `face-font' follows the face
remapping of the current buffer (`text-scale-mode', `buffer-face-mode'),
and the size of such a buffer is not the size of the frame."
  (let* ((name (with-temp-buffer (face-font 'default)))
         (info (and name (font-info name))))
    (and (vectorp info) (aref info 2))))

(defun font-size-beauty--fit-key (family sample base cell narrow)
  "Return the cache key of a fitted ratio for FAMILY and SAMPLE.
BASE is the pixel size of the default font, CELL the width of a cell,
and NARROW is non-nil when narrower widths are preferred."
  (list 'fit family sample base cell (and narrow t)
        (face-attribute 'default :weight)))

(defun font-size-beauty--rank< (a b)
  "Return non-nil if the list of numbers A comes before B.
The first element that differs decides."
  (cl-loop for x in a
           for y in b
           if (< x y) return t
           if (> x y) return nil))

(defun font-size-beauty--fit-ratio (family keys sample estimate
                                           &optional narrow)
  "Return the rescale ratio that draws SAMPLE of FAMILY two cells wide.
KEYS are the `face-font-rescale-alist' keys of the font and ESTIMATE
is the ratio measured at a large size.  Glyph widths are not
proportional to the pixel size: Emacs truncates the scaled size to an
integer and some fonts round their advance, so a ratio that fits at a
large size can be off by a pixel at the real size.  Draw SAMPLE at the
real size for ratios stepping by half a pixel up and down from ESTIMATE,
stopping in each direction once the width moves away from two ASCII
cells, and keep the one whose width is nearest to two cells.  The
result is never worse than ESTIMATE.  Non-nil NARROW prefers the
narrower of two equally good widths, so that a correction can only
add space."
  (let* ((base (font-size-beauty--default-pixel-size))
         (cell (string-pixel-width "a"))
         (key (font-size-beauty--fit-key family sample base cell narrow))
         (cached (gethash key font-size-beauty--cache))
         (last-ratio nil)
         best)
    (cond
     ((not (and base (> base 0) (> cell 0)))
      (font-size-beauty--set-ratio keys estimate)
      (font-size-beauty--refresh)
      estimate)
     (cached
      (font-size-beauty--set-ratio keys cached)
      (font-size-beauty--refresh)
      cached)
     (t
      (let ((steps (round (* base estimate)))
            (best-rank nil))
        (cl-flet ((try (k)
                    ;; Draw SAMPLE at step K and return the error, or nil
                    ;; outside the usable ratios.  The rank orders equal
                    ;; errors: the narrower one if NARROW, then the step
                    ;; nearest to ESTIMATE, upward first.
                    (let ((ratio (+ estimate (* k (/ 0.5 base)))))
                      (when (and (> ratio 0.4) (< ratio 3.0))
                        (font-size-beauty--set-ratio keys ratio)
                        (font-size-beauty--refresh)
                        (setq last-ratio ratio)
                        (let* ((width (string-pixel-width sample))
                               (err (abs (- width (* 2 cell))))
                               (rank (list err
                                           (if (and narrow
                                                    (> width (* 2 cell)))
                                               1 0)
                                           (abs k) (if (< k 0) 1 0))))
                          (when (or (null best-rank)
                                    (font-size-beauty--rank< rank best-rank))
                            (setq best ratio best-rank rank))
                          (when (= err 0) (throw 'exact nil))
                          err)))))
          (catch 'exact
            (let ((start (try 0)))
              ;; The width grows with the ratio, so in each direction the
              ;; error falls and then rises: stop once it rises.
              (dolist (direction '(1 -1))
                (let ((k direction)
                      (previous (or start most-positive-fixnum))
                      err)
                  (while (and (<= (abs k) steps)
                              (setq err (try k))
                              (<= err previous))
                    (setq previous err
                          k (+ k direction)))))))))
      (unless best
        (setq best estimate))
      (unless (eql last-ratio best)
        (font-size-beauty--set-ratio keys best)
        (font-size-beauty--refresh))
      (font-size-beauty--cache-put key best)
      best))))

;;; Emoji

(defun font-size-beauty--compose-emoji (gstring direction)
  "Compose the emoji of GSTRING under DIRECTION with a corrected advance.
This is a function of `composition-function-table'.  The correction
comes from `font-size-beauty--emoji-adjust' and applies to the glyphs
whose advance is the one of a single emoji, so a ZWJ sequence drawn as
one glyph is corrected too.  Return nil for a single character that
has no correction, which leaves it to the default drawing."
  (let* ((font (lgstring-font gstring))
         (family (and font (font-get font :family)))
         (size (and font (font-get font :size)))
         (entry (and font
                     (cl-loop for item in font-size-beauty--emoji-adjust
                              when (and (equal (caar item) family)
                                        (eql (cdar item) size))
                              return item)))
         (advance (cadr entry))
         (delta (cddr entry))
         (shaped (if (= (lgstring-char-len gstring) 1)
                     (and entry (font-shape-gstring gstring direction))
                   (compose-gstring-for-graphic gstring direction))))
    (when (and shaped entry)
      (let ((i 0) glyph)
        (while (and (< i (lgstring-glyph-len shaped))
                    (setq glyph (lgstring-glyph shaped i)))
          ;; The width given here replaces the advance of the glyph.
          (when (= (lglyph-width glyph) advance)
            (lglyph-set-adjustment glyph 0 0 (+ advance delta)))
          (setq i (1+ i)))))
    shaped))

(defun font-size-beauty--install-emoji-composition ()
  "Make emoji go through `font-size-beauty--compose-emoji'.
Replace `compose-gstring-for-graphic' in the rules of the emoji
characters (sequences with ZWJ, variation selectors, skin tones and
flags), and add a rule for the single ones.  Do it once.  The rules
replaced are kept for `font-size-beauty--uninstall-emoji-composition'."
  (unless font-size-beauty--emoji-composition-installed
    (let* ((single (vector nil 0 #'font-size-beauty--compose-emoji))
           (single-list (list single)))
      (map-char-table
       (lambda (key script)
         (when (eq script 'emoji)
           (let ((char (if (consp key) (car key) key))
                 (end (if (consp key) (cdr key) key)))
             (while (<= char end)
               (let* ((rules (aref composition-function-table char))
                      (new (if rules
                               (append
                                (mapcar
                                 (lambda (rule)
                                   (if (eq (aref rule 2)
                                           'compose-gstring-for-graphic)
                                       (vector (aref rule 0) (aref rule 1)
                                               #'font-size-beauty--compose-emoji)
                                     rule))
                                 rules)
                                single-list)
                             single-list)))
                 (push (cons char (cons rules new))
                       font-size-beauty--saved-composition)
                 (aset composition-function-table char new))
               (setq char (1+ char))))))
       char-script-table))
    (setq font-size-beauty--emoji-composition-installed t)))

(defun font-size-beauty--uninstall-emoji-composition ()
  "Give `composition-function-table' back the rules it had before.
A character whose rules were changed again by someone else keeps them."
  (when font-size-beauty--emoji-composition-installed
    (dolist (entry font-size-beauty--saved-composition)
      (when (eq (aref composition-function-table (car entry)) (cddr entry))
        (aset composition-function-table (car entry) (cadr entry))))
    (setq font-size-beauty--saved-composition nil
          font-size-beauty--emoji-composition-installed nil)
    (font-size-beauty--clear-composition-cache)))

(defun font-size-beauty--adjust-emoji (sample)
  "Correct the advance of the emoji SAMPLE to two cells.
Work on the selected frame.  Measure the glyph in the font itself,
not on the screen, so that an earlier correction does not disturb
it.  Return the correction in pixels, or nil if there is none."
  (let* ((font (font-size-beauty--font-at sample))
         (glyphs (and font (font-get-glyphs font 0 1 sample)))
         (glyph (and (vectorp glyphs) (= (length glyphs) 1) (aref glyphs 0)))
         (advance (and (vectorp glyph) (aref glyph 4)))
         (cell (string-pixel-width "a"))
         (key (and font (cons (font-get font :family)
                              (font-get font :size))))
         (delta (and (numberp advance) (> cell 0) (- (* 2 cell) advance)))
         (old (and key (assoc key font-size-beauty--emoji-adjust)))
         (new (and delta (/= delta 0)
                   (<= (abs delta) font-size-beauty-emoji-adjust-limit)
                   (cons key (cons advance delta)))))
    (unless (equal old new)
      (setq font-size-beauty--emoji-adjust
            (append (and new (list new))
                    (cl-remove key font-size-beauty--emoji-adjust
                               :key #'car :test #'equal)))
      (font-size-beauty--clear-composition-cache))
    (when new
      (font-size-beauty--install-emoji-composition)
      delta)))

;;; Padding

(defun font-size-beauty--pad-advance (font)
  "Return the advance in pixels that the glyphs of FONT are widened to.
The entry of the family and the size of FONT gives it.  Another size of
a family in `font-size-beauty--pad-targets' (`text-scale-mode', a face
with another `:height') gets the advance of that entry in proportion to
the size, which can miss by a pixel.  Return nil for a font that is
not padded, or while `font-size-beauty--pad-paused' is non-nil."
  (unless font-size-beauty--pad-paused
    (let* ((family (font-get font :family))
           (size (font-get font :size))
           (exact (cl-loop for item in font-size-beauty--pad-targets
                           when (and (equal (caar item) family)
                                     (eql (cdar item) size))
                           return item)))
      (cond
       (exact (cdr exact))
       ((and (numberp size) (> size 0))
        (let ((entry (cl-find family font-size-beauty--pad-targets
                              :key #'caar)))
          (and entry (> (cdar entry) 0)
               (round (* (cdr entry) (/ (float size) (cdar entry)))))))))))

(defun font-size-beauty--single-glyph (gstring font)
  "Fill the glyph of the one character of GSTRING from FONT.
Return GSTRING, or nil if FONT has no glyph for the character.  The
glyph code and the metrics are the ones that Emacs uses to draw the
character without a composition.  `font-shape-gstring' is not used:
on Windows (Emacs 31.1) it returned the glyphs of other characters for
han characters, which were drawn as wrong ones.  A single character
needs no shaping."
  (let* ((glyph (lgstring-glyph gstring 0))
         (glyphs (font-get-glyphs
                  font 0 1 (string (lgstring-char gstring 0))))
         (source (and (= (length glyphs) 1) (aref glyphs 0))))
    (when (and glyph source (integerp (aref source 3)))
      ;; CODE, WIDTH, LBEARING, RBEARING, ASCENT and DESCENT.
      (lglyph-set-code glyph (aref source 3))
      (lglyph-set-width glyph (aref source 4))
      (aset glyph 5 (aref source 5))
      (aset glyph 6 (aref source 6))
      (aset glyph 7 (aref source 7))
      (aset glyph 8 (aref source 8))
      gstring)))

(defun font-size-beauty--compose-pad-hangul (gstring direction)
  "Compose the Hangul jamo of GSTRING under DIRECTION, widened.
This is the function that replaces `font-shape-gstring' in the rules of
the leading jamo: Emacs shapes a syllable written in jamo (the decomposed
names of macOS) with it, and the syllable is widened to two cells."
  (font-size-beauty--compose-pad gstring direction #'font-shape-gstring))

(defun font-size-beauty--compose-pad-symbol (gstring direction)
  "Compose the ambiguous-width symbol of GSTRING under DIRECTION.
This is the function of the rules of the symbols of
`font-size-beauty--wide-chars' that the default font lacks (see
`font-size-beauty--install-pad-composition').  A symbol that a padded
font draws wider than one cell gets two cells, as the enlarged font of
`rescale' gives it; a narrower one keeps its advance."
  (font-size-beauty--compose-pad gstring direction nil t))

(defun font-size-beauty--variation-selector-p (char)
  "Return non-nil if CHAR is a variation selector of han characters.
Emacs composes a han character and such a selector with the variation
glyph of the font.  The selectors of text and emoji presentation
\(U+FE0E, U+FE0F) are combining marks like others."
  (or (<= #xfe00 char #xfe0d) (<= #xe0100 char #xe01ef)))

(defun font-size-beauty--glyphs-width (shaped)
  "Return the advance in pixels of the glyphs of SHAPED in all."
  (let ((total 0))
    (dotimes (i (lgstring-glyph-len shaped))
      (let ((glyph (lgstring-glyph shaped i)))
        (when glyph
          (cl-incf total (let ((adjustment (lglyph-adjustment glyph)))
                           (if adjustment (aref adjustment 2)
                             (lglyph-width glyph)))))))
    total))

(defun font-size-beauty--pad-cluster (shaped advance)
  "Widen the glyphs of the cluster SHAPED to ADVANCE pixels in all.
A base character with combining marks is shaped to glyphs that sit on
one another, so the marks keep their places: every glyph moves by half
of the missing width, which puts the cluster in the middle as a single
character is, and the last glyph takes the missing width.  Widening
each glyph would drive the marks apart."
  (let ((total 0)
        glyphs)
    (dotimes (i (lgstring-glyph-len shaped))
      (let ((glyph (lgstring-glyph shaped i)))
        (when glyph
          (let ((adjustment (lglyph-adjustment glyph)))
            (cl-incf total (if adjustment (aref adjustment 2)
                             (lglyph-width glyph))))
          (push glyph glyphs))))
    (when (and glyphs (< total advance))
      (let ((missing (- advance total)))
        ;; GLYPHS is in reverse order: the last glyph comes first.
        (dolist (glyph glyphs)
          (let ((adjustment (lglyph-adjustment glyph)))
            (lglyph-set-adjustment
             glyph (+ (/ missing 2) (if adjustment (aref adjustment 0) 0))
             (if adjustment (aref adjustment 1) 0)
             (+ (if adjustment (aref adjustment 2) (lglyph-width glyph))
                (if (eq glyph (car glyphs)) missing 0)))))))))

(defun font-size-beauty--compose-pad (gstring direction &optional shaper
                                               symbol)
  "Compose the characters of GSTRING under DIRECTION, widened to the grid.
This is a function of `composition-function-table'.  A glyph that is
narrower than the advance of `font-size-beauty--pad-advance' gets that
advance (two cells; one cell for a character of width 1, the
half-width forms) and is moved to the middle of it.  GSTRING has more
characters when a character is followed by combining marks (a kana by
the mark of voicing, for example) or by a variation selector.  Emacs
composes such a cluster with SHAPER, by default
`compose-gstring-for-graphic', and the cluster is widened as a whole.
A cluster is composed even for a font that is not padded, as Emacs does
without the rule: these rules shadow the ones of Emacs.  Return nil for
a single character of such a font, which leaves it to the default
drawing.  Non-nil SYMBOL is for an ambiguous-width symbol: it gets two
cells only when its glyphs are wider than one cell, and keeps its
advance otherwise."
  (let* ((font (lgstring-font gstring))
         (count (lgstring-char-len gstring))
         (full (and font (font-size-beauty--pad-advance font)))
         (cell (and full (round (/ full 2.0))))
         ;; Two cells, or one for the half-width forms.
         (advance (if (and (not symbol)
                           (eql (char-width (lgstring-char gstring 0)) 1))
                      cell
                    full))
         (cluster (and (> count 1)
                       (not (and (= count 2)
                                 (font-size-beauty--variation-selector-p
                                  (lgstring-char gstring 1))))))
         (shaped (cond
                  ((null font) nil)
                  ((= count 1)
                   (and advance (font-size-beauty--single-glyph gstring font)))
                  (cluster
                   (funcall (or shaper #'compose-gstring-for-graphic)
                            gstring direction))
                  (t (compose-gstring-for-variation-glyph gstring direction)))))
    (when (and shaped advance)
      (cond
       ((and symbol (<= (font-size-beauty--glyphs-width shaped) cell))
        ;; A multi-character composition (cluster or variation selector)
        ;; stays composed, as Emacs would compose it.
        (when (= count 1)
          (setq shaped nil)))
       (cluster
        (font-size-beauty--pad-cluster shaped advance))
       (t
        (let ((i 0) glyph)
          (while (and (< i (lgstring-glyph-len shaped))
                      (setq glyph (lgstring-glyph shaped i)))
            (let ((width (lglyph-width glyph)))
              (when (< width advance)
                ;; XOFF moves the glyph, WADJUST replaces the advance.
                (lglyph-set-adjustment glyph (/ (- advance width) 2) 0
                                       advance)))
            (setq i (1+ i)))))))
    shaped))

(defconst font-size-beauty--pad-rules
  (list (list (vector nil 0 #'font-size-beauty--compose-pad))
        ;; A combining mark or a variation selector composes with the
        ;; character before it by its own rule (they are all of the
        ;; category ^), which a rule for the character alone would
        ;; shadow.  This one comes first.
        (list (vector ".\\c^+" 0 #'font-size-beauty--compose-pad)
              (vector nil 0 #'font-size-beauty--compose-pad))
        (list (vector ".\\c^+" 0 #'font-size-beauty--compose-pad-symbol)
              (vector nil 0 #'font-size-beauty--compose-pad-symbol)))
  "The rules that `pad' puts into `composition-function-table'.
The first is for a character alone (the half-width forms), the second
for a character of width 2 that may be followed by combining marks, the
third for an ambiguous-width symbol.")

(defconst font-size-beauty--pad-narrow-ranges
  '((#xff61 . #xffdc) (#xffe8 . #xffee))
  "Ranges of the half-width forms, which are one cell wide.
The half-width katakana, Hangul and symbols are half of the em of their
font.  With `rescale' the enlarged font makes them one cell; with `pad'
the font keeps its size, so they are widened to one cell.")

(defun font-size-beauty--two-cell-ranges ()
  "Return the ranges of the characters that `pad' widens to two cells.
Those are the characters that the table of Emacs makes two cells wide,
such as han, kana, Hangul and full-width forms.  The table of Emacs is
the last one of the chain of parent tables: the ambiguous-width symbols
that a Japanese environment makes two cells wide in `char-width-table',
such as line drawing, circles and stars, have rules of their own."
  (let ((root char-width-table)
        ranges)
    (while (char-table-parent root)
      (setq root (char-table-parent root)))
    (map-char-table
     (lambda (key value)
       (when (eql value 2)
         ;; The map reuses KEY, so a copy is kept.
         (push (if (consp key) (cons (car key) (cdr key)) (cons key key))
               ranges)))
     root)
    (nreverse ranges)))

(defun font-size-beauty--uninstall-pad-composition ()
  "Take the pad rules out of `composition-function-table'.
A character whose rules were changed again by someone else keeps them.
The rules of the Hangul jamo are given back."
  (dolist (entry font-size-beauty--pad-saved-rules)
    (when (eq (aref composition-function-table (car entry)) (cddr entry))
      (aset composition-function-table (car entry) (cadr entry))))
  (setq font-size-beauty--pad-saved-rules nil)
  (when font-size-beauty--pad-ranges
    (dolist (range font-size-beauty--pad-ranges)
      (let ((char (car range)))
        (while (<= char (cdr range))
          (when (memq (aref composition-function-table char)
                      font-size-beauty--pad-rules)
            (aset composition-function-table char nil))
          (setq char (1+ char)))))
    (setq font-size-beauty--pad-ranges nil)
    (font-size-beauty--clear-composition-cache)))

(defun font-size-beauty--replace-hangul-rules (char rules)
  "Make the rules of the leading jamo CHAR widen the syllable.
RULES are its rules now: Emacs shapes a syllable written in jamo with
`font-shape-gstring'.  That function is replaced by
`font-size-beauty--compose-pad-hangul', and a rule for the jamo alone
follows.  The old rules are kept for the uninstall."
  (let ((new (append
              (mapcar (lambda (rule)
                        (if (eq (aref rule 2) 'font-shape-gstring)
                            (vector (aref rule 0) (aref rule 1)
                                    #'font-size-beauty--compose-pad-hangul)
                          rule))
                      rules)
              (list (vector nil 0 #'font-size-beauty--compose-pad)))))
    (push (cons char (cons rules new)) font-size-beauty--pad-saved-rules)
    (aset composition-function-table char new)))

(defun font-size-beauty--install-pad-composition (&optional default-font)
  "Put the pad rules on the characters that are two cells wide.
The half-width forms get a rule too, to be one cell wide, and so do the
ambiguous-width symbols of `font-size-beauty--wide-chars' that
DEFAULT-FONT, the font of the default face, lacks (see
`font-size-beauty--compose-pad-symbol'); without DEFAULT-FONT, all of
them do.  The font is only asked here and not kept: Emacs can close a
font behind the back of Lisp.  A composition rule makes Emacs
draw a symbol with the font of the fontset, even when
`use-default-font-for-symbols' would give it the default font, so the
symbols of the default font get no rule, and line drawing keeps joining;
that also spares a call of the rule at each redisplay.  Emoji and
characters that have a rule already (the Hangul jamo, for example) are
left alone, and so are the characters that no script owns.  Do it again
only when the ranges changed: a Japanese environment changes
`char-width-table', and another default font has other symbols."
  (let* ((wide (font-size-beauty--two-cell-ranges))
         (default (and use-default-font-for-symbols default-font))
         (symbols (let ((key (list 'symbol-ranges
                                   font-size-beauty-extra-wide-ranges
                                   (and default
                                        (font-get default :family)))))
                    (or (gethash key font-size-beauty--cache)
                        (puthash key
                                 (font-size-beauty--ranges
                                  (cl-remove-if
                                   (lambda (char)
                                     (and default
                                          (font-has-char-p default char)))
                                   (font-size-beauty--wide-chars)))
                                 font-size-beauty--cache))))
         (ranges (append wide font-size-beauty--pad-narrow-ranges symbols)))
    (unless (equal ranges font-size-beauty--pad-ranges)
      (font-size-beauty--uninstall-pad-composition)
      ;; (RANGES WIDTH RULES): WIDTH is the width that `char-width-table'
      ;; must give a character, or nil for any.  The groups come in this
      ;; order, so a character in two of them keeps the rules of the first.
      (dolist (group (list (list wide 2 (nth 1 font-size-beauty--pad-rules))
                           (list font-size-beauty--pad-narrow-ranges 1
                                 (nth 0 font-size-beauty--pad-rules))
                           (list symbols nil
                                 (nth 2 font-size-beauty--pad-rules))))
        (pcase-let ((`(,group-ranges ,width ,group-rules) group))
          (dolist (range group-ranges)
            (let ((char (car range)))
              (while (<= char (cdr range))
                (let ((script (aref char-script-table char))
                      (rules (aref composition-function-table char)))
                  (when (and script (not (eq script 'emoji))
                             (or (null width)
                                 (eql (aref char-width-table char) width)))
                    (cond
                     ((null rules)
                      (aset composition-function-table char group-rules))
                     ((and (eq script 'hangul)
                           (cl-some (lambda (rule)
                                      (eq (aref rule 2) 'font-shape-gstring))
                                    rules))
                      (font-size-beauty--replace-hangul-rules char rules)))))
                (setq char (1+ char)))))))
      (setq font-size-beauty--pad-ranges ranges))))

(defun font-size-beauty--pad-candidate-p (target)
  "Return non-nil if `pad' may fit TARGET, an element of `--targets'.
Emoji are not padded."
  (and (eq font-size-beauty-cjk-fit 'pad) (not (nth 3 target))))

(defun font-size-beauty--pad-fits-p (target estimate)
  "Return non-nil if TARGET is fitted by padding, not by a ratio.
ESTIMATE is the ratio that makes its glyphs two cells wide.  At 1.0 or
more the glyphs are not wider than two cells, so the font is left at the
size of the default font."
  (and (font-size-beauty--pad-candidate-p target)
       estimate (>= estimate 1.0) (< estimate 2.0)))

(defun font-size-beauty--pad-key (target base cell)
  "Return the cache key of the padding of TARGET.
BASE is the pixel size of the default font and CELL the width of a cell."
  (list 'pad (car target) (nth 2 target) base cell
        (face-attribute 'default :weight)))

(defun font-size-beauty--set-pad-targets (targets)
  "Widen the glyphs of the fonts of TARGETS on the selected frame.
TARGETS come from `font-size-beauty--targets'; only those fitted by
padding count.  The advance is two cells of the selected frame.  The
sizes that other frames added stay, and so do the families of TARGETS
only.  Install the rules when something is padded and take them out
otherwise.  The rules of the symbols follow the font of the default face
of the selected frame.  Nothing was composed with the
rules of the earlier targets while they were paused, and
`font-size-beauty-apply' cleared the glyphs composed before, so the
cache of Emacs needs no clearing here."
  (let* ((base (font-size-beauty--default-pixel-size))
         (cell (string-pixel-width "a"))
         (old-targets font-size-beauty--pad-targets)
         (old-ranges font-size-beauty--pad-ranges)
         (padded (cl-remove-if-not
                  (lambda (target)
                    (and (font-size-beauty--pad-candidate-p target)
                         (gethash (font-size-beauty--pad-key target base cell)
                                  font-size-beauty--cache)))
                  targets))
         (families (mapcar #'car padded))
         (new (cl-loop for target in padded
                       for font = (font-size-beauty--font-at (nth 2 target))
                       when (and font (> cell 0))
                       collect (cons (cons (font-get font :family)
                                           (font-get font :size))
                                     (* 2 cell))))
         (kept (cl-remove-if
                (lambda (entry)
                  (or (assoc (car entry) new)
                      (not (member (format "%s" (caar entry)) families))))
                font-size-beauty--pad-targets)))
    (setq font-size-beauty--pad-targets (append new kept))
    (if font-size-beauty--pad-targets
        (font-size-beauty--install-pad-composition
         (font-size-beauty--font-at "a"))
      (font-size-beauty--uninstall-pad-composition))
    (when (and font-size-beauty--pad-targets
               (or (not (equal font-size-beauty--pad-targets old-targets))
                   (not (equal font-size-beauty--pad-ranges old-ranges))))
      (font-size-beauty--clear-composition-cache))
    padded))

;;; Rescaling

(defun font-size-beauty--targets (ascii)
  "Return the fonts to fit, drawn from `font-size-beauty-probe-strings'.
ASCII is the family name of the default font, which is left out.  The
result is a list of (FAMILY KEYS SAMPLE EMOJI . OTHERS): the family
name, its rescale keys, the string that draws it, non-nil for an emoji,
and the further strings that it draws.  A family appears once."
  (let (targets)
    (dolist (sample font-size-beauty-probe-strings)
      (let* ((font (and (> (length sample) 0)
                        (font-size-beauty--font-at sample)))
             (family (font-size-beauty--font-family font))
             (known (assoc family targets)))
        (cond
         ((or (null family) (equal family ascii)))
         (known (nconc known (list sample)))
         (t (push (list family (font-size-beauty--rescale-keys-for font)
                        sample
                        (eq (aref char-script-table (aref sample 0)) 'emoji))
                  targets)))))
    (nreverse targets)))

(defun font-size-beauty--cached-ratio (ascii target base cell)
  "Return the ratio stored for TARGET at this size, or nil to measure it.
ASCII, BASE and CELL are the family name of the default font, its pixel
size and the width of a cell.  A ratio fitted under `rescale' stays in
the cache file, but `pad' must not take it for a font that it widens."
  (if (and (font-size-beauty--pad-candidate-p target)
           (let ((estimate (gethash (font-size-beauty--estimate-key
                                     ascii target)
                                    font-size-beauty--cache)))
             (or (null estimate)
                 (font-size-beauty--pad-fits-p target estimate))))
      (gethash (font-size-beauty--pad-key target base cell)
               font-size-beauty--cache)
    (gethash (font-size-beauty--fit-key
              (car target) (nth 2 target) base cell
              (and font-size-beauty-emoji-adjust (nth 3 target)))
             font-size-beauty--cache)))

(defun font-size-beauty--drop-stale-ratios (ascii targets errors)
  "Forget the cached ratios that no longer give two cells.
ASCII, TARGETS and ERRORS are as in `font-size-beauty--rescale'.  A ratio
from the cache file is wrong after an update of the font or a change of
the font rendering, which the keys do not show.  A font can also have no
ratio within `font-size-beauty-cell-tolerance', so each one is measured
again only once in a session.  Return non-nil if a ratio was dropped."
  (let ((base (font-size-beauty--default-pixel-size))
        (cell (string-pixel-width "a"))
        dropped)
    (dolist (target targets dropped)
      (let ((key (font-size-beauty--fit-key
                  (car target) (nth 2 target) base cell
                  (and font-size-beauty-emoji-adjust (nth 3 target)))))
        (when (and (> (abs (or (cdr (assoc (car target) errors)) 0))
                      font-size-beauty-cell-tolerance)
                   (not (member key font-size-beauty--remeasured)))
          (push key font-size-beauty--remeasured)
          (remhash key font-size-beauty--cache)
          (remhash (font-size-beauty--estimate-key ascii target)
                   font-size-beauty--cache)
          (setq dropped t))))))

(defun font-size-beauty--estimate-key (ascii target)
  "Return the cache key of the ratio of TARGET estimated at a large size.
ASCII is the family name of the default font."
  (list 'ratio ascii (car target) (nth 2 target)
        (face-attribute 'default :weight)))

(defun font-size-beauty--rescale (ascii targets)
  "Make the glyphs of TARGETS two cells wide.
ASCII is the family name of the default font and TARGETS comes from
`font-size-beauty--targets'.  Measure on the selected frame unless the
ratios are cached.  Return an alist of (FAMILY . RELATIVE-ERROR)
measured after rescaling, for the string that is the most off."
  (let* ((base (font-size-beauty--default-pixel-size))
         (cell (string-pixel-width "a"))
         ;; Ratios already fitted for this size.
         (fitted (mapcar (lambda (target)
                           (font-size-beauty--cached-ratio
                            ascii target base cell))
                         targets))
         errors)
    (font-size-beauty--clear-own-ratios)
    (when (not font-size-beauty-emoji-adjust)
      (when font-size-beauty--emoji-adjust
        (setq font-size-beauty--emoji-adjust nil)
        (font-size-beauty--clear-composition-cache))
      (font-size-beauty--uninstall-emoji-composition))
    (if (cl-every #'identity fitted)
        ;; Nothing to measure: set the fitted ratios at once.
        (progn
          (cl-mapc (lambda (target ratio)
                     (font-size-beauty--set-ratio (nth 1 target) ratio))
                   targets fitted)
          (font-size-beauty--refresh))
      ;; Glyphs composed with the pad rules are in the cache of Emacs,
      ;; which returns them without calling the rules, paused or not.
      ;; This also clears the face cache (`clear-composition-cache' calls
      ;; `clear-face-cache'), which `font-size-beauty--font-at' guards
      ;; against.  Only a run that measures needs it.
      (when font-size-beauty--pad-targets
        (font-size-beauty--clear-composition-cache))
      ;; Measure without the ratios of an earlier run.
      (font-size-beauty--refresh)
      (cl-flet ((estimate-key (target)
                  (font-size-beauty--estimate-key ascii target)))
        (unless (cl-every (lambda (target)
                            (gethash (estimate-key target)
                                     font-size-beauty--cache))
                          targets)
          (let ((saved face-font-rescale-alist)
                (foreign (font-size-beauty--foreign-ratios targets)))
            ;; A ratio that you set for a font would be in its estimate,
            ;; but the ratio of this library replaces it.
            (when foreign
              (setq face-font-rescale-alist
                    (cl-remove-if (lambda (entry) (memq entry foreign)) saved))
              (font-size-beauty--refresh))
            (unwind-protect
                (let ((cell8 (font-size-beauty--width "a")))
                  (dolist (target targets)
                    (let ((width (font-size-beauty--width (nth 2 target))))
                      (when (and (> cell8 0) (> width 0))
                        (font-size-beauty--cache-put
                         (estimate-key target)
                         (/ (* 2.0 cell8) width))))))
              (when foreign
                (setq face-font-rescale-alist saved)))))
      (let ((estimates (mapcar (lambda (target)
                                 (gethash (estimate-key target)
                                          font-size-beauty--cache))
                               targets))
            (pad-set nil)
            (fitted-any nil))
        (cl-mapc (lambda (target ratio)
                   (when (font-size-beauty--pad-fits-p target ratio)
                     ;; The size of the default font; the advance is
                     ;; widened by `font-size-beauty--set-pad-targets'.
                     (font-size-beauty--set-ratio (nth 1 target) 1.0)
                     (font-size-beauty--cache-put
                      (font-size-beauty--pad-key target base cell) 1.0)
                     (setq pad-set t)))
                 targets estimates)
        ;; Refine the estimates at the real size; each fit calls `--refresh'.
        (cl-mapc (lambda (target ratio)
                   (when (and ratio (> ratio 0.5) (< ratio 2.0)
                              (not (font-size-beauty--pad-fits-p
                                    target ratio)))
                     (setq fitted-any t)
                     (font-size-beauty--fit-ratio
                      (car target) (nth 1 target) (nth 2 target) ratio
                      (and font-size-beauty-emoji-adjust (nth 3 target)))))
                 targets estimates)
        (when (and pad-set (not fitted-any))
          (font-size-beauty--refresh)))))
    ;; `font-size-beauty--fit-ratio' has refreshed after its last ratio.
    (when font-size-beauty-emoji-adjust
      (dolist (target targets)
        (when (nth 3 target)
          (font-size-beauty--adjust-emoji (nth 2 target)))))
    (cl-flet ((off-grid (target sample)
                (let ((width (string-pixel-width sample)))
                  ;; The glyphs of a padded font are widened to two cells
                  ;; later, so a narrower one is not off the grid.
                  (when (and (font-size-beauty--pad-candidate-p target)
                             (gethash (font-size-beauty--pad-key
                                       target base cell)
                                      font-size-beauty--cache))
                    (setq width (max width (* 2 cell))))
                  (- (/ width (* 2.0 cell)) 1.0))))
      (when (> cell 0)
        (dolist (target targets)
          (push (cons (car target) (off-grid target (nth 2 target)))
                errors)))
      (if (and (cl-every #'identity fitted)
               (font-size-beauty--drop-stale-ratios ascii targets errors))
          (font-size-beauty--rescale ascii targets)
        ;; A font has one ratio, and the glyphs of its scripts can differ
        ;; in width: the Hangul of Noto Sans CJK is narrower than its
        ;; kana.  Another ratio would not help, so this comes last.
        (dolist (target targets errors)
          (dolist (sample (nthcdr 4 target))
            (let ((entry (assoc (car target) errors))
                  (other (off-grid target sample)))
              (when (and entry (> (abs other) (abs (cdr entry))))
                (setcdr entry other)))))))))

;;; Wide symbols

(defun font-size-beauty--ranges (chars)
  "Return the sorted list of CHARS as a list of (FROM . TO) ranges."
  (let (ranges)
    (dolist (c (sort (copy-sequence chars) #'<))
      (if (and ranges (= c (1+ (cdar ranges))))
          (setcdr (car ranges) c)
        (push (cons c c) ranges)))
    (nreverse ranges)))

(defun font-size-beauty--wide-chars ()
  "Return the sorted list of characters that should be two cells wide.
The list is kept until the cache is cleared."
  (let ((key (list 'wide-chars font-size-beauty-extra-wide-ranges)))
    (or (gethash key font-size-beauty--cache)
        (puthash key (font-size-beauty--collect-wide-chars)
                 font-size-beauty--cache))))

(defun font-size-beauty--collect-wide-chars ()
  "Return the sorted list of Unicode characters that should be two cells wide.
Non-Unicode internal charset code points above #x10FFFF (unmapped slots
of legacy charsets such as `japanese-jisx0208') are excluded."
  (let (chars)
    (cl-flet ((push-range (from to)
                (let ((c from)
                      (limit (min to #x10ffff)))
                  (while (<= c limit)
                    (push c chars)
                    (setq c (1+ c))))))
      (dolist (range font-size-beauty-extra-wide-ranges)
        (push-range (car range) (cdr range)))
      ;; The same ranges as `use-cjk-char-width-table' uses for ja_JP.
      (dolist (info (cddr (assq 'ja_JP cjk-char-width-table-list)))
        (dolist (code-range (cdr info))
          (map-charset-chars
           (lambda (range _arg)
             (push-range (car range) (cdr range)))
           (car info) nil (car code-range) (cdr code-range)))))
    (sort (delete-dups chars) #'<)))

(defun font-size-beauty--sorted-difference (a b)
  "Return elements of sorted integer list A that are not in sorted list B."
  (let (diff)
    (while (and a b)
      (cond
       ((< (car a) (car b))
        (push (car a) diff)
        (setq a (cdr a)))
       ((= (car a) (car b))
        (setq a (cdr a)
              b (cdr b)))
       (t (setq b (cdr b)))))
    (while a
      (push (car a) diff)
      (setq a (cdr a)))
    (nreverse diff)))

(defun font-size-beauty--assign (family chars)
  "Make the fontset of the selected frame draw CHARS with FAMILY.
The entries of CHARS are replaced, not added to, so that doing it again
does not pile up entries.  The font of the `japanese' role keeps the
weight of the role: kana are among CHARS."
  (let ((spec (if (equal family (cdr (assq 'japanese
                                           font-size-beauty--applied-fonts)))
                  (font-size-beauty--role-spec 'japanese family)
                (font-spec :family family)))
        (ranges (font-size-beauty--ranges chars)))
    (dolist (range ranges)
      (set-fontset-font nil range spec))
    (when ranges
      (let ((fontset (face-attribute 'default :fontset)))
        (puthash fontset
                 (cl-union chars
                           (gethash fontset font-size-beauty--assigned))
                 font-size-beauty--assigned))
      (font-size-beauty--mark-ns-face-dirty))))

(defun font-size-beauty--unassign ()
  "Make the default fontset decide the fonts of the symbols again.
An entry of `font-size-beauty--assign' cannot be removed, so it is
replaced with a font that does not exist: Emacs then goes on to the
default fontset.  Emacs keeps the fontset of each font and size, with
its entries, so this is done when the selected frame uses it again."
  (let* ((fontset (face-attribute 'default :fontset))
         (chars (gethash fontset font-size-beauty--assigned)))
    (when chars
      (dolist (range (font-size-beauty--ranges chars))
        (set-fontset-font nil range font-size-beauty--no-font))
      (remhash fontset font-size-beauty--assigned)
      (font-size-beauty--mark-ns-face-dirty)
      (font-size-beauty--refresh))))

(defun font-size-beauty--font-covered-chars (font chars)
  "Return the subset of CHARS that FONT has glyphs for, or nil if unavailable.
Uses a single `font-get-glyphs' call without opening any new font."
  (when (and font chars)
    (let* ((str (apply #'string chars))
           (glyphs (ignore-errors
                     (font-get-glyphs font 0 (length str) str))))
      (when (and (vectorp glyphs) (= (length glyphs) (length str)))
        (let ((i 0)
              covered)
          (dolist (c chars)
            (when (aref glyphs i)
              (push c covered))
            (setq i (1+ i)))
          (cons t (nreverse covered)))))))

(defun font-size-beauty--symbol-fallbacks (main)
  "Return the installed fallback families of the symbols, without MAIN.
They come from `font-size-beauty-symbol-fallback-families'."
  (cl-remove-if-not (lambda (family)
                      (and (not (equal family main))
                           (find-font (font-spec :family family))))
                    font-size-beauty-symbol-fallback-families))

(defun font-size-beauty--symbol-plan (main chars)
  "Plan the fonts of the symbols CHARS on the selected frame.
MAIN is the family of the font that draws the first probe string.
Return a list of (FAMILY RATIO . CHARS): the characters drawn with
FAMILY, and the `face-font-rescale-alist' ratio that makes its glyphs
two cells wide.  The first element is MAIN with the ratio nil (it is
fitted with the probe strings); it also takes the characters that no
family draws two cells wide, which then fall back as usual.  The others
come from `font-size-beauty--symbol-fallbacks'.  When there is none, skip
scanning CHARS and assign them directly to MAIN.  Otherwise, MAIN
coverage is checked in one `font-get-glyphs' call on its already
realized probe font when available, and remaining glyphs are measured
by drawing them through the fontset, with
`use-default-font-for-symbols' off, without opening fonts in Lisp:
`clear-font-cache' closes such fonts behind the back of Lisp, which has
crashed Emacs."
  (let ((fallbacks (font-size-beauty--symbol-fallbacks main)))
    (if (null fallbacks)
        (list (cons main (cons nil chars)))
      (let* ((use-default-font-for-symbols nil)
             (cell (font-size-beauty--width "a"))
             (batch (font-size-beauty--font-covered-chars
                     (font-size-beauty--main-probe-font main) chars))
             (covered (if batch
                          (cdr batch)
                        (font-size-beauty--assign main chars)
                        (font-size-beauty--refresh)
                        (font-size-beauty--drawn-with main chars)))
             (missing (font-size-beauty--sorted-difference chars covered))
             result)
        (dolist (family fallbacks)
          (let ((candidates
                 (and missing (> cell 0)
                      (progn
                        (font-size-beauty--assign family missing)
                        (font-size-beauty--refresh)
                        (font-size-beauty--drawn-with family missing)))))
            (when candidates
              (let* ((widths (mapcar (lambda (c)
                                       (cons c (font-size-beauty--width
                                                (string c))))
                                     candidates))
                     (counts nil)
                     (full (progn
                             ;; Most symbols of a fallback family are full
                             ;; width, so the most frequent width is the one
                             ;; that has to become two cells.
                             (dolist (entry widths)
                               (cl-incf (alist-get (cdr entry) counts 0)))
                             (car (cl-reduce (lambda (a b)
                                               (if (>= (cdr a) (cdr b)) a b))
                                             counts))))
                     (ratio (and full (> full 0) (/ (* 2.0 cell) full)))
                     (taken (and ratio
                                 (mapcar #'car
                                         (cl-remove-if-not
                                          (lambda (entry)
                                            (< (abs (- (* ratio (cdr entry))
                                                       (* 2.0 cell)))
                                               (* 0.1 cell)))
                                          widths)))))
                (when taken
                  (push (cons family (cons ratio taken)) result)
                  (setq missing
                        (font-size-beauty--sorted-difference
                         missing taken)))))))
        (cons (cons main (cons nil (append covered missing)))
              (nreverse result))))))

(defun font-size-beauty--main-probe-font (family)
  "Return the realized font drawing a non-emoji probe string for FAMILY, or nil."
  (cl-some (lambda (sample)
             (and (> (length sample) 0)
                  (not (eq (aref char-script-table (aref sample 0)) 'emoji))
                  (let ((font (font-size-beauty--font-at sample)))
                    (and font
                         (equal (font-size-beauty--font-family font) family)
                         font))))
           font-size-beauty-probe-strings))

(defun font-size-beauty--measure-wide-ranges (plan chars cell)
  "Return sorted (FROM . TO) ranges of CHARS drawn >= 1.5 * CELL wide.
PLAN is the symbol plan from `font-size-beauty--symbol-plan'.  Uses one
`font-get-glyphs' batch call per font in PLAN to avoid per-character
`string-pixel-width' calls, falling back to `string-pixel-width' only
for characters that lack a glyph in their planned font."
  (let ((measured (make-hash-table :test #'eq))
        (cell-f (float cell))
        wide-chars)
    (dolist (entry plan)
      (let* ((family (car entry))
             (entry-chars (cddr entry))
             (probe-chars (and entry-chars
                               (cl-subseq entry-chars 0
                                          (min 8 (length entry-chars)))))
             (sample-font
              (or (cl-some (lambda (c)
                             (let ((f (font-size-beauty--font-at (string c))))
                               (and f
                                    (equal (font-size-beauty--font-family f)
                                           family)
                                    f)))
                           probe-chars)
                  (and (eq entry (car plan))
                       (font-size-beauty--main-probe-font family)))))
        (when (and sample-font entry-chars)
          (let* ((str (apply #'string entry-chars))
                 (glyphs (ignore-errors
                           (font-get-glyphs sample-font 0 (length str) str))))
            (when (and (vectorp glyphs) (= (length glyphs) (length str)))
              (let ((i 0))
                (dolist (c entry-chars)
                  (let ((g (aref glyphs i)))
                    (when (and (vectorp g) (> (length g) 4)
                               (numberp (aref g 4)) (> (aref g 4) 0))
                      (puthash c t measured)
                      (when (>= (/ (float (aref g 4)) cell-f) 1.5)
                        (push c wide-chars))))
                  (setq i (1+ i)))))))))
    (dolist (c chars)
      (unless (gethash c measured)
        (when (>= (/ (float (string-pixel-width (string c))) cell-f) 1.5)
          (push c wide-chars))))
    (font-size-beauty--ranges wide-chars)))

(defun font-size-beauty--ranges-to-width-table (chars wide-ranges)
  "Build an optimized `char-width-table' for CHARS with WIDE-RANGES set to 2."
  (let ((table (make-char-table nil)))
    (dolist (c chars)
      (aset table c 1))
    (dolist (range wide-ranges)
      (let ((c (car range))
            (to (cdr range)))
        (while (<= c to)
          (aset table c 2)
          (setq c (1+ c)))))
    (optimize-char-table table)
    table))

(defun font-size-beauty--uninstall-width-table ()
  "Restore what `font-size-beauty--wide-symbols' changed globally.
That is the `char-width-table' and `use-default-font-for-symbols'."
  (when (and font-size-beauty--width-table
             (eq char-width-table font-size-beauty--width-table))
    (setq char-width-table (char-table-parent font-size-beauty--width-table)))
  (setq font-size-beauty--width-table nil
        font-size-beauty--width-table-key nil)
  (unless (eq font-size-beauty--saved-symbol-font 'unset)
    (setq-default use-default-font-for-symbols
                  font-size-beauty--saved-symbol-font)
    (setq font-size-beauty--saved-symbol-font 'unset)))

(defun font-size-beauty--wide-symbols (ascii main)
  "Make the ambiguous-width symbols two cells wide on the selected frame.
ASCII and MAIN are family names: the default font and the font that
draws the first probe string.  Return the fallback fonts used, as
\(FAMILY . CELLS), CELLS being the drawn width of one of their symbols."
  ;; Symbols are drawn with the font of the default face when it has
  ;; them, which would keep them one cell wide.
  (when (eq font-size-beauty--saved-symbol-font 'unset)
    (setq font-size-beauty--saved-symbol-font
          (default-value 'use-default-font-for-symbols)))
  (setq-default use-default-font-for-symbols nil)
  (let* ((chars (font-size-beauty--wide-chars))
         ;; The characters belong to the key: a change of the ranges
         ;; plans again.  So do the installed families: a fallback font
         ;; installed later must not meet the plan made without it.
         (key (list 'symbols ascii main
                    (font-size-beauty--symbol-fallbacks main)
                    font-size-beauty-extra-wide-ranges))
         (plan (or (gethash key font-size-beauty--cache)
                   (font-size-beauty--cache-put
                    key (font-size-beauty--symbol-plan main chars))))
         (cell (float (string-pixel-width "a"))))
    (dolist (entry plan)
      (font-size-beauty--assign (car entry) (cddr entry)))
    (font-size-beauty--refresh)
    (dolist (entry (cdr plan))
      (let* ((sample (string (nth 2 entry)))
             (font (font-size-beauty--font-at sample)))
        (when font
          (font-size-beauty--fit-ratio
           (car entry) (font-size-beauty--rescale-keys-for font) sample
           (min 2.0 (max 0.5 (cadr entry)))))))
    ;; Make the table agree with what is drawn now.  The table is
    ;; installed once; later runs only update its entries, and only when
    ;; the fonts or their sizes changed.
    (when (> cell 0)
      (let ((parent (if (eq char-width-table font-size-beauty--width-table)
                        (char-table-parent font-size-beauty--width-table)
                      char-width-table)))
        (unless (eq char-width-table font-size-beauty--width-table)
          (setq font-size-beauty--width-table-key nil))
        (let ((table-key (list key (font-size-beauty--default-pixel-size) cell
                               (sort (mapcar #'cdr
                                             (font-size-beauty--own-ratios))
                                     #'<))))
          (unless (equal table-key font-size-beauty--width-table-key)
            ;; Frames of different sizes take turns: each table is measured
            ;; once.  Every table has the current parent table of Emacs.
            (let* ((cache-key (list 'width-table table-key))
                   (ranges-key (list 'width-ranges table-key))
                   (table
                    (or (gethash cache-key font-size-beauty--cache)
                        (let* ((ranges
                                (or (gethash ranges-key font-size-beauty--cache)
                                    (font-size-beauty--cache-put
                                     ranges-key
                                     (font-size-beauty--measure-wide-ranges
                                      plan chars cell))))
                               (new (font-size-beauty--ranges-to-width-table
                                     chars ranges)))
                          (puthash cache-key new font-size-beauty--cache)))))
              (unless (eq (char-table-parent table) parent)
                (set-char-table-parent table parent))
              (setq font-size-beauty--width-table table
                    char-width-table table
                    font-size-beauty--width-table-key table-key))))))
    (when (> cell 0)
      (mapcar (lambda (entry)
                (cons (car entry)
                      (/ (string-pixel-width (string (nth 2 entry))) cell)))
              (cdr plan)))))

;;; Adjustment

(defun font-size-beauty--adjusted-frame-p (frame)
  "Return non-nil if this library adjusts FRAME.
That is a live graphical frame that is not a child frame: pop-ups such
as completion candidates are child frames and keep their own setup."
  (and (frame-live-p frame)
       (display-graphic-p frame)
       (not (frame-parameter frame 'parent-frame))))

(defun font-size-beauty--frames ()
  "Return the frames to adjust, with the selected frame last.
The rescale ratios are shared by all frames, so the frame in use is
adjusted last to get exactly its own ratios."
  (let ((frames (cl-remove-if-not #'font-size-beauty--adjusted-frame-p
                                  (frame-list)))
        (selected (selected-frame)))
    (if (memq selected frames)
        (append (delq selected frames) (list selected))
      frames)))

(defun font-size-beauty--main-family ()
  "Return the family that draws the first probe string that is no emoji.
The ambiguous-width symbols are drawn with it.  Return nil if there is
no such string."
  (cl-some (lambda (sample)
             (and (> (length sample) 0)
                  (not (eq (aref char-script-table (aref sample 0)) 'emoji))
                  (font-size-beauty--font-family
                   (font-size-beauty--font-at sample))))
           font-size-beauty-probe-strings))

(defun font-size-beauty--signature ()
  "Return the families of the fonts that the adjustment measures."
  (mapcar (lambda (string)
            (font-size-beauty--font-family
             (and (> (length string) 0) (font-size-beauty--font-at string))))
          (cons "a" font-size-beauty-probe-strings)))

(defun font-size-beauty--resolve-reason (frame-arg frame interactive-p)
  "Return the trigger reason symbol for a `font-size-beauty-apply' call.
FRAME-ARG is the argument passed by the caller, FRAME is the resolved
frame, and INTERACTIVE-P is non-nil for interactive calls."
  (cond
   (font-size-beauty--current-reason font-size-beauty--current-reason)
   (interactive-p 'manual)
   ((and frame-arg
         (null (frame-parameter frame 'font-size-beauty-signature))
         (memq #'font-size-beauty-apply after-make-frame-functions))
    'new-frame)
   (t 'manual)))

;;;###autoload
(defun font-size-beauty-apply (&optional frame quiet)
  "Fit the fonts of graphical FRAME to the character grid.
FRAME defaults to the selected frame.  Do nothing on a terminal
frame or a child frame.  Non-nil QUIET suppresses the summary and the
grid warnings; failures are still reported.  The result is kept in the
frame parameter `font-size-beauty-result' and in
`font-size-beauty-last-result'."
  (interactive)
  (let* ((frame-arg frame)
         (frame (or frame (selected-frame)))
         (reason (font-size-beauty--resolve-reason
                  frame-arg frame (called-interactively-p 'any)))
         retry)
    (cond
     ((not (font-size-beauty--adjusted-frame-p frame))
      nil)
     (font-size-beauty--applying
      (setq font-size-beauty--reapply-pending t
            font-size-beauty--pending-reason
            (font-size-beauty--merge-reason
             font-size-beauty--pending-reason reason)))
     ((and (eq (window-system frame) 'ns)
           (not (eq (frame-visible-p frame) t)))
      (set-frame-parameter frame 'font-size-beauty-pending-visible t))
     ((and (eq (window-system frame) 'ns)
           inhibit-redisplay)
      (setq retry t))
     (t
      (set-frame-parameter frame 'font-size-beauty-pending-visible nil)
      (with-selected-frame frame
        ;; The glyphs are measured as the fonts draw them: the pad rules
        ;; are off until the end, where `font-size-beauty--set-pad-targets'
        ;; sets them.
        (let ((font-size-beauty--applying t)
              (font-size-beauty--pad-paused t)
              (start-monitor-key (font-size-beauty--monitor-key frame))
              (started-at (float-time))
              (steps nil)
              (err-msg nil))
          (cl-flet ((record-step (key t0)
                      (setq steps
                            (plist-put steps key
                                       (font-size-beauty--elapsed-ms
                                        t0 (float-time))))))
            (when (timerp font-size-beauty--check-timer)
              (cancel-timer font-size-beauty--check-timer)
              (setq font-size-beauty--check-timer nil))
            (font-size-beauty--mark-ns-face-dirty frame)
            (unwind-protect
                (condition-case err
                    (let* ((t0 (float-time))
                           (_ (font-size-beauty--check-options))
                           (_ (when font-size-beauty--options-changed
                                (setq font-size-beauty--options-changed nil
                                      font-size-beauty--width-table-key nil)
                                (clrhash font-size-beauty--cache)))
                           (_ (font-size-beauty--load-disk-cache))
                           (_ (record-step :check-options t0))
                           (_ (setq font-size-beauty--weight-trace nil))
                           (t1 (float-time))
                           (fonts (font-size-beauty--apply-fonts))
                           (_ (record-step :apply-fonts t1))
                           (_ (font-size-beauty--trace-weight 'fonts frame))
                           (t2 (float-time))
                           (height (font-size-beauty--set-height frame))
                           (_ (record-step :set-height t2))
                           (_ (font-size-beauty--trace-weight 'height frame))
                           ;; After the height: a new height gives the frame
                           ;; a new fontset, which has none of the entries
                           ;; set on the old one.
                           (t3 (float-time))
                           (_ (let ((family (cdr (assq 'japanese fonts))))
                                (when family
                                  (font-size-beauty--take-over-japanese
                                   family))))
                           ;; `emoji' and the scripts can lose to entries of
                           ;; the system as `japanese' does.
                           (__ (dolist (entry fonts)
                                 (unless (memq (car entry) '(ascii japanese))
                                   (font-size-beauty--take-over-script
                                    (car entry) (cdr entry)))))
                           (_ (record-step :take-over t3))
                           (t4 (float-time))
                           (ascii (font-size-beauty--font-family
                                   (font-size-beauty--font-at "a")))
                           ;; For a character without an entry in the
                           ;; fontset, Emacs can choose another font at the
                           ;; first refresh after a change of the default
                           ;; font (seen with Emacs 29.3, not traced).
                           ;; Refresh first, or the ratio would be measured
                           ;; and cached for a font that is not drawn.
                           (_ (font-size-beauty--refresh))
                           (targets (font-size-beauty--targets ascii))
                           (errors (font-size-beauty--rescale ascii targets))
                           (_ (record-step :rescale t4))
                           ;; Looked up again: it is left out of TARGETS when
                           ;; the font of the default face draws it.
                           (t5 (float-time))
                           (main (font-size-beauty--main-family))
                           (fallbacks
                            (cond
                             ((and font-size-beauty-wide-width main)
                              (font-size-beauty--wide-symbols ascii main))
                             (t (font-size-beauty--uninstall-width-table)
                                (font-size-beauty--unassign)
                                nil)))
                           (_ (record-step :wide-symbols t5))
                           ;; After the width table: the rules go to the
                           ;; characters that are two cells wide.
                           (t6 (float-time))
                           (padded (let ((font-size-beauty--pad-paused nil))
                                     (font-size-beauty--set-pad-targets
                                      targets)))
                           (_ (record-step :pad-targets t6)))
                      (when (frame-live-p frame)
                        (font-size-beauty--trace-weight 'end frame)
                        (set-frame-parameter frame
                                             'font-size-beauty-monitor-key
                                             start-monitor-key)
                        (set-frame-parameter frame
                                             'font-size-beauty-signature
                                             (font-size-beauty--signature))
                        (setq font-size-beauty--last-error nil)
                        (setq font-size-beauty-last-result
                              (list :ascii ascii
                                    :targets (mapcar #'car targets)
                                    :fonts fonts :height height
                                    :pixels (font-size-beauty--default-pixel-size)
                                    :errors errors
                                    :fallbacks fallbacks
                                    :emoji-adjust font-size-beauty--emoji-adjust
                                    :pad-targets font-size-beauty--pad-targets
                                    :padded (mapcar #'car padded)
                                    :weight-trace
                                    (reverse font-size-beauty--weight-trace)
                                    :ratios (font-size-beauty--own-ratios)))
                        (set-frame-parameter frame 'font-size-beauty-result
                                             font-size-beauty-last-result)
                        (unless quiet
                          (message "font-size-beauty: %s + %s height=%d"
                                   ascii (mapconcat #'car targets ", ") height)
                          (dolist (e errors)
                            (when (> (abs (cdr e))
                                     font-size-beauty-cell-tolerance)
                              (message
                               "font-size-beauty: %s is %+.1f%% off the grid"
                               (car e) (* 100 (cdr e))))))
                        ;; Scheduled below: nothing is scheduled while adjusting.
                        (setq retry
                              (or (font-size-beauty--weight-lost-p frame)
                                  (not (equal start-monitor-key
                                              (font-size-beauty--monitor-key
                                               frame))))))
                      (font-size-beauty--save-disk-cache))
                  (error (setq err-msg (error-message-string err)
                               font-size-beauty--last-error err-msg)
                         ;; Without a signature `--check-fonts' would run
                         ;; into the same error at each major mode.
                         (when (frame-live-p frame)
                           (set-frame-parameter
                            frame 'font-size-beauty-signature
                            (ignore-errors (font-size-beauty--signature))))
                         (message "font-size-beauty: setup failed: %s"
                                  err-msg)))
              (font-size-beauty--record-timing
               started-at (float-time) steps reason err-msg
               (or retry font-size-beauty--reapply-pending))))))))
    (when (and (not font-size-beauty--applying)
               (or retry font-size-beauty--reapply-pending))
      (let ((next-reason (if font-size-beauty--reapply-pending
                             (or font-size-beauty--pending-reason 'retry)
                           'retry)))
        (setq font-size-beauty--reapply-pending nil
              font-size-beauty--pending-reason nil)
        (font-size-beauty--schedule-with-reason next-reason)))))

;;;###autoload
(defun font-size-beauty-refresh ()
  "Discard the measurements and adjust every graphical frame."
  (interactive)
  (clrhash font-size-beauty--cache)
  (font-size-beauty--delete-disk-cache)
  (setq font-size-beauty--remeasured nil)
  (setq font-size-beauty--width-table-key nil)
  (let ((font-size-beauty--current-reason 'refresh))
    (dolist (frame (font-size-beauty--frames))
      (font-size-beauty-apply frame))))

;;; Triggers

(defconst font-size-beauty--burst-runs 5
  "Number of automatic adjustments that make a burst.
When they come within `font-size-beauty--burst-seconds', the next
one waits.")

(defconst font-size-beauty--burst-seconds 10.0
  "Seconds in which `font-size-beauty--burst-runs' adjustments make a burst.")

(defun font-size-beauty--reapply-all ()
  "Adjust every graphical frame quietly.
If an adjustment is already in progress (for example, when `redisplay'
fires timers), remember the request instead of reentering
`font-size-beauty-apply'."
  (setq font-size-beauty--timer nil)
  (let ((reason (or font-size-beauty--scheduled-reason 'font-change)))
    (setq font-size-beauty--scheduled-reason nil)
    (if font-size-beauty--applying
        (setq font-size-beauty--reapply-pending t
              font-size-beauty--pending-reason
              (font-size-beauty--merge-reason
               font-size-beauty--pending-reason reason))
      ;; A changed option can make the measurements wrong.
      (when font-size-beauty--options-changed
        (setq font-size-beauty--options-changed nil
              font-size-beauty--width-table-key nil)
        (clrhash font-size-beauty--cache))
      (push (float-time) font-size-beauty--run-times)
      (let ((font-size-beauty--current-reason reason))
        (dolist (frame (font-size-beauty--frames))
          (font-size-beauty-apply frame t))))))

(defun font-size-beauty--idle-delay ()
  "Return `font-size-beauty-idle-delay', or 0.3 if it is no valid time.
The timers start from advice on `set-face-attribute': an invalid value
must not signal an error to the caller of that function."
  (if (and (numberp font-size-beauty-idle-delay)
           (>= font-size-beauty-idle-delay 0))
      font-size-beauty-idle-delay
    0.3))

(defun font-size-beauty--startup-delay ()
  "Return `font-size-beauty-startup-delay', or `font-size-beauty--idle-delay'."
  (if (and (numberp font-size-beauty-startup-delay)
           (>= font-size-beauty-startup-delay 0))
      font-size-beauty-startup-delay
    (font-size-beauty--idle-delay)))

(defun font-size-beauty--delay ()
  "Return the idle time to wait before the next automatic adjustment.
That is `font-size-beauty-idle-delay', but the burst time when the
adjustment ran `font-size-beauty--burst-runs' times in the last
`font-size-beauty--burst-seconds' seconds.  Another package that sets
the default face again after each adjustment would otherwise make the
two run in a loop."
  (let ((now (float-time))
        (delay (font-size-beauty--idle-delay)))
    (setq font-size-beauty--run-times
          (cl-remove-if (lambda (time)
                          (> (- now time) font-size-beauty--burst-seconds))
                        font-size-beauty--run-times))
    (cond
     ((>= (length font-size-beauty--run-times) font-size-beauty--burst-runs)
      (unless font-size-beauty--slowed
        (setq font-size-beauty--slowed t)
        (message (concat "font-size-beauty: the fonts change again and again "
                         "(another package?); adjusting less often")))
      (max delay font-size-beauty--burst-seconds))
     (t (setq font-size-beauty--slowed nil)
        delay))))

(defun font-size-beauty--schedule-with-reason (reason)
  "Adjust every frame after a short idle time with trigger REASON.
Calls in a row share one timer."
  (unless font-size-beauty--applying
    (setq font-size-beauty--scheduled-reason
          (font-size-beauty--merge-reason
           font-size-beauty--scheduled-reason reason))
    (font-size-beauty--schedule)))

(defun font-size-beauty--schedule (&rest _)
  "Adjust every frame after a short idle time, unless called by ourselves.
Calls in a row share one timer."
  (unless font-size-beauty--applying
    (unless font-size-beauty--scheduled-reason
      (setq font-size-beauty--scheduled-reason 'font-change))
    (when (timerp font-size-beauty--timer)
      (cancel-timer font-size-beauty--timer))
    (let ((delay (if (and (eq font-size-beauty--scheduled-reason 'startup)
                          (not font-size-beauty--slowed))
                     (font-size-beauty--startup-delay)
                   (font-size-beauty--delay))))
      (setq font-size-beauty--timer
            (run-with-idle-timer delay nil #'font-size-beauty--reapply-all)))))

(defun font-size-beauty--schedule-external (&optional reason)
  "Adjust every frame after an external change REASON, deferring while applying.
Unlike `font-size-beauty--schedule', a trigger arriving during
`font-size-beauty-apply' sets `font-size-beauty--reapply-pending' so it
is scheduled once the current adjustment finishes."
  (let ((tag (or reason 'font-change)))
    (if font-size-beauty--applying
        (setq font-size-beauty--reapply-pending t
              font-size-beauty--pending-reason
              (font-size-beauty--merge-reason
               font-size-beauty--pending-reason tag))
      (font-size-beauty--schedule-with-reason tag))))

(defvar font-size-beauty-mode)          ; defined by the minor mode below

(defun font-size-beauty--after-startup ()
  "Adjust every graphical frame once Emacs finishes startup.
Emacs sets up the frames after the init file (via the function
`frame-notice-user-settings'): waiting for `window-setup-hook' avoids
touching half-initialized frames and avoids adjusting twice at startup."
  (remove-hook 'window-setup-hook #'font-size-beauty--after-startup)
  (when font-size-beauty-mode
    (when font-size-beauty--startup-timeline
      (setq font-size-beauty--startup-timeline
            (plist-put font-size-beauty--startup-timeline
                       :scheduled-at (float-time))))
    (font-size-beauty--schedule-external 'startup)))

(defun font-size-beauty--option-changed (symbol _value operation where)
  "Adjust again after option SYMBOL was set.
This is a variable watcher of the options of `font-size-beauty--options'.
It runs before the value is stored, so the adjustment is left to the idle
time.  Only OPERATION `set' counts: a binding by `let' is ignored, and so
is a buffer-local value (WHERE is non-nil).  Changing
`font-size-beauty-idle-delay', `font-size-beauty-startup-delay', or
`font-size-beauty-cache-file' takes effect without discarding the cache."
  (when (and (eq operation 'set) (null where))
    (cond
     ((eq symbol 'font-size-beauty-cache-file)
      ;; The measurements of this session are not in the new file yet.
      (setq font-size-beauty--cache-loaded-file nil
            font-size-beauty--cache-dirty t))
     ((not (memq symbol '(font-size-beauty-idle-delay
                          font-size-beauty-startup-delay)))
      (setq font-size-beauty--options-changed t)
      (font-size-beauty--schedule-external 'option)))))

(defun font-size-beauty--check-fonts ()
  "Adjust the frames if the fonts differ from the ones last measured.
The fonts of the selected frame are compared with the ones measured on
that frame, so that frames with fonts of their own do not look like a
change.  Do nothing if an adjustment is already running, as `redisplay'
during `font-size-beauty-apply' can fire idle timers."
  (setq font-size-beauty--check-timer nil)
  (when (and (not font-size-beauty--applying)
             (font-size-beauty--adjusted-frame-p (selected-frame))
             (or (not (eq (window-system) 'ns))
                 (font-size-beauty--can-redisplay-p))
             (not (equal (font-size-beauty--signature)
                         (frame-parameter nil 'font-size-beauty-signature))))
    (font-size-beauty--schedule-with-reason 'font-change)))

(defun font-size-beauty--schedule-check ()
  "Check the fonts after a short idle time.
This is the function of `after-change-major-mode-hook'.  A major mode
can bring other fonts, and the check is left to the idle time because
buffers are created often."
  (unless (or font-size-beauty--applying
              (timerp font-size-beauty--check-timer))
    (setq font-size-beauty--check-timer
          (run-with-idle-timer (font-size-beauty--idle-delay) nil
                               #'font-size-beauty--check-fonts))))

(defun font-size-beauty--frame-moved (frame)
  "Adjust after FRAME moved to another monitor.
The hook runs repeatedly while a frame is dragged, so it is debounced."
  (when (and (font-size-beauty--adjusted-frame-p frame)
             (not (equal (frame-parameter frame 'font-size-beauty-monitor-key)
                         (font-size-beauty--monitor-key frame))))
    (font-size-beauty--schedule-external 'monitor)))

(defun font-size-beauty--frame-state-changed (frame)
  "Adjust when FRAME becomes visible after a deferred NS adjustment."
  (when (and (framep frame)
             (frame-parameter frame 'font-size-beauty-pending-visible)
             (font-size-beauty--adjusted-frame-p frame)
             (eq (frame-visible-p frame) t))
    (set-frame-parameter frame 'font-size-beauty-pending-visible nil)
    (font-size-beauty--schedule-external 'visibility)))

(defun font-size-beauty--theme-changed (&rest _)
  "Adjust after a theme changed the faces.
A height that the theme sets is noticed by
`font-size-beauty--frame-base-height'."
  (font-size-beauty--schedule-external 'theme))

(defun font-size-beauty--language-changed ()
  "Adjust after the language environment changed.
Emacs replaces `char-width-table' then, and the table that this library
installed for `font-size-beauty-wide-width' with it."
  (font-size-beauty--schedule-external 'font-change))

(defconst font-size-beauty--font-attributes
  '(:family :foundry :width :height :weight :slant :font :fontset)
  "Face attributes that change the font.")

(defun font-size-beauty--after-set-face-attribute (face frame &rest args)
  "Adjust after `set-face-attribute' changed a font attribute of FACE.
Only the default face matters, on all frames (FRAME nil or t) or on a
frame that this library adjusts: Emacs sets the faces of each new frame,
child frames included, which must not adjust the others.  ARGS are the
attributes and values given to `set-face-attribute'; a change of colors
only is ignored."
  (when (and (eq face 'default) (not font-size-beauty--applying)
             (or (not (framep frame))
                 (and (font-size-beauty--adjusted-frame-p frame)
                      ;; Emacs sets the faces of a new frame while it makes
                      ;; the frame; `after-make-frame-functions' adjusts it
                      ;; next, so another run would repeat that.
                      (frame-parameter frame 'font-size-beauty-signature)))
             (cl-loop for (attribute _value) on args by #'cddr
                      thereis (memq attribute
                                    font-size-beauty--font-attributes)))
    (font-size-beauty--schedule)))

(defun font-size-beauty--monitors-changed (&rest _)
  "Adjust again after the monitor setup changed.
This is a function of `display-monitors-changed-functions'.  A monitor
that was plugged in or out, or whose resolution or scale changed, can
change the scale of the frames."
  (font-size-beauty--schedule-external 'monitor))

(defun font-size-beauty--after-reconsider (&rest _)
  "Adjust after Emacs recreated the default font of a frame.
Emacs does so (`reconsider-frame-fonts') when the window system reports
a changed Xft or GTK setting, which can happen shortly after the
startup.  The call resets the height and the fontset of the frame, and
can come with a new scale, which is measured again."
  (font-size-beauty--schedule-external 'font-change))

(defconst font-size-beauty--advices
  '((reconsider-frame-fonts . font-size-beauty--after-reconsider)
    (set-fontset-font . font-size-beauty--schedule)
    (set-face-attribute . font-size-beauty--after-set-face-attribute))
  "Pairs of a function and the :after advice that this mode puts on it.")

(defun font-size-beauty--role-p (role)
  "Return non-nil if ROLE is a role of `font-size-beauty-fonts'.
That is `ascii', `japanese', `emoji' or a script of `char-script-table'."
  (and (symbolp role)
       (or (memq role '(ascii japanese emoji))
           (memq role (char-table-extra-slot char-script-table 0)))))

(defun font-size-beauty--weight-p (weight)
  "Return non-nil if WEIGHT is a weight that `:weight' takes."
  (and (symbolp weight)
       (not (null weight))
       (not (eq weight 'unspecified))
       (or (eq weight 'normal)
           (rassq weight (face-valid-attribute-values :weight)))
       t))

(defun font-size-beauty--check-options ()
  "Signal a `user-error' if an option has an invalid value."
  (unless (font-size-beauty--valid-by-monitor-p font-size-beauty-scale)
    (user-error "Invalid `font-size-beauty-scale': %S" font-size-beauty-scale))
  (unless (or (null font-size-beauty-size)
              (and (numberp font-size-beauty-size)
                   (> font-size-beauty-size 0)))
    (user-error "Invalid `font-size-beauty-size': %S" font-size-beauty-size))
  (unless (and (listp font-size-beauty-weight)
               (cl-every (lambda (entry)
                           (and (consp entry)
                                (or (stringp (car entry))
                                    (font-size-beauty--role-p (car entry)))
                                (or (font-size-beauty--weight-p (cdr entry))
                                    (functionp (cdr entry)))))
                         font-size-beauty-weight))
    (user-error "Invalid `font-size-beauty-weight': %S"
                font-size-beauty-weight))
  (unless (font-size-beauty--valid-by-monitor-p
           font-size-beauty-min-physical-size)
    (user-error "Invalid `font-size-beauty-min-physical-size': %S"
                font-size-beauty-min-physical-size))
  (cl-flet ((check (name valid)
              (unless valid
                (user-error "Invalid `%s': %S" name (symbol-value name)))))
    (check 'font-size-beauty-probe-strings
           (and (listp font-size-beauty-probe-strings)
                (cl-every #'stringp font-size-beauty-probe-strings)))
    (check 'font-size-beauty-symbol-fallback-families
           (and (listp font-size-beauty-symbol-fallback-families)
                (cl-every #'stringp
                          font-size-beauty-symbol-fallback-families)))
    (check 'font-size-beauty-extra-wide-ranges
           (and (listp font-size-beauty-extra-wide-ranges)
                (cl-every (lambda (range)
                            (and (consp range)
                                 (characterp (car range))
                                 (characterp (cdr range))
                                 (<= (car range) (cdr range))))
                          font-size-beauty-extra-wide-ranges)))
    (check 'font-size-beauty-cjk-fit
           (memq font-size-beauty-cjk-fit '(rescale pad)))
    ;; A padded line drawing character breaks up: `pad' leaves the
    ;; symbols that the default font has to it, and the wide symbols
    ;; would undo that.
    (when (and font-size-beauty-wide-width (eq font-size-beauty-cjk-fit 'pad))
      (user-error (concat "`font-size-beauty-wide-width' cannot be used "
                          "with `font-size-beauty-cjk-fit' set to `pad'")))
    (dolist (name '(font-size-beauty-cell-tolerance
                    font-size-beauty-emoji-adjust-limit
                    font-size-beauty-idle-delay))
      (check name (and (numberp (symbol-value name))
                       (>= (symbol-value name) 0))))
    (check 'font-size-beauty-startup-delay
           (or (null font-size-beauty-startup-delay)
               (and (numberp font-size-beauty-startup-delay)
                    (>= font-size-beauty-startup-delay 0))))
    (check 'font-size-beauty-cache-file
           (or (null font-size-beauty-cache-file)
               (and (stringp font-size-beauty-cache-file)
                    (not (string-empty-p font-size-beauty-cache-file))))))
  (unless (and (listp font-size-beauty-fonts)
               (cl-every (lambda (entry)
                           (and (consp entry)
                                (font-size-beauty--role-p (car entry))
                                (or (stringp (cdr entry))
                                    (and (listp (cdr entry))
                                         (cl-every #'stringp (cdr entry))))))
                         font-size-beauty-fonts))
    (user-error "Invalid `font-size-beauty-fonts': %S" font-size-beauty-fonts)))

(defun font-size-beauty--restore-heights ()
  "Give every frame the height it has without this library.
That is the base of the frame (`font-size-beauty--frame-base-height'),
or the height declared for the default face."
  (let* ((declared (face-attribute 'default :height t))
         (fallback (and (integerp declared) declared)))
    (dolist (frame (frame-list))
      (when (font-size-beauty--adjusted-frame-p frame)
        (let ((height (or (frame-parameter frame 'font-size-beauty-base-height)
                          fallback)))
          (when height
            (set-face-attribute 'default frame :height height)
            (font-size-beauty--mark-ns-face-dirty frame))))
      (dolist (parameter font-size-beauty--frame-parameters)
        (set-frame-parameter frame parameter nil)))))

(defun font-size-beauty--enable ()
  "Start adjusting: set the hooks and the advice, and adjust every frame.
An invalid option leaves the mode off."
  (condition-case err
      (font-size-beauty--check-options)
    (user-error
     ;; Turned on again while on: take back the earlier setup too.
     (when (memq #'font-size-beauty-apply after-make-frame-functions)
       (font-size-beauty--disable))
     (setq font-size-beauty-mode nil)
     (signal (car err) (cdr err))))
  (with-eval-after-load 'frameset
    ;; `desktop-save-mode' saves the frame parameters: the height and the
    ;; family to give back belong to this session only.
    (dolist (parameter font-size-beauty--frame-parameters)
      (setf (alist-get parameter frameset-filter-alist) :never)))
  (add-hook 'after-make-frame-functions #'font-size-beauty-apply)
  (add-hook 'move-frame-functions #'font-size-beauty--frame-moved)
  (add-hook 'window-state-change-functions
            #'font-size-beauty--frame-state-changed)
  (add-hook 'display-monitors-changed-functions
            #'font-size-beauty--monitors-changed)
  (add-hook 'enable-theme-functions #'font-size-beauty--theme-changed)
  (add-hook 'disable-theme-functions #'font-size-beauty--theme-changed)
  (add-hook 'set-language-environment-hook
            #'font-size-beauty--language-changed)
  (add-hook 'after-setting-font-hook #'font-size-beauty--schedule)
  (add-hook 'after-change-major-mode-hook #'font-size-beauty--schedule-check)
  (dolist (pair font-size-beauty--advices)
    (when (fboundp (car pair))
      (advice-add (car pair) :after (cdr pair))))
  (dolist (option font-size-beauty--options)
    (add-variable-watcher option #'font-size-beauty--option-changed))
  (setq font-size-beauty--startup-timeline
        (list :enabled-at (float-time) :startup-runs 0)
        font-size-beauty--startup-phase t)
  (if after-init-time
      (let ((font-size-beauty--current-reason 'enable))
        (dolist (frame (font-size-beauty--frames))
          (font-size-beauty-apply frame)))
    (add-hook 'window-setup-hook #'font-size-beauty--after-startup)))

(defun font-size-beauty--disable ()
  "Stop adjusting and take back what this library changed."
  (remove-hook 'after-make-frame-functions #'font-size-beauty-apply)
  (remove-hook 'move-frame-functions #'font-size-beauty--frame-moved)
  (remove-hook 'window-state-change-functions
               #'font-size-beauty--frame-state-changed)
  (remove-hook 'display-monitors-changed-functions
               #'font-size-beauty--monitors-changed)
  (remove-hook 'enable-theme-functions #'font-size-beauty--theme-changed)
  (remove-hook 'disable-theme-functions #'font-size-beauty--theme-changed)
  (remove-hook 'set-language-environment-hook
               #'font-size-beauty--language-changed)
  (remove-hook 'after-setting-font-hook #'font-size-beauty--schedule)
  (remove-hook 'after-change-major-mode-hook
               #'font-size-beauty--schedule-check)
  (dolist (pair font-size-beauty--advices)
    (when (fboundp (car pair))
      (advice-remove (car pair) (cdr pair))))
  (remove-hook 'window-setup-hook #'font-size-beauty--after-startup)
  (dolist (option font-size-beauty--options)
    (remove-variable-watcher option #'font-size-beauty--option-changed))
  (setq font-size-beauty--options-changed nil
        font-size-beauty--reapply-pending nil
        font-size-beauty--scheduled-reason nil
        font-size-beauty--pending-reason nil
        font-size-beauty--startup-timeline nil
        font-size-beauty--startup-phase nil)
  (dolist (timer (list font-size-beauty--timer font-size-beauty--check-timer))
    (when (timerp timer)
      (cancel-timer timer)))
  (setq font-size-beauty--timer nil
        font-size-beauty--check-timer nil
        font-size-beauty--run-times nil
        font-size-beauty--slowed nil)
  (font-size-beauty--clear-own-ratios)
  (setq font-size-beauty--emoji-adjust nil
        font-size-beauty--pad-targets nil)
  (font-size-beauty--uninstall-emoji-composition)
  (font-size-beauty--uninstall-pad-composition)
  (font-size-beauty--uninstall-width-table)
  ;; The fontsets keep what was set, because it cannot be told apart from
  ;; the entries that were there before.
  (font-size-beauty--restore-family)
  (setq font-size-beauty--applied-fonts nil
        font-size-beauty--applied-letters nil
        font-size-beauty--applied-weights nil)
  (font-size-beauty--restore-weight)
  ;; Each frame realizes its fonts from its own fontset.  This comes
  ;; before the heights: it makes Emacs take the height of a frame from
  ;; its font again, which would replace the restored one (105 by 108).
  (dolist (frame (frame-list))
    (when (font-size-beauty--adjusted-frame-p frame)
      (with-selected-frame frame
        (font-size-beauty--refresh))))
  (font-size-beauty--restore-heights))

;;;###autoload
(define-minor-mode font-size-beauty-mode
  "Toggle fitting the fonts to the character grid.
When enabled, the fonts of the probe strings, the emoji advance and
the default height are adjusted for every graphical frame, now and
after a new frame, a move to another monitor, or a change of fonts."
  :global t
  :group 'font-size-beauty
  (if font-size-beauty-mode
      (font-size-beauty--enable)
    (font-size-beauty--disable)))

(defun font-size-beauty-unload-function ()
  "Undo the settings of this library before it is unloaded.
That is done also when the mode is off, since `font-size-beauty-apply'
can run without it.  Return nil, so that the usual unloading follows."
  (if font-size-beauty-mode
      (font-size-beauty-mode -1)
    (font-size-beauty--disable))
  nil)

(provide 'font-size-beauty)
;;; font-size-beauty.el ends here
