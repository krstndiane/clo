# Run `make help` for the list. Agents: run `make verify` before calling work done.
SIM ?= iPhone 17 Pro
LP := (
SIM_ID = $(shell xcrun simctl list devices available | grep -m1 -F "$(SIM) $(LP)" | grep -oE '[0-9A-F-]{36}')
XCB = xcodebuild -project app/CLO.xcodeproj -scheme CLO -destination 'id=$(SIM_ID)' -derivedDataPath /tmp/clo-dd -quiet
export JAVA_HOME ?= /opt/homebrew/opt/openjdk@17

.PHONY: help tokens check ios ios-test android kit verify

help:          ## List targets
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-10s %s\n", $$1, $$2}'

tokens:        ## Regenerate Swift, Kotlin and CSS tokens from kit/tokens.json
	python3 kit/gen.py

check:         ## Fail if generated tokens are stale
	python3 kit/gen.py --check

ios:           ## Generate the Xcode project and build for the Simulator
	cd app && xcodegen generate -q
	$(XCB) build

ios-test:      ## Run iOS unit tests
	cd app && xcodegen generate -q
	$(XCB) test

android:       ## Build the Android kit gallery APK
	cd android && ./gradlew -q :app:assembleDebug

kit:           ## Open the design system page
	open kit/index.html

verify: check ios-test android  ## Everything an agent must pass before done

.PHONY: website
website: check ## Build the static landing page in dist/
	mkdir -p dist/kit
	cp kit/tokens.css kit/DMSans.ttf kit/DMSans-OFL.txt dist/kit/
	cp website/*.js website/*.webp website/*.png website/*.jpg dist/
	cp -R website/wardrobe dist/
	sed 's|\.\./kit/|kit/|g' website/site.css > dist/site.css
	sed 's|\.\./kit/|kit/|g' website/index.html > dist/index.html

.PHONY: deploy
deploy: website ## Publish dist/ to Cloudflare
	CLOUDFLARE_ACCOUNT_ID=2aff44e4abd1d46d64985579f6c65776 npx --yes wrangler@4.167.0 pages deploy dist --project-name clo-website --branch main
