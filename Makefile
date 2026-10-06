.PHONY: tracker

TRACKER_ADDR ?= 127.0.0.1:8765
TRACKER_BROWSER ?= Safari

# Serve the .scratch issue tracker and open it in a new browser window.
# Override with: make tracker TRACKER_BROWSER="Google Chrome" TRACKER_ADDR=127.0.0.1:9000
tracker:
	go run -C _scripts/tracker . -addr '$(TRACKER_ADDR)' -open '$(TRACKER_BROWSER)'
