set shell := ["pwsh", "-NoProfile", "-c"]

src_dir := "src"
build_dir := "build"
exe := "build/orbitance.exe"

_ensure_dir:
    @if (-not (Test-Path {{build_dir}})) { New-Item -ItemType Directory {{build_dir}} | Out-Null }

build: _ensure_dir
    odin build {{src_dir}} -out:{{exe}} -o:speed

build-debug: _ensure_dir
    odin build {{src_dir}} -out:{{exe}} -debug

run: build
    ./{{exe}}

run-debug: build-debug
    ./{{exe}}

clean:
    @if (Test-Path {{exe}}) { Remove-Item {{exe}} }
