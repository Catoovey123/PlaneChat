.PHONY: run test gui-test build self-test clean

run:
	python3 -m planechat_linux

test:
	python3 -m unittest discover -s tests -v

gui-test:
	xvfb-run -a python3 -m unittest discover -s tests -v

self-test:
	python3 -m planechat_linux --self-test

build:
	./build.sh

clean:
	rm -rf dist
	find . -name __pycache__ -type d -exec rm -rf {} + 2>/dev/null || true
