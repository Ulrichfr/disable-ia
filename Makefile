.PHONY: test test-web verify build app serve package

test:
	swift test

test-web:
	cd web && "$(HOME)/Library/Application Support/RAIW/venv/bin/python" -m unittest test_service.py

serve:
	scripts/serve.sh

verify:
	"$(HOME)/Library/Application Support/RAIW/venv/bin/python" scripts/verify-clean.py

package:
	scripts/package-all.sh

build:
	swift build -c release

app: build
	scripts/assemble-app.sh
