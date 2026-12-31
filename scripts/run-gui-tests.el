;;; run-gui-tests.el --- Run the tests on a graphical frame  -*- lexical-binding: t; -*-

;;; Commentary:

;; Used by run-gui-tests.sh and run-gui-tests.ps1.  Write one line per
;; test to the file named by the environment variable
;; FONT_SIZE_BEAUTY_RESULT, then exit.  The optional variable
;; FONT_SIZE_BEAUTY_TESTS is a regexp that selects the tests.  With
;; FONT_SIZE_BEAUTY_SEED, any text, the tests run in an order drawn from
;; it, to find tests that depend on others.

;;; Code:

(require 'ert)

(let ((root (file-name-directory
             (directory-file-name
              (file-name-directory load-file-name))))
      (lines nil))
  (add-to-list 'load-path root)
  ;; A stale .elc next to an edited .el must not be tested.
  (setq load-prefer-newer t
        ;; A new font must not resize the frame: the window system answers
        ;; later, and a test can meet a frame too narrow for its text.
        frame-inhibit-implied-resize t)
  (condition-case err
      (progn
        (load (expand-file-name "test/font-size-beauty-tests.el" root) nil t)
        (ert-run-tests
         (let ((tests (or (getenv "FONT_SIZE_BEAUTY_TESTS")
                          "^font-size-beauty-test-"))
               (seed (getenv "FONT_SIZE_BEAUTY_SEED")))
           (if (member seed '(nil ""))
               tests
             (random seed)
             (cons 'member
                   (mapcar #'cdr
                           (sort (mapcar (lambda (test)
                                           (cons (random) test))
                                         (ert-select-tests tests t))
                                 #'car-less-than-car)))))
         (lambda (event-type &rest event-args)
           ;; Progress, to find a test that does not return.
           (append-to-file
            (format "%s %s\n" event-type
                    (if (memq event-type '(test-started test-ended))
                        (ert-test-name (nth 1 event-args))
                      ""))
            nil (concat (getenv "FONT_SIZE_BEAUTY_RESULT") ".progress"))
           (when (eq event-type 'test-ended)
             (let ((test (nth 1 event-args))
                   (result (nth 2 event-args)))
               (push (format "%-8s %s%s"
                             (cond ((ert-test-skipped-p result) "SKIPPED")
                                   ((ert-test-passed-p result) "PASSED")
                                   (t "FAILED"))
                             (ert-test-name test)
                             (if (ert-test-failed-p result)
                                 (format " %S"
                                         (ert-test-failed-condition result))
                               ""))
                     lines))))))
    ;; `debug' lets ERT see a failing test first: ERT in Emacs 29 records
    ;; failures through the debugger, which a plain handler would bypass.
    ((debug error) (push (format "ERROR %S" err) lines)))
  ;; A failure can hold any character; without this, Emacs would ask for a
  ;; coding system and wait.
  (let ((coding-system-for-write 'utf-8-unix))
    (with-temp-file (getenv "FONT_SIZE_BEAUTY_RESULT")
      (insert (mapconcat #'identity (nreverse lines) "\n") "\n"))))
(kill-emacs)
;;; run-gui-tests.el ends here
