src_dir := "src"
build_dir := "build"
exe := "build/orbitance"

_ensure_dir:
	@mkdir -p {{build_dir}}

build: _ensure_dir
	odin build {{src_dir}} -out:{{exe}} -debug
run: build
	setsid "./{{exe}}"

build-release: _ensure_dir
	odin build {{src_dir}} -out:{{exe}} -o:speed
run-release: build-release
	setsid "./{{exe}}"
clean:
	@rm -f {{exe}}
