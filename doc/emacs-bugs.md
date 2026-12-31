# Emacs Bugs and Workarounds (macOS / `font-at` / font information)

> 日本語版: [emacs-bugs_ja.md](emacs-bugs_ja.md)

This document records the upstream GNU Emacs issues (surfacing on the macOS NS port, or confirmed on Linux) that `font-size-beauty` works around or is affected by, along with their observed C-level behavior and why the package adopts specific safeguards. See [details.md](details.md) for general usage and [design.md](design.md) (Japanese) for design decisions.

Note: Bugs 1 and 2 were observed only when Emacs Lisp code directly invokes `set-fontset-font` / `clear-face-cache` followed by `font-at` without an intervening redisplay. Bugs 3 and 4 were found while examining why tests failed depending on their order. None of the four has been reported upstream (`bug-gnu-emacs`) yet; we are considering upstream reports once minimal debugging traces are prepared.


## Summary of Workarounds

- Bug 1 (suspected upstream `Ffont_at` / `FACE_FOR_CHAR` Use-After-Free, macOS NS port on Emacs 31.1 / ARM64): calling `font-at` without an intervening redisplay while `face_change` invalidations from `set-fontset-font`, `set-face-attribute`, or `clear-composition-cache` are still pending causes `EXC_BAD_ACCESS`. Workaround: track pending invalidations on graphical NS frames with `font-size-beauty--ns-face-dirty`, settle them once with `(redisplay t)` before `font-size-beauty--font-at` (and inside `font-size-beauty--refresh`), and block idle-timer reentry during `font-size-beauty-apply`.
- Bug 2 (`face_at_string_position` NULL dereference, macOS Emacs 31.1 and Linux Emacs 29.3 / 31.1): calling `font-at` with a string after `set-fontset-font` / `clear-face-cache` when > 10 fonts are open causes `SIGSEGV` (`NULL + 0xa0`). Workaround: route all string `font-at` calls through `font-size-beauty--font-at` (and `font-size-beauty-diag--font-at`) and call `(face-font 'default)` first.
- Bug 3 (`font-info` returns the information of another font, Linux Emacs 29.3): after a range that includes ASCII is set in the fontset of the frame, `font-info` returns another font for the name of the default font. There is no workaround.
- Bug 4 (`font-shape-gstring` returns the advance of another size, Linux Emacs 29.3 with cairo 1.18.0): when one family is used in two sizes and many other families are used, characters with combining marks get a wrong width. There is no workaround.


## Bug 1: `struct face *` Use-After-Free in `Ffont_at` / `FACE_FOR_CHAR` (macOS NS Port)

### Symptom and Reproduction Conditions

- Environment: macOS GUI Emacs 31.1 (NS port, ARM64, native-comp enabled), launched via `launchd` (e.g., `open -n -W -a /Applications/Emacs.app` or Dock).
- Triggers:
    - Enabling `font-size-beauty-wide-width` with a full configuration causes `font-size-beauty--symbol-plan` to call `set-fontset-font` and then scan over 1,000 characters via `font-at` (`font-size-beauty--drawn-with`) without an intervening redisplay.
    - Calling `font-size-beauty--targets` (`font-at`) after `font-size-beauty--set-height` (`set-face-attribute`) without passing through `font-size-beauty--refresh` (e.g., when the `japanese` role already renders with the target font and `--take-over-japanese` skips `--refresh`; recurrence observed on 2026-12-07 at `face_for_font + 44`).
    - As a secondary path, an idle timer (such as `font-size-beauty--check-fonts`) firing during `(redisplay t)` inside `font-size-beauty-apply` can reenter `font-at` via `font-size-beauty--signature`.
- Observed crashes: multiple crash reports all stopped inside `Ffont_at + 836` (`FACE_FOR_CHAR`), dereferencing freed `struct face *` memory:
    - `font_find_for_lface + 276` (`src/font.c`): read overwritten heap data from `face->lface`.
    - `face_for_font + 44` (`src/xfaces.c`): `base_face = base_face->ascii_face` became `NULL`, dereferencing offset `0x08` (`LFACE_FAMILY_INDEX`).
- Isolation result: in a 9-case macOS bisect, the unmodified `launchd` startup crashed 2/2 times at the start of the symbol scan, while inserting a single `(redisplay t)` right after `font-size-beauty--refresh` completed without crashing (taking ~1 second for `font-size-beauty-apply`). After the same `face_for_font + 44` (`0x0000000000000008`) crash recurred on the `--set-height` -> `--targets` path (which does not pass through `--refresh`), the workaround was generalized to dirty-flag tracking across all face-invalidating operations.


### C-Level Structural Factors (GNU Emacs 31.1)

1. `set-fontset-font` calls `free_realized_fontsets` (`src/fontset.c`, lines 1340–1349), which calls `Fclear_face_cache (Qt)` (`face_change = true`) and `recompute_basic_faces (f)` (setting `f->face_change = true` when non-basic faces are cached). [^1] [^2]
2. `recompute_basic_faces` (`src/xfaces.c`, lines 740–746) explicitly notes that non-ASCII faces in the cache may now be invalid and reference fontsets no longer in `Vfontset_table`, requiring complete regeneration of all frame faces. [^2]
3. However, `font_at` (`src/font.c`, lines 3877–3882) does not check `face_change` or `f->face_change`: it grabs a raw `struct face *face` via `FACE_FROM_ID (f, face_id)` and passes it to `FACE_FOR_CHAR`. [^3]
4. `face_for_char` (`src/fontset.c`, lines 919–1031) invokes font resolution (`fontset_font` → `fontset_find_font` → `font_find_for_lface` / `font_open_for_lface`) and continues passing the original raw `face` pointer to `face_for_font (f, font_object, face)` without re-fetching it. [^1]
5. Running `(redisplay t)` before `font-at` lets `init_iterator` (`src/xdisp.c`, lines 3269–3281) settle pending `face_change` invalidations (`free_all_realized_faces`) cleanly beforehand. [^4]


### Upstream Status and Open Questions

- As of checking `emacs-31` and `master` after tag `emacs-31.1` (2026-08-24), no upstream commit directly fixes this crash path (related commits `bc3b33c8bc` and `4587e776a0` address different paths). [^5] [^6]
- Because this crash occurs through public Emacs Lisp APIs (`set-fontset-font` and `font-at`), it is currently treated as a suspected upstream issue. However, the exact C call site freeing the `struct face *` (and why reproduction required `launchd` launch with a full `init.el` rather than `-Q` or terminal launch) has not yet been captured with an AddressSanitizer / `--enable-checking` macOS build, so it has not been reported upstream yet.


### Workaround in `font-size-beauty`

Because `set-face-attribute`, `clear-composition-cache`, and external theme/init configuration can leave pending `face_change` state on the NS port just like `set-fontset-font`, the package tracks pending invalidations per NS frame with `font-size-beauty--ns-face-dirty` (`nil`, `t` for all NS frames, or a list of dirty frames) and guards execution by inspecting frame/redisplay state:

1. `font-size-beauty--mark-ns-face-dirty` records frame-local or global (`t`) invalidation at the start of `font-size-beauty-apply` and after every `set-face-attribute`, `set-fontset-font`, and `font-size-beauty--clear-composition-cache` call (which wraps all `clear-composition-cache` calls).
2. `font-size-beauty--settle-ns-faces` runs at the start of `font-size-beauty--font-at` and at the end of `font-size-beauty--refresh`. On NS, it verifies that `inhibit-redisplay` is `nil` and `(eq (frame-visible-p frame) t)`, clears dirty state for visible frames first (preserving dirty state on invisible sibling NS frames and preventing reentry loops), and calls `(redisplay t)` once. If redisplay cannot run or the frame is deleted during `redisplay`, `font-size-beauty--font-at` skips `font-at` and returns `nil`; if focus changes during `redisplay`, it restores the original frame via `select-frame`.
3. Reentry, lost triggers, and half-initialized startup frames are prevented by state checks:
    - Enabling `font-size-beauty-mode` during `init.el` (`after-init-time` is `nil`) defers the initial adjustment to `window-setup-hook` instead of running mid-init.
    - `font-size-beauty-apply` refuses reentry while `font-size-beauty--applying` is non-nil (recording `font-size-beauty--reapply-pending`), defers invisible NS frames until `window-state-change-functions`, and retries when `inhibit-redisplay` is non-nil.
    - `font-size-beauty-apply` cancels pending `font-size-beauty--check-timer` on entry; `font-size-beauty--check-fonts` skips while applying or when NS cannot redisplay; `font-size-beauty--reapply-all` and external triggers (option/monitor/theme/frame changes) arriving during `apply` set `font-size-beauty--reapply-pending` so a single readjustment is scheduled once `apply` exits.
4. `font-size-beauty-diag` also runs one `(redisplay t)` on visible NS frames (when `inhibit-redisplay` is `nil`) before its `font-at` probes.

This adds zero redisplay overhead on Linux and Windows, avoids repeated redisplays during long `font-at` loops on macOS NS, and settles pending `face_change` state before the first `font-at` after a face invalidation, or skips `font-at` when it cannot.


## Bug 2: `face_at_string_position` NULL Dereference After `set-fontset-font` / `clear-face-cache`

### Symptom and Reproduction Conditions

- Originally encountered on macOS Emacs 31.1 (NS port) when opening a third graphical frame (`C-x 5 2`), crashing in `face_at_string_position` ← `Ffont_at` with `EXC_BAD_ACCESS` at `0x00000000000000a0` (`SIGSEGV`).
- Subsequently reproduced without `font-size-beauty` on Linux (Emacs 29.3 and 31.1) with a minimal script: open more than 10 fonts (`open-font`), select a secondary frame, call `(set-fontset-font nil '(#x10fffe . #x10ffff) nil)`, and call `(font-at 0 nil "a")` before any redisplay.
- Right after `clear-face-cache`, one frame is enough. On Linux (Emacs 29.3, `emacs -Q`), this ends with `SIGSEGV`:

  ```elisp
  (let ((count 0))
    (dolist (font (list-fonts (font-spec :spacing 100) nil 40))
      (when (< count 14)
        (ignore-errors (open-font font 15) (setq count (1+ count)))))
    (clear-face-cache t)
    (font-at 0 nil "a"))
  ```


### C-Level Structural Factors (GNU Emacs 31.1)

1. When more than 10 fonts (`CLEAR_FONT_TABLE_NFONTS`) are open, `free_realized_fontsets` (`src/fontset.c`, lines 1336–1350) calls `Fclear_face_cache (Qt)`, freeing realized faces across all frames, and then calls `recompute_basic_faces` on only the first matching frame in `Vfontset_table` before breaking out of the loop (`clear-face-cache` itself recomputes zero frames). [^1]
2. Other frames are left with `DEFAULT_FACE_ID` pointing to `NULL` until the next redisplay.
3. Unlike `face_at_buffer_position` (`src/xfaces.c`, lines 6961–6962), `face_at_string_position` (`src/xfaces.c`, lines 7144–7156)—which `font-at` invokes when passed a string—lacks a `FRAME_FACE_CACHE (f)->used == 0` guard and dereferences `base_face->lface` on a `NULL` pointer. [^2]


### Workaround in `font-size-beauty`

- All calls to `font-at` with a string are routed through `font-size-beauty--font-at` (and an independent copy `font-size-beauty-diag--font-at` in `font-size-beauty-diag.el`, which must run standalone).
- On graphical frames, the helper calls `(face-font 'default)` immediately before `font-at`. Internally `face-font` invokes `lookup_named_face`, which realizes the default face if missing without triggering a redisplay (< 1 microsecond when already realized). If `face-font` returns `nil`, `font-at` is skipped and `nil` is returned.
- Verified by GUI tests that open 30 fonts, call `clear-face-cache`, and call `font-size-beauty--font-at`.


## Bug 3: `font-info` Returns the Information of Another Font

### Symptom and Reproduction Conditions

- After a range that includes ASCII (such as `latin`) is set in the fontset of the frame with a font spec without a family, `font-info` returns the information of another font. The display does not change.
- Confirmed with Emacs 29.3 on Linux (X11), `emacs -Q`. The code below returned `(15 17)`, both for the same name `-PfEd-DejaVu Sans Mono-…-15-…`. The second result was the information of `Noto Sans CJK KR` at 17 px. `query-font` still returns 15 afterwards.

  ```elisp
  (let ((name (face-font 'default)))
    (list (aref (font-info name) 2)
          (progn (set-fontset-font nil 'latin (font-spec :registry "iso10646-1"))
                 (aref (font-info name) 2))))
  ```


### C-Level Structural Factors

1. Emacs registers the name of the default font as an alias of the fontset that it makes from that font (`fontset_from_font` in `src/fontset.c`). [^7]
2. Setting a range that includes ASCII with `set-fontset-font` replaces the ASCII font name of the fontset with the given spec (`Fset_fontset_font` in the same file). [^7]
3. `font-info` first looks for a fontset with the given name and, if there is one, opens a font by the ASCII font name of that fontset (`Ffont_info` in `src/font.c`). The name of the font matches the alias, so another font that fits the spec without a family is chosen. [^8]

Steps 2 and 3 are the same on the `master` branch as of 2026-12-30.


### Effect on `font-size-beauty`

`font-size-beauty--default-pixel-size` uses the value of `font-info`. With `latin` set in the fontset of the frame, `font-size-beauty-size` of 15 and 24 showed no effect, probably because Emacs uses another fontset once the height changes.

Without `font-size-beauty-size` there is an effect: with `pad`, `あ` was 15 px wide instead of the 18 px of two cells. The width with `rescale` was right. To avoid it, do not set `latin` in the fontset of the frame, or set `font-size-beauty-size`.


## Bug 4: `font-shape-gstring` Returns the Advance of Another Size

### Symptom and Reproduction Conditions

- After one family is opened in two sizes and many other families are used, shaping a character with a combining mark (such as a kana with a separate mark of voicing) gives it the advance of the other size.
- Confirmed with Emacs 29.3 on Linux (X11), cairo 1.18.0, and HarfBuzz 8.3.0, `emacs -Q`. Every value of the code below should be 15. In all 3 runs, 24 appeared from some point on.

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

- A character that was shaped before keeps the right value. The advances of `font-get-glyphs` are right too. Characters without combining marks do not take this path.


### Structural Factors (Inferred)

1. Emacs makes its HarfBuzz font from the `FT_Face` of the first use, and keeps using it (`fthbfont_begin_hb_font` in `src/ftfont.c`). [^9]
2. cairo keeps at most 10 `FT_Face` objects open. Beyond that, it closes a random one that is not in use (`MAX_OPEN_FACES` in `src/cairo-ft-font.c`). [^10]
3. When a closed family is used again, cairo opens a new `FT_Face`. The size is then set on the new one, and the old one, which the HarfBuzz font of Emacs refers to, keeps the size of its last use.

Step 3 is inferred from 1 and 2. It fits that the problem appears only after many other families, and at a different point in each run. It has not been confirmed with a C debugger. Step 1 is the same on the `master` branch as of 2026-12-30.


### Effect on `font-size-beauty`

Characters with combining marks can get a wrong width with both `rescale` and `pad`. There is no workaround, because no way was found to repair the internal state of Emacs from Lisp: `clear-font-cache` and `clear-composition-cache` did not always help. The tests leave such strings out (`font-size-beauty-tests--cluster-p`).


## Related macOS Behavior (Unresolved Upstream Cause)

- **Default face weight resetting right after startup**: Observed on macOS right after startup (exact cause unknown). As a mitigation, `font-size-beauty` re-runs adjustment on `window-setup-hook` and retries up to twice per frame if the applied weight reverts (`font-size-beauty--weight-lost-p`).


## References

[^1]: GNU Emacs 31.1 source `src/fontset.c` (lines 919–1031, 1302–1352), <https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/fontset.c> (accessed 2026-11-27)
[^2]: GNU Emacs 31.1 source `src/xfaces.c` (lines 731–803, 5108–5135, 6955–6966, 7144–7156), <https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/xfaces.c> (accessed 2026-11-27)
[^3]: GNU Emacs 31.1 source `src/font.c` (lines 3219–3360, 3823–3889), <https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/font.c> (accessed 2026-11-27)
[^4]: GNU Emacs 31.1 source `src/xdisp.c` (lines 3269–3285), <https://github.com/emacs-mirror/emacs/blob/emacs-31.1/src/xdisp.c> (accessed 2026-11-27)
[^5]: GNU Emacs commit `bc3b33c8bc`, "Prevent reuse of closed font objects (bug#82201) (bug#82057)" (2026-11-10), <https://github.com/emacs-mirror/emacs/commit/bc3b33c8bc> (accessed 2026-11-27)
[^6]: GNU Emacs commit `4587e776a0`, "Make redisplay safer in NS while resizing and dragging (bug#81619)" (2026-11-10), <https://github.com/emacs-mirror/emacs/commit/4587e776a0> (accessed 2026-11-27)
[^7]: GNU Emacs 29.3 source `src/fontset.c` (`Fset_fontset_font`, `fontset_from_font`), <https://github.com/emacs-mirror/emacs/blob/emacs-29.3/src/fontset.c> (accessed 2026-12-30)
[^8]: GNU Emacs 29.3 source `src/font.c` (`Ffont_info`), <https://github.com/emacs-mirror/emacs/blob/emacs-29.3/src/font.c> (accessed 2026-12-30)
[^9]: GNU Emacs 29.3 source `src/ftfont.c` (`fthbfont_begin_hb_font`), <https://github.com/emacs-mirror/emacs/blob/emacs-29.3/src/ftfont.c> (accessed 2026-12-30)
[^10]: cairo 1.18.0 source `src/cairo-ft-font.c` (lines 114, 736–752), <https://cairographics.org/releases/cairo-1.18.0.tar.xz> (accessed 2026-12-30)
