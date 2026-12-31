;;; font-size-beauty-tests.el --- Tests  -*- lexical-binding: t; -*-

;;; Commentary:

;; Tests that need no display run in batch mode:
;;   emacs -Q --batch -L . -l test/font-size-beauty-tests.el \
;;         -f ert-run-tests-batch-and-exit
;; Tests that need a graphical frame are skipped there.  Run them with
;; scripts/run-gui-tests.sh, which uses Xvfb, or on Windows with
;; scripts/run-gui-tests.ps1.  They skip themselves without the fonts of
;; `font-size-beauty-tests--family' below.

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'font-size-beauty)

;; The measurements of the tests must not replace those of the user.
(setq font-size-beauty-cache-file nil)

;; The same tests run with the fonts that each system has: on Windows only
;; those of the base installation of Windows 10 and 11, no optional ones.
;; Courier New has the metrics of Liberation Mono.
(defun font-size-beauty-tests--family (unix windows)
  "Return the family UNIX, or WINDOWS there, as the system reports it.
Windows reports a font of its own language by a localized name: MS Gothic
is not \"MS Gothic\" on a Japanese system.  A family that is missing is
returned as it is, so that the tests find it missing."
  (let* ((family (if (eq system-type 'windows-nt) windows unix))
         (font (and (display-graphic-p)
                    (find-font (font-spec :family family)))))
    (if font (format "%s" (font-get font :family)) family)))

(defconst font-size-beauty-tests--mono
  (font-size-beauty-tests--family "Liberation Mono" "Courier New")
  "The default font of the tests; it has a bold font and no light one.")

(defconst font-size-beauty-tests--mono2
  (font-size-beauty-tests--family "FreeMono" "Consolas")
  "Another monospaced font.")

(defconst font-size-beauty-tests--japanese
  (font-size-beauty-tests--family "IPAGothic" "MS Gothic")
  "The Japanese font of the tests; it has no bold font.")

(defconst font-size-beauty-tests--cjk
  (font-size-beauty-tests--family "WenQuanYi Zen Hei Mono" "NSimSun")
  "Another font with kana, ideographs and symbols.")

(defconst font-size-beauty-tests--symbols
  (font-size-beauty-tests--family "WenQuanYi Zen Hei Mono" "Segoe UI Symbol")
  "A font with symbols that the Japanese font lacks.
On Windows the quadrant blocks (U+2596 to U+259F) are in no CJK font, but
in Segoe UI Symbol.")

(defconst font-size-beauty-tests--hangul
  (font-size-beauty-tests--family "WenQuanYi Zen Hei Mono" "Malgun Gothic")
  "A font with Hangul.")

(defconst font-size-beauty-tests--jamo
  (if (find-font (font-spec :family "Noto Sans CJK KR"))
      "Noto Sans CJK KR"
    font-size-beauty-tests--hangul)
  "A font with Hangul, and with the conjoining jamo if there is one.")

(defconst font-size-beauty-tests--emoji
  (font-size-beauty-tests--family "Noto Color Emoji" "Segoe UI Emoji")
  "The emoji font.")

(defun font-size-beauty-tests--gui-p ()
  "Return non-nil if the GUI tests can run: a graphical frame and fonts."
  (and (display-graphic-p)
       (cl-every (lambda (family) (find-font (font-spec :family family)))
                 (list font-size-beauty-tests--mono
                       font-size-beauty-tests--japanese
                       font-size-beauty-tests--emoji))))

(defun font-size-beauty-tests--reset-fontsets ()
  "Give the fontsets the entries that a new Emacs has.
All tests share the default fontset, and Emacs uses the fontset of a font
again when a frame returns to that font, so entries would add up."
  (create-default-fontset)
  (dolist (fontset (fontset-list))
    (when (string-match-p "-fontset-\\(?:startup\\|auto[0-9]+\\)\\'" fontset)
      ;; Emacs makes them with these entries (`fontset_from_font').  The
      ;; range of ASCII is left out: setting it replaces the main font.
      (let ((spec (font-spec :registry "iso10646-1")))
        (new-fontset fontset nil)
        (dolist (range (font-size-beauty--script-ranges 'latin))
          (when (>= (cdr range) #x80)
            (set-fontset-font fontset (cons (max #x80 (car range)) (cdr range))
                              spec)))
        (set-fontset-font fontset nil spec)))))

(defconst font-size-beauty-tests--initial-weights
  (list (face-attribute 'default :weight) (face-attribute 'default :weight t))
  "The weights of the frame and of new frames before any test ran.")

(defconst font-size-beauty-tests--initial-ratios
  (copy-tree face-font-rescale-alist)
  "The rescale ratios before any test ran.")

(defun font-size-beauty-tests--setup (&optional height)
  "Set the fonts the way an init file does, with HEIGHT (default 105).
Nothing that an earlier test left behind counts."
  (font-size-beauty--disable)
  (dolist (frame (frame-list))
    (dolist (parameter font-size-beauty--frame-parameters)
      (set-frame-parameter frame parameter nil)))
  ;; What the library remembers about the entries of the fontsets.
  (setq font-size-beauty--given-letters nil)
  (clrhash font-size-beauty--assigned)
  (setq face-font-rescale-alist
        (copy-tree font-size-beauty-tests--initial-ratios))
  ;; Before the height, which Emacs takes from the font again here.
  (font-size-beauty-tests--reset-fontsets)
  (cl-mapc (lambda (frame weight)
             (set-face-attribute 'default frame :weight weight))
           (list (selected-frame) t)
           font-size-beauty-tests--initial-weights)
  (set-face-attribute 'default nil :family font-size-beauty-tests--mono
                      :height (or height 105))
  (set-fontset-font t '(#x2000 . #x2bff)
                    (font-spec :family font-size-beauty-tests--japanese))
  (dolist (target font-size-beauty--japanese-targets)
    (set-fontset-font t target
                      (font-spec :family font-size-beauty-tests--japanese)))
  (set-fontset-font t 'kana
                    (font-spec :family font-size-beauty-tests--japanese))
  (set-fontset-font t 'han (font-spec :family font-size-beauty-tests--japanese))
  ;; Without this, Emacs looks for a font of its own, and the first choice
  ;; of a new Emacs is another one than the later ones.
  (set-fontset-font t 'hangul
                    (font-spec :family font-size-beauty-tests--jamo))
  (set-fontset-font t 'emoji (font-spec :family font-size-beauty-tests--emoji)
                    nil 'prepend)
  (clrhash font-size-beauty--cache))

(defconst font-size-beauty-tests--real-scale
  (symbol-function 'font-size-beauty--scale)
  "The function that finds the scale of the desktop.")

(defmacro font-size-beauty-tests--with-gui (&rest body)
  "Run BODY with the test fonts, or skip the test without a GUI.
The scale of the desktop is 1 in BODY, whatever the display of the test
is set to; the tests of the scale use the real function."
  (declare (indent 0))
  `(progn
     (skip-unless (font-size-beauty-tests--gui-p))
     (let ((font-size-beauty-wide-width nil)
           (font-size-beauty-cjk-fit 'rescale)
           (font-size-beauty-emoji-adjust t)
           (font-size-beauty-scale nil)
           (font-size-beauty-weight nil)
           (font-size-beauty-min-physical-size nil)
           (font-size-beauty-cache-file nil)
           (font-size-beauty--cache-loaded-file nil)
           (font-size-beauty--cache-dirty nil))
       (cl-letf (((symbol-function 'font-size-beauty--scale)
                  (lambda (&rest _) 1.0)))
         (font-size-beauty-tests--setup)
         ,@body))))

(defun font-size-beauty-tests--hangul-drawn-p ()
  "Return non-nil if some font draws Hangul, syllables and jamo.
For tests that leave the choice of that font to Emacs."
  (cl-every (lambda (string)
              (let ((font (font-size-beauty--font-at string)))
                (and font (font-has-char-p font (aref string 0)))))
            '("한" "\u1112")))

(defun font-size-beauty-tests--ratio (string)
  "Return the width of STRING in pixels over two ASCII cells."
  (/ (float (string-pixel-width string)) (* 2 (string-pixel-width "a"))))

;;; Height

(ert-deftest font-size-beauty-test-scale-from-the-resolution ()
  "The scale is the resolution of Emacs over 96, rounded to 0.05."
  (cl-letf (((symbol-function 'window-system) (lambda (&rest _) 'w32))
            ((symbol-function 'frame-monitor-attributes)
             (lambda (&rest _) '((name . "DP-1")))))
    (dolist (case '((96.0 1.0) (120.0 1.25) (143.3 1.5) (144.0 1.5)
                    (168.0 1.75) (191.5 2.0) (240.0 2.5) (288.0 3.0)
                    (72.0 0.75)))
      (cl-letf (((symbol-function 'font-size-beauty--resolution)
                 (lambda (&rest _) (nth 0 case))))
        (should (= (nth 1 case) (font-size-beauty--scale nil)))))
    ;; An unreadable resolution leaves the scale at 1.
    (cl-letf (((symbol-function 'font-size-beauty--resolution)
               (lambda (&rest _) nil)))
      (should (= 1.0 (font-size-beauty--scale nil))))))

(ert-deftest font-size-beauty-test-scale-is-one-on-macos ()
  "Emacs counts logical pixels on macOS, whatever its resolution says."
  (cl-letf (((symbol-function 'window-system) (lambda (&rest _) 'ns))
            ((symbol-function 'font-size-beauty--resolution)
             (lambda (&rest _) 72.0)))
    (should (= 1.0 (font-size-beauty--scale nil)))))

(ert-deftest font-size-beauty-test-scale-override ()
  "`font-size-beauty-scale' replaces the measured scale."
  (cl-letf (((symbol-function 'window-system) (lambda (&rest _) 'x))
            ((symbol-function 'font-size-beauty--resolution)
             (lambda (&rest _) 144.0))
            ((symbol-function 'frame-monitor-attributes)
             (lambda (&rest _) '((name . "eDP-1")))))
    (should (= 1.5 (font-size-beauty--scale nil)))
    (let ((font-size-beauty-scale 2.0))
      (should (= 2.0 (font-size-beauty--scale nil))))
    ;; By the name of the monitor, with t for the others.
    (let ((font-size-beauty-scale '(("eDP-1" . 1.25) (t . 1.0))))
      (should (= 1.25 (font-size-beauty--scale nil))))
    (let ((font-size-beauty-scale '(("DP-2" . 1.25) (t . 1.75))))
      (should (= 1.75 (font-size-beauty--scale nil))))
    ;; A monitor that the list does not name keeps the measured scale.
    (let ((font-size-beauty-scale '(("DP-2" . 1.25))))
      (should (= 1.5 (font-size-beauty--scale nil))))))

(ert-deftest font-size-beauty-test-resolution-of-a-hyphenated-family ()
  "A family with a hyphen is opened by its plain name, without escapes."
  (let (names)
    (cl-letf (((symbol-function 'face-attribute)
               (lambda (&rest _) "Unifont-JP"))
              ((symbol-function 'font-info)
               (lambda (name &rest _) (push name names) (vector nil nil 133))))
      (should (= (/ (* 72.0 133) 100) (font-size-beauty--resolution nil)))
      (should (equal '("Unifont-JP-100") names)))))

(ert-deftest font-size-beauty-test-half-a-pixel-rounds-up ()
  "Half a pixel rounds up, not to the even number."
  (let ((font-size-beauty-min-physical-size nil))
    (dolist (case '((15 1.5 23) (10 1.25 13) (14 1.25 18) (14 1.5 21)))
      (let ((font-size-beauty-size (nth 0 case)))
        (cl-letf (((symbol-function 'font-size-beauty--scale)
                   (lambda (&rest _) (nth 1 case))))
          (should (= (nth 2 case) (font-size-beauty--target-pixels nil))))))))

(ert-deftest font-size-beauty-test-pixel-search-survives-no-font ()
  "The search stops without an error when a height gives no font."
  (let ((sizes (list 10 12 nil)))
    (cl-letf (((symbol-function 'font-size-beauty--default-pixel-size)
               (lambda () (pop sizes)))
              ((symbol-function 'face-attribute) (lambda (&rest _) 100))
              ((symbol-function 'set-face-attribute) #'ignore))
      (should (integerp (font-size-beauty--set-pixel-size
                         (selected-frame) 14)))
      (set-frame-parameter nil 'font-size-beauty-height-cache nil))))

(ert-deftest font-size-beauty-test-invalid-option-leaves-mode-off ()
  "Turning the mode on with an invalid option signals and leaves it off."
  (let ((font-size-beauty-scale "x"))
    (unwind-protect
        (progn
          (should-error (font-size-beauty-mode 1) :type 'user-error)
          (should-not font-size-beauty-mode)
          (should-not (memq #'font-size-beauty-apply
                            after-make-frame-functions)))
      (when font-size-beauty-mode
        (let ((font-size-beauty-scale nil))
          (font-size-beauty-mode -1))))))

(ert-deftest font-size-beauty-test-target-pixels ()
  "The pixels are the size times the scale, and at least the limit."
  (let ((font-size-beauty-scale nil) (font-size-beauty-min-physical-size nil))
    (cl-letf (((symbol-function 'font-size-beauty--resolution)
               (lambda (&rest _) 96.0))
              ((symbol-function 'window-system) (lambda (&rest _) 'x))
              ((symbol-function 'frame-monitor-attributes)
               (lambda (&rest _) nil)))
      (let ((font-size-beauty-size 14))
        (dolist (case '((96.0 14) (120.0 18) (144.0 21) (192.0 28)
                        (240.0 35)))
          (cl-letf (((symbol-function 'font-size-beauty--resolution)
                     (lambda (&rest _) (nth 0 case))))
            (should (= (nth 1 case)
                       (font-size-beauty--target-pixels nil)))))
        ;; The lower limit is a physical size: 3 mm at 135.5 pixels per
        ;; inch is 16 pixels.
        (cl-letf (((symbol-function 'font-size-beauty--pixels-per-inch)
                   (lambda (&rest _) 135.5)))
          (let ((font-size-beauty-min-physical-size 3.0))
            (should (= 16 (font-size-beauty--target-pixels nil))))
          ;; A limit below the size changes nothing.
          (let ((font-size-beauty-min-physical-size 2.0))
            (should (= 14 (font-size-beauty--target-pixels nil))))))
      ;; Without a size only the limit applies.
      (let ((font-size-beauty-size nil))
        (should (null (font-size-beauty--target-pixels nil)))
        (cl-letf (((symbol-function 'font-size-beauty--pixels-per-inch)
                   (lambda (&rest _) 135.5)))
          (let ((font-size-beauty-min-physical-size 3.0))
            (should (= 16 (font-size-beauty--target-pixels nil)))))))))

(defconst font-size-beauty-tests--monitors
  '(("Linux laptop (X11)" (0 0 1366 768) (256 144) 1.0 14 16 17)
    ("Windows monitor 1 (150%)" (0 0 3840 2160) (698 393) 1.5 14 21 21)
    ("Windows monitor 2 (125%, geometry in system units)"
     (-3072 296 3072 1728) (597 336) 1.5 14 21 21)
    ("macOS built-in Retina (logical geometry)"
     (0 0 1512 982) (301 195) 1.0 14 15 16)
    ("macOS external 4K (logical geometry)"
     (-2560 -64 2560 1440) (699 389) 1.0 14 14 14))
  "Monitors of real machines as `font-size-beauty-diag' printed them.
Each is (NAME GEOMETRY MM-SIZE SCALE SIZE PIXELS-AT-3.0 PIXELS-AT-3.2).")

(ert-deftest font-size-beauty-test-pixels-per-inch ()
  "The pixels per inch come from the diagonals of `geometry' and `mm-size'."
  (cl-flet ((density (geometry mm)
              (cl-letf (((symbol-function 'frame-monitor-attributes)
                         (lambda (&rest _)
                           `((geometry . ,geometry) (mm-size . ,mm)))))
                (font-size-beauty--pixels-per-inch nil))))
    (should (< (abs (- 135.5 (density '(0 0 1366 768) '(256 144)))) 0.1))
    ;; A dotted pair is accepted too.
    (should (< (abs (- 135.5 (density '(0 0 1366 768) '(256 . 144)))) 0.1))
    ;; No usable size, or a density outside 50 to 400.
    (should-not (density '(0 0 1366 768) nil))
    (should-not (density '(0 0 1366 768) '(0 0)))
    (should-not (density '(0 0 1366 768) '(256 0)))
    (should-not (density '(0 0 1366 768) '("a" "b")))
    (should-not (density nil '(256 144)))
    (should-not (density '(0 0 1920 1080) '(1000 560)))
    (should-not (density '(0 0 1920 1080) '(100 56)))))

(ert-deftest font-size-beauty-test-min-physical-size-everywhere ()
  "One formula gives the pixels on every system and every scale."
  (let ((font-size-beauty-scale nil))
    (dolist (monitor font-size-beauty-tests--monitors)
      (pcase-let ((`(,name ,geometry ,mm ,scale ,size ,at-3 ,at-3.2) monitor))
        (cl-letf (((symbol-function 'frame-monitor-attributes)
                   (lambda (&rest _)
                     `((geometry . ,geometry) (mm-size . ,mm))))
                  ((symbol-function 'font-size-beauty--scale)
                   (lambda (&rest _) scale)))
          (let ((font-size-beauty-size size))
            (let ((font-size-beauty-min-physical-size nil)
                  (expected (floor (+ (* size scale) 0.5))))
              (should (= expected (font-size-beauty--target-pixels nil))))
            (let ((font-size-beauty-min-physical-size 3.0))
              (should (equal (list name at-3)
                             (list name
                                   (font-size-beauty--target-pixels nil)))))
            (let ((font-size-beauty-min-physical-size 3.2))
              (should (equal (list name at-3.2)
                             (list name
                                   (font-size-beauty--target-pixels nil)))))))))))

(ert-deftest font-size-beauty-test-min-physical-size-by-monitor ()
  "An alist limits the monitors it names, with t for the others."
  (let ((name "eDP-1"))
    (cl-letf (((symbol-function 'frame-monitor-attributes)
               (lambda (&rest _)
                 `((name . ,name) (geometry . (0 0 1366 768))
                   (mm-size . (256 144))))))
      (let ((font-size-beauty-min-physical-size '(("eDP-1" . 3.0))))
        (should (= 16 (font-size-beauty--min-pixels nil)))
        (setq name "HDMI-1")
        (should (null (font-size-beauty--min-pixels nil))))
      (let ((font-size-beauty-min-physical-size '(("eDP-1" . 3.0) (t . 3.2))))
        (should (= 17 (font-size-beauty--min-pixels nil)))
        (setq name "eDP-1")
        (should (= 16 (font-size-beauty--min-pixels nil))))
      (let ((font-size-beauty-min-physical-size nil))
        (should (null (font-size-beauty--min-pixels nil))))
      ;; A half rounds up.
      (cl-letf (((symbol-function 'font-size-beauty--pixels-per-inch)
                 (lambda (&rest _) 127.0)))
        (let ((font-size-beauty-min-physical-size 3.5))
          (should (= 18 (font-size-beauty--min-pixels nil))))))))

(ert-deftest font-size-beauty-test-same-size-everywhere ()
  "A size of 14 is 14 logical pixels on every system and every scale."
  (cl-letf (((symbol-function 'frame-monitor-attributes)
             (lambda (&rest _) nil))
            ((symbol-function 'font-size-beauty--min-pixels)
             (lambda (&rest _) nil)))
    (let ((font-size-beauty-size 14) (font-size-beauty-scale nil))
      ;; (window system, resolution of Emacs, pixels of Emacs)
      (dolist (case '((w32 96.0 14) (w32 120.0 18) (w32 144.0 21)
                      (w32 192.0 28) (x 96.0 14) (x 144.0 21) (x 192.0 28)
                      (pgtk 96.0 14) (ns 72.0 14)))
        (cl-letf (((symbol-function 'window-system)
                   (lambda (&rest _) (nth 0 case)))
                  ((symbol-function 'font-size-beauty--resolution)
                   (lambda (&rest _) (nth 1 case))))
          (should (= (nth 2 case)
                     (font-size-beauty--target-pixels nil))))))))

(ert-deftest font-size-beauty-test-check-options ()
  "An invalid option is refused."
  (dolist (scale '(0 -1 "1.5" ((t . 0)) ((1 . 1.5)) (("DP-1" . "x"))))
    (let ((font-size-beauty-scale scale))
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  (dolist (size '(0 -3 "14"))
    (let ((font-size-beauty-size size))
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  (dolist (millimeters '(0 -3 "3" ((t . 0)) ((1 . 3.0)) (("DP-1" . "x"))))
    (let ((font-size-beauty-min-physical-size millimeters))
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  (dolist (weight '(bold "bold" ((ascii . "bold")) ((tiny . bold))
                         ((ascii . unspecified)) ((ascii . no-such-weight)) ((5 . bold))
                         (("Cascadia Code" . unspecified))
                         ((ascii . nil)) (ascii) ((ascii . bold) 5)))
    (let ((font-size-beauty-weight weight))
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  (dolist (weight '(nil ((ascii . bold)) ((ascii . normal))
                        (("Cascadia Code" . semi-light))
                        (("Cascadia Code" . semi-light) (japanese . regular))
                        (("Cascadia Code" . (lambda () 'light)))
                        ((ascii . ignore))
                        ((ascii . semi-light) (japanese . regular)
                         (emoji . regular) (hangul . light))))
    (let ((font-size-beauty-weight weight))
      (font-size-beauty--check-options)))
  (dolist (case '((font-size-beauty-probe-strings "あ")
                  (font-size-beauty-probe-strings ("あ" 1))
                  (font-size-beauty-symbol-fallback-families ("A" nil))
                  (font-size-beauty-extra-wide-ranges ((#x2580 . "x")))
                  (font-size-beauty-extra-wide-ranges ((#x259f . #x2580)))
                  (font-size-beauty-cell-tolerance "0.03")
                  (font-size-beauty-emoji-adjust-limit -1)
                  (font-size-beauty-cjk-fit full)
                  (font-size-beauty-cjk-fit "pad")
                  (font-size-beauty-idle-delay "0.3")))
    (cl-progv (list (car case)) (cdr case)
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  (dolist (fit '(rescale pad))
    (let ((font-size-beauty-cjk-fit fit))
      (font-size-beauty--check-options)))
  ;; The wide symbols go with `rescale' only: a padded line breaks up.
  (dolist (pair '((t . rescale) (nil . pad) (nil . rescale)))
    (let ((font-size-beauty-wide-width (car pair))
          (font-size-beauty-cjk-fit (cdr pair)))
      (font-size-beauty--check-options)))
  (let ((font-size-beauty-wide-width t)
        (font-size-beauty-cjk-fit 'pad))
    (should-error (font-size-beauty--check-options) :type 'user-error))
  (dolist (fonts '(((tiny "A")) ((ascii . 3)) ((ascii "A" 4)) (ascii)))
    (let ((font-size-beauty-fonts fonts))
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  ;; A role is ascii, japanese, emoji or a script.
  (dolist (fonts '(((no-such-script "A")) (("hangul" "A")) ((12 "A"))))
    (let ((font-size-beauty-fonts fonts))
      (should-error (font-size-beauty--check-options) :type 'user-error)))
  (let ((font-size-beauty-fonts '((hangul "A") (thai "B" "C") (cyrillic . "D"))))
    (font-size-beauty--check-options))
  (let ((font-size-beauty-scale '(("DP-1" . 1.5) (t . 1.25)))
        (font-size-beauty-size 14)
        (font-size-beauty-min-physical-size '(("DP-1" . 3.0) (t . 3.2)))
        (font-size-beauty-fonts '((ascii "A" "B") (japanese . "C")
                                  (emoji "D"))))
    (font-size-beauty--check-options))
  (let ((font-size-beauty-min-physical-size 3.0))
    (font-size-beauty--check-options)))

;;; Wide symbols

(ert-deftest font-size-beauty-test-ranges ()
  "Characters are grouped into sorted ranges."
  (should (equal '((1 . 3) (7 . 8))
                 (font-size-beauty--ranges '(3 8 1 2 7)))))

(ert-deftest font-size-beauty-test-wide-chars ()
  "The wide set has Unicode ambiguous symbols and block elements only."
  (let ((font-size-beauty--cache (make-hash-table :test #'equal))
        (chars (font-size-beauty--collect-wide-chars)))
    (dolist (c '(?× ?○ ?① ?α ?─ #x2588))
      (should (memq c chars)))
    (should-not (memq ?a chars))
    ;; Non-Unicode internal charset codes (> #x10FFFF) must be excluded.
    (should (cl-every (lambda (c) (<= c #x10ffff)) chars))
    (let* ((font-size-beauty-extra-wide-ranges
            '((#x10fffe . #x110001) (#x140000 . #x140002)))
           (extra (font-size-beauty--collect-wide-chars)))
      (should (memq #x10ffff extra))
      (should-not (memq #x110000 extra))
      (should-not (memq #x140000 extra)))))

;;; Triggers

(ert-deftest font-size-beauty-test-schedule-shares-one-timer ()
  "Calls in a row leave one timer, and our own changes are ignored."
  (let ((font-size-beauty--timer nil)
        (font-size-beauty--applying nil))
    (unwind-protect
        (progn
          (font-size-beauty--schedule)
          (let ((first font-size-beauty--timer))
            (should (timerp first))
            (font-size-beauty--schedule)
            (should (timerp font-size-beauty--timer))
            (should-not (eq first font-size-beauty--timer))
            (should-not (memq first timer-idle-list))))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer)))
    (let ((font-size-beauty--timer nil)
          (font-size-beauty--applying t))
      (font-size-beauty--schedule)
      (should (null font-size-beauty--timer)))))

(ert-deftest font-size-beauty-test-set-face-attribute-trigger ()
  "Only a font change of the default face schedules the adjustment."
  (let ((font-size-beauty--timer nil)
        (font-size-beauty--applying nil))
    (unwind-protect
        (progn
          (font-size-beauty--after-set-face-attribute 'bold nil :height 100)
          (should (null font-size-beauty--timer))
          (font-size-beauty--after-set-face-attribute
           'default nil :foreground "red" :background "black")
          (should (null font-size-beauty--timer))
          (font-size-beauty--after-set-face-attribute
           'default nil :foreground "red" :height 100)
          (should (timerp font-size-beauty--timer))
          (cancel-timer font-size-beauty--timer)
          (setq font-size-beauty--timer nil)
          (let ((font-size-beauty--applying t))
            (font-size-beauty--after-set-face-attribute
             'default nil :family "Mono"))
          (should (null font-size-beauty--timer)))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer)))))

(ert-deftest font-size-beauty-test-faces-of-a-child-frame-ignored ()
  "Setting the default face of a frame that is not adjusted schedules nothing.
Emacs sets the faces of each new frame, child frames included."
  (let ((font-size-beauty--timer nil)
        (font-size-beauty--applying nil))
    (unwind-protect
        (progn
          (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
                     (lambda (_) nil)))
            (font-size-beauty--after-set-face-attribute
             'default (selected-frame) :family "Mono" :height 100)
            (should (null font-size-beauty--timer))
            ;; All frames (nil) still count.
            (font-size-beauty--after-set-face-attribute
             'default nil :height 100)
            (should (timerp font-size-beauty--timer))))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer)))))

(ert-deftest font-size-beauty-test-theme-schedules ()
  "A theme change schedules the adjustment."
  (let ((font-size-beauty--timer nil))
    (unwind-protect
        (progn
          (font-size-beauty--theme-changed 'some-theme)
          (should (timerp font-size-beauty--timer)))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer)))))

(ert-deftest font-size-beauty-test-frames-selected-last ()
  "The selected frame is adjusted last, and child frames not at all."
  (let ((frames '(a b c)))
    (cl-letf (((symbol-function 'frame-list) (lambda () frames))
              ((symbol-function 'selected-frame) (lambda () 'b))
              ((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (frame) (not (eq frame 'c)))))
      (should (equal '(a b) (font-size-beauty--frames))))))

(ert-deftest font-size-beauty-test-mode-sets-and-removes-triggers ()
  "The mode sets the hooks and the advice, and the off switch removes them."
  (let ((font-size-beauty-size nil))
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (dolist (hook '(after-make-frame-functions move-frame-functions
                          window-state-change-functions
                          display-monitors-changed-functions
                          enable-theme-functions disable-theme-functions
                          after-setting-font-hook
                          after-change-major-mode-hook))
            (should (cl-some (lambda (fn)
                               (and (symbolp fn)
                                    (string-prefix-p "font-size-beauty"
                                                     (symbol-name fn))))
                             (symbol-value hook))))
          (dolist (pair font-size-beauty--advices)
            (should (advice-member-p (cdr pair) (car pair)))))
      (font-size-beauty-mode -1))
    (dolist (hook '(after-make-frame-functions move-frame-functions
                    window-state-change-functions
                    display-monitors-changed-functions
                    enable-theme-functions disable-theme-functions
                    after-setting-font-hook after-change-major-mode-hook))
      (should-not (cl-some (lambda (fn)
                             (and (symbolp fn)
                                  (string-prefix-p "font-size-beauty"
                                                   (symbol-name fn))))
                           (symbol-value hook))))
    (dolist (pair font-size-beauty--advices)
      (should-not (advice-member-p (cdr pair) (car pair))))))

;;; Fitting (graphical frame)

(ert-deftest font-size-beauty-test-gui-cells-fit ()
  "Japanese and emoji glyphs are two ASCII cells wide after the setup."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-apply nil t)
    (dolist (sample '("あ" "亜" "Ａ" "😀"))
      (should (< (abs (- (font-size-beauty-tests--ratio sample) 1.0)) 0.03)))
    (should (assoc font-size-beauty-tests--japanese
                   (plist-get font-size-beauty-last-result :errors)))))

(ert-deftest font-size-beauty-test-gui-small-sizes-fit ()
  "Glyphs fit two cells at real small sizes, not only at a large size."
  (font-size-beauty-tests--with-gui
    (dolist (height '(60 70 80 90 105 120 140))
      (set-face-attribute 'default nil :height height)
      (clrhash font-size-beauty--cache)
      (font-size-beauty-apply nil t)
      (let ((target (* 2 (string-pixel-width "a"))))
        (should (= target (string-pixel-width "あ")))
        (should (<= (abs (- target (string-pixel-width "😀"))) 1))))))

(ert-deftest font-size-beauty-test-gui-height-from-declaration ()
  "Without a size the declared height is kept as Emacs defines it."
  (font-size-beauty-tests--with-gui
    (dolist (height '(105 140 98 60))
      (set-face-attribute 'default nil :height height)
      (font-size-beauty-apply nil t)
      (should (= height (plist-get font-size-beauty-last-result :height))))
    ;; A later declaration is followed.
    (set-face-attribute 'default nil :height 120)
    (font-size-beauty-apply nil t)
    (should (= 120 (plist-get font-size-beauty-last-result :height)))))

(ert-deftest font-size-beauty-test-gui-size-is-the-same-everywhere ()
  "A size of 14 gives 14 logical pixels on every scale."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (scale 1.0))
      (cl-letf (((symbol-function 'font-size-beauty--scale)
                 (lambda (&rest _) scale)))
        ;; (scale and the pixels Emacs has to draw)
        (dolist (case '((1.0 14) (1.25 18) (1.5 21) (2.0 28) (2.5 35)))
          (setq scale (nth 0 case))
          (font-size-beauty-apply nil t)
          (should (= (nth 1 case)
                     (plist-get font-size-beauty-last-result :pixels)))
          (should (= (nth 1 case) (font-size-beauty--default-pixel-size))))))))

(ert-deftest font-size-beauty-test-gui-minimum-physical-size ()
  "The lower limit raises a small size on a dense screen only."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (font-size-beauty-min-physical-size 3.0)
          (density 135.5))
      (cl-letf (((symbol-function 'font-size-beauty--pixels-per-inch)
                 (lambda (&rest _) density)))
        (font-size-beauty-apply nil t)
        (should (= 16 (plist-get font-size-beauty-last-result :pixels)))
        ;; A screen of 93 pixels per inch needs 11 pixels for 3 mm.
        (setq density 93.0)
        (font-size-beauty-apply nil t)
        (should (= 14 (plist-get font-size-beauty-last-result :pixels)))
        ;; The height of the frame is raised as well without a size.
        (let ((font-size-beauty-size nil))
          (setq density 135.5)
          (set-face-attribute 'default nil :height 60)
          (font-size-beauty-apply nil t)
          (should (>= (plist-get font-size-beauty-last-result :pixels)
                      16)))))))

(ert-deftest font-size-beauty-test-gui-pixel-search ()
  "The height search reaches every pixel size, and the next run reuses it."
  (font-size-beauty-tests--with-gui
    (dolist (pixels '(9 11 14 17 21 28 40))
      (let ((height (font-size-beauty--set-pixel-size (selected-frame)
                                                      pixels)))
        (should (= pixels (font-size-beauty--default-pixel-size)))
        (should (equal (cons pixels height)
                       (frame-parameter nil 'font-size-beauty-height-cache)))
        (should (= height (font-size-beauty--set-pixel-size
                           (selected-frame) pixels)))))))

(ert-deftest font-size-beauty-test-gui-each-frame-its-own-monitor ()
  "Frames on monitors of different scale get their own sizes."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (second (make-frame)))
      (unwind-protect
          (cl-letf (((symbol-function 'font-size-beauty--scale)
                     (lambda (frame) (if (eq frame second) 1.5 1.0))))
            (font-size-beauty--reapply-all)
            (should (= 14 (with-selected-frame (selected-frame)
                            (font-size-beauty--default-pixel-size))))
            (should (= 21 (with-selected-frame second
                            (font-size-beauty--default-pixel-size))))
            ;; The frame in use is adjusted last.
            (should (eq (selected-frame)
                        (car (last (font-size-beauty--frames))))))
        (delete-frame second)))))

(ert-deftest font-size-beauty-test-gui-scale-matches-the-pixels ()
  "The scale that is measured agrees with how Emacs turns points to pixels."
  (font-size-beauty-tests--with-gui
    (cl-letf (((symbol-function 'font-size-beauty--scale)
               font-size-beauty-tests--real-scale))
      (set-face-attribute 'default nil :height 105)
      (let* ((scale (font-size-beauty--scale (selected-frame)))
             (pixels (font-size-beauty--default-pixel-size)))
        ;; 10.5 points at 96 DPI times the scale, within a pixel and a half.
        (should (<= 0.5 scale 4.0))
        (should (< (abs (- pixels (* 10.5 (/ (* 96 scale) 72.0)))) 1.5))
        ;; Own rescale ratios do not change the measurement.
        (let ((face-font-rescale-alist (list (cons "." 1.5))))
          (should (= scale (font-size-beauty--scale (selected-frame)))))))))

(ert-deftest font-size-beauty-test-gui-rescale-keys-match-font ()
  "The rescale keys match the name of the font that draws the string."
  (font-size-beauty-tests--with-gui
    (let* ((font (font-size-beauty--font-at "あ"))
           (keys (font-size-beauty--rescale-keys-for font)))
      (should (string-match-p (car keys) (font-xlfd-name font)))
      (should (font-match-p (cadr keys) font)))))

(ert-deftest font-size-beauty-test-gui-spec-key-rescales ()
  "A font spec key alone makes a rescale ratio effective."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-apply nil t)
    (let* ((keys (font-size-beauty--rescale-keys-for
                  (font-size-beauty--font-at "あ")))
           (spec (cadr keys)))
      (setq face-font-rescale-alist nil)
      (font-size-beauty--refresh)
      (let ((plain (font-size-beauty--width "あ")))
        ;; Only the font spec key remains, with a large ratio.
        (setq face-font-rescale-alist (list (cons spec 1.2)))
        (font-size-beauty--refresh)
        (should (> (font-size-beauty--width "あ") (* 1.1 plain)))))))

(ert-deftest font-size-beauty-test-gui-quiet-apply-prints-nothing ()
  "A quiet run, as after a monitor move, prints no message."
  (font-size-beauty-tests--with-gui
    (let (messages)
      (cl-letf (((symbol-function 'message)
                 (lambda (&rest args) (push args messages) nil)))
        (font-size-beauty-apply nil t)
        (should (null messages))
        (font-size-beauty-apply)
        (should messages)))))

;;; Emoji

(defun font-size-beauty-tests--emoji-height ()
  "Return a height at which the emoji need a correction, or skip the test.
Whether they do depends on the font and on the size of a pixel, which
differ between systems.  The correction is left off, and the height as
it was."
  (let ((height (cl-find-if
                 (lambda (height)
                   (set-face-attribute 'default nil :height height)
                   (font-size-beauty-apply nil t)
                   font-size-beauty--emoji-adjust)
                 (cons 108 (number-sequence 90 140)))))
    (font-size-beauty--uninstall-emoji-composition)
    (setq font-size-beauty--emoji-adjust nil)
    (set-face-attribute 'default nil :height 105)
    (or height (ert-skip "No height needs the correction of the emoji"))))

(ert-deftest font-size-beauty-test-gui-emoji-adjust-exact ()
  "Emoji are exactly two cells wide at every size, sequences too."
  (font-size-beauty-tests--with-gui
    (dolist (height (number-sequence 60 140 4))
      (set-face-attribute 'default nil :height height)
      (font-size-beauty-apply nil t)
      (let ((cell (string-pixel-width "a")))
        ;; Segoe UI Emoji has no flags: Windows draws the two letters.
        (dolist (string (append '("😀" "😀😥🫠🙄🤔" "😶‍🌫️" "👍🏽")
                                (unless (eq system-type 'windows-nt)
                                  '("🇯🇵"))))
          ;; A ZWJ sequence or a skin tone is one glyph, whose advance
          ;; Segoe UI Emoji sets one pixel short at some sizes, while
          ;; the single emoji fit.  The correction takes its advance
          ;; from the single one.
          (should (<= (abs (- (string-pixel-width string)
                              (* cell (if (= (length string) 5) 10 2))))
                      (if (and (eq system-type 'windows-nt)
                               (member string '("😶‍🌫️" "👍🏽")))
                          1
                        0))))))))

(ert-deftest font-size-beauty-test-gui-emoji-adjust-off ()
  "Without the option, emoji keep the advance of the font."
  (font-size-beauty-tests--with-gui
    (set-face-attribute 'default nil
                        :height (font-size-beauty-tests--emoji-height))
    (font-size-beauty-apply nil t)
    (should font-size-beauty--emoji-adjust)
    (let ((font-size-beauty-emoji-adjust nil))
      (font-size-beauty-apply nil t)
      (should (null font-size-beauty--emoji-adjust))
      (should (/= (string-pixel-width "😀")
                  (* 2 (string-pixel-width "a")))))))

;;; Padding

(defmacro font-size-beauty-tests--with-pad (&rest body)
  "Run BODY with `font-size-beauty-cjk-fit' set to `pad'.
Take the rules and the advances out afterwards, so that no test leaves
them in `composition-function-table'."
  (declare (indent 0))
  `(let ((font-size-beauty-cjk-fit 'pad)
         (font-size-beauty--pad-targets nil))
     (unwind-protect (progn ,@body)
       (font-size-beauty--uninstall-pad-composition)
       (clrhash font-size-beauty--cache))))

(defun font-size-beauty-tests--advance-of (string)
  "Return the advance in pixels of the first character of STRING.
It is measured on the screen, in the selected window, so that the
composition counts."
  (with-temp-buffer
    (insert string "a")
    (set-window-buffer nil (current-buffer))
    (redisplay t)
    (car (posn-x-y (posn-at-point (1+ (point-min)))))))

(defun font-size-beauty-tests--width-of (string)
  "Return the width in pixels of STRING, a cluster included, on the screen."
  (with-temp-buffer
    (insert string "x")
    (set-window-buffer nil (current-buffer))
    (redisplay t)
    (let ((start (posn-x-y (posn-at-point (point-min))))
          (end (posn-x-y (posn-at-point (1+ (length string))))))
      ;; In a narrow window the row wraps, and the columns say nothing.
      (should (< (abs (- (cdr end) (cdr start))) (frame-char-height)))
      (- (car end) (car start)))))

(ert-deftest font-size-beauty-test-pad-advance-of-a-font ()
  "The advance is the one of the entry, in proportion for another size."
  (let ((font-size-beauty--pad-targets '(((Foo . 17) . 20)))
        (font-size-beauty--pad-paused nil))
    (cl-letf (((symbol-function 'font-get)
               (lambda (font prop)
                 (if (eq prop :family) (car font) (cadr font)))))
      (should (= 20 (font-size-beauty--pad-advance '(Foo 17))))
      (should (= 40 (font-size-beauty--pad-advance '(Foo 34))))
      (should (= 29 (font-size-beauty--pad-advance '(Foo 25))))
      (should (= 17 (font-size-beauty--pad-advance '(Foo 14.5))))
      (should (null (font-size-beauty--pad-advance '(Bar 17))))
      (should (null (font-size-beauty--pad-advance '(Foo nil))))
      (should (null (font-size-beauty--pad-advance '(Foo 0))))
      (let ((font-size-beauty--pad-paused t))
        (should (null (font-size-beauty--pad-advance '(Foo 17))))))
    ;; An exact entry wins over the proportion of the others.
    (let ((font-size-beauty--pad-targets
           '(((Foo . 17) . 20) ((Foo . 25) . 31))))
      (cl-letf (((symbol-function 'font-get)
                 (lambda (font prop)
                   (if (eq prop :family) (car font) (cadr font)))))
        (should (= 31 (font-size-beauty--pad-advance '(Foo 25))))))))

(ert-deftest font-size-beauty-test-pad-fits ()
  "Padding fits a font that is no wider than two cells, and not emoji."
  (let ((target '("Foo" nil "あ" nil))
        (emoji '("Bar" nil "😀" t)))
    (let ((font-size-beauty-cjk-fit 'pad))
      (should (font-size-beauty--pad-fits-p target 1.0))
      (should (font-size-beauty--pad-fits-p target 1.18))
      (should (font-size-beauty--pad-fits-p target 1.99))
      (should-not (font-size-beauty--pad-fits-p target 0.99))
      (should-not (font-size-beauty--pad-fits-p target 2.0))
      (should-not (font-size-beauty--pad-fits-p target nil))
      (should-not (font-size-beauty--pad-fits-p emoji 1.18)))
    (let ((font-size-beauty-cjk-fit 'rescale))
      (should-not (font-size-beauty--pad-fits-p target 1.18)))))

(ert-deftest font-size-beauty-test-pad-rules-follow-the-width-table ()
  "The rules go to the characters that are two cells wide, and only those.
Emoji, characters that have a rule already, and the characters of
another width are left alone.  Taking the rules out leaves the rules of
other code."
  (let* ((jamo #x1100)
         (own-rule (list (vector nil 0 #'ignore)))
         (foreign (list (vector nil 0 #'identity)))
         (jamo-before (aref composition-function-table jamo))
         (emoji-before (aref composition-function-table ?😀))
         ;; An emoji without a rule: another test may have given it one.
         (watch-before (aref composition-function-table ?⌚))
         (font-size-beauty--pad-ranges nil))
    (unwind-protect
        (progn
          (aset composition-function-table ?亜 own-rule)
          (aset composition-function-table ?⌚ nil)
          (font-size-beauty--install-pad-composition)
          ;; Every character of width 2 may be followed by combining marks.
          (dolist (char (list ?あ ?한 ?漢 ?ア ?Ａ))
            (should (eq (aref composition-function-table char)
                        (nth 1 font-size-beauty--pad-rules))))
          ;; The half-width forms are one cell wide: a rule for the character
          ;; alone.  ASCII and Latin letters have none.
          (dolist (char (list ?ｱ ?ﾝ ?ﾞ ?ﾟ #xffa1 #xffe8))
            (should (eq (aref composition-function-table char)
                        (nth 0 font-size-beauty--pad-rules))))
          (should (null (aref composition-function-table ?a)))
          (should (null (aref composition-function-table ?é)))
          (should (eq (aref composition-function-table ?亜) own-rule))
          ;; The jamo keep the pattern of Emacs (see the test of the jamo).
          (should (equal (aref (car (aref composition-function-table jamo)) 0)
                         (aref (car jamo-before) 0)))
          (should (eq (aref composition-function-table ?😀) emoji-before))
          (should (null (aref composition-function-table ?⌚)))
          ;; The ambiguous-width symbols have rules of their own.
          (dolist (char (list ?○ ?★ ?─ ?①))
            (should (eq (aref composition-function-table char)
                        (nth 2 font-size-beauty--pad-rules))))
          ;; Unchanged ranges: nothing to do, and no cache to clear.
          (let ((cleared 0))
            (cl-letf (((symbol-function 'clear-composition-cache)
                       (lambda () (cl-incf cleared))))
              (font-size-beauty--install-pad-composition))
            (should (= 0 cleared)))
          (let ((table (make-char-table nil))
                (char-width-table char-width-table))
            (set-char-table-parent table char-width-table)
            (aset table ?○ 2)
            (setq char-width-table table)
            ;; A table that makes a symbol wide keeps the rule of a symbol.
            (font-size-beauty--install-pad-composition)
            (should (eq (aref composition-function-table ?○)
                        (nth 2 font-size-beauty--pad-rules))))
          (aset composition-function-table ?漢 foreign)
          (font-size-beauty--uninstall-pad-composition)
          (should (eq (aref composition-function-table ?漢) foreign))
          (should (null (aref composition-function-table ?あ)))
          (should (null (aref composition-function-table ?○)))
          (should (eq (aref composition-function-table ?亜) own-rule))
          (should (null font-size-beauty--pad-ranges)))
      (font-size-beauty--uninstall-pad-composition)
      (should (eq (aref composition-function-table jamo) jamo-before))
      (aset composition-function-table ?亜 nil)
      (aset composition-function-table ?漢 nil)
      (aset composition-function-table ?⌚ watch-before))))

(ert-deftest font-size-beauty-test-pad-rules-in-a-japanese-environment ()
  "The rules reach the han characters that the table of ja_JP shares.
The symbols that the table makes wide get the rules of a symbol, not
those of a character of width 2.  A table that has a parent gives
`map-char-table' only the values that differ from the parent: read
through the ja_JP table, a common han character such as U+4E2D would
get no rule."
  (let ((char-width-table char-width-table)
        (font-size-beauty--width-table nil)
        (font-size-beauty--pad-ranges nil))
    (unwind-protect
        (progn
          (use-cjk-char-width-table 'ja_JP)
          (should (char-table-parent char-width-table))
          (should (= 2 (char-width ?○)))
          (font-size-beauty--install-pad-composition)
          (dolist (char (list ?中 ?亜 ?漢 ?あ ?한))
            (should (aref composition-function-table char)))
          (dolist (char (list ?○ ?─ ?│ ?■ ?★))
            (should (eq (aref composition-function-table char)
                        (nth 2 font-size-beauty--pad-rules))))
          ;; A character that the table narrows is left out.
          (font-size-beauty--uninstall-pad-composition)
          (aset char-width-table ?字 1)
          (font-size-beauty--install-pad-composition)
          (should (null (aref composition-function-table ?字)))
          (should (aref composition-function-table ?漢)))
      (font-size-beauty--uninstall-pad-composition))))

(ert-deftest font-size-beauty-test-pad-rule-follows-combining-marks ()
  "A character of width 2 matches itself with the marks that follow it.
A rule for the character alone would shadow the rules of Emacs for the
marks, which lie on the marks and look back to the character: the
voicing mark of a kana (the decomposed names of macOS), the selectors of
variation and of emoji presentation, and the combining marks."
  (let ((regexp (aref (car (nth 1 font-size-beauty--pad-rules)) 0)))
    (dolist (string (list (string ?葛 #xe0100) (string ?葛 #xe01ef)
                          (string ?逸 #xfe00) (string ?か #x3099)
                          (string ?カ #x309a) (string ?㊙ #xfe0f)
                          (string ?漢 #xfe0e) (string ?가 #x3099)
                          (string ?あ #x301 #x302)))
      (should (string-match-p regexp string)))
    (should-not (string-match-p regexp (string ?葛)))
    (should-not (string-match-p regexp (string ?葛 ?a)))
    (should-not (string-match-p regexp (string ?か ?キ)))
    ;; The rule for the character alone follows.
    (should (null (aref (cadr (nth 1 font-size-beauty--pad-rules)) 0)))))

(ert-deftest font-size-beauty-test-pad-takes-the-rules-of-the-hangul-jamo ()
  "A syllable of jamo is shaped by Emacs and widened; the rules come back.
Emacs shapes the jamo with `font-shape-gstring' by a rule on the leading
jamo.  `pad' replaces that function, and gives the old rules back."
  (let ((old (aref composition-function-table #x1112))
        (font-size-beauty--pad-ranges nil)
        (font-size-beauty--pad-saved-rules nil))
    (should old)
    (unwind-protect
        (progn
          (font-size-beauty--install-pad-composition)
          (let ((rules (aref composition-function-table #x1112)))
            (should-not (eq rules old))
            ;; The pattern of Emacs is kept, the function is ours.
            (should (equal (aref (car rules) 0) (aref (car old) 0)))
            (should (eq (aref (car rules) 2)
                        'font-size-beauty--compose-pad-hangul))
            ;; The jamo alone is widened, too.
            (should (null (aref (car (last rules)) 0))))
          ;; Others have changed the rules: they stay.
          (let ((foreign (list (vector nil 0 #'identity))))
            (aset composition-function-table #x1100 foreign)
            (font-size-beauty--uninstall-pad-composition)
            (should (eq (aref composition-function-table #x1100) foreign))
            (aset composition-function-table #x1100 old))
          (should (eq (aref composition-function-table #x1112) old)))
      (font-size-beauty--uninstall-pad-composition)
      (aset composition-function-table #x1100 old))))

(ert-deftest font-size-beauty-test-pad-cluster-is-centered ()
  "A cluster moves by half of the missing width and the last glyph widens.
The marks keep their places relative to the base, which is what a
single character does too: it is put in the middle of the advance."
  (let* ((base (vector 0 1 ?か 1 15 0 15 12 3 nil))
         (mark (vector 0 1 #x3099 2 0 0 0 0 0 (vector -15 0 0)))
         (shaped (vector nil nil base mark nil)))
    (font-size-beauty--pad-cluster shaped 18)
    ;; The missing 3 pixels: 1 on the left (3 / 2), all of them on the
    ;; advance of the last glyph.
    (should (equal [1 0 15] (lglyph-adjustment base)))
    (should (equal [-14 0 3] (lglyph-adjustment mark))))
  ;; Wide enough already: nothing changes.
  (let* ((base (vector 0 1 ?か 1 18 0 18 12 3 nil))
         (shaped (vector nil nil base nil)))
    (font-size-beauty--pad-cluster shaped 18)
    (should (null (lglyph-adjustment base)))))

(ert-deftest font-size-beauty-test-gui-pad-keeps-the-size-and-widens-the-advance ()
  "The glyphs keep the size of the default font; their advance is two cells."
  (font-size-beauty-tests--with-gui
    (skip-unless (font-size-beauty-tests--hangul-drawn-p))
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (let ((cell (string-pixel-width "a"))
            (size (font-size-beauty--default-pixel-size)))
        (dolist (string '("あ" "漢" "한" "😀"))
          (should (= (* 2 cell) (string-pixel-width string))))
        (dolist (string '("あ" "漢"))
          (should (= size (font-get (font-size-beauty--font-at string)
                                    :size))))
        ;; The ratio of the font is 1.0: it is not enlarged.
        (should (cl-some (lambda (entry) (and (= 1.0 (cdr entry)) entry))
                         (font-size-beauty--own-ratios)))
        (should (= 2 (length (aref composition-function-table ?漢))))
        (should (= 2 (length (aref composition-function-table ?あ))))
        (should (= 1 (length (aref composition-function-table ?ｱ))))
        ;; The advance of this font at this size is two cells.
        (should (= (* 2 cell)
                   (cdr (assoc (cons (font-get (font-size-beauty--font-at "あ")
                                               :family)
                                     size)
                               font-size-beauty--pad-targets))))
        (should (plist-get font-size-beauty-last-result :pad-targets))
        ;; The padded glyphs are on the grid, so nothing is reported.
        (dolist (error-entry (plist-get font-size-beauty-last-result :errors))
          (should (<= (abs (cdr error-entry)) font-size-beauty-cell-tolerance)))
        ;; The default option enlarges the font to fit.
        (let ((font-size-beauty-cjk-fit 'rescale))
          (clrhash font-size-beauty--cache)
          (font-size-beauty-apply nil t)
          (should (> (font-get (font-size-beauty--font-at "あ") :size)
                     size))
          (should (= (* 2 cell) (string-pixel-width "あ"))))))))

(ert-deftest font-size-beauty-test-gui-pad-puts-the-glyph-in-the-middle ()
  "The glyph moves by half of the room that the advance gives."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (let* ((font (font-size-beauty--font-at "あ"))
             (gstring (font-size-beauty--compose-pad
                       (composition-get-gstring 0 1 font "あ") 'L2R))
             (glyph (lgstring-glyph gstring 0))
             (adjustment (lglyph-adjustment glyph))
             (cell (string-pixel-width "a"))
             (left (aref adjustment 0))
             (right (- (aref adjustment 2) (lglyph-width glyph) left)))
        (should (= (* 2 cell) (aref adjustment 2)))
        (should (> (aref adjustment 2) (lglyph-width glyph)))
        ;; The glyph is the one that the font draws the character with.
        (let ((source (aref (font-get-glyphs font 0 1 "あ") 0)))
          (should (= (lglyph-code glyph) (aref source 3)))
          (should (= (lglyph-width glyph) (aref source 4)))
          (should (= (lglyph-char glyph) ?あ)))
        (should (<= 0 (- right left) 1))
        ;; The glyph is built from the font, not taken from the template
        ;; or from the shaper (which gave wrong glyphs for han characters
        ;; on Windows): a template with wrong values is made right.
        (let* ((source (aref (font-get-glyphs font 0 1 "鯉") 0))
               (fresh (composition-get-gstring 0 1 font "鯉"))
               (template (lgstring-glyph fresh 0)))
          (skip-unless source)
          (lglyph-set-code template 0)
          (lglyph-set-width template 1)
          ;; A shaper that returns a wrong glyph, as on Windows, is not used.
          (cl-letf (((symbol-function 'font-shape-gstring)
                     (lambda (gstring _direction)
                       (lglyph-set-code (lgstring-glyph gstring 0) 0)
                       gstring)))
            (should (font-size-beauty--compose-pad fresh 'L2R)))
          (should (= (lglyph-code template) (aref source 3)))
          (should (= (lglyph-width template) (aref source 4))))
        ;; A glyph that is wider than the advance is left as it is.
        (let* ((font-size-beauty--pad-targets
                (list (cons (cons (font-get font :family)
                                  (font-get font :size))
                            (1- (lglyph-width glyph)))))
               (wide (font-size-beauty--compose-pad
                      (composition-get-gstring 0 1 font "亜") 'L2R)))
          (should wide)
          (should (null (lglyph-adjustment (lgstring-glyph wide 0)))))
        ;; A font that is not padded is left to the default drawing.
        (let ((ascii (font-size-beauty--font-at "a")))
          (should (null (font-size-beauty--compose-pad
                         (composition-get-gstring 0 1 ascii "a") 'L2R))))))))

(ert-deftest font-size-beauty-test-gui-pad-measures-without-the-rules ()
  "The rules of an earlier run do not change what the next run measures."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (let ((estimates (cl-loop for key being the hash-keys of
                                font-size-beauty--cache
                                using (hash-values value)
                                when (eq (car-safe key) 'ratio)
                                collect (cons key value))))
        (should estimates)
        (should font-size-beauty--pad-targets)
        (clrhash font-size-beauty--cache)
        (font-size-beauty-apply nil t)
        (dolist (estimate estimates)
          (should (= (cdr estimate)
                     (gethash (car estimate) font-size-beauty--cache))))
        ;; The fonts of CJK glyphs need more than 1.0 here: padded glyphs
        ;; would measure exactly 1.0.  The emoji font is rescaled down.
        (dolist (estimate estimates)
          (unless (equal (nth 3 (car estimate)) "😀")
            (should (> (cdr estimate) 1.0))))))))

(ert-deftest font-size-beauty-test-gui-pad-clears-the-composition-cache-to-measure ()
  "Only a run that measures clears the cache of compositions.
`clear-composition-cache' also clears the faces of every frame, so a run
that sets the cached ratios must not call it, and neither must a run
without padding."
  (font-size-beauty-tests--with-gui
    (let ((cleared 0)
          (real (symbol-function 'clear-composition-cache)))
      (cl-letf (((symbol-function 'clear-composition-cache)
                 (lambda () (cl-incf cleared) (funcall real))))
        ;; Without padding, a run that measures does not clear it.
        (font-size-beauty-apply nil t)
        (clrhash font-size-beauty--cache)
        (setq cleared 0)
        (font-size-beauty-apply nil t)
        (should (= 0 cleared))
        (font-size-beauty-tests--with-pad
          ;; Setting the option discards the measurements.
          (clrhash font-size-beauty--cache)
          (font-size-beauty-apply nil t)
          (should font-size-beauty--pad-targets)
          ;; Padded glyphs may be in the cache: a run that measures
          ;; clears it, once.
          (clrhash font-size-beauty--cache)
          (setq cleared 0)
          (font-size-beauty-apply nil t)
          (should (= 1 cleared))
          ;; A run that sets the cached ratios does not.
          (setq cleared 0)
          (font-size-beauty-apply nil t)
          (should (= 0 cleared)))))))

(ert-deftest font-size-beauty-test-gui-pad-fits-ambiguous-symbols ()
  "`pad' keeps the symbols of the default font and fits the others.
A symbol that the default font has (line drawing, circles) keeps its
glyph, so that line drawing joins.  A symbol that the default font
lacks is drawn with the CJK font, which `pad' does not enlarge: it is
widened to two cells, as `rescale' draws it.  This holds with the table
of Emacs and with the ja_JP table, which makes the symbols two cells
wide for `string-width'."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (dolist (japanese '(nil t))
        (let ((char-width-table char-width-table))
          (when japanese
            (use-cjk-char-width-table 'ja_JP))
          (clrhash font-size-beauty--cache)
          (font-size-beauty-apply nil t)
          (let* ((cell (string-pixel-width "a"))
                 (default (font-size-beauty--font-at "a"))
                 (symbols (list ?○ ?─ ?│ ?┼ ?→ ?★ ?① ?※ ?■))
                 (own (cl-remove-if-not
                       (lambda (char) (font-has-char-p default char))
                       symbols))
                 (others (cl-set-difference symbols own)))
            ;; Both kinds are in the list, so that neither check is empty.
            (should own)
            (should others)
            (dolist (char own)
              ;; No rule: a rule would give it the font of the fontset,
              ;; and would be called at each redisplay.
              (should (null (aref composition-function-table char)))
              (should (= cell (font-size-beauty-tests--width-of
                               (string char)))))
            (dolist (char others)
              (should (= (* 2 cell) (font-size-beauty-tests--width-of
                                     (string char)))))
            (dolist (string '("あ" "中" "亜" "漢"))
              (should (= (* 2 cell) (string-pixel-width string))))))))))

(ert-deftest font-size-beauty-test-gui-pad-switches-off ()
  "Setting the option back to `rescale', or turning the mode off, ends it."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (should font-size-beauty--pad-targets)
      ;; The cache keeps the padding of the first run, as it does when
      ;; the option is set by hand without the mode.
      (let ((font-size-beauty-cjk-fit 'rescale))
        (font-size-beauty-apply nil t)
        (should (null font-size-beauty--pad-targets))
        (should (null font-size-beauty--pad-ranges))
        (should (null (aref composition-function-table ?漢)))
        (should (null (aref composition-function-table ?あ)))
        (should (= (* 2 (string-pixel-width "a"))
                   (string-pixel-width "あ"))))
      (clrhash font-size-beauty--cache)
      (font-size-beauty-apply nil t)
      (should (aref composition-function-table ?漢))
      (unwind-protect
          (font-size-beauty-mode 1)
        (font-size-beauty-mode -1))
      (should (null font-size-beauty--pad-targets))
      (should (null (aref composition-function-table ?漢)))
      (should (null (aref composition-function-table ?あ))))))

(ert-deftest font-size-beauty-test-gui-pad-fits-the-half-width-forms ()
  "The half-width katakana are one cell wide, as with `rescale'.
They are half of the em of their font: the enlarged font of `rescale'
makes them one cell, but `pad' keeps the size, so it widens them."
  (font-size-beauty-tests--with-gui
    (dolist (fit '(rescale pad))
      (let ((font-size-beauty-cjk-fit fit))
        (clrhash font-size-beauty--cache)
        (font-size-beauty-apply nil t)
        (let ((cell (string-pixel-width "a")))
          (dolist (string '("ｱｲｳｴｵｱｲｳ" "ｶﾞｷﾞｸﾞ" "ｱﾝｯｰ･｡｢｣"))
            (should (= (* cell (length string))
                       (font-size-beauty-tests--width-of string)))))
        (font-size-beauty--uninstall-pad-composition)))))

(defun font-size-beauty-tests--shaped-advance (string font)
  "Return the advance in pixels that Emacs gives STRING, shaped with FONT.
The rules of `composition-function-table' have no part in it."
  (let* ((gstring (composition-get-gstring 0 (length string) font string))
         (shaped (font-shape-gstring gstring nil))
         (advance 0))
    ;; Emacs keeps the record of the characters and would use it again.
    (font-size-beauty--clear-composition-cache)
    (dotimes (i (if shaped (lgstring-glyph-len shaped) 0))
      (when-let ((glyph (lgstring-glyph shaped i)))
        (cl-incf advance (if (lglyph-adjustment glyph)
                             (aref (lglyph-adjustment glyph) 2)
                           (lglyph-width glyph)))))
    advance))

(defun font-size-beauty-tests--cluster-p (string)
  "Return non-nil if a fitted CJK font can draw STRING as one cluster.
Only the fonts that draw a probe string are fitted.  The font needs the
glyph of the mark too, except for a variation selector.
After many fonts, Emacs can shape a cluster with the advance of a larger
size of its font (bug 4 of doc/emacs-bugs.md); it does not count then."
  (let ((font (font-size-beauty--font-at string))
        (mark (aref string (1- (length string)))))
    (and font
         (not (equal font-size-beauty-tests--emoji
                     (font-size-beauty--font-family font)))
         (cl-some (lambda (probe)
                    (equal (font-size-beauty--font-family font)
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at probe))))
                  font-size-beauty-probe-strings)
         (or (<= #xfe00 mark #xfe0f)
             (font-has-char-p font mark))
         (<= (font-size-beauty-tests--shaped-advance string font)
             (* 2 (string-pixel-width "a"))))))

(ert-deftest font-size-beauty-test-gui-pad-keeps-the-clusters-together ()
  "A character with a combining mark is one cluster, two cells wide.
`rescale' leaves the composition to Emacs.  A rule for the character
alone would take the base and leave the mark on its own: the decomposed
names of macOS (kana with the mark of voicing, Hangul written in jamo)
and the emoji presentation of a character of width 2."
  (font-size-beauty-tests--with-gui
    (skip-unless (font-size-beauty-tests--hangul-drawn-p))
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (let ((cell (string-pixel-width "a")))
        (dolist (string (cl-remove-if-not
                         #'font-size-beauty-tests--cluster-p
                         (list (string ?か #x3099) (string ?カ #x309a)
                               (string ?Ａ #x3099) (string ?가 #x3099)
                               (string #x1112 #x1161 #x11ab)
                               (string ?㊙ #xfe0f) (string ?㊗ #xfe0e)
                               (string ?漢 #xfe0e))))
          (should (= (* 2 cell) (font-size-beauty-tests--width-of string)))
          ;; One composition covers all of it.
          (with-temp-buffer
            (insert string)
            (set-window-buffer nil (current-buffer))
            (redisplay t)
            (should (equal (list 1 (1+ (length string)))
                           (let ((composition (find-composition 1)))
                             (list (nth 0 composition)
                                   (nth 1 composition)))))))))))

(ert-deftest font-size-beauty-test-gui-pad-composes-clusters-of-other-fonts ()
  "A cluster is composed also when the font is not padded.
The rules for a character with marks shadow the rules of Emacs, so they
compose the cluster themselves: without that, the mark would be drawn
as a character of its own."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      ;; No font is padded now, as with a font that is not in the targets.
      (let ((font-size-beauty--pad-paused t))
        (clear-composition-cache)
        (dolist (string (append
                         (list (string ?か #x3099) (string ?カ #x309a))
                         (when (font-size-beauty-tests--hangul-drawn-p)
                           (list (string #x1112 #x1161 #x11ab)))))
          (with-temp-buffer
            (insert string)
            (set-window-buffer nil (current-buffer))
            (redisplay t)
            (should (equal (list 1 (1+ (length string)))
                           (let ((composition (find-composition 1)))
                             (list (nth 0 composition)
                                   (nth 1 composition)))))))
        (clear-composition-cache)))))

(ert-deftest font-size-beauty-test-gui-pad-puts-a-cluster-in-the-middle ()
  "The base of a cluster is where the character alone is."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (cl-flet ((xoff (string)
                  (with-temp-buffer
                    (insert string)
                    (set-window-buffer nil (current-buffer))
                    (redisplay t)
                    (let ((gstring (nth 2 (find-composition 1))))
                      (aref (lglyph-adjustment (lgstring-glyph gstring 0)) 0)))))
        (let ((alone (xoff (string ?か))))
          (should (> alone 0))
          (should (= alone (xoff (string ?か #x3099))))
          (should (= alone (xoff (string ?カ #x309a)))))))))

(ert-deftest font-size-beauty-test-gui-pad-follows-text-scale ()
  "Text scaled by `text-scale-mode' stays within a pixel of two cells."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-pad
      (font-size-beauty-apply nil t)
      (with-temp-buffer
        (set-window-buffer nil (current-buffer))
        (dolist (scale '(-1 0 2 3))
          (text-scale-set scale)
          (let ((ascii (font-size-beauty-tests--advance-of "a"))
                (wide (font-size-beauty-tests--advance-of "漢")))
            (should (<= (abs (- wide (* 2 ascii))) 1))))))))

;;; Events (graphical frame)

(ert-deftest font-size-beauty-test-gui-config-change-restores-setup ()
  "The setup comes back after a window system settings change.
The event goes through `dynamic-setting.el', as it does after the
startup on GTK, and makes Emacs recreate the default font."
  (skip-unless (and (fboundp 'reconsider-frame-fonts)
                    (fboundp 'dynamic-setting-handle-config-changed-event)))
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (let ((pixels (font-size-beauty--default-pixel-size))
                messages)
            (cl-letf (((symbol-function 'message)
                       (lambda (&rest args) (push args messages) nil))
                      ((symbol-function 'font-get-system-font)
                       (lambda () "Monospace-10")))
              (dynamic-setting-handle-config-changed-event
               (list 'config-changed-event 'font-render
                     (frame-parameter nil 'display)))
              ;; Idle timers do not run inside a test, so run its job.
              (should (timerp font-size-beauty--timer))
              (cancel-timer font-size-beauty--timer)
              (font-size-beauty--reapply-all))
            (should (null messages))
            (should (= pixels (font-size-beauty--default-pixel-size)))
            (should (< (abs (- 1.0 (font-size-beauty-tests--ratio "あ")))
                       0.03))))
      (font-size-beauty-mode -1))))

(ert-deftest font-size-beauty-test-gui-font-change-after-startup ()
  "The default font changed later is fitted again."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--mono2)))
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (set-face-attribute 'default nil
                              :family font-size-beauty-tests--mono2)
          (should (timerp font-size-beauty--timer))
          (cancel-timer font-size-beauty--timer)
          (font-size-beauty--reapply-all)
          (should (equal font-size-beauty-tests--mono2
                         (plist-get font-size-beauty-last-result :ascii)))
          (should (< (abs (- 1.0 (font-size-beauty-tests--ratio "あ"))) 0.03)))
      (font-size-beauty-mode -1)
      (set-face-attribute 'default nil :family font-size-beauty-tests--mono))))

(ert-deftest font-size-beauty-test-gui-major-mode-check ()
  "Fonts changed behind our back are noticed when a major mode starts."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--mono2)))
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (let ((font-size-beauty--applying t))
            (set-face-attribute 'default nil
                                :family font-size-beauty-tests--mono2))
          (font-size-beauty--check-fonts)
          (should (timerp font-size-beauty--timer))
          (cancel-timer font-size-beauty--timer)
          (font-size-beauty--reapply-all)
          (should (equal font-size-beauty-tests--mono2
                         (plist-get font-size-beauty-last-result :ascii)))
          ;; Nothing changed any more: no new adjustment.
          (setq font-size-beauty--timer nil)
          (font-size-beauty--check-fonts)
          (should (null font-size-beauty--timer)))
      (font-size-beauty-mode -1)
      (set-face-attribute 'default nil :family font-size-beauty-tests--mono))))

(ert-deftest font-size-beauty-test-gui-move-schedules ()
  "A move to another monitor schedules the adjustment."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-apply nil t)
    (let ((font-size-beauty--timer nil))
      (unwind-protect
          (progn
            (font-size-beauty--frame-moved (selected-frame))
            (should (null font-size-beauty--timer))
            (cl-letf (((symbol-function 'font-size-beauty--monitor-key)
                       (lambda (&rest _) 'another-monitor)))
              (font-size-beauty--frame-moved (selected-frame)))
            (should (timerp font-size-beauty--timer)))
        (when (timerp font-size-beauty--timer)
          (cancel-timer font-size-beauty--timer))))))

(ert-deftest font-size-beauty-test-gui-theme-keeps-height ()
  "Theme changes do not take a raised height for a declared one."
  (font-size-beauty-tests--with-gui
    (let* ((font-size-beauty-size nil)
           (font-size-beauty-min-physical-size 4.0)
           (frame (selected-frame))
           ;; The pixels of the height 105 depend on the scale of the
           ;; display: 14 at 96 dpi, 21 at 144 dpi.
           (small (progn
                    (set-face-attribute 'default nil :height 'unspecified)
                    (set-face-attribute 'default frame :height 105)
                    (font-size-beauty--default-pixel-size)))
           (limit (+ small 6)))
      (cl-letf (((symbol-function 'font-size-beauty--pixels-per-inch)
                 ;; 4 mm at this many pixels per inch are LIMIT pixels.
                 (lambda (&rest _) (/ (* limit 25.4) 4.0))))
        ;; No declared height: the height of the frame is the base.
        (dolist (parameter '(font-size-beauty-base-height
                             font-size-beauty-applied-size))
          (set-frame-parameter frame parameter nil))
        (unwind-protect
            (progn
              (font-size-beauty-apply nil t)
              (let ((first (plist-get font-size-beauty-last-result :height)))
                ;; The small height is raised to the limit.
                (should (= limit (font-size-beauty--default-pixel-size)))
                (dotimes (_ 3)
                  (font-size-beauty--theme-changed 'some-theme)
                  (cancel-timer font-size-beauty--timer)
                  (font-size-beauty--reapply-all)
                  (should (= first (plist-get font-size-beauty-last-result
                                              :height))))
                ;; A height set from outside becomes the new base.
                (let ((font-size-beauty--applying t))
                  (set-face-attribute 'default frame :height 200))
                (font-size-beauty-apply nil t)
                (should (= 200 (plist-get font-size-beauty-last-result
                                          :height)))))
          (set-face-attribute 'default nil :height 105))))))

(ert-deftest font-size-beauty-test-gui-child-frame-left-alone ()
  "A child frame (a pop-up) is not adjusted and prints nothing."
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (let (messages)
          (font-size-beauty-mode 1)
          (cl-letf (((symbol-function 'message)
                     (lambda (&rest args) (push args messages) nil)))
            (let ((child (make-frame `((parent-frame . ,(selected-frame))
                                       (width . 20) (height . 5)))))
              (unwind-protect
                  (progn
                    (should-not (frame-parameter
                                 child 'font-size-beauty-monitor-key))
                    (should-not (frame-parameter
                                 child 'font-size-beauty-result))
                    (should (null messages)))
                (delete-frame child)))))
      (font-size-beauty-mode -1))))

(ert-deftest font-size-beauty-test-gui-result-per-frame ()
  "The result of the adjustment is kept in the frame."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-apply nil t)
    (should (equal font-size-beauty-last-result
                   (frame-parameter nil 'font-size-beauty-result)))))

(ert-deftest font-size-beauty-test-gui-invalid-option-reported ()
  "An invalid option set later is reported, not signaled."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-scale "x")
          messages)
      (cl-letf (((symbol-function 'message)
                 (lambda (&rest args) (push (apply #'format args) messages))))
        (font-size-beauty-apply nil t))
      (should (cl-some (lambda (m) (string-match-p "setup failed" m))
                       messages)))))

(ert-deftest font-size-beauty-test-gui-second-apply-skips-measuring ()
  "With nothing changed, the second run measures no ratio and no width."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-wide-width t)
          (font-size-beauty-symbol-fallback-families nil)
          (table char-width-table)
          (fits 0)
          (tables 0))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (cl-letf* ((fit (symbol-function 'font-size-beauty--fit-ratio))
                       (optimize (symbol-function 'optimize-char-table))
                       ((symbol-function 'font-size-beauty--fit-ratio)
                        (lambda (&rest args) (cl-incf fits) (apply fit args)))
                       ((symbol-function 'optimize-char-table)
                        (lambda (&rest args)
                          (cl-incf tables) (apply optimize args))))
              (font-size-beauty-apply nil t))
            (should (= 0 fits))
            (should (= 0 tables))
            (should (< (abs (- 1.0 (font-size-beauty-tests--ratio "あ")))
                       0.03)))
        (font-size-beauty--uninstall-width-table)
        (setq char-width-table table)))))

(ert-deftest font-size-beauty-test-gui-refresh-command ()
  "The refresh command measures again and adjusts the frame."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-apply nil t)
    (setq font-size-beauty-last-result nil)
    (cl-letf (((symbol-function 'message) (lambda (&rest _) nil)))
      (font-size-beauty-refresh))
    (should font-size-beauty-last-result)
    (should (< (abs (- 1.0 (font-size-beauty-tests--ratio "あ"))) 0.03))))

(ert-deftest font-size-beauty-test-gui-composition-restored ()
  "Turning the mode off and unloading give the composition rules back."
  (font-size-beauty-tests--with-gui
    (set-face-attribute 'default nil
                        :height (font-size-beauty-tests--emoji-height))
    (let ((single (aref composition-function-table ?😀))
          (sequence (copy-sequence (aref composition-function-table ?😶))))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should font-size-beauty--emoji-composition-installed)
            (should-not (equal single
                               (aref composition-function-table ?😀)))
            (font-size-beauty-mode -1)
            (should (equal single (aref composition-function-table ?😀)))
            (should (equal sequence (aref composition-function-table ?😶)))
            (font-size-beauty-mode 1)
            (should (null (font-size-beauty-unload-function)))
            (should-not font-size-beauty-mode)
            (should (equal single (aref composition-function-table ?😀))))
        (font-size-beauty-mode -1)
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-gui-new-frame ()
  "A frame made later gets the setup (the daemon case)."
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (let ((frame (make-frame)))
            (unwind-protect
                (progn
                  (should (frame-parameter frame 'font-size-beauty-monitor-key))
                  (with-selected-frame frame
                    (should (< (abs (- 1.0 (font-size-beauty-tests--ratio "あ")))
                               0.03))))
              (delete-frame frame))))
      (font-size-beauty-mode -1))))

(ert-deftest font-size-beauty-test-gui-disable-restores ()
  "Turning the mode off gives back the height, the ratios and the width table."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 28)
          (font-size-beauty-wide-width t)
          (font-size-beauty-symbol-fallback-families
           `(,font-size-beauty-tests--cjk))
          (table char-width-table)
          (pixels (font-size-beauty--default-pixel-size))
          (ratios face-font-rescale-alist))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (/= pixels (font-size-beauty--default-pixel-size)))
            (should font-size-beauty--rescale-keys)
            (should-not (eq table char-width-table)))
        (font-size-beauty-mode -1))
      (should (= pixels (font-size-beauty--default-pixel-size)))
      (should (null font-size-beauty--rescale-keys))
      (should (equal ratios face-font-rescale-alist))
      (should (eq table char-width-table))
      (should (null font-size-beauty--emoji-adjust)))))

(ert-deftest font-size-beauty-test-gui-disable-keeps-declared-height ()
  "Turning the mode off leaves the declared height, not one Emacs derived."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil))
      (unwind-protect
          (font-size-beauty-mode 1)
        (font-size-beauty-mode -1))
      (should (= 105 (face-attribute 'default :height))))))

(ert-deftest font-size-beauty-test-gui-set-frame-font-kept ()
  "Without a size, a size given by `set-frame-font' is kept."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (set-frame-font (concat font-size-beauty-tests--mono "-16")
                            nil nil)
            (let ((pixels (font-size-beauty--default-pixel-size)))
              (font-size-beauty-apply nil t)
              (should (= pixels (font-size-beauty--default-pixel-size)))))
        (font-size-beauty--disable)
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-gui-unload-without-mode ()
  "Unloading takes back an adjustment made without the mode."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-wide-width t)
          (table char-width-table))
      (font-size-beauty-apply nil t)
      (let ((keys (mapcar #'car (font-size-beauty--own-ratios))))
        (should keys)
        (should-not (eq table char-width-table))
        (should (null (font-size-beauty-unload-function)))
        (should (eq table char-width-table))
        (should-not (cl-some (lambda (key) (assoc key face-font-rescale-alist))
                             keys))))))

(ert-deftest font-size-beauty-test-gui-composition-of-others-kept ()
  "Turning the mode off keeps composition rules that others set since."
  (font-size-beauty-tests--with-gui
    (set-face-attribute 'default nil
                        :height (font-size-beauty-tests--emoji-height))
    (let ((other (list (vector "." 0 #'compose-gstring-for-graphic)))
          (original (aref composition-function-table ?😃)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should font-size-beauty--emoji-composition-installed)
            (aset composition-function-table ?😃 other)
            (font-size-beauty-mode -1)
            (should (eq other (aref composition-function-table ?😃))))
        (font-size-beauty-mode -1)
        (aset composition-function-table ?😃 original)))))

(ert-deftest font-size-beauty-test-gui-main-family-with-a-cjk-default ()
  "The main family is the font of \"あ\" even when it is the default font."
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (set-face-attribute 'default nil
                              :family font-size-beauty-tests--japanese)
          (should (equal font-size-beauty-tests--japanese
                         (font-size-beauty--main-family))))
      (set-face-attribute 'default nil :family font-size-beauty-tests--mono))))

(ert-deftest font-size-beauty-test-gui-rescale-key-matches-whole-family ()
  "The regexp key matches the whole family field of the XLFD name."
  (font-size-beauty-tests--with-gui
    (let* ((font (font-size-beauty--font-at "a"))
           (regexp (car (font-size-beauty--rescale-keys-for font)))
           (xlfd (font-xlfd-name font)))
      (should (string-match-p regexp xlfd))
      ;; A family that only starts with the same name does not match.
      (should-not (string-match-p
                   regexp
                   (replace-regexp-in-string font-size-beauty-tests--mono
                                             (concat
                                              font-size-beauty-tests--mono
                                                     " Extra")
                                             xlfd)))
      ;; A family with a hyphen keeps it in the key.
      (let ((unifont (find-font (font-spec :family "Unifont-JP"))))
        (when unifont
          (let ((key (car (font-size-beauty--rescale-keys-for unifont))))
            (should (string-match-p key (font-xlfd-name unifont)))
            (should-not (string-match-p
                         key (concat "-GNU -Unifont-regular-normal-normal-"
                                     "*-*-*-*-*-d-0-iso10646-1")))))))))

(ert-deftest font-size-beauty-test-gui-signature-per-frame ()
  "The fonts measured are kept per frame and compared for the selected one."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty--timer nil))
      (font-size-beauty-apply nil t)
      (should (equal (font-size-beauty--signature)
                     (frame-parameter nil 'font-size-beauty-signature)))
      (font-size-beauty--check-fonts)
      (should (null font-size-beauty--timer)))))

;;; Fonts by role (graphical frame)

(defmacro font-size-beauty-tests--counting-fontsets (&rest body)
  "Run BODY and return the (TARGET . SPEC) of each `set-fontset-font' call."
  (declare (indent 0))
  `(let ((calls nil)
         (original (symbol-function 'set-fontset-font)))
     (cl-letf (((symbol-function 'set-fontset-font)
                (lambda (name target &rest args)
                  (unless (and (consp target) (>= (car target) #x10fffe))
                    (push (cons target (car args)) calls))
                  (apply original name target args))))
       ,@body)
     (nreverse calls)))

(defconst font-size-beauty-tests--probe-ranges
  '((#x3042 . #x3042) (#x4e9c . #x4e9c))
  "The ranges the tests let the library take over: the probe characters only.
The default fontset is shared by all tests, so a test must not leave the
whole CJK range with a test font.")

(ert-deftest font-size-beauty-test-gui-fonts-first-existing ()
  "The first family that exists is used; a role with none is left alone."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts
           `((ascii "No Such Mono" ,font-size-beauty-tests--mono)
             (japanese "No Such Gothic" ,font-size-beauty-tests--japanese)
             (emoji "No Such Emoji"))))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (equal `((ascii . ,font-size-beauty-tests--mono)
                             (japanese . ,font-size-beauty-tests--japanese))
                           (plist-get font-size-beauty-last-result :fonts)))
            (should (equal font-size-beauty-tests--mono
                           (face-attribute 'default :family))))
        (font-size-beauty-mode -1)))))

(ert-deftest font-size-beauty-test-gui-fonts-set-once ()
  "The fontsets are set once, and again only when the family changes."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((japanese ,font-size-beauty-tests--japanese)
                                    (emoji ,font-size-beauty-tests--emoji))))
      (unwind-protect
          (progn
            (should (font-size-beauty-tests--counting-fontsets
                      (font-size-beauty-apply nil t)))
            (should-not (font-size-beauty-tests--counting-fontsets
                          (font-size-beauty-apply nil t)))
            (let ((font-size-beauty-fonts `((japanese
                                             ,font-size-beauty-tests--cjk))))
              (should (font-size-beauty-tests--counting-fontsets
                        (font-size-beauty-apply nil t)))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-fonts-family-restored ()
  "Turning the mode off gives the default face its family back."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--mono2)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono2)))
          (before (face-attribute 'default :family t)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (equal font-size-beauty-tests--mono2
                           (face-attribute 'default :family)))
            ;; A later call of `set-face-attribute' is undone.
            (set-face-attribute 'default nil
                                :family font-size-beauty-tests--mono)
            (font-size-beauty-apply nil t)
            (should (equal font-size-beauty-tests--mono2
                           (face-attribute 'default :family))))
        (font-size-beauty-mode -1))
      (should (equal before (face-attribute 'default :family t))))))

(ert-deftest font-size-beauty-test-gui-ascii-taken-out-restores-family ()
  "Taking `ascii' out of the fonts gives the family back, the mode on."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono2))))
      (skip-unless (find-font
                    (font-spec :family font-size-beauty-tests--mono2)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (equal font-size-beauty-tests--mono2
                           (face-attribute 'default :family)))
            ;; With the role set, the family is not taken back and forth.
            (cl-letf (((symbol-function 'font-size-beauty--restore-family)
                       #'ert-fail))
              (font-size-beauty-apply nil t)
              (should-not font-size-beauty--last-error))
            (setq font-size-beauty-fonts `((japanese
                                            ,font-size-beauty-tests--japanese)))
            (font-size-beauty-apply nil t)
            (should (equal font-size-beauty-tests--mono
                           (face-attribute 'default :family)))
            ;; The family is yours again: a later change stays.
            (set-face-attribute 'default nil
                                :family font-size-beauty-tests--mono2)
            (font-size-beauty-apply nil t)
            (font-size-beauty-mode -1)
            (should (equal font-size-beauty-tests--mono2
                           (face-attribute 'default :family))))
        (font-size-beauty-mode -1)))))

(ert-deftest font-size-beauty-test-gui-failed-frame-not-tried-again ()
  "A major mode does not repeat a failed adjustment of a frame."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (set-frame-parameter nil 'font-size-beauty-signature nil)
            (setq font-size-beauty-size 'big)
            (let ((inhibit-message t))
              (font-size-beauty-apply nil t))
            (should font-size-beauty--last-error)
            (when (timerp font-size-beauty--timer)
              (cancel-timer font-size-beauty--timer))
            (setq font-size-beauty--timer nil)
            (font-size-beauty--check-fonts)
            (should-not font-size-beauty--timer))
        (setq font-size-beauty-size nil
              font-size-beauty--last-error nil)
        (font-size-beauty-mode -1)))))

(ert-deftest font-size-beauty-test-gui-frame-parameters-not-saved ()
  "The state in the frame parameters stays out of a saved desktop."
  (require 'frameset)
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono)))
          (own (lambda (entry)
                 (string-prefix-p "font-size-beauty-"
                                  (symbol-name (car entry)))))
          (frameset-filter-alist (copy-tree frameset-filter-alist)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (let ((parameters (cl-remove-if-not own (frame-parameters))))
              (should parameters)
              ;; The list has all of them, and so does the clean-up.
              (dolist (entry parameters)
                (should (memq (car entry)
                              font-size-beauty--frame-parameters))))
            (should-not (cl-some own (caar (frameset-states
                                            (frameset-save
                                             (list (selected-frame))))))))
        (font-size-beauty-mode -1))
      (should-not (cl-some (lambda (entry)
                             (and (funcall own entry) (cdr entry)))
                           (frame-parameters))))))

(ert-deftest font-size-beauty-test-gui-language-keeps-wide-symbols ()
  "The wide symbols count two columns after a change of the language."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-wide-width t)
          (language current-language-environment))
      (unwind-protect
          (progn
            (set-language-environment "Japanese")
            (font-size-beauty-mode 1)
            (set-language-environment "English")
            (should (timerp font-size-beauty--timer))
            (cancel-timer font-size-beauty--timer)
            (font-size-beauty--reapply-all)
            (should (= 2 (char-width ?○)))
            (should (= 1.0 (font-size-beauty-tests--ratio "○")))
            (font-size-beauty-mode -1)
            (should (= 1 (char-width ?○)))
            (should-not (memq #'font-size-beauty--language-changed
                              set-language-environment-hook)))
        (font-size-beauty-mode -1)
        (set-language-environment language)))))

(ert-deftest font-size-beauty-test-gui-fonts-unspecified-family-restored ()
  "The family comes back when no family was declared for new frames.
That is the case of `emacs -Q', where the font of the frame decides."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--mono2)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono2))))
      (set-face-attribute 'default t :family 'unspecified)
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (equal font-size-beauty-tests--mono2
                           (face-attribute 'default :family)))
            (font-size-beauty-mode -1)
            (should (equal font-size-beauty-tests--mono
                           (face-attribute 'default :family)))
            (should (eq 'unspecified (face-attribute 'default :family t))))
        (font-size-beauty-mode -1)))))

(ert-deftest font-size-beauty-test-gui-japanese-added-when-it-takes ()
  "No range is set outright while the added entries are in effect."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((japanese ,font-size-beauty-tests--cjk))))
      (unwind-protect
          (let ((calls (font-size-beauty-tests--counting-fontsets
                         (font-size-beauty-apply nil t))))
            (should calls)
            (should-not (cl-intersection (mapcar #'car calls)
                                         font-size-beauty--japanese-ranges
                                         :test #'equal))
            (should (font-size-beauty--draws-p
                     font-size-beauty-tests--cjk '(?あ ?亜))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-japanese-ranges-when-it-does-not ()
  "If the added entries do not take, the ranges are set in both fontsets."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty--japanese-ranges
           font-size-beauty-tests--probe-ranges)
          (font-size-beauty-size nil)
          (font-size-beauty-fonts `((japanese ,font-size-beauty-tests--cjk))))
      (unwind-protect
          (cl-letf (((symbol-function 'font-size-beauty--draws-p)
                     (lambda (&rest _) nil))
                    ;; These are set as ranges too.
                    ((symbol-function
                      'font-size-beauty--japanese-other-chars)
                     #'ignore))
            (let* ((calls (font-size-beauty-tests--counting-fontsets
                            (font-size-beauty-apply nil t)))
                   (ranges (cl-remove-if-not (lambda (c) (consp (car c)))
                                             calls)))
              ;; Every range, once for the default fontset and once for
              ;; the fontset of the frame.
              (should (equal font-size-beauty--japanese-ranges
                             (delete-dups (mapcar #'car ranges))))
              (should (= (* 2 (length font-size-beauty--japanese-ranges))
                         (length ranges)))
              (should (equal font-size-beauty-tests--cjk
                             (font-size-beauty--font-family
                              (font-size-beauty--font-at "亜"))))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-japanese-checked-every-time ()
  "A frame whose entries were lost gets the ranges on the next adjustment."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty--japanese-ranges
           font-size-beauty-tests--probe-ranges)
          (font-size-beauty-size nil)
          (font-size-beauty-fonts `((japanese ,font-size-beauty-tests--cjk)))
          (drawn t))
      (unwind-protect
          (cl-letf (((symbol-function 'font-size-beauty--draws-p)
                     (lambda (&rest _) drawn)))
            (font-size-beauty-apply nil t)
            (should-not (cl-remove-if-not
                         (lambda (c) (consp (car c)))
                         (font-size-beauty-tests--counting-fontsets
                           (font-size-beauty-apply nil t))))
            (setq drawn nil)
            (should (cl-remove-if-not
                     (lambda (c) (consp (car c)))
                     (font-size-beauty-tests--counting-fontsets
                       (font-size-beauty-apply nil t)))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-script-ranges ()
  "The ranges of a script come from `char-script-table'."
  (let ((ranges (font-size-beauty--script-ranges 'hangul)))
    (should ranges)
    (should (cl-some (lambda (range)
                       (and (<= (car range) ?한) (<= ?한 (cdr range))))
                     ranges))
    (should-not (cl-some (lambda (range)
                           (and (<= (car range) ?a) (<= ?a (cdr range))))
                         ranges)))
  (should (font-size-beauty--role-p 'hangul))
  (should (font-size-beauty--role-p 'ascii))
  (should-not (font-size-beauty--role-p 'korean))
  (should-not (font-size-beauty--role-p "hangul")))

(ert-deftest font-size-beauty-test-gui-script-role ()
  "A script as a role sets the fontset of that script."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--hangul)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((hangul "No Such Gothic"
                                            ,font-size-beauty-tests--hangul))))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (should (equal `((hangul . ,font-size-beauty-tests--hangul))
                           (plist-get font-size-beauty-last-result :fonts)))
            (should (equal font-size-beauty-tests--hangul
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at "한")))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-han-role-after-japanese ()
  "The role `han' wins over `japanese' for the ideographs, not for kana."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((han ,font-size-beauty-tests--cjk)
                                    (japanese
                                     ,font-size-beauty-tests--japanese))))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            ;; Set in the order ascii, japanese, emoji, then the scripts.
            (should (equal font-size-beauty-tests--cjk
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at "亜"))))
            (should (equal font-size-beauty-tests--japanese
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at "あ")))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-script-role-takes-over ()
  "If the entries added for a script do not take, its ranges are set."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--hangul)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-fonts `((hangul ,font-size-beauty-tests--hangul))))
      (unwind-protect
          (cl-letf (((symbol-function 'font-size-beauty--draws-p)
                     (lambda (&rest _) nil)))
            (let* ((calls (font-size-beauty-tests--counting-fontsets
                            (font-size-beauty-apply nil t)))
                   (ranges (cl-remove-if-not (lambda (c) (consp (car c)))
                                             calls)))
              ;; Each range of the script, in both fontsets.
              (should (equal (font-size-beauty--script-ranges 'hangul)
                             (delete-dups (mapcar #'car ranges))))
              (should (= (* 2 (length (font-size-beauty--script-ranges
                                       'hangul)))
                         (length ranges)))
              (should (equal font-size-beauty-tests--hangul
                             (font-size-beauty--font-family
                              (font-size-beauty--font-at "한"))))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-draws-p-needs-the-family ()
  "A family that is not drawn, or does not exist, is not taken for drawn."
  (font-size-beauty-tests--with-gui
    (should-not (font-size-beauty--draws-p "No Such Gothic" '(?あ)))
    (set-fontset-font t 'kana
                      (font-spec :family font-size-beauty-tests--japanese))
    (should-not (font-size-beauty--draws-p font-size-beauty-tests--mono
                                           '(?あ)))))

(ert-deftest font-size-beauty-test-gui-japanese-beats-frame-entries ()
  "The role wins over entries in the fontset of the frame, and a new height."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--cjk)))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty--japanese-ranges
           font-size-beauty-tests--probe-ranges)
          (font-size-beauty-size 20)
          (font-size-beauty-min-physical-size nil)
          (font-size-beauty-fonts `((japanese ,font-size-beauty-tests--cjk))))
      (unwind-protect
          (progn
            ;; The frame has entries of its own, which come first.
            (set-fontset-font nil '(#x3000 . #x9fff)
                              (font-spec
                               :family font-size-beauty-tests--japanese))
            (should (equal font-size-beauty-tests--japanese
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at "亜"))))
            ;; Setting the height makes a fontset for the frame.
            (set-face-attribute 'default nil :height 90)
            (font-size-beauty-apply nil t)
            (should (= 20 (font-size-beauty--default-pixel-size)))
            (dolist (s '("あ" "亜" "ア"))
              (should (equal font-size-beauty-tests--cjk
                             (font-size-beauty--font-family
                              (font-size-beauty--font-at s))))))
        (font-size-beauty--disable)))))

;;; Wide symbols (graphical frame)

(defmacro font-size-beauty-tests--with-wide (&rest body)
  "Run BODY with wide symbols on and a fallback family for the rest."
  (declare (indent 0))
  `(font-size-beauty-tests--with-gui
     (skip-unless
      (find-font (font-spec :family ,font-size-beauty-tests--symbols)))
     (let ((font-size-beauty-wide-width t)
           (font-size-beauty-symbol-fallback-families
            '(,font-size-beauty-tests--symbols))
           (table char-width-table))
       (unwind-protect (progn ,@body)
         (font-size-beauty--uninstall-width-table)
         (setq char-width-table table)))))

(defun font-size-beauty-tests--fallback-symbol ()
  "Return a line or a shape that only the second CJK font has, or nil.
Those are full-width in such a font."
  (cl-flet ((opened (family)
              (open-font (find-font (font-spec :family family)))))
    (let ((main (opened font-size-beauty-tests--japanese))
          (other (opened font-size-beauty-tests--symbols)))
      (cl-find-if (lambda (char)
                    (and (>= char #x2500)
                         (font-has-char-p other char)
                         (not (font-has-char-p main char))))
                  (font-size-beauty--wide-chars)))))

(ert-deftest font-size-beauty-test-gui-wide-width-consistent ()
  "`char-width' agrees with the drawn width for every wide symbol."
  (font-size-beauty-tests--with-wide
    (font-size-beauty-apply nil t)
    (let ((cell (float (font-size-beauty--width "a")))
          (bad nil))
      (dolist (c (font-size-beauty--wide-chars))
        (let ((cells (/ (font-size-beauty--width (string c)) cell)))
          (unless (< (abs (- cells (char-width c))) 0.3)
            (push (format "%c cw=%d cells=%.2f" c (char-width c) cells) bad))))
      (should (null bad)))))

(ert-deftest font-size-beauty-test-gui-ambiguous-symbols-wide ()
  "Common ambiguous symbols are two cells wide in width and in drawing."
  (font-size-beauty-tests--with-wide
    (font-size-beauty-apply nil t)
    (let ((cell (float (font-size-beauty--width "a"))))
      (dolist (c '(?× ?○ ?● ?△ ?→ ?① ?α ?─))
        (should (= 2 (char-width c)))
        (should (< (abs (- 2.0 (/ (font-size-beauty--width (string c)) cell)))
                   0.1))))))

(ert-deftest font-size-beauty-test-gui-wide-apply-twice-keeps-fontset ()
  "Running the adjustment again does not pile up fontset entries."
  (font-size-beauty-tests--with-wide
    (font-size-beauty-apply nil t)
    (let ((before (copy-tree (aref (fontset-info nil) ?█))))
      (should before)
      (font-size-beauty-apply nil t)
      (font-size-beauty-apply nil t)
      (should (equal before (aref (fontset-info nil) ?█))))))

(ert-deftest font-size-beauty-test-gui-symbol-plan-opens-no-font ()
  "The symbol plan measures by drawing and never opens a font in Lisp."
  (font-size-beauty-tests--with-wide
    (clrhash font-size-beauty--cache)
    (let ((symbol (font-size-beauty-tests--fallback-symbol)))
      (skip-unless symbol)
      ;; `font-has-char-p' is not asked either: it cannot tell for a font
      ;; entity on every system.
      (cl-letf (((symbol-function 'open-font)
                 (lambda (&rest _) (error "Font opened in Lisp")))
                ((symbol-function 'font-has-char-p)
                 (lambda (&rest _) (error "Font asked for a glyph"))))
        (let ((plan (font-size-beauty--symbol-plan
                     font-size-beauty-tests--japanese
                     (font-size-beauty--wide-chars))))
          (should (equal font-size-beauty-tests--japanese (caar plan)))
          (should (memq symbol
                        (cddr (assoc font-size-beauty-tests--symbols plan)))))))))

(ert-deftest font-size-beauty-test-gui-fallback-ratio-corrected ()
  "A wrong planned ratio of a fallback font is corrected by measuring."
  (font-size-beauty-tests--with-wide
    (let ((symbol (font-size-beauty-tests--fallback-symbol)))
      (skip-unless symbol)
      (cl-letf (((symbol-function 'font-size-beauty--symbol-plan)
                 (lambda (main _chars)
                   (list (cons main (cons nil (list ?○)))
                         (cons font-size-beauty-tests--symbols
                               (cons 1.0 (list symbol)))))))
        (font-size-beauty-apply nil t))
      ;; The width is compared with that of a symbol of the main font,
      ;; which the pixel rounding of the cell moves too (2.07 cells at
      ;; 12.5 pixels a cell on Windows).
      (let ((cell (float (font-size-beauty--width "a")))
            (width (font-size-beauty--width (string symbol)))
            (main (font-size-beauty--width "○")))
        (should (< (abs (- 2.0 (/ main cell))) 0.1))
        (should (< (abs (- main width)) (* 0.06 cell)))))))

;; Tests of the third review.

(ert-deftest font-size-beauty-test-script-role-with-a-vector ()
  "A script whose representative characters are a vector is checked too."
  ;; `symbol' has a vector of characters in `script-representative-chars'.
  (should (vectorp (cdr (assq 'symbol script-representative-chars))))
  (let (checked replaced)
    (cl-letf (((symbol-function 'font-size-beauty--draws-p)
               (lambda (_family chars) (push chars checked) nil))
              ((symbol-function 'font-size-beauty--script-ranges)
               (lambda (_script) '((#x2190 . #x2193))))
              ((symbol-function 'set-fontset-font)
               (lambda (_fontset range &rest _) (push range replaced)))
              ((symbol-function 'font-size-beauty--refresh) #'ignore))
      (font-size-beauty--take-over-script 'symbol "Some Family"))
    (should (equal checked
                   (list (list (aref (cdr (assq 'symbol
                                                script-representative-chars))
                                     0)))))
    (should (equal replaced '((#x2190 . #x2193) (#x2190 . #x2193))))))

(ert-deftest font-size-beauty-test-invalid-option-when-on-takes-back ()
  "Turning the mode on again with an invalid option removes the old setup."
  (unwind-protect
      (progn
        (font-size-beauty-mode 1)
        (should (memq #'font-size-beauty-apply after-make-frame-functions))
        (let ((font-size-beauty-size "x"))
          (should-error (font-size-beauty-mode 1) :type 'user-error))
        (should-not font-size-beauty-mode)
        (should-not (memq #'font-size-beauty-apply
                          after-make-frame-functions))
        (should-not (advice-member-p #'font-size-beauty--after-set-face-attribute
                                     'set-face-attribute)))
    (when font-size-beauty-mode
      (font-size-beauty-mode -1))))

(ert-deftest font-size-beauty-test-idle-delay-falls-back ()
  "An invalid idle delay does not reach `run-with-idle-timer'."
  (let ((font-size-beauty-idle-delay "x"))
    (should (= 0.3 (font-size-beauty--idle-delay))))
  (let ((font-size-beauty-idle-delay -1))
    (should (= 0.3 (font-size-beauty--idle-delay))))
  (let ((font-size-beauty-idle-delay 1.5))
    (should (= 1.5 (font-size-beauty--idle-delay))))
  (let ((font-size-beauty-idle-delay "x")
        (font-size-beauty--timer nil))
    (unwind-protect
        (progn
          (font-size-beauty--schedule)
          (should (timerp font-size-beauty--timer)))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer)))))

(ert-deftest font-size-beauty-test-gui-last-error-cleared ()
  "A successful run clears the error of an earlier run."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty--last-error "earlier error"))
      (font-size-beauty-apply nil t)
      (should (null font-size-beauty--last-error)))))

(ert-deftest font-size-beauty-test-gui-disable-leaves-child-frames ()
  "Turning the mode off does not touch the height of a child frame."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          child)
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (setq child (make-frame `((parent-frame . ,(selected-frame))
                                      (width . 20) (height . 5))))
            (set-face-attribute 'default child :height 200)
            ;; Emacs rewrites the height from the font (200 becomes 202).
            (redisplay t)
            (let ((height (face-attribute 'default :height child)))
              (should (> height 150))
              (font-size-beauty-mode -1)
              (should (= height (face-attribute 'default :height child)))))
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (when (frame-live-p child)
          (delete-frame child))
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-gui-declared-height-is-the-new-base ()
  "A height declared for new frames becomes the base, not the searched one."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (set-face-attribute 'default t :height 150)
            (font-size-beauty-apply nil t)
            (should (= 150 (frame-parameter nil
                                            'font-size-beauty-base-height)))
            (font-size-beauty--disable)
            (should (= 150 (face-attribute 'default :height))))
        (font-size-beauty--disable)
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-gui-diag-with-a-dotted-mm-size ()
  "The diagnostics accept a `mm-size' given as a dotted pair."
  (font-size-beauty-tests--with-gui
    (require 'font-size-beauty-diag)
    (let ((monitors (list (list '(name . "TEST-1")
                                '(geometry 0 0 1366 768)
                                '(workarea 0 0 1366 768)
                                '(mm-size 256 . 144)
                                '(source . "test")
                                (cons 'frames (list (selected-frame)))))))
      (unwind-protect
          (cl-letf (((symbol-function 'display-monitor-attributes-list)
                     (lambda (&rest _) monitors)))
            (font-size-beauty-diag)
            (with-current-buffer "*font-size-beauty-diag*"
              (goto-char (point-min))
              (should (search-forward "monitor: name=TEST-1" nil t))
              (should (re-search-forward "diagonal DPI d .*: 135" nil t))))
        (when (get-buffer "*font-size-beauty-diag*")
          (kill-buffer "*font-size-beauty-diag*"))))))

;; Tests of the combination with other code.

(ert-deftest font-size-beauty-test-gui-scaled-buffer-keeps-the-height ()
  "An adjustment in a buffer with face remapping does not follow the remap."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (buffer (generate-new-buffer " *scaled*")))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (let ((pixels (font-size-beauty--default-pixel-size)))
              (save-window-excursion
                (switch-to-buffer buffer)
                ;; What `text-scale-increase' does to the default face.
                (face-remap-add-relative 'default :height 1.4)
                (redisplay t)
                ;; The font the buffer is drawn with is not the frame's.
                (should (> (aref (font-info (face-font 'default)) 2) pixels))
                (set-face-attribute 'default nil :height 120)
                (font-size-beauty-apply nil t))
              ;; Back in a buffer without remapping.
              (should (= pixels (font-size-beauty--default-pixel-size)))))
        (kill-buffer buffer)
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-latin-role-leaves-ascii ()
  "A script that contains ASCII is never set over ASCII."
  (should (cl-every (lambda (range) (>= (car range) #x80))
                    (font-size-beauty--script-ranges 'latin)))
  (let (replaced checked)
    (cl-letf (((symbol-function 'font-size-beauty--draws-p)
               (lambda (&rest args) (push args checked) nil))
              ((symbol-function 'set-fontset-font)
               (lambda (&rest args) (push args replaced)))
              ((symbol-function 'font-size-beauty--refresh) #'ignore))
      ;; The representative character of `latin' is ASCII.
      (font-size-beauty--take-over-script 'latin "Some Family"))
    (should-not checked)
    (should-not replaced)))

(ert-deftest font-size-beauty-test-gui-latin-role-keeps-the-default-font ()
  "The role `latin' does not change the font of the default face."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono)
                                    (latin ,font-size-beauty-tests--japanese))))
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (should (equal font-size-beauty-tests--mono
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at "a"))))
            (should (equal font-size-beauty-tests--mono
                           (face-attribute 'default :family))))
        (font-size-beauty--disable)
        (set-face-attribute 'default nil :family font-size-beauty-tests--mono
                            :height 105)))))

(ert-deftest font-size-beauty-test-delay-after-a-burst ()
  "Many automatic adjustments in a short time make the next one wait."
  (let ((font-size-beauty-idle-delay 0.3)
        (font-size-beauty--run-times nil)
        (font-size-beauty--slowed nil)
        messages)
    (cl-letf (((symbol-function 'message)
               (lambda (&rest args) (push (apply #'format args) messages))))
      (should (= 0.3 (font-size-beauty--delay)))
      (setq font-size-beauty--run-times
            (make-list (1- font-size-beauty--burst-runs) (float-time)))
      (should (= 0.3 (font-size-beauty--delay)))
      (push (float-time) font-size-beauty--run-times)
      (should (>= (font-size-beauty--delay) font-size-beauty--burst-seconds))
      ;; The message comes once.
      (font-size-beauty--delay)
      (should (= 1 (length messages)))
      ;; Old runs do not count.
      (setq font-size-beauty--run-times
            (make-list 10 (- (float-time)
                             (* 2 font-size-beauty--burst-seconds))))
      (should (= 0.3 (font-size-beauty--delay)))
      (should-not font-size-beauty--slowed))))

(ert-deftest font-size-beauty-test-gui-conflicting-package-is-slowed ()
  "A package that resets the default face after each run does not loop."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (font-size-beauty--run-times nil)
          (font-size-beauty--slowed nil)
          (runs 0))
      (cl-letf (((symbol-function 'message) #'ignore))
        (unwind-protect
            (progn
              (font-size-beauty-mode 1)
              (advice-add 'font-size-beauty--reapply-all :before
                          (lambda (&rest _) (setq runs (1+ runs)))
                          '((name . test-counter)))
              ;; The other package: it sets the height each time the
              ;; adjustment has changed it.
              (dotimes (_ 12)
                (set-face-attribute 'default nil :height 120)
                (font-size-beauty--reapply-all))
              (should (>= (font-size-beauty--delay)
                          font-size-beauty--burst-seconds))
              (should font-size-beauty--slowed))
          (advice-remove 'font-size-beauty--reapply-all 'test-counter)
          (when (timerp font-size-beauty--timer)
            (cancel-timer font-size-beauty--timer))
          (font-size-beauty-mode -1)
          (set-face-attribute 'default nil :height 105))))))

(ert-deftest font-size-beauty-test-gui-new-frame-is-adjusted-once ()
  "A new frame is adjusted by the hook, not again after the idle time."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 14)
          (default-frame-alist (cons (cons 'font
                                           (concat font-size-beauty-tests--mono
                                                   "-12"))
                                     default-frame-alist))
          frame)
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (when (timerp font-size-beauty--timer)
              (cancel-timer font-size-beauty--timer))
            (setq font-size-beauty--timer nil)
            (setq frame (make-frame '((width . 40) (height . 10))))
            (should (frame-parameter frame 'font-size-beauty-signature))
            (should-not font-size-beauty--timer))
        (when (timerp font-size-beauty--timer)
          (cancel-timer font-size-beauty--timer))
        (font-size-beauty-mode -1)
        (when (frame-live-p frame)
          (delete-frame frame))
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-gui-width-tables-are-kept-per-size ()
  "Frames of different sizes take turns without measuring the table again."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (font-size-beauty-wide-width t)
          (count 0)
          second)
      (unwind-protect
          (progn
            (setq second (make-frame '((width . 40) (height . 10))))
            (set-face-attribute 'default second :height 150)
            (font-size-beauty--reapply-all)
            (should font-size-beauty--width-table)
            (cl-letf (((symbol-function 'font-size-beauty--measure-wide-ranges)
                       (lambda (&rest _) (setq count (1+ count)) nil))
                      ((symbol-function
                        'font-size-beauty--ranges-to-width-table)
                       (lambda (&rest _)
                         (setq count (1+ count))
                         (make-char-table nil))))
              (font-size-beauty--reapply-all)
              (font-size-beauty--reapply-all))
            (should (= count 0)))
        (when (frame-live-p second)
          (delete-frame second))
        (font-size-beauty--disable)
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-gui-ratio-of-others-is-not-in-the-estimate ()
  "A ratio that you set for a font does not change the fitted ratio."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size nil)
          (saved face-font-rescale-alist)
          without)
      (unwind-protect
          (progn
            (font-size-beauty-apply nil t)
            (setq without (mapcar #'cdr (font-size-beauty--own-ratios)))
            (should without)
            (font-size-beauty--disable)
            (clrhash font-size-beauty--cache)
            (push (cons font-size-beauty-tests--japanese 0.8)
                  face-font-rescale-alist)
            (should (font-size-beauty--foreign-ratios
                     (font-size-beauty--targets
                      (font-size-beauty--font-family (font-size-beauty--font-at "a")))))
            (font-size-beauty-apply nil t)
            (should (equal without
                           (mapcar #'cdr (font-size-beauty--own-ratios))))
            ;; The entry of the user is still there, behind ours.
            (should (assoc font-size-beauty-tests--japanese
                           face-font-rescale-alist)))
        (font-size-beauty--disable)
        (setq face-font-rescale-alist saved)
        (set-face-attribute 'default nil :height 105)))))

(ert-deftest font-size-beauty-test-rescale-entry-matches ()
  "A rescale entry matches a font by its name or its spec."
  (font-size-beauty-tests--with-gui
    (let ((font (font-size-beauty--font-at "a")))
      (should (font-size-beauty--entry-matches-p
               (cons font-size-beauty-tests--mono 0.9) font))
      (should (font-size-beauty--entry-matches-p
               (cons
                (font-spec :family font-size-beauty-tests--mono) 0.9) font))
      (should-not (font-size-beauty--entry-matches-p
                   (cons font-size-beauty-tests--japanese 0.9) font))
      (should-not (font-size-beauty--entry-matches-p
                   (cons (font-spec
                          :family font-size-beauty-tests--japanese)
                         0.9)
                   font)))))


;; Tests of the weight.

(ert-deftest font-size-beauty-test-gui-weight-set-and-given-back ()
  "The weight is set on every frame and given back when the mode is off."
  (font-size-beauty-tests--with-gui
    (let ((before-global (face-attribute 'default :weight t))
          (before-frame (face-attribute 'default :weight))
          (font-size-beauty-weight '((ascii . bold)))
          second)
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (eq 'bold (face-attribute 'default :weight t)))
            (should (eq 'bold (face-attribute 'default :weight)))
            (should (eq 'bold (font-get (font-size-beauty--font-at "a") :weight)))
            ;; A weight set by someone else is undone.
            (set-face-attribute 'default nil :weight 'regular)
            (font-size-beauty-apply nil t)
            (should (eq 'bold (face-attribute 'default :weight)))
            ;; A frame made while it is set gets it, and gives it back.
            (setq second (make-frame '((width . 30) (height . 8))))
            (should (eq 'bold (face-attribute 'default :weight second)))
            (font-size-beauty-mode -1)
            (should (equal before-global (face-attribute 'default :weight t)))
            (should (equal before-frame (face-attribute 'default :weight)))
            ;; A weight that is not specified comes from the older frame.
            (should (equal (if (eq before-global 'unspecified)
                               before-frame
                             before-global)
                           (face-attribute 'default :weight second)))
            (should (eq 'regular
                        (with-selected-frame second
                          (font-get (font-size-beauty--font-at "a")
                                    :weight)))))
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (when (frame-live-p second)
          (delete-frame second))
        (set-face-attribute 'default nil :weight before-frame)))))

(ert-deftest font-size-beauty-test-gui-weight-nil-leaves-the-weight ()
  "Without the option the weight of the default face is not touched."
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (set-face-attribute 'default nil :weight 'bold)
          (font-size-beauty-mode 1)
          (font-size-beauty-apply nil t)
          (should (eq 'bold (face-attribute 'default :weight)))
          (font-size-beauty-mode -1)
          (should (eq 'bold (face-attribute 'default :weight))))
      (when font-size-beauty-mode
        (font-size-beauty-mode -1))
      (set-face-attribute 'default nil :weight 'regular))))

(ert-deftest font-size-beauty-test-gui-weight-by-family ()
  "A family name gives the weight to that font alone, and wins over a role."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono)
                                    (greek ,font-size-beauty-tests--japanese)))
          (before (face-attribute 'default :weight)))
      (cl-flet ((weight-of (string)
                  (font-get (font-size-beauty--font-at string) :weight)))
        (unwind-protect
            (progn
              ;; The family that is used: its weight is set.
              (setq font-size-beauty-weight
                    `((,font-size-beauty-tests--mono . bold)))
              (font-size-beauty-mode 1)
              (should (eq 'bold (weight-of "a")))
              ;; A family that is not used: nothing is set.
              (setq font-size-beauty-weight '(("Menlo" . bold)))
              (font-size-beauty-refresh)
              (should (eq 'regular (weight-of "a")))
              ;; The family wins over the role.
              (setq font-size-beauty-weight
                    `((ascii . bold) (,font-size-beauty-tests--mono . regular)))
              (font-size-beauty-refresh)
              (should (eq 'regular (weight-of "a")))
              (setq font-size-beauty-weight
                    `((,font-size-beauty-tests--mono . bold) (ascii . regular)))
              (font-size-beauty-refresh)
              (should (eq 'bold (weight-of "a"))))
          (setq font-size-beauty-weight nil)
          (when font-size-beauty-mode
            (font-size-beauty-mode -1))
          (set-face-attribute 'default nil :weight before))))))

(ert-deftest font-size-beauty-test-gui-weight-by-family-without-fonts ()
  "Without `font-size-beauty-fonts' the family of the default face counts."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-fonts nil)
          (font-size-beauty-weight `((,font-size-beauty-tests--mono . bold)))
          (before (face-attribute 'default :weight)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should (eq 'bold (font-get (font-size-beauty--font-at "a") :weight))))
        (font-size-beauty-mode -1)
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-gui-weight-the-family-lacks ()
  "A weight that the family lacks gives the nearest font, every time."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-weight '((ascii . light)))
          (before (face-attribute 'default :weight)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            ;; The family has no light font: the nearest is drawn.
            (should (eq 'regular (font-get (font-size-beauty--font-at "a") :weight)))
            (let ((pixels (font-size-beauty--default-pixel-size)))
              (font-size-beauty-apply nil t)
              (font-size-beauty-apply nil t)
              (should (eq 'regular (font-get (font-size-beauty--font-at "a") :weight)))
              (should (= pixels (font-size-beauty--default-pixel-size)))))
        (font-size-beauty-mode -1)
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-gui-weight-by-role ()
  "The weight of one role does not reach the fonts of the others."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono)
                                    (greek ,font-size-beauty-tests--mono)))
          (before (face-attribute 'default :weight)))
      (cl-flet ((weight-of (string)
                  (font-get (font-size-beauty--font-at string) :weight)))
        (unwind-protect
            (progn
              ;; The weight of `ascii' alone: Greek keeps the weight that
              ;; the default face had.
              (setq font-size-beauty-weight '((ascii . bold)))
              (font-size-beauty-mode 1)
              (should (eq 'bold (weight-of "a")))
              (should (eq 'regular (weight-of "α")))
              ;; Greek alone: ASCII keeps its weight.
              (font-size-beauty-mode -1)
              (set-face-attribute 'default nil :weight before)
              (setq font-size-beauty-weight '((greek . bold)))
              (font-size-beauty-mode 1)
              (should (eq 'regular (weight-of "a")))
              (should (eq 'bold (weight-of "α")))
              ;; Both.
              (setq font-size-beauty-weight '((ascii . bold) (greek . bold)))
              (font-size-beauty-apply nil t)
              (should (eq 'bold (weight-of "a")))
              (should (eq 'bold (weight-of "α"))))
          (setq font-size-beauty-weight nil)
          (when font-size-beauty-mode
            (font-size-beauty-mode -1))
          (set-face-attribute 'default nil :weight before))))))

(ert-deftest font-size-beauty-test-gui-weight-the-family-lacks-keeps-the-font ()
  "A role weight that the family lacks does not send the glyphs elsewhere."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono)
                                    (japanese
                                     ,font-size-beauty-tests--japanese)))
          (font-size-beauty-weight '((japanese . bold))))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            ;; The Japanese font has no bold: the entry is not pinned, and
            ;; the glyph is still drawn with that font.
            (should (equal font-size-beauty-tests--japanese
                           (font-size-beauty--font-family
                            (font-size-beauty--font-at "あ")))))
        (font-size-beauty-mode -1)))))

(ert-deftest font-size-beauty-test-gui-weight-option-turned-off ()
  "Turning the option off while the mode is on gives the weight back."
  (font-size-beauty-tests--with-gui
    (let ((before (face-attribute 'default :weight)))
      (unwind-protect
          (progn
            (setq font-size-beauty-weight '((ascii . bold)))
            (font-size-beauty-mode 1)
            (should (eq 'bold (face-attribute 'default :weight)))
            (setq font-size-beauty-weight nil)
            (font-size-beauty-apply nil t)
            (should (equal before (face-attribute 'default :weight))))
        (setq font-size-beauty-weight nil)
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-gui-diag-shows-the-weight ()
  "The diagnostics tell the weight of the drawn font and of its family."
  (font-size-beauty-tests--with-gui
    (require 'font-size-beauty-diag)
    (unwind-protect
        (progn
          (font-size-beauty-diag)
          (with-current-buffer "*font-size-beauty-diag*"
            (goto-char (point-min))
            (should (search-forward "== 10. Font weight ==" nil t))
            (should (re-search-forward "drawn font of ASCII: .*:weight regular"
                                       nil t))
            ;; The vertical bar of the bold font is wider at 100 pixels.
            (let (bars)
              (dolist (weight '("regular" "bold"))
                (goto-char (point-min))
                (should (re-search-forward
                         (format ":weight %s +ink H=[0-9]+ bar=\\([0-9]+\\)"
                                 weight)
                         nil t))
                (push (string-to-number (match-string 1)) bars))
              (should (> (nth 0 bars) (nth 1 bars))))))
      (when (get-buffer "*font-size-beauty-diag*")
        (kill-buffer "*font-size-beauty-diag*")))))


;; Tests of the adjustment after an option was set.

(ert-deftest font-size-beauty-test-gui-option-set-adjusts-again ()
  "Setting an option while the mode is on adjusts the frames again."
  (font-size-beauty-tests--with-gui
    (let ((before (face-attribute 'default :weight)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (when (timerp font-size-beauty--timer)
              (cancel-timer font-size-beauty--timer))
            (setq font-size-beauty--timer nil)
            ;; A `let' binding is not a change of the option.
            (let ((font-size-beauty-weight '((ascii . bold))))
              (should-not font-size-beauty--timer))
            (setq font-size-beauty-weight '((ascii . bold)))
            (should (timerp font-size-beauty--timer))
            (should font-size-beauty--options-changed)
            (should (eq 'regular (font-get (font-size-beauty--font-at "a") :weight)))
            ;; The idle timer does this.
            (funcall (timer--function font-size-beauty--timer))
            (should (eq 'bold (font-get (font-size-beauty--font-at "a") :weight)))
            (should-not font-size-beauty--options-changed))
        (setq font-size-beauty-weight nil)
        (when (timerp font-size-beauty--timer)
          (cancel-timer font-size-beauty--timer))
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-gui-option-watchers-removed ()
  "The watchers of the options are set with the mode and removed with it."
  (font-size-beauty-tests--with-gui
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (dolist (option font-size-beauty--options)
            (should (memq #'font-size-beauty--option-changed
                          (get-variable-watchers option))))
          (font-size-beauty-mode -1)
          (dolist (option font-size-beauty--options)
            (should-not (memq #'font-size-beauty--option-changed
                              (get-variable-watchers option)))))
      (when font-size-beauty-mode
        (font-size-beauty-mode -1)))))

(ert-deftest font-size-beauty-test-options-are-all-watched ()
  "Every option of the group is in the list of the watched options."
  (require 'cus-edit)
  (let (options)
    (dolist (member (custom-group-members 'font-size-beauty nil))
      ;; The variable of the mode is in the group too.
      (when (and (eq (cadr member) 'custom-variable)
                 (not (eq (car member) 'font-size-beauty-mode)))
        (push (car member) options)))
    (should options)
    (dolist (option options)
      (should (memq option font-size-beauty--options)))
    (dolist (option font-size-beauty--options)
      (should (memq option options)))))


;; Tests of the weight by a function, and of the dark background.

(ert-deftest font-size-beauty-test-gui-dark-p ()
  "A background darker than the text is dark."
  (font-size-beauty-tests--with-gui
    (let ((background (face-background 'default))
          (foreground (face-foreground 'default)))
      (unwind-protect
          (progn
            (set-face-background 'default "black")
            (set-face-foreground 'default "white")
            (should (font-size-beauty-dark-p))
            (set-face-background 'default "white")
            (set-face-foreground 'default "black")
            (should-not (font-size-beauty-dark-p))
            ;; A dark gray background with light gray text.
            (set-face-background 'default "#222222")
            (set-face-foreground 'default "#cccccc")
            (should (font-size-beauty-dark-p)))
        (set-face-background 'default background)
        (set-face-foreground 'default foreground)))))

(defun font-size-beauty-tests--light ()
  "Return the weight `light'; a function named in an option."
  'light)

(ert-deftest font-size-beauty-test-weight-function ()
  "A function of the weight gives a weight, nil, or an error."
  ;; The name of a function, as an init file gives it.
  (should (eq 'light (font-size-beauty--weight-value
                      'font-size-beauty-tests--light)))
  (let ((font-size-beauty-weight
         '(("A" . font-size-beauty-tests--light))))
    (font-size-beauty--check-options)
    (should (eq 'light (font-size-beauty--weight-of 'ascii "A"))))
  (should (eq 'bold (font-size-beauty--weight-value 'bold)))
  (should (eq 'light (font-size-beauty--weight-value (lambda () 'light))))
  (should-not (font-size-beauty--weight-value (lambda () nil)))
  (should-not (font-size-beauty--weight-value nil))
  (should-error (font-size-beauty--weight-value (lambda () 'no-such-weight))
                :type 'user-error)
  (let ((font-size-beauty-weight
         '(("A" . (lambda () 'light)) (japanese . bold))))
    (should (eq 'light (font-size-beauty--weight-of 'ascii "A")))
    (should (eq 'bold (font-size-beauty--weight-of 'japanese "A2")))
    (should-not (font-size-beauty--weight-of 'ascii "B"))))

(ert-deftest font-size-beauty-test-gui-weight-by-function-follows-the-theme ()
  "The weight of a function changes with the theme: dark and light."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-fonts `((ascii ,font-size-beauty-tests--mono)))
          (font-size-beauty-weight
           `((,font-size-beauty-tests--mono
              . (lambda () (if (font-size-beauty-dark-p) 'bold 'regular)))))
          (before (face-attribute 'default :weight)))
      (cl-flet ((weight-of (string)
                  (font-get (font-size-beauty--font-at string) :weight))
                (idle ()
                  (when (timerp font-size-beauty--timer)
                    (funcall (timer--function font-size-beauty--timer)))))
        (unwind-protect
            (progn
              (load-theme 'tango t)
              (font-size-beauty-mode 1)
              (should (eq 'regular (weight-of "a")))
              ;; A theme is enabled: the adjustment follows in the idle time.
              (load-theme 'tango-dark t)
              (should (timerp font-size-beauty--timer))
              (idle)
              (should (eq 'bold (weight-of "a")))
              (disable-theme 'tango-dark)
              (idle)
              (should (eq 'regular (weight-of "a"))))
          (mapc #'disable-theme (copy-sequence custom-enabled-themes))
          (setq font-size-beauty-weight nil)
          (when (timerp font-size-beauty--timer)
            (cancel-timer font-size-beauty--timer))
          (when font-size-beauty-mode
            (font-size-beauty-mode -1))
          (set-face-attribute 'default nil :weight before))))))


;; Tests of the weight that does not stay.

(ert-deftest font-size-beauty-test-drawn-with-same-name-other-symbol ()
  "Families of the same name are the same family, whatever the symbol."
  (let ((entity-name (make-symbol "ＭＳ ゴシック"))
        (font-name (make-symbol "ＭＳ ゴシック"))
        (other-name (make-symbol "NSimSun")))
    ;; Windows gives the entity and the opened font two symbols.
    (should-not (eq entity-name font-name))
    (should-not (equal entity-name font-name))
    (cl-letf (((symbol-function 'find-font) (lambda (&rest _) 'entity))
              ((symbol-function 'font-size-beauty--font-at)
               (lambda (string) (and (equal string "a") 'font)))
              ((symbol-function 'font-get)
               (lambda (object _property)
                 (if (eq object 'entity) entity-name font-name))))
      (should (equal '(?a) (font-size-beauty--drawn-with "x" '(?a ?b))))
      (setq font-name other-name)
      (should-not (font-size-beauty--drawn-with "x" '(?a ?b))))))

(ert-deftest font-size-beauty-test-weight-lost-p-near-weight ()
  "A font of the nearest weight is no lost weight, whatever the system."
  (let ((frame (selected-frame))
        (asked 'light)
        (face 'regular)
        found)
    (cl-letf (((symbol-function 'font-size-beauty--ascii-family)
               (lambda (&rest _) "Family"))
              ((symbol-function 'font-size-beauty--weight-of)
               (lambda (&rest _) asked))
              ((symbol-function 'face-attribute)
               (lambda (&rest _) face))
              ((symbol-function 'find-font)
               (lambda (&rest _) found)))
      (set-frame-parameter frame 'font-size-beauty-weight-retries nil)
      (unwind-protect
          (progn
            ;; No font of the weight: nothing to ask for again.
            (setq found nil)
            (should-not (font-size-beauty--weight-lost-p frame))
            ;; The system found the nearest weight, which the face has.
            (setq found (font-spec :family "Family" :weight 'regular))
            (should-not (font-size-beauty--weight-lost-p frame))
            ;; A font of the weight exists, and the face lacks it.
            (setq found (font-spec :family "Family" :weight 'light))
            (should (font-size-beauty--weight-lost-p frame)))
        (set-frame-parameter frame 'font-size-beauty-weight-retries nil)))))

(ert-deftest font-size-beauty-test-gui-weight-lost-is-tried-again ()
  "A weight that did not stay is asked for again, three times at most."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-weight '((ascii . bold)))
          (before (face-attribute 'default :weight))
          messages)
      (unwind-protect
          (cl-letf (((symbol-function 'message)
                     (lambda (&rest args)
                       (push (apply #'format args) messages))))
            (font-size-beauty-mode 1)
            (let ((frame (selected-frame)))
              (should-not (font-size-beauty--weight-lost-p frame))
              ;; Something gave the weight back.
              (set-face-attribute 'default nil :weight 'regular)
              (should (font-size-beauty--weight-lost-p frame))
              (should (font-size-beauty--weight-lost-p frame))
              (should-not (font-size-beauty--weight-lost-p frame))
              (should (cl-some (lambda (m) (string-match-p "does not stay" m))
                               messages))
              ;; It stays now: the count starts again.
              (font-size-beauty-apply nil t)
              (should-not (font-size-beauty--weight-lost-p frame))
              (should (eql 0 (frame-parameter
                              frame 'font-size-beauty-weight-retries)))))
        (setq font-size-beauty-weight nil)
        (when (timerp font-size-beauty--timer)
          (cancel-timer font-size-beauty--timer))
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-gui-weight-the-family-lacks-is-not-lost ()
  "A weight that the family lacks is not counted as lost."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-weight '((ascii . light)))
          (before (face-attribute 'default :weight)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (should-not (font-size-beauty--weight-lost-p (selected-frame))))
        (setq font-size-beauty-weight nil)
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-gui-weight-trace ()
  "The result tells the weight of the default face after each step."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-weight '((ascii . bold)))
          (before (face-attribute 'default :weight)))
      (unwind-protect
          (progn
            (font-size-beauty-mode 1)
            (let ((trace (plist-get font-size-beauty-last-result
                                    :weight-trace)))
              (should (equal '(fonts height end) (mapcar #'car trace)))
              (should (eq 'bold (cdr (assq 'end trace))))))
        (setq font-size-beauty-weight nil)
        (when font-size-beauty-mode
          (font-size-beauty-mode -1))
        (set-face-attribute 'default nil :weight before)))))

(ert-deftest font-size-beauty-test-adjusts-again-after-startup ()
  "Turning the mode on during init defers adjustment until `window-setup-hook'."
  (let ((after-init-time nil)
        (window-setup-hook nil)
        (applied 0))
    (unwind-protect
        (cl-letf (((symbol-function 'font-size-beauty--frames)
                   (lambda () (list (selected-frame))))
                  ((symbol-function 'font-size-beauty-apply)
                   (lambda (&rest _) (setq applied (1+ applied)))))
          (font-size-beauty-mode 1)
          (should (= 0 applied))
          (should (memq #'font-size-beauty--after-startup window-setup-hook))
          (when (timerp font-size-beauty--timer)
            (cancel-timer font-size-beauty--timer))
          (setq font-size-beauty--timer nil)
          (font-size-beauty--after-startup)
          (should-not (memq #'font-size-beauty--after-startup
                            window-setup-hook))
          (should (timerp font-size-beauty--timer)))
      (when font-size-beauty-mode
        (font-size-beauty-mode -1))
      (should-not (memq #'font-size-beauty--after-startup
                        window-setup-hook))))
  ;; Once startup has finished, enabling applies immediately.
  (let ((after-init-time '(0 0 0 0))
        (window-setup-hook nil)
        (applied 0))
    (unwind-protect
        (cl-letf (((symbol-function 'font-size-beauty--frames)
                   (lambda () (list (selected-frame))))
                  ((symbol-function 'font-size-beauty-apply)
                   (lambda (&rest _) (setq applied (1+ applied)))))
          (font-size-beauty-mode 1)
          (should (= 1 applied))
          (should-not (memq #'font-size-beauty--after-startup
                            window-setup-hook)))
      (when font-size-beauty-mode
        (font-size-beauty-mode -1)))))

(provide 'font-size-beauty-tests)
;;; Realizing the default face before `font-at'

(ert-deftest font-size-beauty-test-font-at-realizes-the-default-face-first ()
  "The helper calls `face-font' before `font-at' on a graphical frame."
  (let (calls)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'face-font)
               (lambda (face &rest _) (push (list 'face-font face) calls)))
              ((symbol-function 'font-at)
               (lambda (&rest args) (push (cons 'font-at args) calls) 'font)))
      (should (eq (font-size-beauty--font-at "a") 'font)))
    (should (equal (nreverse calls)
                   '((face-font default) (font-at 0 nil "a"))))))

(ert-deftest font-size-beauty-test-font-at-skipped-without-a-default-face ()
  "`font-at' is not called when the default face cannot be realized."
  (let (called)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'face-font) (lambda (&rest _) nil))
              ((symbol-function 'font-at)
               (lambda (&rest _) (setq called t) 'font)))
      (should-not (font-size-beauty--font-at "a")))
    (should-not called)))

(ert-deftest font-size-beauty-test-font-at-leaves-a-terminal-alone ()
  (let (called)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil))
              ((symbol-function 'face-font)
               (lambda (&rest _) (setq called t)))
              ((symbol-function 'font-at) (lambda (&rest _) nil)))
      (font-size-beauty--font-at "a"))
    (should-not called)))

(ert-deftest font-size-beauty-test-refresh-redisplays-on-ns ()
  "On the NS port, `font-size-beauty--refresh' forces a redisplay after `set-fontset-font'."
  (let (calls)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'set-fontset-font)
               (lambda (&rest args) (push (cons 'set-fontset-font args) calls)))
              ((symbol-function 'redisplay)
               (lambda (&rest args) (push (cons 'redisplay args) calls))))
      (font-size-beauty--refresh))
    (should (equal (nreverse calls)
                   '((set-fontset-font nil (#x10fffe . #x10ffff) nil)
                     (redisplay t))))))

(ert-deftest font-size-beauty-test-refresh-skips-redisplay-outside-ns ()
  "Outside the NS port, `font-size-beauty--refresh' does not force a redisplay."
  (let (calls)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'x))
              ((symbol-function 'set-fontset-font)
               (lambda (&rest args) (push (cons 'set-fontset-font args) calls)))
              ((symbol-function 'redisplay)
               (lambda (&rest args) (push (cons 'redisplay args) calls))))
      (font-size-beauty--refresh))
    (should (equal (nreverse calls)
                   '((set-fontset-font nil (#x10fffe . #x10ffff) nil))))))

(ert-deftest font-size-beauty-test-refresh-leaves-a-terminal-alone ()
  "On a terminal frame, `font-size-beauty--refresh' does nothing."
  (let (calls)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) nil))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'set-fontset-font)
               (lambda (&rest args) (push (cons 'set-fontset-font args) calls)))
              ((symbol-function 'redisplay)
               (lambda (&rest args) (push (cons 'redisplay args) calls))))
      (font-size-beauty--refresh))
    (should-not calls)))

(ert-deftest font-size-beauty-test-font-at-settles-ns-dirty-once ()
  "On NS, `font-size-beauty--font-at' settles pending invalidation once."
  (let ((font-size-beauty--ns-face-dirty nil)
        calls)
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'redisplay)
               (lambda (&rest args) (push (cons 'redisplay args) calls)))
              ((symbol-function 'face-font)
               (lambda (&rest args) (push (cons 'face-font args) calls) 'ok))
              ((symbol-function 'font-at)
               (lambda (&rest args) (push (cons 'font-at args) calls) 'font))
              ((symbol-function 'clear-composition-cache)
               (lambda () (push '(clear-composition-cache) calls))))
      (font-size-beauty--mark-ns-face-dirty)
      (should font-size-beauty--ns-face-dirty)
      (should (eq 'font (font-size-beauty--font-at "a")))
      (should-not font-size-beauty--ns-face-dirty)
      (should (eq 'font (font-size-beauty--font-at "あ")))
      (should (eq 'font (font-size-beauty--font-at "漢")))
      (should (equal (nreverse calls)
                     '((redisplay t)
                       (face-font default)
                       (font-at 0 nil "a")
                       (face-font default)
                       (font-at 0 nil "あ")
                       (face-font default)
                       (font-at 0 nil "漢"))))
      (setq calls nil)
      (font-size-beauty--clear-composition-cache)
      (should font-size-beauty--ns-face-dirty)
      (font-size-beauty--font-at "a")
      (should (equal (nreverse calls)
                     '((clear-composition-cache)
                       (redisplay t)
                       (face-font default)
                       (font-at 0 nil "a")))))))

(ert-deftest font-size-beauty-test-refresh-clears-ns-dirty-for-font-at ()
  "A `font-size-beauty--font-at' right after `--refresh' does not redisplay again."
  (let ((font-size-beauty--ns-face-dirty nil)
        (redisplays 0))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'set-fontset-font) #'ignore)
              ((symbol-function 'redisplay)
               (lambda (&rest _) (setq redisplays (1+ redisplays))))
              ((symbol-function 'face-font) (lambda (&rest _) 'ok))
              ((symbol-function 'font-at) (lambda (&rest _) 'font)))
      (font-size-beauty--refresh)
      (should (= 1 redisplays))
      (should-not font-size-beauty--ns-face-dirty)
      (font-size-beauty--font-at "a")
      (should (= 1 redisplays)))))

(ert-deftest font-size-beauty-test-settle-ns-faces-is-reentry-safe ()
  "Clearing the dirty flag before `redisplay' prevents recursive redisplay."
  (let ((font-size-beauty--ns-face-dirty t)
        (redisplays 0))
    (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'redisplay)
               (lambda (&rest _)
                 (setq redisplays (1+ redisplays))
                 (when (= redisplays 1)
                   (font-size-beauty--font-at "a"))))
              ((symbol-function 'face-font) (lambda (&rest _) 'ok))
              ((symbol-function 'font-at) (lambda (&rest _) 'font)))
      (font-size-beauty--font-at "a")
      (should (= 1 redisplays))
      (should-not font-size-beauty--ns-face-dirty))))

(ert-deftest font-size-beauty-test-ns-dirty-noop-outside-ns ()
  "NS face-dirty tracking and settling do nothing outside graphical NS frames."
  (dolist (case '((x . t) (w32 . t) (nil . t) (ns . nil)))
    (let ((font-size-beauty--ns-face-dirty nil)
          (redisplays 0))
      (cl-letf (((symbol-function 'window-system) (lambda (&rest _) (car case)))
                ((symbol-function 'display-graphic-p) (lambda (&rest _) (cdr case)))
                ((symbol-function 'redisplay)
                 (lambda (&rest _) (setq redisplays (1+ redisplays)))))
        (font-size-beauty--mark-ns-face-dirty)
        (should-not font-size-beauty--ns-face-dirty)
        (setq font-size-beauty--ns-face-dirty t)
        (font-size-beauty--settle-ns-faces)
        (should (= 0 redisplays))))))

(ert-deftest font-size-beauty-test-set-height-marks-ns-dirty ()
  "Setting frame height marks NS dirty so the next `--font-at' redisplays first."
  (let ((font-size-beauty--ns-face-dirty nil)
        (font-size-beauty-size nil)
        (font-size-beauty-min-physical-size nil)
        calls)
    (cl-letf (((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'font-size-beauty--frame-base-height)
               (lambda (&rest _) 120))
              ((symbol-function 'font-size-beauty--default-pixel-size)
               (lambda () 14))
              ((symbol-function 'set-face-attribute)
               (lambda (&rest _) (push 'set-face-attribute calls)))
              ((symbol-function 'set-frame-parameter) #'ignore)
              ((symbol-function 'redisplay)
               (lambda (&rest _) (push 'redisplay calls)))
              ((symbol-function 'face-font)
               (lambda (&rest _) (push 'face-font calls) 'ok))
              ((symbol-function 'font-at)
               (lambda (&rest _) (push 'font-at calls) 'font)))
      (font-size-beauty--set-height nil)
      (should font-size-beauty--ns-face-dirty)
      (font-size-beauty--font-at "a")
      (should (equal (nreverse calls)
                     '(set-face-attribute redisplay face-font font-at))))))

(ert-deftest font-size-beauty-test-check-fonts-skips-while-applying ()
  "`font-size-beauty--check-fonts' does not inspect fonts during `apply'."
  (let ((font-size-beauty--check-timer 'dummy)
        (signature-calls 0)
        (schedule-calls 0))
    (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (&rest _) t))
              ((symbol-function 'font-size-beauty--signature)
               (lambda () (setq signature-calls (1+ signature-calls)) 'new))
              ((symbol-function 'frame-parameter) (lambda (&rest _) 'old))
              ((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq schedule-calls (1+ schedule-calls)))))
      (let ((font-size-beauty--applying t))
        (font-size-beauty--check-fonts)
        (should-not font-size-beauty--check-timer)
        (should (= 0 signature-calls))
        (should (= 0 schedule-calls)))
      (let ((font-size-beauty--applying nil))
        (font-size-beauty--check-fonts)
        (should (= 1 signature-calls))
        (should (= 1 schedule-calls))))))

(ert-deftest font-size-beauty-test-reapply-all-defers-while-applying ()
  "`font-size-beauty--reapply-all' marks pending instead of reentering `apply'."
  (let ((font-size-beauty--timer nil)
        (font-size-beauty--applying t)
        (font-size-beauty--reapply-pending nil)
        (font-size-beauty--options-changed t)
        (font-size-beauty--run-times nil)
        (applied nil))
    (cl-letf (((symbol-function 'font-size-beauty--frames)
               (lambda () (list (selected-frame))))
              ((symbol-function 'font-size-beauty-apply)
               (lambda (&rest _) (setq applied t))))
      (font-size-beauty--reapply-all)
      (should-not applied)
      (should font-size-beauty--options-changed)
      (should-not font-size-beauty--run-times)
      (should-not font-size-beauty--timer)
      (should font-size-beauty--reapply-pending))))

(ert-deftest font-size-beauty-test-apply-cancels-check-timer-and-marks-dirty ()
  "Entering `font-size-beauty-apply' cancels pending check-timer and marks NS dirty."
  (let ((font-size-beauty--check-timer (run-with-idle-timer 60 nil #'ignore))
        (font-size-beauty--ns-face-dirty nil)
        (font-size-beauty--last-error nil)
        observed-timer
        observed-dirty)
    (unwind-protect
        (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
                   (lambda (&rest _) t))
                  ((symbol-function 'window-system) (lambda (&rest _) 'ns))
                  ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'message) #'ignore)
                  ((symbol-function 'font-size-beauty--check-options)
                   (lambda ()
                     (setq observed-timer font-size-beauty--check-timer
                           observed-dirty (font-size-beauty--ns-face-dirty-p
                                           (selected-frame)))
                     (error "stop-early"))))
          (font-size-beauty-apply (selected-frame) t)
          (should-not observed-timer)
          (should-not font-size-beauty--check-timer)
          (should observed-dirty)
          (should (equal font-size-beauty--last-error "stop-early")))
      (when (timerp font-size-beauty--check-timer)
        (cancel-timer font-size-beauty--check-timer)))))

(ert-deftest font-size-beauty-test-settle-ns-skips-when-inhibited-or-invisible ()
  "When NS cannot redisplay, `--font-at' keeps dirty set and skips `font-at'."
  (dolist (case '((t . t) (nil . nil) (nil . icon)))
    (let ((inhibit-redisplay (car case))
          (font-size-beauty--ns-face-dirty (list (selected-frame)))
          (redisplays 0)
          (font-at-calls 0))
      (cl-letf (((symbol-function 'window-system) (lambda (&rest _) 'ns))
                ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'frame-visible-p)
                 (lambda (&rest _) (cdr case)))
                ((symbol-function 'redisplay)
                 (lambda (&rest _) (setq redisplays (1+ redisplays))))
                ((symbol-function 'face-font) (lambda (&rest _) 'ok))
                ((symbol-function 'font-at)
                 (lambda (&rest _)
                   (setq font-at-calls (1+ font-at-calls))
                   'font)))
        (should-not (font-size-beauty--font-at "a"))
        (should (= 0 redisplays))
        (should (= 0 font-at-calls))
        (should (font-size-beauty--ns-face-dirty-p (selected-frame)))))))

(ert-deftest font-size-beauty-test-ns-dirty-tracks-per-frame-and-keeps-invisible ()
  "Per-frame NS dirty state isolates frames and keeps invisible frames dirty."
  (let ((font-size-beauty--ns-face-dirty nil)
        (current 'f1)
        (redisplays 0))
    (cl-letf (((symbol-function 'selected-frame) (lambda () current))
              ((symbol-function 'frame-list) (lambda () '(f1 f2)))
              ((symbol-function 'frame-live-p) (lambda (f) (memq f '(f1 f2))))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'frame-visible-p)
               (lambda (f) (if (eq f 'f1) t 'icon)))
              ((symbol-function 'redisplay)
               (lambda (&rest _) (setq redisplays (1+ redisplays)))))
      ;; Frame-local dirty on f1 does not mark f2.
      (font-size-beauty--mark-ns-face-dirty 'f1)
      (should (font-size-beauty--ns-face-dirty-p 'f1))
      (should-not (font-size-beauty--ns-face-dirty-p 'f2))
      ;; Global dirty marks both; settling visible f1 leaves invisible f2 dirty.
      (font-size-beauty--mark-ns-face-dirty t)
      (should (font-size-beauty--ns-face-dirty-p 'f1))
      (should (font-size-beauty--ns-face-dirty-p 'f2))
      (should (font-size-beauty--settle-ns-faces))
      (should (= 1 redisplays))
      (should-not (font-size-beauty--ns-face-dirty-p 'f1))
      (should (font-size-beauty--ns-face-dirty-p 'f2)))))

(ert-deftest font-size-beauty-test-settle-ns-restores-focus-and-handles-dead-frame ()
  "`--settle-ns-faces' restores focus if `redisplay' switches it, and bails if deleted."
  ;; Focus switch during redisplay is restored via `select-frame'.
  (let ((font-size-beauty--ns-face-dirty '(f1))
        (current 'f1)
        restored)
    (cl-letf (((symbol-function 'selected-frame) (lambda () current))
              ((symbol-function 'frame-live-p) (lambda (_) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'frame-visible-p) (lambda (_) t))
              ((symbol-function 'redisplay)
               (lambda (&rest _) (setq current 'f2)))
              ((symbol-function 'select-frame)
               (lambda (f &optional norecord)
                 (setq current f restored (list f norecord)))))
      (should (font-size-beauty--settle-ns-faces))
      (should (equal restored '(f1 t)))))
  ;; Frame deleted during redisplay returns nil and skips `font-at'.
  (let ((font-size-beauty--ns-face-dirty '(f1))
        (alive t)
        (font-at-calls 0))
    (cl-letf (((symbol-function 'selected-frame) (lambda () 'f1))
              ((symbol-function 'frame-live-p) (lambda (_) alive))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'frame-visible-p) (lambda (_) t))
              ((symbol-function 'redisplay)
               (lambda (&rest _) (setq alive nil)))
              ((symbol-function 'face-font) (lambda (&rest _) 'ok))
              ((symbol-function 'font-at)
               (lambda (&rest _) (setq font-at-calls (1+ font-at-calls)) 'font)))
      (should-not (font-size-beauty--font-at "a"))
      (should (= 0 font-at-calls)))))

(ert-deftest font-size-beauty-test-apply-blocks-reentry-and-flushes-pending ()
  "Reentrant `apply' and external triggers during `apply' flush once on exit."
  (let ((font-size-beauty--reapply-pending nil)
        (font-size-beauty--last-error nil)
        (check-calls 0)
        (schedule-calls 0))
    (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'x))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'message) #'ignore)
              ((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq schedule-calls (1+ schedule-calls))))
              ((symbol-function 'font-size-beauty--check-options)
               (lambda ()
                 (setq check-calls (1+ check-calls))
                 ;; Reentrant `apply' and external trigger during outer `apply'.
                 (font-size-beauty-apply (selected-frame) t)
                 (font-size-beauty--monitors-changed)
                 (should font-size-beauty--reapply-pending)
                 (should (= 0 schedule-calls))
                 (error "stop-early"))))
      (font-size-beauty-apply (selected-frame) t)
      (should (= 1 check-calls))
      (should-not font-size-beauty--reapply-pending)
      (should (= 1 schedule-calls))))
  ;; External triggers during `--applying' record pending without losing options.
  (let ((font-size-beauty--applying t)
        (font-size-beauty--reapply-pending nil)
        (font-size-beauty--options-changed nil)
        (schedule-calls 0))
    (cl-letf (((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq schedule-calls (1+ schedule-calls)))))
      (font-size-beauty--option-changed 'font-size-beauty-size 16 'set nil)
      (should font-size-beauty--options-changed)
      (should font-size-beauty--reapply-pending)
      (should (= 0 schedule-calls)))))

(ert-deftest font-size-beauty-test-apply-defers-invisible-or-inhibited-ns-frame ()
  "Invisible NS frames wait for visibility; `inhibit-redisplay' schedules a retry."
  (let ((pending-param nil)
        (visible 'icon)
        (schedule-calls 0)
        (body-calls 0))
    (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'frame-visible-p) (lambda (&rest _) visible))
              ((symbol-function 'frame-parameter)
               (lambda (_f param)
                 (when (eq param 'font-size-beauty-pending-visible)
                   pending-param)))
              ((symbol-function 'set-frame-parameter)
               (lambda (_f param val)
                 (when (eq param 'font-size-beauty-pending-visible)
                   (setq pending-param val))))
              ((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq schedule-calls (1+ schedule-calls))))
              ((symbol-function 'font-size-beauty--check-options)
               (lambda () (setq body-calls (1+ body-calls)))))
      ;; Invisible NS frame sets pending parameter and does not spin a timer.
      (font-size-beauty-apply (selected-frame) t)
      (should pending-param)
      (should (= 0 body-calls))
      (should (= 0 schedule-calls))
      ;; Becoming visible fires `font-size-beauty--frame-state-changed'.
      (setq visible t)
      (font-size-beauty--frame-state-changed (selected-frame))
      (should-not pending-param)
      (should (= 1 schedule-calls))
      ;; Visible NS frame with `inhibit-redisplay' schedules a retry.
      (let ((inhibit-redisplay t))
        (font-size-beauty-apply (selected-frame) t)
        (should (= 0 body-calls))
        (should (= 2 schedule-calls))))))

(ert-deftest font-size-beauty-test-apply-detects-mid-apply-monitor-change ()
  "A monitor move during `font-size-beauty-apply' keeps start key and retries."
  (let ((keys (list 'mon1 'mon2))
        (recorded-key nil)
        (schedule-calls 0))
    (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'x))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'font-size-beauty--monitor-key)
               (lambda (&rest _) (pop keys)))
              ((symbol-function 'font-size-beauty--check-options) #'ignore)
              ((symbol-function 'font-size-beauty--apply-fonts) (lambda () nil))
              ((symbol-function 'font-size-beauty--set-height) (lambda (_) 100))
              ((symbol-function 'font-size-beauty--font-at) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--font-family) (lambda (_) "F"))
              ((symbol-function 'font-size-beauty--refresh) #'ignore)
              ((symbol-function 'font-size-beauty--targets) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--rescale) (lambda (_ _) nil))
              ((symbol-function 'font-size-beauty--main-family) (lambda () nil))
              ((symbol-function 'font-size-beauty--uninstall-width-table) #'ignore)
              ((symbol-function 'font-size-beauty--set-pad-targets) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--signature) (lambda () nil))
              ((symbol-function 'font-size-beauty--default-pixel-size) (lambda () 14))
              ((symbol-function 'font-size-beauty--own-ratios) (lambda () nil))
              ((symbol-function 'font-size-beauty--weight-lost-p) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--trace-weight) #'ignore)
              ((symbol-function 'set-frame-parameter)
               (lambda (_f param val)
                 (when (eq param 'font-size-beauty-monitor-key)
                   (setq recorded-key val))))
              ((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq schedule-calls (1+ schedule-calls)))))
      (font-size-beauty-apply (selected-frame) t)
      (should (eq recorded-key 'mon1))
      (should (= 1 schedule-calls)))))

(ert-deftest font-size-beauty-test-check-fonts-skips-unsettled-ns-frame ()
  "`font-size-beauty--check-fonts' skips when NS cannot redisplay."
  (let ((signature-calls 0)
        (schedule-calls 0))
    (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'ns))
              ((symbol-function 'frame-visible-p) (lambda (&rest _) 'icon))
              ((symbol-function 'font-size-beauty--signature)
               (lambda () (setq signature-calls (1+ signature-calls)) 'new))
              ((symbol-function 'frame-parameter) (lambda (&rest _) 'old))
              ((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq schedule-calls (1+ schedule-calls)))))
      (font-size-beauty--check-fonts)
      (should (= 0 signature-calls))
      (should (= 0 schedule-calls)))))

(ert-deftest font-size-beauty-test-diag-settles-ns-before-probing ()
  "`font-size-beauty-diag' forces one redisplay on visible NS frames first."
  (require 'font-size-beauty-diag)
  (dolist (case '((ns nil t 1) (ns t t 0) (ns nil icon 0) (x nil t 0)))
    (pcase-let ((`(,ws ,inhibit-redisplay ,visible ,expected) case)
                (redisplays 0))
      (cl-letf (((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                ((symbol-function 'window-system) (lambda (&rest _) ws))
                ((symbol-function 'frame-visible-p) (lambda (&rest _) visible))
                ((symbol-function 'redisplay)
                 (lambda (&rest _) (setq redisplays (1+ redisplays))))
                ((symbol-function 'font-size-beauty-diag--insert)
                 (lambda (&rest _) (throw 'diag-stop nil))))
        (catch 'diag-stop
          (font-size-beauty-diag)))
      (should (= expected redisplays)))))

(ert-deftest font-size-beauty-test-timings-cap-and-copy ()
  "Timing history keeps at most `font-size-beauty--max-timings' entries."
  (let ((font-size-beauty--timings nil)
        (font-size-beauty--startup-timeline nil)
        (font-size-beauty--startup-phase nil))
    (dotimes (i 25)
      (font-size-beauty--record-timing (+ 100.0 i) (+ 100.01 i)
                                       (list :check-options 1.0)
                                       'manual nil))
    (should (= font-size-beauty--max-timings
               (length (font-size-beauty-timings))))
    (should (= 124.0 (plist-get (font-size-beauty-last-timing) :started-at)))
    (should (< (abs (- 10.0 (plist-get (font-size-beauty-last-timing) :total-ms)))
               0.01))
    (should (equal (font-size-beauty-last-timing)
                   (car (font-size-beauty-timings))))
    ;; Mutating the returned list does not alter internal storage.
    (let ((copy (font-size-beauty-timings)))
      (setcar copy :mutated)
      (should-not (eq :mutated (car (font-size-beauty-timings)))))
    ;; Small injected cap is respected.
    (let ((font-size-beauty--max-timings 3)
          (font-size-beauty--timings nil))
      (dotimes (i 5)
        (font-size-beauty--record-timing (+ 1.0 i) (+ 1.05 i) nil 'manual nil))
      (should (= 3 (length (font-size-beauty-timings))))
      (should (= 5.0 (plist-get (font-size-beauty-last-timing) :started-at))))))

(ert-deftest font-size-beauty-test-timings-records-steps-and-error ()
  "`font-size-beauty-apply' records all steps on success and partial steps on error."
  (let ((font-size-beauty--timings nil)
        (font-size-beauty--startup-timeline nil)
        (font-size-beauty--startup-phase nil)
        (font-size-beauty--last-error nil)
        (fail-height nil))
    (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
               (lambda (&rest _) t))
              ((symbol-function 'window-system) (lambda (&rest _) 'x))
              ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
              ((symbol-function 'font-size-beauty--monitor-key) (lambda (_) 'm))
              ((symbol-function 'font-size-beauty--check-options) #'ignore)
              ((symbol-function 'font-size-beauty--apply-fonts) (lambda () nil))
              ((symbol-function 'font-size-beauty--set-height)
               (lambda (_) (if fail-height (error "boom") 100)))
              ((symbol-function 'font-size-beauty--font-at) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--font-family) (lambda (_) "F"))
              ((symbol-function 'font-size-beauty--refresh) #'ignore)
              ((symbol-function 'font-size-beauty--targets) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--rescale) (lambda (_ _) nil))
              ((symbol-function 'font-size-beauty--main-family) (lambda () nil))
              ((symbol-function 'font-size-beauty--uninstall-width-table) #'ignore)
              ((symbol-function 'font-size-beauty--set-pad-targets) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--signature) (lambda () nil))
              ((symbol-function 'font-size-beauty--default-pixel-size) (lambda () 14))
              ((symbol-function 'font-size-beauty--own-ratios) (lambda () nil))
              ((symbol-function 'font-size-beauty--weight-lost-p) (lambda (_) nil))
              ((symbol-function 'font-size-beauty--trace-weight) #'ignore)
              ((symbol-function 'set-frame-parameter) #'ignore)
              ((symbol-function 'message) #'ignore))
      ;; Successful run records all 7 step keys.
      (font-size-beauty-apply (selected-frame) t)
      (let* ((rec (font-size-beauty-last-timing))
             (steps (plist-get rec :steps)))
        (should (numberp (plist-get rec :started-at)))
        (should (>= (plist-get rec :total-ms) 0.0))
        (should (eq 'manual (plist-get rec :reason)))
        (should-not (plist-get rec :error))
        (dolist (key '(:check-options :apply-fonts :set-height :take-over
                       :rescale :wide-symbols :pad-targets))
          (should (numberp (plist-get steps key)))
          (should (>= (plist-get steps key) 0.0))))
      ;; Failing run still records cleanly with :error and completed steps only.
      (setq fail-height t)
      (font-size-beauty-apply (selected-frame) t)
      (let* ((rec (font-size-beauty-last-timing))
             (steps (plist-get rec :steps)))
        (should (equal "boom" (plist-get rec :error)))
        (should (numberp (plist-get steps :check-options)))
        (should (numberp (plist-get steps :apply-fonts)))
        (should-not (plist-member steps :set-height))
        (should-not (plist-member steps :rescale))))))

(ert-deftest font-size-beauty-test-timings-reasons ()
  "Each trigger path records the expected `:reason' symbol."
  (let ((font-size-beauty--timings nil)
        (font-size-beauty--scheduled-reason nil)
        (font-size-beauty--pending-reason nil)
        (font-size-beauty--timer nil)
        (font-size-beauty--options-changed nil)
        (font-size-beauty--run-times nil)
        (font-size-beauty-mode t)
        (observed nil))
    (unwind-protect
        (cl-letf (((symbol-function 'font-size-beauty--frames)
                   (lambda () (list (selected-frame))))
                  ((symbol-function 'font-size-beauty-apply)
                   (lambda (&rest _)
                     (push font-size-beauty--current-reason observed))))
          (font-size-beauty--after-startup)
          (should (eq 'startup font-size-beauty--scheduled-reason))
          ;; Stray theme change while startup is queued keeps `startup'.
          (font-size-beauty--theme-changed)
          (should (eq 'startup font-size-beauty--scheduled-reason))
          (font-size-beauty--reapply-all)
          (font-size-beauty--option-changed 'font-size-beauty-size 15 'set nil)
          (font-size-beauty--reapply-all)
          (font-size-beauty--monitors-changed)
          (font-size-beauty--reapply-all)
          (font-size-beauty--theme-changed)
          (font-size-beauty--reapply-all)
          (should (equal (nreverse observed)
                         '(startup option monitor theme))))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer))))
  ;; `new-frame' vs `manual' resolution.
  (let ((after-make-frame-functions '(font-size-beauty-apply))
        (font-size-beauty--current-reason nil))
    (cl-letf (((symbol-function 'frame-parameter) (lambda (&rest _) nil)))
      (should (eq 'new-frame
                  (font-size-beauty--resolve-reason 'f1 'f1 nil)))
      (should (eq 'manual
                  (font-size-beauty--resolve-reason nil 'f1 nil)))
      (should (eq 'manual
                  (font-size-beauty--resolve-reason 'f1 'f1 t))))
    (cl-letf (((symbol-function 'frame-parameter) (lambda (&rest _) '(sig))))
      (should (eq 'manual
                  (font-size-beauty--resolve-reason 'f1 'f1 nil)))))
  ;; Retry reason is passed when weight-lost triggers a retry.
  (let ((font-size-beauty--timings nil)
        (font-size-beauty--scheduled-reason nil)
        (font-size-beauty--timer nil))
    (unwind-protect
        (cl-letf (((symbol-function 'font-size-beauty--adjusted-frame-p)
                   (lambda (&rest _) t))
                  ((symbol-function 'window-system) (lambda (&rest _) 'x))
                  ((symbol-function 'display-graphic-p) (lambda (&rest _) t))
                  ((symbol-function 'font-size-beauty--monitor-key) (lambda (_) 'm))
                  ((symbol-function 'font-size-beauty--check-options) #'ignore)
                  ((symbol-function 'font-size-beauty--apply-fonts) (lambda () nil))
                  ((symbol-function 'font-size-beauty--set-height) (lambda (_) 100))
                  ((symbol-function 'font-size-beauty--font-at) (lambda (_) nil))
                  ((symbol-function 'font-size-beauty--font-family) (lambda (_) "F"))
                  ((symbol-function 'font-size-beauty--refresh) #'ignore)
                  ((symbol-function 'font-size-beauty--targets) (lambda (_) nil))
                  ((symbol-function 'font-size-beauty--rescale) (lambda (_ _) nil))
                  ((symbol-function 'font-size-beauty--main-family) (lambda () nil))
                  ((symbol-function 'font-size-beauty--uninstall-width-table) #'ignore)
                  ((symbol-function 'font-size-beauty--set-pad-targets) (lambda (_) nil))
                  ((symbol-function 'font-size-beauty--signature) (lambda () nil))
                  ((symbol-function 'font-size-beauty--default-pixel-size) (lambda () 14))
                  ((symbol-function 'font-size-beauty--own-ratios) (lambda () nil))
                  ((symbol-function 'font-size-beauty--weight-lost-p) (lambda (_) t))
                  ((symbol-function 'font-size-beauty--trace-weight) #'ignore)
                  ((symbol-function 'set-frame-parameter) #'ignore))
          (font-size-beauty-apply (selected-frame) t)
          (should (eq 'retry font-size-beauty--scheduled-reason)))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer)))))

(ert-deftest font-size-beauty-test-startup-timeline-and-applied-p ()
  "Startup timeline tracks enable, schedule, first apply, retries, and errors."
  (let ((after-init-time nil)
        (window-setup-hook nil)
        (font-size-beauty--timings nil)
        (font-size-beauty--startup-timeline nil)
        (font-size-beauty--startup-phase nil)
        (font-size-beauty--timer nil))
    (unwind-protect
        (progn
          (font-size-beauty-mode 1)
          (should (numberp (plist-get (font-size-beauty-startup-timeline)
                                      :enabled-at)))
          (should-not (plist-get (font-size-beauty-startup-timeline)
                                 :scheduled-at))
          (should-not (font-size-beauty-startup-applied-p))
          (font-size-beauty--after-startup)
          (should (numberp (plist-get (font-size-beauty-startup-timeline)
                                      :scheduled-at)))
          (should-not (font-size-beauty-startup-applied-p))
          ;; First startup apply with a follow-up retry.
          (font-size-beauty--record-timing 10.0 10.2 nil 'startup nil t)
          (should (font-size-beauty-startup-applied-p))
          (should (= 10.0 (plist-get (font-size-beauty-startup-timeline)
                                     :first-start-at)))
          (should (= 10.2 (plist-get (font-size-beauty-startup-timeline)
                                     :first-end-at)))
          (should (= 1 (plist-get (font-size-beauty-startup-timeline)
                                  :startup-runs)))
          ;; Chained retry increments :startup-runs.
          (font-size-beauty--record-timing 10.5 10.6 nil 'retry nil nil)
          (should (= 2 (plist-get (font-size-beauty-startup-timeline)
                                  :startup-runs)))
          ;; Later unrelated manual apply does not change :startup-runs.
          (font-size-beauty--record-timing 20.0 20.1 nil 'manual nil nil)
          (should (= 2 (plist-get (font-size-beauty-startup-timeline)
                                  :startup-runs)))
          (should (= 10.0 (plist-get (font-size-beauty-startup-timeline)
                                     :first-start-at))))
      (when (timerp font-size-beauty--timer)
        (cancel-timer font-size-beauty--timer))
      (when font-size-beauty-mode
        (font-size-beauty-mode -1)))
    ;; Disabling resets startup state.
    (should-not (font-size-beauty-startup-applied-p))
    (should-not (font-size-beauty-startup-timeline)))
  ;; Error on first apply still marks startup-applied-p true.
  (let ((font-size-beauty--timings nil)
        (font-size-beauty--startup-timeline (list :enabled-at 1.0 :startup-runs 0))
        (font-size-beauty--startup-phase t))
    (font-size-beauty--record-timing 2.0 2.1 nil 'startup "boom" nil)
    (should (font-size-beauty-startup-applied-p))
    (should (equal "boom" (plist-get (font-size-beauty-last-timing) :error)))))

(ert-deftest font-size-beauty-test-diag-emit-timings-and-standalone ()
  "`font-size-beauty-diag' prints timings and works without `font-size-beauty.el'."
  (require 'font-size-beauty-diag)
  (let ((font-size-beauty--startup-timeline
         (list :enabled-at 100.0 :scheduled-at 100.05
               :first-start-at 100.35 :first-end-at 100.45 :startup-runs 2))
        (font-size-beauty--timings
         (list (list :started-at 100.50 :total-ms 12.5
                     :steps (list :check-options 0.1 :apply-fonts 2.0)
                     :reason 'retry :error "boom")
               (list :started-at 100.35 :total-ms 100.0
                     :steps (list :check-options 0.2 :set-height 30.0)
                     :reason 'startup :error nil))))
    (with-temp-buffer
      (font-size-beauty-diag--emit-timings)
      (let ((out (buffer-string)))
        (should (string-match-p "== 11\\. Apply timings ==" out))
        (should (string-match-p "startup applied: yes  startup runs: 2" out))
        (should (string-match-p "schedule->first-start (idle wait): 300\\.0 ms" out))
        (should (string-match-p "first-apply duration: 100\\.0 ms" out))
        (should (string-match-p "recent applies (2, newest first):" out))
        (should (string-match-p "reason=startup" out))
        (should (string-match-p "status=ok" out))
        (should (string-match-p "status=ERROR: boom" out))
        (should (string-match-p "steps (ms): check-options=0\\.2 set-height=30\\.0" out)))))
  ;; Standalone Emacs without loading `font-size-beauty.el' must succeed cleanly.
  (let* ((dir (file-name-directory (locate-library "font-size-beauty-diag")))
         (emacs (expand-file-name invocation-name invocation-directory))
         (out (with-temp-buffer
                (should (= 0 (call-process
                              emacs nil t nil
                              "-Q" "--batch" "-L" dir
                              "-l" "font-size-beauty-diag"
                              "--eval"
                              (concat "(with-temp-buffer "
                                      "(font-size-beauty-diag--emit-timings) "
                                      "(princ (buffer-string)))"))))
                (buffer-string))))
    (should (string-match-p "== 11\\. Apply timings ==" out))
    (should (string-match-p "startup timeline: (none)" out))
    (should (string-match-p "recent applies: (none)" out))))

(ert-deftest font-size-beauty-test-sorted-difference ()
  "Difference of two sorted integer lists keeps only elements unique to A."
  (should (equal '(1 3 5)
                 (font-size-beauty--sorted-difference '(1 2 3 4 5) '(2 4))))
  (should (equal '(1 2 3)
                 (font-size-beauty--sorted-difference '(1 2 3) nil)))
  (should-not (font-size-beauty--sorted-difference nil '(1 2)))
  (should-not (font-size-beauty--sorted-difference '(2 4) '(1 2 3 4 5)))
  (should (equal '(1 5)
                 (font-size-beauty--sorted-difference '(1 3 5) '(0 2 3 4 6)))))

(ert-deftest font-size-beauty-test-weight-equal-normalizes-normal ()
  "`normal' and `regular' compare as equal weights."
  (should (font-size-beauty--weight-equal-p 'normal 'regular))
  (should (font-size-beauty--weight-equal-p 'regular 'normal))
  (should (font-size-beauty--weight-equal-p 'bold 'bold))
  (should-not (font-size-beauty--weight-equal-p 'bold 'regular))
  (should-not (font-size-beauty--weight-equal-p 'normal 'light)))

(ert-deftest font-size-beauty-test-clear-own-ratios-preserves-order ()
  "Removing own ratios preserves the order of foreign entries."
  (let ((face-font-rescale-alist '(("a" . 1.1) ("own1" . 1.2)
                                   ("b" . 1.3) ("own2" . 1.4) ("c" . 1.5)))
        (font-size-beauty--rescale-keys '("own1" "own2")))
    (font-size-beauty--clear-own-ratios)
    (should (equal face-font-rescale-alist
                   '(("a" . 1.1) ("b" . 1.3) ("c" . 1.5))))
    (should-not font-size-beauty--rescale-keys)))

(ert-deftest font-size-beauty-test-set-pixel-size-clamps-lower-bound ()
  "An overshoot below 10 still tries height 10 before stopping."
  (let ((tried nil))
    (cl-letf (((symbol-function 'face-attribute) (lambda (&rest _) 100))
              ((symbol-function 'set-face-attribute)
               (lambda (_face _frame _attr h) (push h tried)))
              ((symbol-function 'font-size-beauty--default-pixel-size)
               (let ((first t))
                 (lambda ()
                   (if first (progn (setq first nil) 100)
                     ;; Height 10 gives 5 px; higher heights give 50 px.
                     (if (= (car tried) 10) 5 50)))))
              ((symbol-function 'frame-parameter) (lambda (&rest _) nil))
              ((symbol-function 'set-frame-parameter) #'ignore))
      (should (= 10 (font-size-beauty--set-pixel-size nil 5)))
      (should (memq 10 tried)))))

(ert-deftest font-size-beauty-test-nil-and-empty-guards ()
  "Nil font info, nil default pixel size, and empty glyphs do not signal."
  (cl-letf (((symbol-function 'face-font) (lambda (&rest _) "dummy"))
            ((symbol-function 'font-info) (lambda (&rest _) nil)))
    (should-not (font-size-beauty--default-pixel-size)))
  (cl-letf (((symbol-function 'font-size-beauty--font-at)
             (lambda (&rest _) 'fake-font))
            ((symbol-function 'font-get-glyphs) (lambda (&rest _) []))
            ((symbol-function 'font-get) (lambda (&rest _) 'fake))
            ((symbol-function 'string-pixel-width) (lambda (&rest _) 8)))
    (let ((font-size-beauty--emoji-adjust nil))
      (should-not (font-size-beauty--adjust-emoji "😀")))))

(ert-deftest font-size-beauty-test-compose-pad-keeps-narrow-vs-symbol ()
  "A narrow symbol keeps its variation-selector composition, but single returns nil."
  (let* ((font-size-beauty--pad-targets '((("F" . 16) . 16)))
         (font-size-beauty--pad-paused nil)
         ;; Header [FONT C0 C1], one glyph of width 8 (<= cell 8).
         (vs-gstring (vector (vector 'font ?★ #xfe00)
                             (vector 0 1 ?★ 1 8 0 8 8 0 nil)))
         ;; Header [FONT C0], single narrow symbol of width 8 (<= cell 8).
         (single-gstring (vector (vector 'font ?★)
                                 (vector 0 0 ?★ 1 8 0 8 8 0 nil))))
    (cl-letf (((symbol-function 'font-get)
               (lambda (_f prop) (if (eq prop :family) "F" 16)))
              ((symbol-function 'compose-gstring-for-variation-glyph)
               (lambda (gs _dir) gs))
              ((symbol-function 'font-size-beauty--single-glyph)
               (lambda (gs _font) gs)))
      (should (eq vs-gstring
                  (font-size-beauty--compose-pad vs-gstring 'L2R nil t)))
      (should-not (font-size-beauty--compose-pad single-gstring 'L2R nil t)))))

(ert-deftest font-size-beauty-test-gui-diag-survives-errors ()
  "The diagnostics print what they can when a function of Emacs fails."
  (require 'font-size-beauty-diag)
  (font-size-beauty-tests--with-gui
    (cl-flet ((text ()
                (save-window-excursion
                  (font-size-beauty-diag)
                  (with-current-buffer "*font-size-beauty-diag*"
                    (buffer-string)))))
      (unwind-protect
          (progn
            (dolist (function '(font-info list-fonts
                                display-monitor-attributes-list
                                frame-monitor-attributes))
              (cl-letf (((symbol-function function)
                         (lambda (&rest _) (error "Injected"))))
                (let ((text (text)))
                  (should (string-search "== 12. Row widths" text))
                  (should-not (string-search "STOPPED" text)))))
            ;; An error at another place still shows the earlier sections.
            (cl-letf (((symbol-function 'font-family-list)
                       (lambda (&rest _) (error "Injected"))))
              (let ((text (text)))
                (should (string-search "== 2. Monitors" text))
                (should (string-search "STOPPED by an error: (error \"Injected\")"
                                       text)))))
        (when (get-buffer "*font-size-beauty-diag*")
          (kill-buffer "*font-size-beauty-diag*"))))))

(ert-deftest font-size-beauty-test-gui-diag-hides-the-home ()
  "The report, which is meant to be shared, does not name the home."
  (require 'font-size-beauty-diag)
  (font-size-beauty-tests--with-gui
    (let ((user-init-file (expand-file-name "~/.emacs.d/init.el")))
      (unwind-protect
          (save-window-excursion
            (font-size-beauty-diag)
            (with-current-buffer "*font-size-beauty-diag*"
              (goto-char (point-min))
              (should (search-forward "user-init-file: ~/.emacs.d/init.el"
                                      nil t))))
        (when (get-buffer "*font-size-beauty-diag*")
          (kill-buffer "*font-size-beauty-diag*"))))))

(ert-deftest font-size-beauty-test-diag-reports-a-failed-startup ()
  "A first adjustment that failed is not reported as applied."
  (require 'font-size-beauty-diag)
  (dolist (case '((nil . "startup applied: yes")
                  ("boom" . "startup applied: failed")))
    (let ((font-size-beauty--startup-timeline
           '(:enabled-at 1.0 :first-start-at 2.0 :first-end-at 3.0))
          (font-size-beauty--timings
           (list '(:started-at 5.0 :total-ms 1.0 :reason theme)
                 (list :started-at 2.0 :total-ms 1.0 :reason 'startup
                       :error (car case)))))
      (with-temp-buffer
        (font-size-beauty-diag--emit-timings)
        (should (string-search (cdr case) (buffer-string)))))))

(ert-deftest font-size-beauty-test-idle-delay-change-keeps-cache ()
  "Changing `font-size-beauty-idle-delay' does not invalidate the cache."
  (let ((font-size-beauty--options-changed nil)
        (scheduled nil))
    (cl-letf (((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq scheduled t))))
      (font-size-beauty--option-changed 'font-size-beauty-idle-delay 0.5 'set nil)
      (should-not font-size-beauty--options-changed)
      (should-not scheduled)
      (font-size-beauty--option-changed 'font-size-beauty-size 16 'set nil)
      (should font-size-beauty--options-changed)
      (should scheduled))))

(defun font-size-beauty-tests--count-in-library (library regexp)
  "Return the number of matches of REGEXP in the source of LIBRARY."
  (with-temp-buffer
    (insert-file-contents (locate-library library))
    (goto-char (point-min))
    (let ((count 0))
      (while (re-search-forward regexp nil t)
        (setq count (1+ count)))
      count)))

(ert-deftest font-size-beauty-test-startup-delay-and-option-changes ()
  "`font-size-beauty-startup-delay' controls startup idle wait and option hooks."
  (let ((font-size-beauty-idle-delay 0.4))
    (let ((font-size-beauty-startup-delay 0.0))
      (should (= 0.0 (font-size-beauty--startup-delay))))
    (let ((font-size-beauty-startup-delay 0.15))
      (should (= 0.15 (font-size-beauty--startup-delay))))
    (let ((font-size-beauty-startup-delay nil))
      (should (= 0.4 (font-size-beauty--startup-delay))))
    (let ((font-size-beauty-startup-delay -0.5))
      (should (= 0.4 (font-size-beauty--startup-delay))))
    (let ((font-size-beauty-startup-delay "bad"))
      (should (= 0.4 (font-size-beauty--startup-delay)))))
  ;; `--schedule' uses startup delay for `'startup' unless burst-slowed.
  (let ((font-size-beauty-idle-delay 0.3)
        (font-size-beauty-startup-delay 0.0)
        (font-size-beauty--timer nil)
        (font-size-beauty--applying nil)
        (font-size-beauty--run-times nil)
        (font-size-beauty--slowed nil)
        (font-size-beauty--scheduled-reason nil)
        delays)
    (cl-letf (((symbol-function 'run-with-idle-timer)
               (lambda (secs _rep _fn &rest _) (push secs delays) 'fake-timer))
              ((symbol-function 'timerp) (lambda (_) nil)))
      (font-size-beauty--schedule-with-reason 'startup)
      (should (= 0.0 (car delays)))
      ;; Non-startup reason uses normal `--delay'.
      (setq font-size-beauty--scheduled-reason nil)
      (font-size-beauty--schedule-with-reason 'option)
      (should (= 0.3 (car delays)))
      ;; Burst-slowed startup falls back to `--delay' (burst seconds).
      (setq font-size-beauty--scheduled-reason nil
            font-size-beauty--slowed t
            font-size-beauty--run-times
            (make-list font-size-beauty--burst-runs (float-time)))
      (font-size-beauty--schedule-with-reason 'startup)
      (should (>= (car delays) font-size-beauty--burst-seconds))))
  ;; Changing startup-delay or cache-file does not invalidate cache or reschedule.
  (let ((font-size-beauty--options-changed nil)
        (font-size-beauty--cache-loaded-file "/tmp/old.eld")
        (font-size-beauty--cache-dirty nil)
        (scheduled nil))
    (cl-letf (((symbol-function 'font-size-beauty--schedule)
               (lambda (&rest _) (setq scheduled t))))
      (font-size-beauty--option-changed
       'font-size-beauty-startup-delay 0.1 'set nil)
      (should-not font-size-beauty--options-changed)
      (should-not scheduled)
      (should (equal "/tmp/old.eld" font-size-beauty--cache-loaded-file))
      (font-size-beauty--option-changed
       'font-size-beauty-cache-file "/tmp/new.eld" 'set nil)
      (should-not font-size-beauty--options-changed)
      (should-not scheduled)
      (should-not font-size-beauty--cache-loaded-file)
      ;; The new file gets what this session measured.
      (should font-size-beauty--cache-dirty)))
  ;; Option validation in `--check-options'.
  (let ((font-size-beauty-startup-delay nil)
        (font-size-beauty-cache-file nil))
    (font-size-beauty--check-options))
  (let ((font-size-beauty-startup-delay 0.0)
        (font-size-beauty-cache-file "/tmp/fsb-test-cache.eld"))
    (font-size-beauty--check-options))
  (let ((font-size-beauty-startup-delay -0.1))
    (should-error (font-size-beauty--check-options) :type 'user-error))
  (let ((font-size-beauty-startup-delay "0.1"))
    (should-error (font-size-beauty--check-options) :type 'user-error))
  (let ((font-size-beauty-cache-file ""))
    (should-error (font-size-beauty--check-options) :type 'user-error))
  (let ((font-size-beauty-cache-file 123))
    (should-error (font-size-beauty--check-options) :type 'user-error)))

(ert-deftest font-size-beauty-test-cache-entry-types ()
  "An entry of the cache file with a value of the wrong type is ignored."
  (dolist (entry '(((height "M" regular 16 nil) . 120)
                   ((ratio "M" "JP" "あ" regular) . 1.2)
                   ((fit "JP" "あ" 16 8 nil regular) . 1)
                   ((pad "JP" "あ" 16 8 regular) . 1.0)
                   ((symbols "M" "JP" nil nil) . (("JP" nil 9733) ("X" 1.5)))
                   ((width-ranges k) . nil)
                   ((width-ranges k) . ((#x2580 . #x259f)))))
    (should (font-size-beauty--cache-entry-p entry)))
  (dolist (entry '(nil x (height . 1) ((unknown) . 1)
                   ((height) . 1.5) ((height) . -1)
                   ((ratio) . "x") ((fit) . nil) ((pad) . 0) ((fit) . -1)
                   ((fit) . 10)
                   ((symbols) . nil) ((symbols) . ("JP"))
                   ((symbols) . ((JP nil 9733))) ((symbols) . (("JP" "x")))
                   ((symbols) . (("JP" nil "x"))) ((symbols) . (("JP" . 1)))
                   ((symbols) . (("JP") . 1))
                   ((width-ranges) . 1) ((width-ranges) . (1))
                   ((width-ranges) . (("a" . 1))) ((width-ranges) . ((1 . "a")))
                   ((width-ranges) . ((1 . 2) . 3))))
    (should-not (font-size-beauty--cache-entry-p entry))))

(defmacro font-size-beauty-tests--with-cache-file (file &rest body)
  "Run BODY with an empty cache that is saved in FILE, a new file."
  (declare (indent 1))
  `(let* ((directory (make-temp-file "fsb-cache-test-" t))
          (,file (expand-file-name "cache.eld" directory))
          (font-size-beauty-cache-file ,file)
          (font-size-beauty--cache (make-hash-table :test #'equal))
          (font-size-beauty--cache-loaded-file nil)
          (font-size-beauty--cache-dirty nil)
          (font-size-beauty--remeasured nil))
     (unwind-protect
         (progn ,@body)
       (delete-directory directory t))))

(defun font-size-beauty-tests--next-session ()
  "Forget what a new Emacs does not know; the cache file stays."
  (clrhash font-size-beauty--cache)
  (setq font-size-beauty--cache-loaded-file nil
        font-size-beauty--remeasured nil))

(ert-deftest font-size-beauty-test-disk-cache-keeps-the-newest ()
  "A full cache file drops the oldest entries, in later sessions too."
  (font-size-beauty-tests--with-cache-file file
    (let ((font-size-beauty--max-disk-cache-entries 3))
      (dotimes (i 5)
        (font-size-beauty--cache-put (list 'ratio i) 1.0))
      (dolist (expected '((2 3 4) (3 4 5)))
        (font-size-beauty--save-disk-cache)
        (font-size-beauty-tests--next-session)
        (font-size-beauty--load-disk-cache)
        (let (found)
          (maphash (lambda (key _) (push (cadr key) found))
                   font-size-beauty--cache)
          (should (equal expected (nreverse found))))
        (font-size-beauty--cache-put (list 'ratio 5) 1.0)))))

(ert-deftest font-size-beauty-test-gui-stale-ratio-measured-again ()
  "A ratio of the cache file that gives no two cells is measured again."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-cache-file file
      (unwind-protect
          (cl-flet ((ratios (kinds)
                      (let (ratios)
                        (maphash (lambda (key ratio)
                                   (when (memq (car key) kinds)
                                     (push (cons key ratio) ratios)))
                                 font-size-beauty--cache)
                        ratios)))
            (font-size-beauty-apply nil t)
            (should (= 1.0 (font-size-beauty-tests--ratio "あ")))
            (let ((good (ratios '(ratio fit))))
              (should good)
              ;; Another version of the fonts had other widths.
              (dolist (entry good)
                (font-size-beauty--cache-put (car entry) (* 0.8 (cdr entry))))
              (font-size-beauty--save-disk-cache)
              (font-size-beauty-tests--next-session)
              (font-size-beauty-apply nil t)
              (should (= 1.0 (font-size-beauty-tests--ratio "あ")))
              (should (cl-subsetp good (ratios '(ratio fit)) :test #'equal)))
            ;; A font that has no better ratio is measured only once more.
            (let ((font-size-beauty-cell-tolerance -1)
                  (count (length (ratios '(fit))))
                  (measured 0))
              (cl-letf* ((put (symbol-function 'font-size-beauty--cache-put))
                         ((symbol-function 'font-size-beauty--cache-put)
                          (lambda (key value)
                            (when (eq (car key) 'fit)
                              (setq measured (1+ measured)))
                            (funcall put key value))))
                (cl-letf (((symbol-function 'font-size-beauty--check-options)
                           #'ignore))
                  ;; What this run itself measured is not measured twice.
                  (font-size-beauty-tests--next-session)
                  (font-size-beauty--delete-disk-cache)
                  (font-size-beauty-apply nil t)
                  (should (= measured count))
                  (font-size-beauty-apply nil t)
                  (should (= measured (* 2 count)))
                  (font-size-beauty-apply nil t)
                  (should (= measured (* 2 count)))))))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-cached-ratio-under-pad ()
  "`pad' takes a fitted ratio only for a font that it does not widen."
  (let* ((font-size-beauty--cache (make-hash-table :test #'equal))
         (font-size-beauty-cjk-fit 'pad)
         (target '("JP" nil "あ" nil))
         (cached (lambda ()
                   (font-size-beauty--cached-ratio "Mono" target 16 10))))
    (font-size-beauty--cache-put
     (font-size-beauty--fit-key "JP" "あ" 16 10 nil) 1.25)
    ;; Without an estimate it is not known which way the font is fitted.
    (should-not (funcall cached))
    (dolist (case '((1.25 nil) (1.0 nil) (0.9 1.25) (2.0 1.25)))
      (font-size-beauty--cache-put
       (font-size-beauty--estimate-key "Mono" target) (nth 0 case))
      (should (equal (nth 1 case) (funcall cached))))
    (let ((font-size-beauty-cjk-fit 'rescale))
      (should (equal 1.25 (funcall cached))))
    (font-size-beauty--cache-put
     (font-size-beauty--estimate-key "Mono" target) 1.25)
    (font-size-beauty--cache-put
     (font-size-beauty--pad-key target 16 10) 1.0)
    (should (equal 1.0 (funcall cached)))))

(ert-deftest font-size-beauty-test-gui-pad-after-a-rescale-session ()
  "`pad' does not take the ratios that a `rescale' session saved."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--with-cache-file file
      (let ((sizes nil))
        (unwind-protect
            (dolist (font-size-beauty-cjk-fit '(rescale pad pad rescale))
              (font-size-beauty-tests--next-session)
              (font-size-beauty-apply nil t)
              (push (font-get (font-size-beauty--font-at "あ") :size) sizes))
          (font-size-beauty--disable))
        (setq sizes (nreverse sizes))
        (let ((base (font-size-beauty--default-pixel-size)))
          (should (equal (cdr sizes) (list base base (car sizes))))
          (should (> (car sizes) base)))))))

(ert-deftest font-size-beauty-test-gui-fallback-installed-later ()
  "A fallback family installed after the first session is used."
  (font-size-beauty-tests--with-gui
    (skip-unless (find-font (font-spec :family font-size-beauty-tests--symbols)))
    (font-size-beauty-tests--with-cache-file file
      (let ((font-size-beauty-wide-width t)
            (font-size-beauty-symbol-fallback-families
             `(,font-size-beauty-tests--symbols))
            (find (symbol-function 'find-font)))
        (unwind-protect
            (progn
              (cl-letf (((symbol-function 'find-font)
                         (lambda (spec &optional frame)
                           (unless (equal
                                    font-size-beauty-tests--symbols
                                    (format "%s" (font-get spec :family)))
                             (funcall find spec frame)))))
                (font-size-beauty-apply nil t)
                (should-not (plist-get font-size-beauty-last-result
                                       :fallbacks)))
              (font-size-beauty-tests--next-session)
              (font-size-beauty-apply nil t)
              (should (assoc font-size-beauty-tests--symbols
                             (plist-get font-size-beauty-last-result
                                        :fallbacks))))
          (font-size-beauty--disable))))))

(ert-deftest font-size-beauty-test-disk-cache-roundtrip-and-validation ()
  "Persistent cache round-trips valid entries and rejects stale or corrupt files."
  (let* ((tmp-dir (make-temp-file "fsb-cache-test-" t))
         (cache-file (expand-file-name "sub/cache.eld" tmp-dir)))
    (unwind-protect
        (let ((font-size-beauty-cache-file cache-file)
              (font-size-beauty--cache (make-hash-table :test #'equal))
              (font-size-beauty--cache-loaded-file nil)
              (font-size-beauty--cache-dirty nil))
          ;; Non-persistent key does not mark dirty.
          (font-size-beauty--cache-put '(width-table k) 'table)
          (font-size-beauty--cache-put '(wide-chars nil) '(65))
          (should-not font-size-beauty--cache-dirty)
          (font-size-beauty--save-disk-cache)
          (should-not (file-exists-p cache-file))
          ;; Persistent keys mark dirty and persist to disk.
          (font-size-beauty--cache-put '(height "Mono" regular 16 nil) 120)
          (font-size-beauty--cache-put '(ratio "Mono" "JP" "あ" regular) 1.2)
          (font-size-beauty--cache-put '(fit "JP" "あ" 16 8 regular nil) 1.25)
          (font-size-beauty--cache-put '(pad "JP" "あ" 16 8 regular) 1.0)
          (font-size-beauty--cache-put '(symbols "Mono" "JP" nil nil) '(("JP" nil 9733)))
          (font-size-beauty--cache-put '(width-ranges k) '((#x2580 . #x259f)))
          (should font-size-beauty--cache-dirty)
          ;; Writing the same value again after clearing dirty stays clean.
          (setq font-size-beauty--cache-dirty nil)
          (font-size-beauty--cache-put '(height "Mono" regular 16 nil) 120)
          (should-not font-size-beauty--cache-dirty)
          ;; Changing a persistent value marks dirty and writes disk file.
          (font-size-beauty--cache-put '(height "Mono" regular 16 nil) 125)
          (should font-size-beauty--cache-dirty)
          (font-size-beauty--save-disk-cache)
          (should-not font-size-beauty--cache-dirty)
          (should (file-exists-p cache-file))
          ;; Inspect raw disk file to ensure non-persistent keys were not written.
          (let* ((raw (with-temp-buffer
                        (insert-file-contents cache-file)
                        (goto-char (point-min))
                        (read (current-buffer))))
                 (raw-keys (mapcar #'car (plist-get raw :entries))))
            (should-not (cl-some (lambda (k) (eq (car-safe k) 'width-table))
                                 raw-keys))
            (should-not (cl-some (lambda (k) (eq (car-safe k) 'wide-chars))
                                 raw-keys))
            (should (= 6 (length raw-keys))))
          ;; Reload into a fresh hash table (keeping pre-existing in-memory key).
          (clrhash font-size-beauty--cache)
          (puthash '(height "Mono" regular 16 nil) 999 font-size-beauty--cache)
          (setq font-size-beauty--cache-loaded-file nil)
          (font-size-beauty--load-disk-cache)
          (should (equal cache-file font-size-beauty--cache-loaded-file))
          (should (= 999 (gethash '(height "Mono" regular 16 nil)
                                  font-size-beauty--cache)))
          (should (= 1.2 (gethash '(ratio "Mono" "JP" "あ" regular)
                                  font-size-beauty--cache)))
          (should (equal '((#x2580 . #x259f))
                         (gethash '(width-ranges k) font-size-beauty--cache)))
          ;; Non-persistent keys were not persisted.
          (should-not (gethash '(width-table k) font-size-beauty--cache))
          (should-not (gethash '(wide-chars nil) font-size-beauty--cache))
          ;; Second load with same `--cache-loaded-file' is a no-op.
          (clrhash font-size-beauty--cache)
          (font-size-beauty--load-disk-cache)
          (should (= 0 (hash-table-count font-size-beauty--cache)))
          ;; Schema/environment mismatches and corrupt files are ignored safely.
          (dolist (bad-payload
                   (list
                    (list :version 999 :emacs emacs-version
                          :system system-type :window-system (window-system)
                          :entries '(((height a) . 100)))
                    (list :version font-size-beauty--cache-version
                          :emacs "0.0-other" :system system-type
                          :window-system (window-system)
                          :entries '(((height a) . 100)))
                    (list :version font-size-beauty--cache-version
                          :emacs emacs-version :system 'other-os
                          :window-system (window-system)
                          :entries '(((height a) . 100)))
                    (list :version font-size-beauty--cache-version
                          :emacs emacs-version :system system-type
                          :window-system 'other-ws
                          :entries '(((height a) . 100)))
                    (list :version font-size-beauty--cache-version
                          :emacs emacs-version :system system-type
                          :window-system (window-system)
                          :entries '(((unknown-prefix a) . 100)))))
            (with-temp-file cache-file
              (prin1 bad-payload (current-buffer)))
            (clrhash font-size-beauty--cache)
            (setq font-size-beauty--cache-loaded-file nil)
            (font-size-beauty--load-disk-cache)
            (should (= 0 (hash-table-count font-size-beauty--cache))))
          (with-temp-file cache-file
            (insert "((unterminated"))
          (clrhash font-size-beauty--cache)
          (setq font-size-beauty--cache-loaded-file nil)
          (font-size-beauty--load-disk-cache)
          (should (= 0 (hash-table-count font-size-beauty--cache)))
          ;; Delete removes the file and resets flags.
          (setq font-size-beauty--cache-dirty t)
          (font-size-beauty--delete-disk-cache)
          (should-not (file-exists-p cache-file))
          (should-not font-size-beauty--cache-loaded-file)
          (should-not font-size-beauty--cache-dirty))
      (when (file-directory-p tmp-dir)
        (delete-directory tmp-dir t)))))

(ert-deftest font-size-beauty-test-set-pixel-size-uses-disk-height-seed ()
  "`--set-pixel-size' seeds from persistent cache and updates on drift."
  (let* ((font-size-beauty--cache (make-hash-table :test #'equal))
         (font-size-beauty--cache-dirty nil)
         (mon-key '((0 0 1920 1080) (527 296)))
         (disk-key (list 'height "Mono" 'regular 16 mon-key))
         (tried nil))
    ;; Case 1: disk cache hit matches target on first try (1 step).
    (puthash disk-key 120 font-size-beauty--cache)
    (cl-letf (((symbol-function 'face-attribute)
               (lambda (_face attr &rest _)
                 (pcase attr (:family "Mono") (:weight 'regular) (:height 100))))
              ((symbol-function 'frame-monitor-attributes)
               (lambda (&rest _) '((geometry 0 0 1920 1080) (mm-size 527 296))))
              ((symbol-function 'set-face-attribute)
               (lambda (_face _frame _attr h) (push h tried)))
              ((symbol-function 'font-size-beauty--default-pixel-size)
               (lambda () (if (equal (car tried) 120) 16 12)))
              ((symbol-function 'frame-parameter) (lambda (&rest _) nil))
              ((symbol-function 'set-frame-parameter) #'ignore))
      (should (= 120 (font-size-beauty--set-pixel-size nil 16)))
      (should (equal '(120) tried))
      (should-not font-size-beauty--cache-dirty))
    ;; Case 2: stale disk seed drifts -> searches to 135 and updates cache.
    (setq tried nil)
    (cl-letf (((symbol-function 'face-attribute)
               (lambda (_face attr &rest _)
                 (pcase attr (:family "Mono") (:weight 'regular) (:height 100))))
              ((symbol-function 'frame-monitor-attributes)
               (lambda (&rest _) '((geometry 0 0 1920 1080) (mm-size 527 296))))
              ((symbol-function 'set-face-attribute)
               (lambda (_face _frame _attr h) (push h tried)))
              ((symbol-function 'font-size-beauty--default-pixel-size)
               (lambda ()
                 (let ((h (or (car tried) 100)))
                   (round (* h 0.1185)))))
              ((symbol-function 'frame-parameter) (lambda (&rest _) nil))
              ((symbol-function 'set-frame-parameter) #'ignore))
      (let ((res (font-size-beauty--set-pixel-size nil 16)))
        (should (= 120 (car (last tried))))
        (should (= res (gethash disk-key font-size-beauty--cache)))
        (should (= 16 (round (* res 0.1185))))
        (should font-size-beauty--cache-dirty)))))

(ert-deftest font-size-beauty-test-symbol-plan-skips-scan-without-fallbacks ()
  "`--symbol-plan' skips fontset scanning when no usable fallback exists."
  (let ((chars '(?★ ?○ ?■))
        (scanned nil))
    (cl-letf (((symbol-function 'font-size-beauty--assign)
               (lambda (&rest _) (setq scanned t)))
              ((symbol-function 'font-size-beauty--refresh)
               (lambda (&rest _) (setq scanned t)))
              ((symbol-function 'font-size-beauty--drawn-with)
               (lambda (&rest _) (setq scanned t) nil))
              ((symbol-function 'find-font)
               (lambda (spec)
                 (let ((fam (and (listp spec) (plist-get spec :family))))
                   (member fam '("MainJP" "InstalledFallback")))))
              ((symbol-function 'font-spec)
               (lambda (&rest args) args)))
      ;; Nil fallbacks -> fast path, zero scan calls.
      (let ((font-size-beauty-symbol-fallback-families nil))
        (should (equal '(("MainJP" nil ?★ ?○ ?■))
                       (font-size-beauty--symbol-plan "MainJP" chars)))
        (should-not scanned))
      ;; Only missing or equal-to-main fallbacks -> fast path, zero scan calls.
      (let ((font-size-beauty-symbol-fallback-families '("MainJP" "MissingFont")))
        (should (equal '(("MainJP" nil ?★ ?○ ?■))
                       (font-size-beauty--symbol-plan "MainJP" chars)))
        (should-not scanned))
      ;; Installed non-main fallback -> batches main via `font-get-glyphs'
      ;; and scans only `missing' chars for the fallback family.
      (let ((font-size-beauty-symbol-fallback-families '("InstalledFallback"))
            (drawn-calls nil)
            (glyph-calls 0))
        (cl-letf (((symbol-function 'font-size-beauty--width)
                   (lambda (&rest _) 80))
                  ((symbol-function 'font-size-beauty--main-probe-font)
                   (lambda (_) 'fake-main-font))
                  ((symbol-function 'font-get-glyphs)
                   (lambda (_font _from _to _str)
                     (setq glyph-calls (1+ glyph-calls))
                     ;; ?★ and ?○ covered by main; ?■ missing from main.
                     (vector [0 0 ?★ 1 16 0 16 12 4 nil]
                             [0 0 ?○ 2 16 0 16 12 4 nil]
                             nil)))
                  ((symbol-function 'font-size-beauty--drawn-with)
                   (lambda (fam cs)
                     (push (cons fam cs) drawn-calls)
                     (if (equal fam "InstalledFallback") cs nil))))
          (let ((plan (font-size-beauty--symbol-plan "MainJP" chars)))
            (should (= 1 glyph-calls))
            (should (equal '(("InstalledFallback" ?■)) drawn-calls))
            (should (equal "MainJP" (caar plan)))
            (should (equal '(?★ ?○) (cddr (car plan))))
            (should (equal "InstalledFallback" (car (cadr plan))))
            (should (equal '(?■) (cddr (cadr plan)))))))
      ;; When `font-get-glyphs' is unavailable, falls back to `--drawn-with' main.
      (let ((font-size-beauty-symbol-fallback-families '("InstalledFallback"))
            (drawn-fams nil))
        (cl-letf (((symbol-function 'font-size-beauty--width)
                   (lambda (&rest _) 80))
                  ((symbol-function 'font-size-beauty--main-probe-font)
                   (lambda (_) nil))
                  ((symbol-function 'font-size-beauty--drawn-with)
                   (lambda (fam _cs) (push fam drawn-fams) nil)))
          (font-size-beauty--symbol-plan "MainJP" chars)
          (should (member "MainJP" drawn-fams)))))))

(ert-deftest font-size-beauty-test-measure-wide-ranges-and-table ()
  "`--measure-wide-ranges' batches via `font-get-glyphs' and falls back per char."
  (let ((plan '(("MainJP" nil ?★ ?☆ ?○ ?■)))
        (chars '(?★ ?☆ ?○ ?■))
        (glyph-calls 0)
        (spw-chars nil))
    (cl-letf (((symbol-function 'font-size-beauty--font-at)
               (lambda (_s) 'fake-main-font))
              ((symbol-function 'font-size-beauty--font-family)
               (lambda (f) (when (eq f 'fake-main-font) "MainJP")))
              ((symbol-function 'font-get-glyphs)
               (lambda (_font _from _to str)
                 (setq glyph-calls (1+ glyph-calls))
                 (should (= 4 (length str)))
                 ;; ?★ width 16 (>= 12 -> wide)
                 ;; ?☆ width 12 (= 1.5*8 -> wide)
                 ;; ?○ width 11 (< 12 -> narrow)
                 ;; ?■ nil -> falls back to string-pixel-width
                 (vector [0 0 ?★ 1 16 0 16 12 4 nil]
                         [0 0 ?☆ 2 12 0 12 12 4 nil]
                         [0 0 ?○ 3 11 0 11 12 4 nil]
                         nil)))
              ((symbol-function 'string-pixel-width)
               (lambda (s)
                 (push (aref s 0) spw-chars)
                 (if (eq (aref s 0) ?■) 16 8))))
      ;; Test with integer cell = 8 (must use float division, not integer!).
      (let* ((ranges (font-size-beauty--measure-wide-ranges plan chars 8))
             (table (font-size-beauty--ranges-to-width-table chars ranges)))
        (should (= 1 glyph-calls))
        (should (equal '(?■) spw-chars))
        (should (equal (font-size-beauty--ranges '(?★ ?☆ ?■)) ranges))
        (should (= 2 (aref table ?★)))
        (should (= 2 (aref table ?☆)))
        (should (= 1 (aref table ?○)))
        (should (= 2 (aref table ?■)))
        (should-not (aref table ?a)))))
  ;; When `font-get-glyphs' fails/returns nil, all chars fall back cleanly.
  (let ((plan '(("MainJP" nil ?★ ?○)))
        (chars '(?★ ?○))
        (spw-count 0))
    (cl-letf (((symbol-function 'font-size-beauty--font-at)
               (lambda (_s) 'fake-main-font))
              ((symbol-function 'font-size-beauty--font-family)
               (lambda (_) "MainJP"))
              ((symbol-function 'font-get-glyphs) (lambda (&rest _) nil))
              ((symbol-function 'string-pixel-width)
               (lambda (s)
                 (setq spw-count (1+ spw-count))
                 (if (eq (aref s 0) ?★) 16 8))))
      (should (equal '((?★ . ?★))
                     (font-size-beauty--measure-wide-ranges plan chars 8.0)))
      (should (= 2 spw-count)))))

(ert-deftest font-size-beauty-test-all-font-at-calls-use-the-helper ()
  "Only the helper of each library may call `font-at' itself.
The diagnostics have their own helper, because they run without the
main library, and must not use the one of the main library.  Likewise,
all `clear-composition-cache' calls in the main library go through
`font-size-beauty--clear-composition-cache'."
  (should (= 1 (font-size-beauty-tests--count-in-library
                "font-size-beauty.el" "(font-at ")))
  (should (= 1 (font-size-beauty-tests--count-in-library
                "font-size-beauty-diag.el" "(font-at ")))
  (should (= 0 (font-size-beauty-tests--count-in-library
                "font-size-beauty-diag.el" "(font-size-beauty--font-at ")))
  (should (= 1 (font-size-beauty-tests--count-in-library
                "font-size-beauty.el" "(clear-composition-cache)"))))

(ert-deftest font-size-beauty-test-gui-font-at-after-the-faces-were-freed ()
  "`font-at' with a string must not end Emacs without the default face.
With more than 10 fonts open, `clear-face-cache' frees the realized
faces of every frame.  Without the guard of the helper, Emacs ends with
a segmentation fault here (Emacs 29.3 and 31.1), which fails the run."
  (font-size-beauty-tests--with-gui
    (let ((fonts nil)
          (new (make-frame)))
      (unwind-protect
          (progn
            ;; Emacs frees the faces above 10 open fonts; far more keeps the
            ;; test meaningful if the limit grows.
            (dotimes (i 30)
              (push (open-font (find-font (font-spec
                                           :family font-size-beauty-tests--mono))
                               (+ 6 i))
                    fonts))
            (with-selected-frame new
              (clear-face-cache t)
              (should (font-size-beauty--font-at "a"))))
        (delete-frame new)
        (setq fonts nil)))))

(ert-deftest font-size-beauty-test-gui-diag-runs-without-the-main-helper ()
  "The diagnostics must work without the main library, as `emacs -Q' does."
  (font-size-beauty-tests--with-gui
    (require 'font-size-beauty-diag)
    (unwind-protect
        (cl-letf (((symbol-function 'font-size-beauty--font-at)
                   (lambda (&rest _) (error "main helper used"))))
          (font-size-beauty-diag)
          (with-current-buffer "*font-size-beauty-diag*"
            (goto-char (point-min))
            (should-not (search-forward "main helper used" nil t))
            (goto-char (point-min))
            (should (re-search-forward "drawn font of ASCII: " nil t))))
      (when (get-buffer "*font-size-beauty-diag*")
        (kill-buffer "*font-size-beauty-diag*")))))

;;; Other languages

(defmacro font-size-beauty-tests--with-languages (&rest body)
  "Run BODY with the `japanese' role, then restore the language and fonts."
  (declare (indent 0))
  `(font-size-beauty-tests--with-gui
     (let ((font-size-beauty-size 18)
           (font-size-beauty-fonts '((japanese
                                      ,font-size-beauty-tests--japanese)))
           (language current-language-environment)
           (letters '(#x80 . #x4ff)))
       (unwind-protect
           (progn
             ;; Another test can have set the letters before.
             (dolist (fontset '(nil t))
               (set-fontset-font fontset letters
                                 (font-spec
                                  :family ,font-size-beauty-tests--mono)))
             (set-language-environment "English")
             ,@body)
         (set-language-environment language)
         (font-size-beauty--disable)
         (dolist (fontset '(nil t))
           (set-fontset-font fontset letters
                             (font-spec
                              :family ,font-size-beauty-tests--mono)))))))

(defun font-size-beauty-tests--columns-match-p (string)
  "Return non-nil if STRING is drawn as wide as its columns say."
  (= (string-pixel-width string)
     (* (string-width string) (string-pixel-width "a"))))

(ert-deftest font-size-beauty-test-gui-japanese-leaves-narrow-letters ()
  "The `japanese' role does not widen letters that are one column wide."
  (font-size-beauty-tests--with-languages
    (dolist (font-size-beauty-cjk-fit '(rescale pad))
      (font-size-beauty-apply nil t)
      (should-not font-size-beauty--last-error)
      (dolist (string '("Русский" "Ελληνικά" "×§±" "Tiếng Việt" "日本語"))
        (ert-info (string :prefix "Text: ")
          (should (font-size-beauty-tests--columns-match-p string))))
      ;; The symbols that the default font lacks stay with the role.
      (should (font-size-beauty--draws-p font-size-beauty-tests--japanese
                                         '(?※ ?あ ?亜))))))

(ert-deftest font-size-beauty-test-gui-letters-follow-the-language ()
  "The role gets the letters when the language makes them two columns."
  (font-size-beauty-tests--with-languages
    (let (targets)
      (cl-flet ((adjust ()
                  (setq targets
                        (mapcar #'car
                                (font-size-beauty-tests--counting-fontsets
                                  (font-size-beauty-apply nil t)))))
                (set-p (char)
                  (cl-some (lambda (target)
                             (and (consp target)
                                  (<= (car target) char (cdr target))))
                           targets)))
        (adjust)
        (should (memq 'kana targets))
        (should (set-p ?※))
        (dolist (char '(?Ж ?Ω ?×))
          (should-not (set-p char)))
        ;; Nothing is set again while nothing changes.
        (should-not (adjust))
        (set-language-environment "Japanese")
        (adjust)
        (dolist (char '(?※ ?Ж ?Ω ?×))
          (should (set-p char)))
        ;; Whether the accented letters get the role follows their width,
        ;; which is a single column in Emacs 29 and two from Emacs 30.
        (should (eq (= 2 (char-width ?é)) (and (set-p ?é) t)))
        (should-not (adjust))
        (font-size-beauty--disable)
        (should-not font-size-beauty--applied-letters)))))

(ert-deftest font-size-beauty-test-gui-wide-width-widens-the-letters ()
  "With `font-size-beauty-wide-width' the letters are two cells wide."
  (font-size-beauty-tests--with-languages
    (let ((font-size-beauty-wide-width t))
      (font-size-beauty-apply nil t)
      (dolist (string '("Русский" "Ελλην" "×§±"))
        (should (= (* 2 (length string)) (string-width string)))
        (should (font-size-beauty-tests--columns-match-p string))))))

(ert-deftest font-size-beauty-test-gui-wide-width-off-gives-letters-back ()
  "Without `font-size-beauty-wide-width' the letters are one cell again."
  (font-size-beauty-tests--with-languages
    (cl-flet ((adjust (wide size)
                (let ((font-size-beauty-wide-width wide)
                      (font-size-beauty-size size))
                  (font-size-beauty-apply nil t)
                  (should-not font-size-beauty--last-error)
                  (dolist (string '("Русский" "Ελλην" "×§±" "Ђорђе" "日本"))
                    (ert-info (string :prefix "Text: ")
                      (should (font-size-beauty-tests--columns-match-p
                               string))))
                  (should (font-size-beauty--draws-p
                           font-size-beauty-tests--japanese '(?※ ?あ ?亜))))))
      (adjust nil 18)
      (adjust t 18)
      (let ((font-size-beauty-cjk-fit 'pad))
        (adjust nil 18))
      (adjust t 18)
      (adjust nil 18)
      ;; Emacs keeps the fontset of each size: the one of 18 has the
      ;; symbols again when the option is off.
      (adjust t 18)
      (adjust t 20)
      (adjust nil 20)
      (adjust nil 18)
      ;; Nothing is set again while nothing changes.
      (let ((font-size-beauty-size 18))
        (should-not (font-size-beauty-tests--counting-fontsets
                      (font-size-beauty-apply nil t))))
      ;; The symbols follow the default fontset.
      (set-fontset-font t ?※ (font-spec :family font-size-beauty-tests--mono2))
      (when-let ((mono2 (find-font (font-spec
                                    :family font-size-beauty-tests--mono2)))
                 ((font-has-char-p mono2 ?※)))
        (should (font-size-beauty--draws-p font-size-beauty-tests--mono2
                                           '(?※)))))))

(ert-deftest font-size-beauty-test-gui-letters-come-back-from-japanese ()
  "The letters get their font back when the language makes them narrow."
  (skip-unless (find-font (font-spec :family font-size-beauty-tests--mono2)))
  (font-size-beauty-tests--with-languages
    ;; A font that the user has set for a script.
    (set-fontset-font t 'greek
                      (font-spec :family font-size-beauty-tests--mono2)
                      nil 'prepend)
    (dolist (language '("English" "Japanese" "English" "Japanese" "English"))
      (set-language-environment language)
      (font-size-beauty-apply nil t)
      (should-not font-size-beauty--last-error))
    (should (font-size-beauty-tests--columns-match-p "Русский"))
    (should (font-size-beauty--draws-p font-size-beauty-tests--mono '(?Ж ?×)))
    (should (font-size-beauty--draws-p font-size-beauty-tests--mono2
                                       '(?Ω ?λ)))
    (should-not font-size-beauty--given-letters)))

(ert-deftest font-size-beauty-test-narrow-letters ()
  "The letters that are left out follow the width of the characters."
  (let ((font-size-beauty--cache (make-hash-table :test #'equal))
        (font-size-beauty-wide-width nil))
    (cl-flet ((left-out-p (char)
                (cl-some (lambda (range) (<= (car range) char (cdr range)))
                         (font-size-beauty--narrow-letters))))
      (cl-letf (((symbol-function 'char-width)
                 (lambda (char) (if (eql char ?Ω) 2 1))))
        (dolist (char '(?Ж ?λ ?× ?é))
          (should (left-out-p char)))
        ;; Two columns, a symbol, and ASCII.
        (dolist (char '(?Ω ?※ ?─ ?a))
          (should-not (left-out-p char))))
      ;; The table of `font-size-beauty-wide-width' does not count, but
      ;; the one of the language environment below it does.
      (let* ((language (copy-sequence char-width-table))
             (char-width-table (make-char-table nil))
             (font-size-beauty--width-table char-width-table))
        (aset language ?Ж 1)
        (aset language ?Ω 2)
        (set-char-table-parent char-width-table language)
        (dolist (char '(?Ж ?Ω))
          (aset char-width-table char 2))
        (should (left-out-p ?Ж))
        (should-not (left-out-p ?Ω))
        (should (= 2 (char-width ?Ж)))))
    (let ((others (font-size-beauty--japanese-other-chars)))
      (should (memq ?※ others))
      ;; The script targets cover these.
      (dolist (char '(?亜 ?あ ?、))
        (should-not (memq char others)))
      (should (<= (apply #'max others) #x10ffff)))))

(defun font-size-beauty-tests--check-weights (role family string)
  "Check the weights of STRING in ROLE with FAMILY, also the font of ASCII.
The language environment must not matter."
  (let ((font-size-beauty-size 18)
        (font-size-beauty-fonts `((ascii ,family) (,role ,family)))
        (language current-language-environment))
    (cl-flet ((adjust () (font-size-beauty-apply nil t)
                (should-not font-size-beauty--last-error))
              (weights (text)
                (delete-dups
                 (mapcar (lambda (char)
                           (font-get (font-size-beauty--font-at (string char))
                                     :weight))
                         text))))
      (unwind-protect
          (dolist (environment '("English" "Japanese" "Korean" "English"))
            (set-language-environment environment)
            (pcase-dolist (`(,weight ,ascii ,other)
                           `((((,role . bold)) regular bold)
                             ;; The weight of ASCII does not reach the role.
                             (((ascii . bold)) bold regular)
                             (((ascii . bold) (,role . bold)) bold bold)
                             (nil regular regular)))
              (ert-info ((format "%s %S" environment weight) :prefix "Case: ")
                (let ((font-size-beauty-weight weight))
                  (adjust)
                  (should (equal (list ascii) (weights "a")))
                  (should (equal (list other) (weights string)))
                  ;; Nothing is set again while nothing changes.
                  (should-not (font-size-beauty-tests--counting-fontsets
                                (adjust)))))))
        (set-language-environment language)
        (let ((font-size-beauty-weight nil))
          (adjust))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-weight-of-a-script-of-the-ascii-font ()
  "The weight of a script holds when its font is also the one of ASCII."
  (font-size-beauty-tests--with-gui
    (font-size-beauty-tests--check-weights
     'greek font-size-beauty-tests--mono "αΩ")))

(ert-deftest font-size-beauty-test-gui-weight-of-japanese-of-the-ascii-font ()
  "The weight of `japanese' holds when its font is also the one of ASCII."
  (let ((family (font-size-beauty-tests--family "Noto Sans Mono CJK JP"
                                                "Yu Gothic")))
    (skip-unless (find-font (font-spec :family family :weight 'bold)))
    (font-size-beauty-tests--with-gui
      (font-size-beauty-tests--check-weights 'japanese family "あ亜"))))

(ert-deftest font-size-beauty-test-gui-weight-with-wide-symbols ()
  "The wide symbols, kana among them, have the weight of `japanese'."
  (let ((family (font-size-beauty-tests--family "Noto Sans CJK JP"
                                                "Yu Gothic")))
    (skip-unless (find-font (font-spec :family family :weight 'bold)))
    (font-size-beauty-tests--with-gui
      (let ((font-size-beauty-size 18)
            (font-size-beauty-wide-width t)
            (font-size-beauty-fonts `((japanese ,family)))
            (font-size-beauty-weight '((japanese . bold))))
        (unwind-protect
            (dotimes (_ 2)
              (font-size-beauty-apply nil t)
              (dolist (string '("あ" "亜" "○"))
                (should (eq 'bold (font-get (font-size-beauty--font-at string)
                                            :weight)))))
          (font-size-beauty--disable))))))

(ert-deftest font-size-beauty-test-gui-weight-over-an-entry-of-the-frame ()
  "An entry of the frame with another weight does not hide the new weight."
  (font-size-beauty-tests--with-gui
    (let* ((family font-size-beauty-tests--mono)
           (font-size-beauty-size 18)
           (font-size-beauty-fonts `((ascii ,family) (greek ,family)))
           (weight-of-alpha
            (lambda ()
              (font-get (font-size-beauty--font-at "α") :weight))))
      (unwind-protect
          (let ((font-size-beauty-weight nil))
            (font-size-beauty-apply nil t)
            (set-fontset-font nil 'greek
                              (font-spec :family family :weight 'regular))
            (clear-face-cache t)
            (should (eq 'regular (funcall weight-of-alpha)))
            (setq font-size-beauty-weight '((greek . bold)))
            (font-size-beauty-apply nil t)
            (should (eq 'bold (funcall weight-of-alpha))))
        (let ((font-size-beauty-weight nil))
          (font-size-beauty-apply nil t))
        (font-size-beauty--disable)))))

(ert-deftest font-size-beauty-test-gui-weight-not-for-other-symbol-fonts ()
  "Only the font of `japanese' gives symbols the weight of `japanese'."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty--applied-fonts '((japanese . "Another Font")))
          (font-size-beauty-weight '((japanese . bold))))
      (unwind-protect
          (progn
            (font-size-beauty--assign font-size-beauty-tests--mono '(?α))
            (font-size-beauty--refresh)
            (should (eq 'regular (font-get (font-size-beauty--font-at "α")
                                           :weight))))
        (font-size-beauty--unassign)))))

(ert-deftest font-size-beauty-test-gui-weight-of-a-character-without-a-font ()
  "A character that no font can draw is no reason to set fonts again."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-weight '((greek . bold))))
      (cl-letf (((symbol-function 'font-size-beauty--font-at) #'ignore))
        (should-not (font-size-beauty-tests--counting-fontsets
                      (font-size-beauty--take-over-weight
                       'greek font-size-beauty-tests--mono '(?α)
                       '((?α . ?α)))))))))

(ert-deftest font-size-beauty-test-gui-near-weight-is-not-set-again ()
  "A system that finds a font of a near weight is not asked over and over."
  (font-size-beauty-tests--with-gui
    (let* ((family font-size-beauty-tests--japanese)
           (regular (find-font (font-spec :family family)))
           (font-size-beauty-weight '((japanese . semi-bold))))
      ;; Windows does so; the font has only a regular weight.
      (cl-letf (((symbol-function 'find-font) (lambda (&rest _) regular)))
        (should (eq 'semi-bold
                    (font-size-beauty--spec-weight 'japanese family)))
        (should-not (font-size-beauty-tests--counting-fontsets
                      (font-size-beauty--take-over-weight
                       'japanese family '(?あ) '((#x3040 . #x309f)))))))))

(ert-deftest font-size-beauty-test-gui-font-chosen-anew-is-fitted ()
  "The font that Emacs chooses at the first refresh is the one to fit.
Emacs does so for a character without an entry in the fontset.  Which
fonts are installed decides if it happens, so it is imitated here."
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-probe-strings '("あ"))
          (font-at (symbol-function 'font-size-beauty--font-at))
          (refresh (symbol-function 'font-size-beauty--refresh))
          (refreshed nil))
      (cl-letf (((symbol-function 'font-size-beauty--refresh)
                 (lambda () (setq refreshed t) (funcall refresh)))
                ((symbol-function 'font-size-beauty--font-at)
                 (lambda (string)
                   (funcall font-at (if (and (not refreshed)
                                             (equal string "あ"))
                                        "😀"
                                      string)))))
        ;; Measure first, then take the ratios from the cache.
        (dotimes (_ 2)
          (setq refreshed nil)
          (font-size-beauty-apply nil t)
          (should-not font-size-beauty--last-error)
          (should (member font-size-beauty-tests--japanese
                          (plist-get font-size-beauty-last-result :targets)))
          (should (= 1.0 (font-size-beauty-tests--ratio "あ"))))))))

(ert-deftest font-size-beauty-test-gui-error-of-every-probe-string ()
  "A font that fits one probe string but not another is reported."
  (skip-unless (find-font (font-spec :family "Noto Sans CJK JP")))
  (font-size-beauty-tests--with-gui
    (let ((font-size-beauty-size 18)
          (font-size-beauty-probe-strings '("あ" "한" "中"))
          (font-size-beauty-fonts '((japanese "Noto Sans CJK JP")
                                    (hangul "Noto Sans CJK JP"))))
      (unwind-protect
          (cl-flet ((off ()
                      (font-size-beauty--clear-own-ratios)
                      (font-size-beauty-apply nil t)
                      (cdr (assoc "Noto Sans CJK JP"
                                  (plist-get font-size-beauty-last-result
                                             :errors)))))
            ;; Hangul has 0.92 em, kana and han have 1 em.
            (should (< (off) -0.05))
            (should (= 1.0 (font-size-beauty-tests--ratio "あ")))
            (should (= (off) (1- (font-size-beauty-tests--ratio "한"))))
            ;; `pad' widens each glyph.
            (let ((font-size-beauty-cjk-fit 'pad))
              (should (= 0 (off)))
              (should (= 1.0 (font-size-beauty-tests--ratio "한")))))
        (font-size-beauty--disable)))))

;;; Fonts and languages of Windows 11 (graphical frame)

;; The fonts are those that every Windows 11 has, not the optional ones:
;; https://learn.microsoft.com/typography/fonts/windows_11_font_list
;; The page of each font there lists its scripts ("Script Tags").

(defun font-size-beauty-tests--check-font (role text family cells language)
  "Check TEXT with FAMILY in ROLE, next to Japanese and emoji.
Each character of TEXT must be CELLS cells wide.  If CELLS is nil, the
font is proportional: both ways to fit must leave TEXT as it is.
LANGUAGE is the language environment."
  (let (;; The fontset of a frame is kept for each font and size, with what
        ;; the earlier tests set in it.  No other test uses this size.
        (font-size-beauty-size 17)
        (font-size-beauty-probe-strings
         (append '("あ" "😀") (and (eql cells 2) (list (substring text 0 1)))))
        (font-size-beauty-fonts
         `((,role ,family)
           ,@(unless (eq role 'japanese)
               `((japanese ,font-size-beauty-tests--japanese)))
           (emoji ,font-size-beauty-tests--emoji)))
        (chars (string-to-list text))
        (startup-language current-language-environment)
        widths)
    (cl-flet ((check-cells (string count)
                (ert-info (string :prefix "Text: ")
                  (should (= count (string-width string)))
                  ;; A font has whole pixels only.
                  (should (<= (abs (- (string-pixel-width string)
                                      (* count (string-pixel-width "a"))))
                              1)))))
      (unwind-protect
          (progn
            (set-language-environment language)
            (when (eq role 'ascii)
              ;; The earlier tests can have given the letters another font.
              (set-fontset-font t '(#x80 . #x4ff) (font-spec :family family)))
            (dolist (font-size-beauty-cjk-fit '(rescale pad))
              (ert-info ((format "%s" font-size-beauty-cjk-fit) :prefix "Fit: ")
                (font-size-beauty-apply nil t)
                (should-not font-size-beauty--last-error)
                (should (equal family
                               (alist-get role
                                          (plist-get
                                           font-size-beauty-last-result
                                           :fonts))))
                (should (equal chars (font-size-beauty--drawn-with
                                      family chars)))
                (dolist (string '("あ" "ア" "😀"))
                  (check-cells string 2))
                (when cells
                  (dolist (char chars)
                    (check-cells (string char) cells)))
                (push (string-pixel-width text) widths)))
            (should (or cells (apply #'= widths))))
        (set-language-environment startup-language)
        (font-size-beauty--disable)))))

(defmacro font-size-beauty-tests--define-font-tests (&rest rows)
  "Define a test for each of ROWS.
A row is (ROLE TEXT UNIX WINDOWS &optional CELLS LANGUAGE).  UNIX and
WINDOWS are families, for `font-size-beauty-tests--family'; the others
are for `font-size-beauty-tests--check-font'.  LANGUAGE is English by
default."
  (declare (indent 0))
  `(progn
     ,@(mapcar
        (pcase-lambda (`(,role ,text ,unix ,windows ,cells ,language))
          `(ert-deftest
               ,(intern
                 (concat "font-size-beauty-test-language-font-"
                         (downcase
                          (string-replace
                           " " "-"
                           (string-join
                            (delq nil (list (symbol-name role) windows
                                            language))
                            "-")))))
               ()
             ,(format "The role `%s' works with %s." role windows)
             (let ((family (font-size-beauty-tests--family ,unix ,windows)))
               (skip-unless (find-font (font-spec :family family)))
               (font-size-beauty-tests--with-gui
                 (font-size-beauty-tests--check-font
                  ',role ,text family ,cells ,(or language "English"))))))
        rows)))

(font-size-beauty-tests--define-font-tests
  ;; Europe and the Middle East
  (arabic "العربية" "Noto Sans Arabic" "Segoe UI")
  (armenian "Հայերեն" "Noto Sans Armenian" "Segoe UI")
  (coptic "ⲙⲉⲧ" "Noto Sans Coptic" "Segoe UI Symbol")
  (cyrillic "Русский" "Noto Sans Mono" "Segoe UI")
  (georgian "ქართული" "Noto Sans Georgian" "Segoe UI")
  (gothic "𐌲𐌿𐍄" "Noto Sans Gothic" "Segoe UI Historic")
  (greek "Ελληνικά" "Noto Sans Mono" "Segoe UI")
  (hebrew "עברית" "Noto Sans Hebrew" "Segoe UI")
  (ogham "ᚑᚌᚐᚋ" "Noto Sans Ogham" "Segoe UI Historic")
  (runic "ᚱᚢᚾᚨ" "Noto Sans Runic" "Segoe UI Historic")
  (syriac "ܣܘܪܝܝܐ" "Noto Sans Syriac" "Segoe UI Historic")
  ;; Africa and the Americas
  (adlam "𞤆𞤵𞤤𞤢𞤪" "Noto Sans Adlam" "Ebrima")
  (bamum "ꚠꚡꚢ" "Noto Sans Bamum" "Ebrima")
  (ethiopic "አማርኛ" "Noto Sans Ethiopic" "Ebrima")
  (nko "ߒߞߏ" "Noto Sans NKo" "Ebrima")
  (osmanya "𐒈𐒝𐒑𐒛" "Noto Sans Osmanya" "Ebrima")
  (tifinagh "ⵜⴰⵎⴰⵣⵉⵖⵜ" "Noto Sans Tifinagh" "Ebrima")
  (vai "ꕙꔤ" "Noto Sans Vai" "Ebrima")
  (canadian-aboriginal "ᐃᓄᒃᑎᑐᑦ" "Noto Sans Canadian Aboriginal" "Gadugi")
  (cherokee "ᏣᎳᎩ" "Noto Sans Cherokee" "Gadugi")
  ;; South Asia
  (bengali "বাংলা" "Noto Sans Bengali" "Nirmala UI")
  (chakma "𑄌𑄋𑄴𑄟𑄳𑄦" "Noto Sans Chakma" "Nirmala UI")
  (devanagari "हिन्दी" "Noto Sans Devanagari" "Nirmala UI")
  (gujarati "ગુજરાતી" "Noto Sans Gujarati" "Nirmala UI")
  (gurmukhi "ਪੰਜਾਬੀ" "Noto Sans Gurmukhi" "Nirmala UI")
  (kannada "ಕನ್ನಡ" "Noto Sans Kannada" "Nirmala UI")
  (malayalam "മലയാളം" "Noto Sans Malayalam" "Nirmala UI")
  (meetei-mayek "ꯃꯩꯇꯩ" "Noto Sans Meetei Mayek" "Nirmala UI")
  (ol-chiki "ᱥᱟᱱᱛᱟᱲᱤ" "Noto Sans Ol Chiki" "Nirmala UI")
  (oriya "ଓଡ଼ିଆ" "Noto Sans Oriya" "Nirmala UI")
  (sinhala "සිංහල" "Noto Sans Sinhala" "Nirmala UI")
  (sora-sompeng "𑃐𑃑𑃒" "Noto Sans Sora Sompeng" "Nirmala UI")
  (tamil "தமிழ்" "Noto Sans Tamil" "Nirmala UI")
  (telugu "తెలుగు" "Noto Sans Telugu" "Nirmala UI")
  (thaana "ދިވެހި" "Noto Sans Thaana" "MV Boli")
  ;; Central and Southeast Asia
  (buginese "ᨅᨔᨕᨘᨁᨗ" "Noto Sans Buginese" "Leelawadee UI")
  (burmese "မြန်မာ" "Noto Sans Myanmar" "Myanmar Text")
  (javanese "ꦗꦮ" "Noto Sans Javanese" "Javanese Text")
  (khmer "ភាសាខ្មែរ" "Noto Sans Khmer" "Leelawadee UI")
  (lao "ພາສາລາວ" "Noto Sans Lao" "Leelawadee UI")
  (lisu "ꓡꓲꓢꓴ" "Noto Sans Lisu" "Segoe UI")
  (mongolian "ᠮᠣᠩᠭᠣᠯ" "Noto Sans Mongolian" "Mongolian Baiti")
  (tai-lue "ᦺᦑᦟᦹᧉ" "Noto Sans New Tai Lue" "Microsoft New Tai Lue")
  (phags-pa "ꡏꡡꡃ" "Noto Sans PhagsPa" "Microsoft PhagsPa")
  (tai-le "ᥖᥭᥰ" "Noto Sans Tai Le" "Microsoft Tai Le")
  (thai "ภาษาไทย" "Noto Sans Thai" "Leelawadee UI")
  (tibetan "བོད་སྐད་" "Noto Serif Tibetan" "Microsoft Himalaya")
  ;; Noto Sans Yi is half as wide as its size, too narrow to be widened to
  ;; the two columns that Emacs counts.
  (yi "ꆈꌠꉙ" "Noto Sans Yi" "Microsoft Yi Baiti")
  ;; East Asia
  (bopomofo "ㄅㄆㄇ" "Noto Sans CJK TC" "Microsoft JhengHei" 2)
  (han "简体汉字" "AR PL UMing CN" "NSimSun" 2)
  (han "简体汉字" "WenQuanYi Zen Hei Mono" "Microsoft YaHei" 2)
  (han "繁體漢字" "Noto Sans CJK TC" "Microsoft JhengHei" 2)
  (han "𠀀𠀋" "HanaMinB" "MingLiU-ExtB" 2)
  (han "𠀀𠀋" "HanaMinB" "SimSun-ExtB" 2)
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2)
  (japanese "漢字かなカナ" "IPAGothic" "MS Gothic" 2)
  (japanese "漢字かなカナ" "Noto Sans CJK JP" "Yu Gothic" 2)
  ;; Letters of the default font
  (ascii "ŁódźРусскийΕλλην" "Cascadia Code" "Cascadia Code" 1)
  (ascii "ŁódźРусскийΕλλην" "Cascadia Mono" "Cascadia Mono" 1)
  (ascii "ŁódźРусскийΕλλην" "DejaVu Sans Mono" "Consolas" 1)
  (ascii "ŁódźРусскийΕλλην" "Liberation Mono" "Courier New" 1)
  (ascii "ŁódźРусскийΕλλην" "FreeMono" "Lucida Console" 1)
  ;; Language environments, which change widths and the order of the fonts
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Arabic")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Chinese-BIG5")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Chinese-GB18030")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Devanagari")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Ethiopic")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Georgian")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Greek")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Hebrew")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Japanese")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Korean")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Lao")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Russian")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Thai")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Tibetan")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Turkish")
  (hangul "한국어" "WenQuanYi Zen Hei Mono" "Malgun Gothic" 2 "Vietnamese"))

;;; The measurement of the startup (scripts/measure-apply-timings.el)

(defvar fsb-measure--cache-path)
(declare-function fsb-measure--build-payload "measure-apply-timings")
(declare-function fsb-measure--fonts "measure-apply-timings")
(declare-function fsb-measure--redirect-cache "measure-apply-timings")
(declare-function fsb-measure--redirect-package-file "measure-apply-timings"
                  (file pkg-dir))
(declare-function fsb-measure--run-error "measure-apply-timings" (library))

(defmacro font-size-beauty-tests--with-measure (package-dir error &rest body)
  "Run BODY as if a startup with ERROR was measured for PACKAGE-DIR."
  (declare (indent 2))
  `(let ((process-environment
          (cons (concat "FSB_MEASURE_PACKAGE_DIR=" ,package-dir)
                process-environment))
         (font-size-beauty--timings
          (list '(:started-at 5.0 :total-ms 1.0 :reason theme)
                (list :started-at 2.0 :total-ms 1.0 :reason 'startup
                      :error ,error))))
     (load (expand-file-name
            "scripts/measure-apply-timings.el"
            (file-name-directory (locate-library "font-size-beauty")))
           nil t)
     ,@body))

(ert-deftest font-size-beauty-test-measure-rejects-a-failed-startup ()
  "A measurement counts only if the tested library was applied."
  (let ((here (file-name-directory (locate-library "font-size-beauty"))))
    (cl-flet ((outcome (directory error)
                (font-size-beauty-tests--with-measure directory error
                  (let ((payload (fsb-measure--build-payload)))
                    (list (alist-get 'ok payload)
                          (alist-get 'error payload))))))
      (should (equal '(t nil) (outcome here nil)))
      ;; Windows gives the directory with a drive in either case and
      ;; without the last slash.
      (should (equal '(t nil) (outcome (directory-file-name here) nil)))
      (should (equal '(:json-false "startup apply failed: boom")
                     (outcome here "boom")))
      (let ((other (outcome (expand-file-name "test" here) nil)))
        (should (eq :json-false (car other)))
        (should (string-search "another copy" (cadr other)))))
    (let* ((root (file-name-as-directory (make-temp-file "fsb-" t)))
           (tested (concat root "fsb/font-size-beauty.el"))
           (other (concat root "fsb-old/font-size-beauty.el")))
      (cl-flet ((other-p (directory library)
                  (font-size-beauty-tests--with-measure directory nil
                    (and (fsb-measure--run-error library) t))))
        (unwind-protect
            (progn
              (dolist (file (list tested other))
                (make-directory (file-name-directory file))
                (write-region "" nil file nil 'silent))
              ;; A name that only begins like the tested one is another copy.
              (dolist (directory (list (concat root "fsb")
                                       (concat root "fsb/")))
                (should-not (other-p directory tested))
                (should (other-p directory other)))
              ;; Without a directory to test, any copy will do.
              (let ((default-directory (file-name-directory other)))
                (should-not (other-p "" tested))))
          (delete-directory root t))))))

(ert-deftest font-size-beauty-test-measure-loads-the-newer-file ()
  "The compiled library is measured unless the source is newer."
  (font-size-beauty-tests--with-measure "" nil
    (let* ((dir (file-name-as-directory (make-temp-file "fsb-" t)))
           (source (concat dir "font-size-beauty.el"))
           (compiled (concat source "c")))
      (cl-flet ((chosen (file) (fsb-measure--redirect-package-file file dir)))
        (unwind-protect
            (progn
              (write-region "" nil source nil 'silent)
              (should (equal source (chosen "font-size-beauty")))
              (write-region "" nil compiled nil 'silent)
              (set-file-times source '(1 0))
              (should (equal compiled (chosen "~/old/font-size-beauty.el")))
              (set-file-times compiled '(0 9))
              (should (equal source (chosen "~/old/font-size-beauty.elc")))
              (should (equal "other" (chosen "other"))))
          (delete-directory dir t))))))

(ert-deftest font-size-beauty-test-measure-reports-the-fonts ()
  "The fonts and their width errors in percent go to the report."
  (font-size-beauty-tests--with-measure "" nil
    (let ((font-size-beauty-last-result
           '(:fonts ((ascii . "A")) :errors (("J" . -0.090909)))))
      (should (equal '(((ascii . "A")) (("J" . -9.09)))
                     (fsb-measure--fonts))))
    (let ((font-size-beauty-last-result nil))
      (should (equal '(nil nil) (fsb-measure--fonts))))))

(ert-deftest font-size-beauty-test-measure-redirects-the-cache ()
  "The isolated cache replaces a file set in the init file, but not nil."
  (font-size-beauty-tests--with-measure "" nil
    (let ((fsb-measure--cache-path "/isolated/cache.eld"))
      (let ((font-size-beauty-cache-file "~/mine.eld"))
        (fsb-measure--redirect-cache)
        (should (equal "/isolated/cache.eld" font-size-beauty-cache-file)))
      (let ((font-size-beauty-cache-file nil))
        (fsb-measure--redirect-cache)
        (should-not font-size-beauty-cache-file)))))

;;; font-size-beauty-tests.el ends here
