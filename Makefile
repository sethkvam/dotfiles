.PHONY: tracker cabinet cabinet-build cabinet-rebuild cabinet-serve context-stack context-stack-page context-stack-test

TRACKER_ADDR ?= 127.0.0.1:8765
TRACKER_BROWSER ?= Safari

CABINET := _experiments/skill-catalog
CABINET_DB := $(CABINET)/data/catalog.sqlite3
CABINET_PORT ?= 4317
CABINET_ORIGIN ?= https://your-mac.your-tailnet.ts.net

CONTEXT_STACK := _scripts/context-stack
CONTEXT_STACK_PORT ?= 4331
CONTEXT_STACK_CWD ?= $(CURDIR)

# Serve the .scratch issue tracker and open it in a new browser window.
# Override with: make tracker TRACKER_BROWSER="Google Chrome" TRACKER_ADDR=127.0.0.1:9000
tracker:
	go run -C _scripts/tracker . -addr '$(TRACKER_ADDR)' -open '$(TRACKER_BROWSER)'

# Rescan skill sources into the skill cabinet database, keeping profiles and history.
cabinet-build:
	bun $(CABINET)/catalog.ts scan

# Start from an empty cabinet database. The old database and its WAL sidecars
# move to data/backup-<timestamp>/ because they hold profiles and Undo backups.
cabinet-rebuild:
	@if lsof -ti tcp:$(CABINET_PORT) >/dev/null 2>&1; then \
		echo "Stop the cabinet server on port $(CABINET_PORT) before rebuilding."; exit 1; fi
	@if [ -e '$(CABINET_DB)' ]; then \
		backup='$(CABINET)/data/backup-'$$(date +%Y%m%d-%H%M%S); \
		mkdir -p "$$backup" && mv '$(CABINET_DB)'* "$$backup"/ && echo "Moved old database to $$backup"; fi
	bun $(CABINET)/catalog.ts scan

# Rescan, then serve the cabinet at http://127.0.0.1:$(CABINET_PORT) and through
# the Tailscale HTTPS origin. Mac-only: make cabinet-serve CABINET_ORIGIN=
cabinet-serve:
	bun $(CABINET)/catalog.ts serve --port '$(CABINET_PORT)' $(if $(CABINET_ORIGIN),--allow-origin '$(CABINET_ORIGIN)')

# Shorthand for cabinet-serve.
cabinet: cabinet-serve

# Serve the Codex vs Claude context stack for a directory (default: this checkout)
# at http://127.0.0.1:$(CONTEXT_STACK_PORT); reloading the page rescans.
# Override with: make context-stack CONTEXT_STACK_CWD=~/code/other CONTEXT_STACK_PORT=4400
context-stack:
	python3 -B $(CONTEXT_STACK)/context_stack.py --cwd '$(CONTEXT_STACK_CWD)' --serve '$(CONTEXT_STACK_PORT)'

# Write a standalone page to $(CONTEXT_STACK)/context-stack.html (gitignored; it
# holds private configuration and a real session's first request).
context-stack-page:
	python3 -B $(CONTEXT_STACK)/context_stack.py --cwd '$(CONTEXT_STACK_CWD)'

# Run the context stack fixture tests on their own (python3 -B _scripts/check.py also runs them).
context-stack-test:
	python3 -B $(CONTEXT_STACK)/test_context_stack.py
