# Development tasks of font-size-beauty.
EMACS ?= emacs

.PHONY: all compile checkdoc lint test gui-test clean

# lint needs LINT_LOAD_PATH (see below), so it is not part of all.
all: compile checkdoc test

# A warning fails the build.
compile:
	$(EMACS) -Q --batch -L . --eval '(setq byte-compile-error-on-warn t)' \
	  -f batch-byte-compile font-size-beauty.el font-size-beauty-diag.el

# checkdoc prints its findings and exits with 0, so any output fails here.
checkdoc:
	@out="$$($(EMACS) -Q --batch \
	  --eval '(checkdoc-file "font-size-beauty.el")' \
	  --eval '(checkdoc-file "font-size-beauty-diag.el")' 2>&1)"; \
	if [ -n "$$out" ]; then echo "$$out"; exit 1; fi

# package-lint, the checker of MELPA.  Give the load path of package-lint and
# its dependencies, for example
#   make lint LINT_LOAD_PATH="-L /path/package-lint -L /path/compat"
lint:
	$(EMACS) -Q --batch $(LINT_LOAD_PATH) -l package-lint \
	  --eval '(setq package-lint-main-file "font-size-beauty.el")' \
	  -f package-lint-batch-and-exit font-size-beauty.el \
	  font-size-beauty-diag.el

# Tests that need no display.
# load-prefer-newer: a stale .elc must not be tested after an edit.
test:
	$(EMACS) -Q --batch -L . --eval '(setq load-prefer-newer t)' \
	  -l test/font-size-beauty-tests.el \
	  -f ert-run-tests-batch-and-exit

# Tests that need a graphical frame (Xvfb).
gui-test:
	bash scripts/run-gui-tests.sh

clean:
	rm -f font-size-beauty.elc font-size-beauty-diag.elc
