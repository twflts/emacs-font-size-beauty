;;; measure-apply-timings.el --- Isolated probe for font-size-beauty apply timings -*- lexical-binding: t; -*-

;; Copyright (C) 2026  twofaults

;; Author: twofaults <twofaults@users.noreply.github.com>
;; URL: https://github.com/twflts/emacs-font-size-beauty
;; Package-Requires: ((emacs "29.1"))
;; Keywords: faces, convenience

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

;; Used by scripts/measure-windows.ps1 to measure `font-size-beauty-apply'
;; startup timings in a real GUI Emacs process without modifying the user's
;; live `~/.emacs.d/'.  Waits by polling `font-size-beauty-startup-applied-p'
;; and idle timer state, writes structured JSON (and optionally the
;; `*font-size-beauty-diag*' buffer), and exits with `kill-emacs-hook' nil.

;;; Code:

(require 'json)

(defvar recentf-save-file)
(defvar savehist-file)
(defvar save-place-file)
(defvar bookmark-default-file)
(defvar tramp-persistency-file-name)
(defvar package-user-dir)
(defvar package-quickstart-file)
(defvar package-gnupghome-dir)
(defvar native-comp-eln-load-path)
(defvar custom-theme-directory)
(defvar user-lisp-directory)
(defvar font-size-beauty-mode)
(defvar font-size-beauty-cache-file)
(defvar font-size-beauty-startup-delay)
(defvar font-size-beauty-last-result)
(defvar font-size-beauty--timer)
(defvar font-size-beauty--check-timer)
(defvar font-size-beauty--applying)
(defvar font-size-beauty--reapply-pending)

(declare-function desktop-owner "desktop")
(declare-function desktop-release-lock "desktop")
(declare-function startup-redirect-eln-cache "startup")
(declare-function font-size-beauty-timings "font-size-beauty")
(declare-function font-size-beauty-startup-timeline "font-size-beauty")
(declare-function font-size-beauty-startup-applied-p "font-size-beauty")
(declare-function font-size-beauty-diag "font-size-beauty-diag")

(defvar fsb-measure--watch-timer nil
  "Repeating timer polling startup apply completion.")

(defvar fsb-measure--watch-start nil
  "Epoch time when startup apply watch began.")

(defvar fsb-measure--settled-ticks 0
  "Consecutive ticks where startup apply finished and no timer is pending.")

(defvar fsb-measure--done nil
  "Non-nil once measurement output has been written.")

(defvar fsb-measure--cache-path nil
  "Isolated file that replaces `font-size-beauty-cache-file', or nil.")

(defvar fsb-measure--cache-at-start nil
  "Non-nil if the isolated cache file existed when Emacs started.")

(defvar fsb-measure--diag-error nil
  "Message of an error in the diagnostics, or nil.")

(defun fsb-measure--round-ms (val)
  "Return VAL rounded to 0.01, or nil if VAL is not a number."
  (when (numberp val)
    (/ (round (* (float val) 100.0)) 100.0)))

(defun fsb-measure--exit-cleanly (code)
  "Exit Emacs with CODE without running `kill-emacs-hook'."
  (when (timerp fsb-measure--watch-timer)
    (cancel-timer fsb-measure--watch-timer)
    (setq fsb-measure--watch-timer nil))
  (when (and (fboundp 'desktop-owner) (fboundp 'desktop-release-lock)
             (eql (ignore-errors (desktop-owner)) (emacs-pid)))
    (ignore-errors (desktop-release-lock)))
  (let ((kill-emacs-hook nil))
    (kill-emacs code)))

(defun fsb-measure--redirect-cache ()
  "Use the isolated cache file, unless the user turned the cache off."
  (when (and fsb-measure--cache-path
             (bound-and-true-p font-size-beauty-cache-file))
    (setq font-size-beauty-cache-file fsb-measure--cache-path)))

(defun fsb-measure--apply-isolation ()
  "Redirect common Emacs state files under `FSB_MEASURE_STATE_DIR'."
  (let ((state-dir (getenv "FSB_MEASURE_STATE_DIR")))
    (when (and (stringp state-dir) (not (string-empty-p state-dir)))
      (let ((dir (file-name-as-directory (expand-file-name state-dir))))
        (make-directory dir t)
        (when (fboundp 'startup-redirect-eln-cache)
          (ignore-errors
            (startup-redirect-eln-cache (expand-file-name "eln-cache/" dir))))
        (setq auto-save-list-file-prefix
              (expand-file-name "auto-save-list/.saves-" dir))
        (with-eval-after-load 'recentf
          (setq recentf-save-file (expand-file-name "recentf" dir)))
        (with-eval-after-load 'savehist
          (setq savehist-file (expand-file-name "history" dir)))
        (with-eval-after-load 'saveplace
          (setq save-place-file (expand-file-name "places" dir)))
        (with-eval-after-load 'bookmark
          (setq bookmark-default-file (expand-file-name "bookmarks" dir)))
        (let ((cache-path (expand-file-name "font-size-beauty-cache.eld" dir)))
          (when (and (equal (getenv "FSB_MEASURE_COLD_CACHE") "1")
                     (file-exists-p cache-path))
            (delete-file cache-path))
          (setq fsb-measure--cache-path cache-path
                fsb-measure--cache-at-start (file-exists-p cache-path))
          (with-eval-after-load 'font-size-beauty
            (fsb-measure--redirect-cache)))
        (with-eval-after-load 'tramp-cache
          (setq tramp-persistency-file-name (expand-file-name "tramp" dir))))))
  (with-eval-after-load 'server
    (advice-add 'server-start :override #'ignore)))

(defun fsb-measure--search-real-eln-cache ()
  "Keep the user's real `eln-cache' readable after the isolated cache dir."
  (when (and (boundp 'native-comp-eln-load-path)
             (consp native-comp-eln-load-path))
    (let ((real (expand-file-name "eln-cache/" user-emacs-directory)))
      (unless (member real native-comp-eln-load-path)
        (setq native-comp-eln-load-path
              (cons (car native-comp-eln-load-path)
                    (cons real (cdr native-comp-eln-load-path))))))))

(defun fsb-measure--prepend-package-dir ()
  "Ensure `FSB_MEASURE_PACKAGE_DIR' is first on `load-path'."
  (let ((pkg-dir (getenv "FSB_MEASURE_PACKAGE_DIR")))
    (when (and (stringp pkg-dir) (not (string-empty-p pkg-dir)))
      (setq load-prefer-newer t)
      (setq load-path (cons pkg-dir (delete pkg-dir load-path))))))

(defun fsb-measure--steps-alist (plist)
  "Convert step timing PLIST to an alist suitable for `json-encode'."
  (let (pairs)
    (while plist
      (let ((k (car plist))
            (v (cadr plist)))
        (when (keywordp k)
          (push (cons (substring (symbol-name k) 1)
                      (fsb-measure--round-ms v))
                pairs)))
      (setq plist (cddr plist)))
    (nreverse pairs)))

(defun fsb-measure--timing-alist (entry)
  "Convert one timing ENTRY plist to an alist for `json-encode'."
  `((started_at . ,(plist-get entry :started-at))
    (total_ms . ,(fsb-measure--round-ms (plist-get entry :total-ms)))
    (reason . ,(let ((r (plist-get entry :reason)))
                 (if r (symbol-name r) nil)))
    (error . ,(plist-get entry :error))
    (steps . ,(fsb-measure--steps-alist (plist-get entry :steps)))))

(defun fsb-measure--monitors-vector ()
  "Return a vector of monitor summary alists for JSON encoding."
  (vconcat
   (mapcar (lambda (attrs)
             (let ((geom (cdr (assq 'geometry attrs)))
                   (mm (cdr (assq 'mm-size attrs))))
               `((name . ,(cdr (assq 'name attrs)))
                 (geometry . ,(and (listp geom) (vconcat geom)))
                 (mm_size . ,(cond
                              ((and (consp mm) (consp (cdr mm)))
                               (vector (car mm) (cadr mm)))
                              ((consp mm)
                               (vector (car mm) (cdr mm)))
                              (t nil))))))
           (ignore-errors (display-monitor-attributes-list)))))

(defun fsb-measure--run-error (library)
  "Return why this run is no measurement of the tested package, or nil.
LIBRARY is the file that `font-size-beauty' was loaded from.  A failed
adjustment ends early, so its time would look like a fast one."
  (let* ((timings (and (fboundp 'font-size-beauty-timings)
                       (font-size-beauty-timings)))
         (failure (plist-get (car (last timings)) :error))
         (pkg-dir (getenv "FSB_MEASURE_PACKAGE_DIR")))
    (cond
     (failure (format "startup apply failed: %s" failure))
     ;; An autoload loads from C, past the advice of
     ;; `fsb-measure--install-package-precedence'.
     ((and library pkg-dir (not (string-empty-p pkg-dir))
           (not (file-in-directory-p library pkg-dir)))
      (format "another copy was loaded: %s" library)))))

(defun fsb-measure--fonts ()
  "Return the fonts of the last adjustment, for JSON: (FONTS ERRORS).
FONTS has the family of each role, ERRORS how far the width of each
fitted font is from two cells, in percent."
  (let ((result (bound-and-true-p font-size-beauty-last-result)))
    (list (plist-get result :fonts)
          (mapcar (lambda (entry)
                    (cons (car entry)
                          (fsb-measure--round-ms (* 100.0 (cdr entry)))))
                  (plist-get result :errors)))))

(defun fsb-measure--code-kind ()
  "Return how the tested library runs: native, byte-code or source."
  (let ((code (and (fboundp 'font-size-beauty-apply)
                   (symbol-function 'font-size-beauty-apply))))
    (cond
     ((subrp code) "native")
     ((byte-code-function-p code) "byte-code")
     (code "source"))))

(defun fsb-measure--build-payload (&optional status-error)
  "Build JSON-encodable alist for the current run.
STATUS-ERROR, when non-nil, records a harness-level failure message."
  (let* ((timeline (and (fboundp 'font-size-beauty-startup-timeline)
                        (font-size-beauty-startup-timeline)))
         (timings (and (fboundp 'font-size-beauty-timings)
                       (font-size-beauty-timings)))
         (enabled (plist-get timeline :enabled-at))
         (scheduled (plist-get timeline :scheduled-at))
         (first-start (plist-get timeline :first-start-at))
         (first-end (plist-get timeline :first-end-at))
         (monitors (fsb-measure--monitors-vector))
         (actual-lib (or (and (fboundp 'font-size-beauty-apply)
                              (symbol-file 'font-size-beauty-apply 'defun))
                         (locate-library "font-size-beauty")))
         (status-error (or status-error
                           (fsb-measure--run-error actual-lib)))
         (cache-file (and (boundp 'font-size-beauty-cache-file)
                          font-size-beauty-cache-file)))
    `((ok . ,(if status-error :json-false t))
      (error . ,status-error)
      (emacs_version . ,emacs-version)
      (system_type . ,(symbol-name system-type))
      (window_system . ,(if window-system (symbol-name window-system) nil))
      (loaded_library . ,actual-lib)
      (code_kind . ,(fsb-measure--code-kind))
      (fonts . ,(car (fsb-measure--fonts)))
      (width_errors_percent . ,(cadr (fsb-measure--fonts)))
      (startup_delay . ,(and (boundp 'font-size-beauty-startup-delay)
                             font-size-beauty-startup-delay))
      (cache_file . ,cache-file)
      (cache_file_exists . ,(if (and (stringp cache-file)
                                     (file-exists-p cache-file))
                                t :json-false))
      (cache_at_start . ,(if fsb-measure--cache-at-start t :json-false))
      (init_had_error . ,(if (bound-and-true-p init-file-had-error)
                             t :json-false))
      (diag_error . ,fsb-measure--diag-error)
      (mode_enabled . ,(if (bound-and-true-p font-size-beauty-mode)
                           t :json-false))
      (startup_applied . ,(if (and (fboundp 'font-size-beauty-startup-applied-p)
                                   (font-size-beauty-startup-applied-p))
                              t :json-false))
      (monitor_count . ,(length monitors))
      (monitors . ,monitors)
      (timeline
       . ((enabled_at . ,enabled)
          (scheduled_at . ,scheduled)
          (first_start_at . ,first-start)
          (first_end_at . ,first-end)
          (startup_runs . ,(or (plist-get timeline :startup-runs) 0))
          (enable_to_schedule_ms
           . ,(and enabled scheduled
                   (fsb-measure--round-ms (* 1000.0 (- scheduled enabled)))))
          (schedule_to_first_start_ms
           . ,(and scheduled first-start
                   (fsb-measure--round-ms (* 1000.0 (- first-start scheduled)))))
          (first_apply_ms
           . ,(and first-start first-end
                   (fsb-measure--round-ms (* 1000.0 (- first-end first-start)))))))
      (timings . ,(vconcat (mapcar #'fsb-measure--timing-alist
                                   (reverse timings)))))))

(defun fsb-measure--write-json (file payload)
  "Write PAYLOAD as pretty UTF-8 JSON to FILE."
  (when (and (stringp file) (not (string-empty-p file)))
    (let ((dir (file-name-directory file))
          (json-encoding-pretty-print t)
          (coding-system-for-write 'utf-8-unix))
      (when dir (make-directory dir t))
      (with-temp-file file
        (insert (json-encode payload) "\n")))))

(defun fsb-measure--capture-diag (diag-file)
  "Run `font-size-beauty-diag' and save its output to DIAG-FILE."
  (when (and (stringp diag-file) (not (string-empty-p diag-file))
             (display-graphic-p))
    (fsb-measure--prepend-package-dir)
    (require 'font-size-beauty-diag)
    (font-size-beauty-diag)
    (when (get-buffer "*font-size-beauty-diag*")
      (let ((dir (file-name-directory diag-file))
            (coding-system-for-write 'utf-8-unix))
        (when dir (make-directory dir t))
        (with-current-buffer "*font-size-beauty-diag*"
          (write-region (point-min) (point-max) diag-file nil 'silent))))))

(defun fsb-measure--settled-p ()
  "Return non-nil when startup apply completed and no follow-up is pending."
  (and (fboundp 'font-size-beauty-startup-applied-p)
       (font-size-beauty-startup-applied-p)
       (not (bound-and-true-p font-size-beauty--applying))
       (not (bound-and-true-p font-size-beauty--reapply-pending))
       (not (timerp (bound-and-true-p font-size-beauty--timer)))
       (not (timerp (bound-and-true-p font-size-beauty--check-timer)))))

(defun fsb-measure--finish (file payload code)
  "Write PAYLOAD to FILE and exit with CODE, or with 2 if that fails.
This runs from a timer, where an error would leave Emacs running."
  (let ((problem (alist-get 'error payload)))
    (condition-case err
        (fsb-measure--write-json file payload)
      (error (setq problem (error-message-string err)
                   code 2)))
    (when problem
      (princ (format "FSB_MEASURE_ERROR: %s\n" problem)
             #'external-debugging-output))
    (fsb-measure--exit-cleanly code)))

(defun fsb-measure--poll ()
  "Timer callback that waits for startup apply completion, then exits."
  (unless fsb-measure--done
    (let* ((timeout-str (getenv "FSB_MEASURE_WAIT_TIMEOUT"))
           (timeout (if (and (stringp timeout-str)
                             (string-match-p "\\`[0-9]+\\(?:\\.[0-9]+\\)?\\'"
                                             timeout-str))
                        (string-to-number timeout-str)
                      20.0))
           (elapsed (- (float-time) (or fsb-measure--watch-start (float-time))))
           (json-file (getenv "FSB_MEASURE_JSON_OUT"))
           (diag-file (getenv "FSB_MEASURE_DIAG_OUT")))
      (cond
       ((fsb-measure--settled-p)
        (setq fsb-measure--settled-ticks (1+ fsb-measure--settled-ticks))
        ;; Require two consecutive settled checks so any timer armed right
        ;; after the first apply is also captured.
        (when (>= fsb-measure--settled-ticks 2)
          (setq fsb-measure--done t)
          ;; The payload comes first: the diagnostics open other fonts.
          (let* ((payload (fsb-measure--build-payload))
                 (ok (eq t (alist-get 'ok payload))))
            (condition-case err
                (fsb-measure--capture-diag diag-file)
              (error (setf (alist-get 'diag_error payload)
                           (error-message-string err))))
            (fsb-measure--finish json-file payload (if ok 0 2)))))
       ((>= elapsed timeout)
        (setq fsb-measure--done t)
        (let ((msg (cond
                    ((not (featurep 'font-size-beauty))
                     "font-size-beauty was not loaded by init.el")
                    ((not (bound-and-true-p font-size-beauty-mode))
                     "font-size-beauty-mode is not enabled")
                    ((not (fboundp 'font-size-beauty-startup-applied-p))
                     "loaded font-size-beauty lacks timing API (stale copy?)")
                    (t
                     (format "timed out after %.1fs waiting for startup apply"
                             timeout)))))
          (fsb-measure--finish json-file (fsb-measure--build-payload msg) 2)))
       (t
        (setq fsb-measure--settled-ticks 0))))))

(defun fsb-measure--start-watch ()
  "Start polling `font-size-beauty-startup-applied-p' after `window-setup-hook'."
  ;; The init file can set the option after the library was loaded.
  (fsb-measure--redirect-cache)
  (setq fsb-measure--watch-start (float-time)
        fsb-measure--settled-ticks 0
        fsb-measure--done nil)
  (setq fsb-measure--watch-timer
        (run-with-timer 0.05 0.05 #'fsb-measure--poll)))

(defun fsb-measure--redirect-package-file (file pkg-dir)
  "If FILE names `font-size-beauty' or `font-size-beauty-diag', point to PKG-DIR.
Handles both bare library names and explicit paths such as
`~/.emacs.d/mylisps/font-size-beauty.el'."
  (if (not (stringp file))
      file
    (let* ((base (file-name-nondirectory file))
           (stem (cond
                  ((string-match
                    "\\`\\(font-size-beauty\\(?:-diag\\)?\\)\\(?:\\.elc?\\)?\\'"
                    base)
                   (match-string 1 base))
                  (t nil)))
           (source (and stem
                        (expand-file-name (concat stem ".el") pkg-dir)))
           ;; The compiled file, unless the source was edited after it.
           (compiled (and stem (concat source "c")))
           (candidate (if (and stem (file-newer-than-file-p compiled source))
                          compiled
                        source)))
      (if (and candidate (file-readable-p candidate))
          candidate
        file))))

(defun fsb-measure--install-package-precedence ()
  "Keep `FSB_MEASURE_PACKAGE_DIR' first when loading `font-size-beauty'.
Stays active across deferred hooks, `elpreload' (depth -50), and explicit
`load' calls such as
`(mapc \\='load (file-expand-wildcards \"~/.emacs.d/mylisps/*.el\"))'.
An autoload does not call the advice; `fsb-measure--run-error' reports a
copy that was loaded that way."
  (let ((pkg-dir (getenv "FSB_MEASURE_PACKAGE_DIR")))
    (when (and (stringp pkg-dir) (not (string-empty-p pkg-dir)))
      (advice-add 'require :before
                  (lambda (feature &rest _)
                    (when (memq feature '(font-size-beauty
                                          font-size-beauty-diag))
                      (fsb-measure--prepend-package-dir)))
                  '((name . fsb-measure-prefer-pkg-require)
                    (depth . -90)))
      (advice-add 'load :around
                  (lambda (orig-fn file &rest args)
                    (let ((target (fsb-measure--redirect-package-file
                                   file pkg-dir)))
                      (unless (equal target file)
                        (fsb-measure--prepend-package-dir))
                      (apply orig-fn target args)))
                  '((name . fsb-measure-prefer-pkg-load)
                    (depth . -90))))))

(defun fsb-measure-begin-early (real-user-emacs-dir)
  "Initialize isolated measurement from overlay `early-init.el'.
Restores `user-emacs-directory' to REAL-USER-EMACS-DIR, ensures the
tested `font-size-beauty' directory leads `load-path', and loads the
user's original `early-init.el'."
  (fsb-measure--apply-isolation)
  (fsb-measure--prepend-package-dir)
  (fsb-measure--install-package-precedence)
  (setq user-emacs-directory (file-name-as-directory
                              (expand-file-name real-user-emacs-dir))
        abbrev-file-name (expand-file-name "abbrev_defs" user-emacs-directory)
        custom-theme-directory user-emacs-directory)
  (fsb-measure--search-real-eln-cache)
  (when (boundp 'user-lisp-directory)
    (setq user-lisp-directory (file-name-as-directory
                               (expand-file-name "user-lisp"
                                                 user-emacs-directory))))
  (with-eval-after-load 'package
    (setq package-user-dir (expand-file-name "elpa" user-emacs-directory)
          package-gnupghome-dir
          (expand-file-name "elpa/gnupg" user-emacs-directory)
          package-quickstart-file
          (expand-file-name "package-quickstart.el" user-emacs-directory)))
  (setq package-user-dir (expand-file-name "elpa" user-emacs-directory)
        package-gnupghome-dir
        (expand-file-name "elpa/gnupg" user-emacs-directory)
        package-quickstart-file
        (expand-file-name "package-quickstart.el" user-emacs-directory))
  (add-hook 'window-setup-hook #'fsb-measure--start-watch 99)
  (let ((orig-early (expand-file-name "early-init.el" user-emacs-directory)))
    (when (file-readable-p orig-early)
      (load orig-early nil t t)))
  ;; Keep package directory first even if early-init modified `load-path'.
  (fsb-measure--prepend-package-dir))

(defun fsb-measure-run-init ()
  "Evaluate the user's real `init.el' while keeping the tested package first."
  (fsb-measure--prepend-package-dir)
  (let* ((real-ued (file-name-as-directory
                    (expand-file-name user-emacs-directory)))
         (real-init (expand-file-name "init.el" real-ued))
         (load-file-name real-init)
         (load-true-file-name
          (or (ignore-errors (file-truename real-init)) real-init)))
    (setq user-init-file real-init)
    (when (file-readable-p real-init)
      (with-temp-buffer
        (insert-file-contents real-init)
        (eval-buffer (current-buffer) nil real-init nil t)))
    (fsb-measure--prepend-package-dir)))

(provide 'measure-apply-timings)
;;; measure-apply-timings.el ends here
