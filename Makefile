LUA_FILES := $(shell find . -name "*.lua" -not -path "*/data/*" -not -path "*/.git/*" -not -name "nil.lua")
MD_FILES  := $(shell find . -name "*.md" -not -path "*/data/*" -not -path "*/.git/*")

export VIMRUNTIME ?= $(shell nvim --clean --headless -c 'echo $$VIMRUNTIME' -c q 2>&1)

.PHONY: format format-lua format-md lint lint-lua check bench bench-profile

format: format-lua format-md

format-lua:
	stylua $(LUA_FILES)

format-md:
	dprint fmt $(MD_FILES)

lint: lint-lua

lint-lua:
	stylua --check $(LUA_FILES)
	emmylua_check .

check: format lint

BENCH_RUNS ?= 10

bench:
	nvim -l scripts/bench/run.lua $(BENCH_RUNS)

bench-profile:
	nvim -l scripts/bench/run.lua profile $(FILE)
