;;; font-size-beauty-diag.el --- Diagnostics for font-size-beauty  -*- lexical-binding: t; -*-

;; Copyright (C) 2026  twofaults

;; Author: twofaults <twofaults@users.noreply.github.com>
;; Assisted-by: Claude Code:claude-sonnet-5-5
;; Maintainer: twofaults <twofaults@users.noreply.github.com>
;; URL: https://github.com/twflts/emacs-font-size-beauty
;; Version: 0.1.0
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

;; `M-x font-size-beauty-diag' prints the environment, the monitors, the
;; availability of fonts and the drawn widths into the buffer
;; *font-size-beauty-diag*.  Copy the whole buffer into a bug report.  It
;; does not change any setting.
;;
;; Usage:
;;   1. In a graphical frame, `M-x font-size-beauty-diag'.  With a
;;      daemon, use a frame made by `emacsclient -c'.
;;   2. Copy the buffer.
;;
;; Run it twice to compare:
;;   A. Start with `emacs -Q' (no configuration), then load this file.
;;   B. Start with your configuration (`font-size-beauty-mode' enabled).

;;; Code:

(require 'cl-lib)

(defvar font-size-beauty-last-result)
(defvar font-size-beauty-mode)
(defvar font-size-beauty--last-error)
(defvar font-size-beauty--emoji-adjust)
(defvar font-size-beauty-cjk-fit)
(defvar font-size-beauty--pad-targets)
(defvar font-size-beauty--cache)
(defvar font-size-beauty-scale)
(defvar font-size-beauty-fonts)
(defvar font-size-beauty-size)
(defvar font-size-beauty-min-physical-size)
(defvar font-size-beauty--applied-fonts)
(defvar font-size-beauty-wide-width)
(defvar font-size-beauty--timings)
(defvar font-size-beauty--startup-timeline)

(declare-function font-info "font.c" (name &optional frame))
(declare-function fontset-font "fontset.c" (name ch &optional all))
(declare-function ns-get-resource "nsfns.m" (owner name))
(declare-function font-size-beauty-dark-p "font-size-beauty" (&optional frame))
(declare-function font-size-beauty--weight-of "font-size-beauty" (role family))
(declare-function font-size-beauty--ascii-family "font-size-beauty" (frame))
(declare-function font-size-beauty--scale "font-size-beauty" (frame))
(declare-function font-size-beauty--resolution "font-size-beauty" (frame))
(declare-function font-size-beauty--target-pixels "font-size-beauty" (frame))
(declare-function font-size-beauty--pixels-per-inch "font-size-beauty" (frame))
(declare-function font-size-beauty--min-pixels "font-size-beauty" (frame))

(defun font-size-beauty-diag--font-at (string)
  "Return the font that draws the first character of STRING.
This is `font-at' with the guard of `font-size-beauty--font-at', which
is not used here because this library runs without the other one.
`font-at' with a string ends Emacs when the default face of the
selected frame is not realized; `face-font' realizes it first."
  (and (or (not (display-graphic-p))
           (face-font 'default))
       (font-at 0 nil string)))

(defconst font-size-beauty-diag--candidate-families
  '(;; Monospace (Latin)
    "Cascadia Code" "Cascadia Mono" "JetBrains Mono" "Menlo" "SF Mono"
    "Monaco" "DejaVu Sans Mono" "Noto Sans Mono" "Consolas" "HackGen"
    "HackGen Console"
    ;; Japanese
    "BIZ UDGothic" "Hiragino Kaku Gothic ProN" "Hiragino Sans"
    "Noto Sans CJK JP" "Noto Sans Mono CJK JP" "IPAGothic" "Meiryo"
    "Yu Gothic"
    ;; Emoji
    "Apple Color Emoji" "Apple Emoji" "Noto Color Emoji" "Noto Emoji"
    "Segoe UI Emoji" "Twemoji Mozilla" "Symbola")
  "Font family names whose availability is checked.")

(defconst font-size-beauty-diag--test-strings
  '(("ASCII a"          . "a")
    ("Kana あ"          . "あ")
    ("Fullwidth Ａ"     . "Ａ")
    ("Kanji 亜"         . "亜")
    ("Kanji plane 2 𠀋"  . "𠀋")
    ("Kanji plane 2 𡈽"  . "𡈽")
    ("Arrow →"          . "→")
    ("Box drawing ─"    . "─")
    ("Shape ■"          . "■")
    ("Shape ○"          . "○")
    ("Emoji 😀"         . "😀")
    ("Emoji 😥"         . "😥")
    ("Emoji 🫠"         . "🫠")
    ("ZWJ 😶‍🌫️"        . "😶‍🌫️")
    ("VS16 ❤️"          . "❤️")
    ("VS16 ⚠️"          . "⚠️"))
  "Strings whose display width is measured, as (LABEL . STRING).")

(defconst font-size-beauty-diag--ambiguous-chars
  (concat "×÷±°§¶‰′″※"                  ; Latin-1 and punctuation
          "○●◎◇◆□■△▲▽▼★☆♀♂♪♭♯"  ; geometric shapes and symbols
          "←↑→↓⇒⇔∀∃∇∈∋∑√∞∠∧∨∩∪∫≒≠≡⊂⊃"  ; arrows and math
          "①②⑩ⅠⅡαβΩАБЯ"            ; enclosed, roman, Greek, Cyrillic
          "─│┌┏╋▀▄█▒")                  ; box drawing and blocks
  "East Asian Ambiguous width characters whose width is measured.")

(defun font-size-beauty-diag--insert (fmt &rest args)
  "Insert a line formatted from FMT and ARGS into the current buffer."
  (insert (apply #'format fmt args) "\n"))

(defun font-size-beauty-diag--safe (thunk)
  "Call THUNK and return its value, or an error string on failure."
  (condition-case err
      (funcall thunk)
    (error (format "ERROR: %S" err))))

(defun font-size-beauty-diag--decode (name)
  "Return NAME with raw CP932 bytes decoded, or NAME if it has none.
Windows font names such as the Japanese name of Meiryo may reach Emacs
as raw bytes, which print as control characters."
  (if (cl-some (lambda (c) (or (< c 32) (>= c #x3fff80))) name)
      (decode-coding-string (encode-coding-string name 'raw-text) 'cp932)
    name))

(defun font-size-beauty-diag--ink (font &optional size)
  "Return the strokes of FONT in pixels, as \"H=W bar=W dash=T\".
H is the width of the ink of the letter H, bar the width of the ink of
the vertical bar (the thickness of a vertical stem), and dash the height
of the ink of the hyphen (the thickness of a horizontal stroke).  A
heavier weight makes all three larger.  FONT is a font object, or a font
entity that is opened at SIZE pixels."
  (let ((object (if size (open-font font size) font)))
    (cl-flet ((glyph (string)
                (aref (font-get-glyphs object 0 1 string) 0)))
      (let ((h (glyph "H")) (bar (glyph "|")) (dash (glyph "-")))
        (format "H=%s bar=%s dash=%s"
                (if h (- (aref h 6) (aref h 5)) "?")
                (if bar (- (aref bar 6) (aref bar 5)) "?")
                (if dash (+ (aref dash 7) (aref dash 8)) "?"))))))

(defun font-size-beauty-diag--font-name (font)
  "Return a readable description of FONT, a font object or a string.
The family name is decoded when it holds raw bytes, and the XLFD name
is appended."
  (if (not (fontp font))
      (format "%s" font)
    (let ((family (font-size-beauty-diag--decode
                   (format "%s" (font-get font :family)))))
      (format "%s [%s]" family
              (font-size-beauty-diag--safe
               (lambda ()
                 (font-size-beauty-diag--decode (font-xlfd-name font))))))))

(defconst font-size-beauty-diag--rows
  '("亜唖娃阿哀" "😀😥🫠🙄🤔" "aaaaaaaaaa"
    "亜唖娃阿哀亜唖娃阿哀" "😥😓🫣🤗🫡🤔🫢🤭🤫🤥"
    "あいうえお" "😀😀😀😀😀" "𠀋𡈽𡌛𡑮𡢽")
  "Rows of five or ten cells drawn to compare Japanese and emoji widths.")

(defun font-size-beauty-diag--glyph-line (font string)
  "Return a line describing the first glyph of STRING drawn with FONT."
  (let* ((g (aref (font-get-glyphs font 0 (length string) string) 0))
         (adv (aref g 4))
         (lb (aref g 5))
         (rb (aref g 6)))
    (format "size=%s adv=%s lb=%s rb=%s ink=%s asc=%s desc=%s"
            (font-get font :size) adv lb rb (- rb lb) (aref g 7) (aref g 8))))

(defun font-size-beauty-diag--emit-timings ()
  "Insert the Apply timings section into the current buffer.
Safe when `font-size-beauty.el' is not loaded."
  (font-size-beauty-diag--insert "")
  (font-size-beauty-diag--insert "== 11. Apply timings ==")
  (let ((timeline (and (boundp 'font-size-beauty--startup-timeline)
                       font-size-beauty--startup-timeline))
        (timings (and (boundp 'font-size-beauty--timings)
                      font-size-beauty--timings)))
    (if (not timeline)
        (font-size-beauty-diag--insert "startup timeline: (none)")
      (let* ((enabled (plist-get timeline :enabled-at))
             (scheduled (plist-get timeline :scheduled-at))
             (first-start (plist-get timeline :first-start-at))
             (first-end (plist-get timeline :first-end-at))
             (runs (or (plist-get timeline :startup-runs) 0))
             (first (and first-start
                         (cl-find first-start timings
                                  :key (lambda (entry)
                                         (plist-get entry :started-at))))))
        (font-size-beauty-diag--insert
         "startup applied: %s  startup runs: %d"
         (cond ((plist-get first :error) "failed")
               (first-end "yes")
               (t "no"))
         runs)
        (font-size-beauty-diag--insert
         "  enabled-at=%s  scheduled-at=%s"
         (if enabled (format-time-string "%H:%M:%S.%3N" enabled) "-")
         (if scheduled (format-time-string "%H:%M:%S.%3N" scheduled) "-"))
        (font-size-beauty-diag--insert
         "  first-start-at=%s  first-end-at=%s"
         (if first-start (format-time-string "%H:%M:%S.%3N" first-start) "-")
         (if first-end (format-time-string "%H:%M:%S.%3N" first-end) "-"))
        (when (and enabled scheduled)
          (font-size-beauty-diag--insert
           "  enable->schedule: %.1f ms"
           (* 1000.0 (- scheduled enabled))))
        (when (and scheduled first-start)
          (font-size-beauty-diag--insert
           "  schedule->first-start (idle wait): %.1f ms"
           (* 1000.0 (- first-start scheduled))))
        (when (and first-start first-end)
          (font-size-beauty-diag--insert
           "  first-apply duration: %.1f ms"
           (* 1000.0 (- first-end first-start))))))
    (if (not timings)
        (font-size-beauty-diag--insert "recent applies: (none)")
      (font-size-beauty-diag--insert
       "recent applies (%d, newest first):" (length timings))
      (dolist (entry timings)
        (let* ((started (plist-get entry :started-at))
               (total (plist-get entry :total-ms))
               (reason (plist-get entry :reason))
               (err (plist-get entry :error))
               (steps (plist-get entry :steps)))
          (font-size-beauty-diag--insert
           "  %s reason=%-11s total=%6.1f ms  status=%s"
           (if started (format-time-string "%H:%M:%S.%3N" started) "-")
           reason (or total 0.0)
           (if err (format "ERROR: %s" err) "ok"))
          (when steps
            (let (parts)
              (cl-loop for (k v) on steps by #'cddr
                       do (push (format "%s=%.1f"
                                        (substring (symbol-name k) 1)
                                        v)
                                parts))
              (font-size-beauty-diag--insert
               "    steps (ms): %s"
               (mapconcat #'identity (nreverse parts) " ")))))))))

;;;###autoload
(defun font-size-beauty-diag ()
  "Print font and monitor diagnostics into *font-size-beauty-diag*.
No setting is changed.  Only a GUI frame is supported."
  (interactive)
  (unless (display-graphic-p)
    (user-error "Run in a GUI frame (with a daemon: emacsclient -c)"))
  (let ((buffer (get-buffer-create "*font-size-beauty-diag*")))
    (condition-case err
        (font-size-beauty-diag--print buffer)
      (error
       ;; What was printed so far matters most when something is broken.
       (with-current-buffer buffer
         (let ((inhibit-read-only t))
           (goto-char (point-max))
           (insert (format "\nSTOPPED by an error: %S\n" err))))
       (pop-to-buffer buffer)))))

(defun font-size-beauty-diag--print (buf)
  "Print the diagnostics into the buffer BUF and display it."
  ;; Settle pending NS `face_change' before calling `font-at' repeatedly.
  (when (and (eq (window-system) 'ns)
             (not inhibit-redisplay)
             (eq (frame-visible-p (selected-frame)) t))
    (redisplay t))
  (cl-flet ((emit (fmt &rest args)
              (apply #'font-size-beauty-diag--insert fmt args))
            (safely (thunk) (font-size-beauty-diag--safe thunk))
            (glyph-line (font string)
              (font-size-beauty-diag--glyph-line font string))
            (decode (name) (font-size-beauty-diag--decode name))
            (font-name (font) (font-size-beauty-diag--font-name font)))
    (let ((result (or (frame-parameter nil 'font-size-beauty-result)
                    (bound-and-true-p font-size-beauty-last-result)))
          rows)
      (with-current-buffer buf
        (let ((inhibit-read-only t))
          (erase-buffer)
          (emit "Date: %s"
                (format-time-string "%Y-%m-%d %H:%M:%S %z"))
          (emit "")

          ;; Section 1: environment
          (emit "== 1. Environment ==")
          (emit "emacs-version: %s" emacs-version)
          (emit "system-type: %s" system-type)
          (emit "window-system: %s" window-system)
          (emit "system-configuration: %s" system-configuration)
          (emit "system-configuration-features: %s"
                system-configuration-features)
          (emit "daemonp: %s" (daemonp))
          (emit "user-init-file: %s  init-file-had-error: %s  -q or -Q: %s"
                (and user-init-file (abbreviate-file-name user-init-file))
                (bound-and-true-p init-file-had-error)
                (null user-init-file))
          (emit "font-size-beauty loaded from: %s"
                (safely (lambda ()
                          (let ((file (locate-library "font-size-beauty")))
                            (and file (abbreviate-file-name file))))))
          (emit "font-size-beauty-mode: %s  last error: %s"
                (if (boundp 'font-size-beauty-mode)
                    font-size-beauty-mode
                  "(not loaded)")
                (and (boundp 'font-size-beauty--last-error)
                     font-size-beauty--last-error))
          (emit "default face: family=%s height=%s weight=%s"
                (face-attribute 'default :family)
                (face-attribute 'default :height)
                (face-attribute 'default :weight))
          (emit "frame font parameter: %s"
                (frame-parameter nil 'font))
          (emit "frame-char-width/height: %s / %s"
                (frame-char-width) (frame-char-height))
          (emit "face-font-rescale-alist: %S"
                face-font-rescale-alist)
          (emit "use-default-font-for-symbols: %s"
                (and (boundp 'use-default-font-for-symbols)
                     use-default-font-for-symbols))
          (emit "")

          ;; Section 2: monitors
          (emit "== 2. Monitors ==")
          (emit "frame-scale-factor: %s"
                (if (fboundp 'frame-scale-factor)
                    (safely #'frame-scale-factor)
                  "(undefined)"))
          (dolist (attrs (ignore-errors (display-monitor-attributes-list)))
            (let* ((geometry (cdr (assq 'geometry attrs)))
                   (mm-size (cdr (assq 'mm-size attrs)))
                   ;; (WIDTH HEIGHT), or (WIDTH . HEIGHT) on some systems.
                   (mm-width (car-safe mm-size))
                   (mm-height (and (consp mm-size)
                                   (if (consp (cdr mm-size))
                                       (cadr mm-size)
                                     (cdr mm-size))))
                   (mm-diagonal (and (numberp mm-width) (numberp mm-height)
                                     (sqrt (+ (* 1.0 mm-width mm-width)
                                              (* 1.0 mm-height mm-height)))))
                   (dpi (and mm-diagonal (> mm-diagonal 0)
                             (numberp (nth 2 geometry))
                             (numberp (nth 3 geometry))
                             (/ (sqrt (+ (* 1.0 (nth 2 geometry)
                                            (nth 2 geometry))
                                         (* 1.0 (nth 3 geometry)
                                            (nth 3 geometry))))
                                (/ mm-diagonal 25.4)))))
              (emit
               "monitor: name=%s geometry=%S workarea=%S mm-size=%S source=%s"
               (cdr (assq 'name attrs)) geometry
               (cdr (assq 'workarea attrs)) mm-size
               (cdr (assq 'source attrs)))
              (emit
               "  diagonal DPI d (geometry units are the pixels of Emacs): %s"
               (if dpi
                   (format "%.1f" dpi)
                 "unknown (mm-size is 0 or invalid)"))))
          (when (fboundp 'font-size-beauty--scale)
            (emit (concat "resolution of Emacs, measured with a font of 100 "
                          "points (DPI; Xft.dpi on X, the DPI of the "
                          "desktop on Windows): %S")
                  (safely (lambda () (font-size-beauty--resolution nil))))
            (emit (concat "font-size-beauty scale (Emacs pixels for one "
                          "logical pixel; 1.0 on macOS): %S")
                  (safely (lambda () (font-size-beauty--scale nil))))
            (emit "font-size-beauty-scale (replaces the measured scale): %S"
                  (and (boundp 'font-size-beauty-scale)
                       font-size-beauty-scale)))
          (let ((attrs (ignore-errors (frame-monitor-attributes))))
            (emit "monitor of this frame: name=%S geometry=%S mm-size=%S"
                  (cdr (assq 'name attrs))
                  (cdr (assq 'geometry attrs))
                  (cdr (assq 'mm-size attrs))))
          (emit "")

          ;; Section 3: font availability and metrics at 12 pt
          (emit "== 3. Available fonts and metrics at 12 pt ==")
          (emit
           "list=in font-family-list / find=found by find-font")
          (let ((families (font-family-list)))
            (dolist (family font-size-beauty-diag--candidate-families)
              (let* ((in-list (and (member family families) t))
                     (found (safely
                             (lambda ()
                               (and (find-font (font-spec :family family))
                                    t))))
                     (info (and (or in-list (eq found t))
                                (safely
                                 (lambda ()
                                   (font-info (format "%s-12" family)))))))
                (emit
                 "%-28s list=%-5s find=%-5s %s"
                 family in-list found
                 (cond
                  ((vectorp info)
                   (format (concat "size=%s height=%s max-width=%s "
                                   "space-width=%s avg-width=%s")
                           (aref info 2) (aref info 3) (aref info 7)
                           (aref info 10) (aref info 11)))
                  (info info)
                  (t "-")))))
            (emit ""))

          ;; Section 4: actual display width under the current settings
          (emit "== 4. Drawn widths (current settings) ==")
          (emit
           "px; cells=px / px of ASCII a; expect=columns of string-width")
          (let ((base (float (string-pixel-width "a"))))
            (emit "width of ASCII a: %s px" (round base))
            (dolist (item font-size-beauty-diag--test-strings)
              (let* ((str (cdr item))
                     (px (string-pixel-width str))
                     (cells (/ px base))
                     (expect (string-width str))
                     (font (safely
                            (lambda () (font-size-beauty-diag--font-at str))))
                     (family (if (stringp font)
                                 font
                               (font-name font))))
                (emit
                 "%-22s px=%-4s cells=%-5.2f expect=%s %s font=%s"
                 (car item) px cells expect
                 (if (< (abs (- cells expect)) 0.05) "OK  " "MISS")
                 family))))

          ;; Section 5: East Asian Ambiguous width characters
          (emit "")
          (emit "== 5. Ambiguous-width characters ==")
          (emit
           "cw=char-width; cells=px / px of ASCII a; cw unlike cells misaligns")
          (let ((base (float (string-pixel-width "a")))
                (bad nil))
            (dolist (ch (string-to-list font-size-beauty-diag--ambiguous-chars))
              (let* ((str (string ch))
                     (cw (char-width ch))
                     (cells (/ (string-pixel-width str) base))
                     (ok (< (abs (- cells cw)) 0.05))
                     (font (font-name
                            (safely
                             (lambda ()
                               (font-size-beauty-diag--font-at str))))))
                (unless ok (push str bad))
                (emit "%s U+%04X cw=%s cells=%-4.2f %s font=%s"
                      str ch cw cells (if ok "OK  " "MISS")
                      font)))
            (emit "misaligned: %s" (apply #'concat (nreverse bad))))

          ;; Section 6: how face-font-rescale-alist applies to each font
          (emit "")
          (emit "== 6. Rescale ratios in effect ==")
          (emit (concat "Whether each key matches the entity "
                      "(regexp: string-match on the XLFD, spec: font-match-p)"))
          (dolist (family (delete-dups
                           (delq nil
                                 (append
                                  (cons (plist-get result :ascii)
                                        (plist-get result
                                                   :targets))
                                  (mapcar #'car
                                          (plist-get result
                                                     :fallbacks))))))
            (let* ((entity (find-font (font-spec :family family)))
                   (xlfd (and entity (font-xlfd-name entity)))
                   (effective nil))
              (emit "%s: entity size=%s XLFD=%s"
                    family
                    (and entity (font-get entity :size))
                    (and xlfd (decode xlfd)))
              (dolist (entry face-font-rescale-alist)
                (let ((hit (and entity
                                (safely
                                 (lambda ()
                                   (if (stringp (car entry))
                                       (and (string-match-p (car entry) xlfd) t)
                                     (and (font-match-p (car entry) entity)
                                          t)))))))
                  (when (and (eq hit t) (not effective))
                    (setq effective (cdr entry)))
                  (when (eq hit t)
                    (emit "  match: %s . %s"
                          (if (stringp (car entry))
                              (decode (car entry))
                            "font-spec")
                          (cdr entry)))))
              (emit "  ratio in use: %s" (or effective "none"))))

          ;; Section 7: does the large-size measurement of font-size-beauty
          ;; agree with the drawing at the real size?
          (emit "")
          (emit "== 7. Measurement check ==")
          (emit
           (concat "font-size-beauty estimates at :height 8.0: "
                   "same font and ratio as at the real size?"))
          (let ((frame (selected-frame)))
            (emit "default :height  global=%s frame=%s"
                  (face-attribute 'default :height t)
                  (face-attribute 'default :height frame))
            (emit "default :weight  global=%s frame=%s"
                  (face-attribute 'default :weight t)
                  (face-attribute 'default :weight frame))
            (emit "font-size-beauty-fonts: %S"
                  (and (boundp 'font-size-beauty-fonts)
                       font-size-beauty-fonts))
            (emit "font-size-beauty-size: %S"
                  (and (boundp 'font-size-beauty-size)
                       font-size-beauty-size))
            (emit "min-physical-size (mm): %S"
                  (and (boundp 'font-size-beauty-min-physical-size)
                       font-size-beauty-min-physical-size))
            (let ((density (and (fboundp 'font-size-beauty--pixels-per-inch)
                                (safely
                                 (lambda ()
                                   (font-size-beauty--pixels-per-inch nil)))))
                  (pixels (ignore-errors
                            (aref (font-info (face-font 'default)) 2))))
              (emit (concat "pixels per inch d of this monitor (nil: no "
                            "usable mm-size, the limit is not applied): %S")
                    density)
              (emit "size of the text now: %s mm (%s px)"
                    (if (and (numberp density) (numberp pixels))
                        (format "%.2f" (/ (* 25.4 pixels) density))
                      "unknown")
                    pixels))
            (emit "smallest pixels from min-physical-size: %S"
                  (and (fboundp 'font-size-beauty--min-pixels)
                       (safely (lambda ()
                                 (font-size-beauty--min-pixels nil)))))
            (emit "target pixels (size x scale, at least the limit): %S"
                  (and (fboundp 'font-size-beauty--target-pixels)
                       (safely (lambda ()
                                 (font-size-beauty--target-pixels nil)))))
            (emit "font-size-beauty-last-result :height=%s :pixels=%s"
                  (plist-get result :height)
                  (plist-get result :pixels))
            (emit "  :fonts=%S :errors=%S"
                  (plist-get result :fonts)
                  (plist-get result :errors))
            (emit "font-size-beauty--emoji-adjust: %S"
                  (and (boundp 'font-size-beauty--emoji-adjust)
                       font-size-beauty--emoji-adjust))
            (emit "font-size-beauty-cjk-fit: %S  --pad-targets: %S"
                  (and (boundp 'font-size-beauty-cjk-fit)
                       font-size-beauty-cjk-fit)
                  (and (boundp 'font-size-beauty--pad-targets)
                       font-size-beauty--pad-targets))
            (emit "font-size-beauty--cache: %S"
                  (and (boundp 'font-size-beauty--cache)
                       (let (items)
                         (maphash
                          (lambda (k v)
                            (when (eq (car-safe k) 'ratio)
                              (push (cons k v) items)))
                          font-size-beauty--cache)
                         items))))
          (emit "relative-height string  px  cells(a=1)  font")
          (dolist (h '(1.0 2.0 4.0 8.0))
            (let ((cell (float (string-pixel-width
                                (propertize "a" 'face `(:height ,h))))))
              (dolist (s '("a" "あ" "😀" "▀" "▄" "█" "▒" "○"))
                (let* ((str (propertize s 'face `(:height ,h)))
                       (px (string-pixel-width str)))
                  (emit
                   "  h=%.1f %s px=%-4d cells=%-5.2f cw=%s font=%s"
                   h s px (/ px cell) (string-width s)
                   (font-name
                    (safely
                     (lambda () (font-size-beauty-diag--font-at str)))))))))

          ;; Section 8: glyph metrics (advance, bearings, ascent, descent)
          (emit "")
          (emit "== 8. Glyph metrics ==")
          (emit
           "adv=advance lb/rb=bearings (ink=rb-lb) asc/desc, in px")
          (emit "frame-char-width/height: %s / %s"
                (frame-char-width) (frame-char-height))
          (dolist (s '("a" "あ" "😀" "▄"))
            (emit
             "%s %s" s
             (safely
              (lambda () (glyph-line (font-size-beauty-diag--font-at s) s)))))
          ;; No font object is kept in Lisp: Emacs can close such a font
          ;; behind the back of Lisp (`clear-font-cache') and crash.  The
          ;; fonts that section 10 opens are used at once, without a
          ;; redisplay in between.

          ;; Section 9: what the fontsets hold for a few characters, to
          ;; tell why a character is drawn with the font it is.
          (emit "")
          (emit "== 9. Fontset entries ==")
          (emit
           (concat "entries of the frame fontset (nil) and the default "
                   "fontset (t), first first; each is FAMILY.REGISTRY "
                   "or a font spec"))
          (emit "default face :fontset: %S  frame font: %S"
                (safely (lambda () (face-attribute 'default :fontset)))
                (frame-parameter nil 'font))
          (emit "applied-fonts: %S  wide-width: %S"
                (and (boundp 'font-size-beauty--applied-fonts)
                     font-size-beauty--applied-fonts)
                (and (boundp 'font-size-beauty-wide-width)
                     font-size-beauty-wide-width))
          (dolist (ch '(?あ ?亜 ?Ａ ?→ ?한 ?😀))
            (dolist (name '(nil t))
              (emit
               "%c U+%04X fontset %s: %s" ch ch name
               (safely
                (lambda ()
                  (let ((entries (fontset-font name ch t)))
                    (format
                     "%S"
                     (mapcar
                      (lambda (entry)
                        (cond
                         ((and (consp entry) (car entry))
                          (format "%s.%s" (car entry) (cdr entry)))
                         ((consp entry) (format "*.%s" (cdr entry)))
                         ((fontp entry)
                          (format "%s" (font-get entry :family)))
                         (t entry)))
                      (seq-take entries 12)))))))))

          ;; Section 10: the weight of the font that is drawn, and of the
          ;; fonts of its family.
          (emit "")
          (emit "== 10. Font weight ==")
          (emit "default face :weight  global=%S frame=%S"
                (face-attribute 'default :weight t)
                (face-attribute 'default :weight))
          (emit "font-size-beauty-weight: %S"
                (and (boundp 'font-size-beauty-weight)
                     font-size-beauty-weight))
          (when (fboundp 'font-size-beauty-dark-p)
            (emit "font-size-beauty-dark-p: %S"
                  (safely #'font-size-beauty-dark-p)))
          (when (fboundp 'font-size-beauty--weight-of)
            (emit "weight asked for the font of ASCII (after the functions): %S"
                  (safely
                   (lambda ()
                     (font-size-beauty--weight-of
                      'ascii (font-size-beauty--ascii-family
                              (selected-frame)))))))
          (emit (concat "weight of the default face after each step of the "
                        "last adjustment (fonts, height, end): %S")
                (plist-get result :weight-trace))
          (emit "retries of the weight on this frame: %S"
                (frame-parameter nil 'font-size-beauty-weight-retries))
          (emit "ns-use-thin-smoothing: %S"
                (and (boundp 'ns-use-thin-smoothing)
                     ns-use-thin-smoothing))
          (when (fboundp 'ns-get-resource)
            (emit (concat "AppleFontSmoothing in the defaults of the "
                          "application (nil: not set, macOS decides): %S")
                  (safely (lambda ()
                            (ns-get-resource nil "AppleFontSmoothing")))))
          (let* ((drawn (font-size-beauty-diag--font-at "a"))
                 (family (and drawn (format "%s" (font-get drawn :family))))
                 (size (and drawn (font-get drawn :size))))
            (emit "drawn font of ASCII: %s  :weight %S"
                  (safely (lambda () (font-xlfd-name drawn)))
                  (and drawn (font-get drawn :weight)))
            (emit (concat "ink = strokes in pixels (H width, vertical bar "
                          "width, hyphen thickness); a heavier weight "
                          "has larger ones"))
            (emit "ink of the drawn font at %s px: %s" size
                  (safely (lambda ()
                            (font-size-beauty-diag--ink drawn))))
            (emit "fonts of the family (upright), ink at 100 px and at %s px:"
                  size)
            ;; Without a family, `list-fonts' would return every font.
            (dolist (entity (and family
                                 (ignore-errors
                                   (list-fonts (font-spec :family family)))))
              (when (and (fontp entity)
                         (eq (font-get entity :slant) 'normal))
                (emit "  %-52s :weight %-10S ink %s | %s"
                      (safely (lambda () (font-xlfd-name entity)))
                      (font-get entity :weight)
                      (safely (lambda ()
                                (font-size-beauty-diag--ink entity 100)))
                      (safely (lambda ()
                                (font-size-beauty-diag--ink entity size))))))
            (emit "find-font for each requested weight (nil: none of that weight):")
            (dolist (weight '(thin ultra-light light semi-light normal
                                   medium semi-bold bold extra-bold black))
              (emit "  %-12s -> %S" weight
                    (safely
                     (lambda ()
                       (let ((found (find-font (font-spec :family family
                                                          :weight weight))))
                         (and found (font-get found :weight))))))))

          ;; Section 11: apply timings and startup timeline
          (font-size-beauty-diag--emit-timings)

          ;; Section 12: rows as drawn in this buffer.  The rows are
          ;; measured after the buffer is displayed (see below).
          (emit "")
          (emit "== 12. Row widths (as drawn) ==")
          (emit
           "Do the | at the ends line up (column 10)?  Measured after display.")
          (dolist (row font-size-beauty-diag--rows)
            (let ((start (point)))
              (insert row)
              (push (list row (copy-marker start) (copy-marker (point))) rows))
            (insert "|\n"))
          (goto-char (point-min))))
      (pop-to-buffer buf)
      (redisplay t)
      (with-current-buffer buf
        (let ((inhibit-read-only t)
              (win (get-buffer-window buf)))
          (goto-char (point-max))
          (insert "\n-- Widths of the rows above in px.  drawn=in the window, "
                  "string=string-pixel-width\n")
          (dolist (row (reverse rows))
            (insert (format "drawn=%-4s string=%-4s %s\n"
                            (safely
                             (lambda ()
                               (car (window-text-pixel-size
                                     win (nth 1 row) (nth 2 row)))))
                            (safely
                             (lambda () (string-pixel-width (nth 0 row))))
                            (nth 0 row))))
          (goto-char (point-min)))))))

(provide 'font-size-beauty-diag)
;;; font-size-beauty-diag.el ends here
