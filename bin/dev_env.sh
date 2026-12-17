#!/bin/sh
# Source this file before running JuliaPackages development commands.
export JULIAPACKAGES_DATA="${JULIAPACKAGES_DATA:?Set JULIAPACKAGES_DATA to the catalog data root}"
export JULIA_PKG_GC_AUTO=false
export JULIA_NUM_PRECOMPILE_TASKS=1
export JULIAPACKAGES_PG_SOCKET="$JULIAPACKAGES_DATA/tmp"
export JULIA_DEPOT_PATH="$JULIAPACKAGES_DATA/depot"
export npm_config_cache="$JULIAPACKAGES_DATA/npm"
export BUNDLE_PATH="$JULIAPACKAGES_DATA/bundle"
export GEM_HOME="$JULIAPACKAGES_DATA/gems"
export TMPDIR="$JULIAPACKAGES_DATA/tmp"
export PYTHONPYCACHEPREFIX="$JULIAPACKAGES_DATA/cache/pycache"
export XDG_CACHE_HOME="$JULIAPACKAGES_DATA/cache"
export RBENV_ROOT="$JULIAPACKAGES_DATA/rbenv"
export PATH="$JULIAPACKAGES_DATA/toolchains/bin:$GEM_HOME/bin:$PATH"
mkdir -p "$JULIA_DEPOT_PATH" "$npm_config_cache" "$BUNDLE_PATH" "$GEM_HOME" "$TMPDIR" "$XDG_CACHE_HOME"
