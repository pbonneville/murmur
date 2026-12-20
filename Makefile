.PHONY: build run clean

build:
	./scripts/build.sh

run: build
	open "build/Murmur.app"

clean:
	rm -rf .build build
