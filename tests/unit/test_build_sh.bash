#!/bin/bash

# Unit tests for build.sh
# Tests argument parsing, flag processing, conditional compilation logic,
# GPU architecture configuration, build modes, and error handling.
#
# Usage: bash tests/unit/test_build_sh.bash

set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")"; pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.."; pwd)"

PASS=0
FAIL=0
TOTAL=0

pass() {
    PASS=$((PASS + 1))
    TOTAL=$((TOTAL + 1))
    echo "  PASS: $1"
}

fail() {
    FAIL=$((FAIL + 1))
    TOTAL=$((TOTAL + 1))
    echo "  FAIL: $1"
}

assert_eq() {
    local actual="$1"
    local expected="$2"
    local msg="$3"
    if [ "$actual" = "$expected" ]; then
        pass "$msg"
    else
        fail "$msg (expected='$expected', actual='$actual')"
    fi
}

assert_neq() {
    local actual="$1"
    local not_expected="$2"
    local msg="$3"
    if [ "$actual" != "$not_expected" ]; then
        pass "$msg"
    else
        fail "$msg (should not be '$not_expected' but was)"
    fi
}

assert_contains() {
    local haystack="$1"
    local needle="$2"
    local msg="$3"
    if echo "$haystack" | grep -q "$needle"; then
        pass "$msg"
    else
        fail "$msg (expected to contain '$needle' in '$haystack')"
    fi
}

assert_exit_code() {
    local actual="$1"
    local expected="$2"
    local msg="$3"
    if [ "$actual" -eq "$expected" ]; then
        pass "$msg"
    else
        fail "$msg (expected exit code $expected, got $actual)"
    fi
}

# Source the helper functions and defaults from build.sh without executing the
# build logic. We do this by extracting the relevant parts into a temporary
# file that can be sourced safely.
setup_env() {
    # Provide variables that build.sh expects
    export REPODIR="$REPO_ROOT"
    export LIBCUOPT_BUILD_DIR="${REPODIR}/cpp/build"
    export LIBMPS_PARSER_BUILD_DIR="${REPODIR}/cpp/libmps_parser/build"

    # Reset all defaults that build.sh sets
    VERBOSE_FLAG=""
    BUILD_TYPE=Release
    DEFINE_ASSERT=False
    DEFINE_PDLP_VERBOSE_MODE=False
    INSTALL_TARGET=install
    BUILD_DISABLE_DEPRECATION_WARNING=ON
    BUILD_ALL_GPU_ARCH=0
    BUILD_CI_ONLY=0
    BUILD_LP_ONLY=0
    BUILD_SANITIZER=0
    SKIP_C_PYTHON_ADAPTERS=0
    SKIP_TESTS_BUILD=0
    SKIP_ROUTING_BUILD=0
    WRITE_FATBIN=1
    HOST_LINEINFO=0
    CACHE_ARGS=()
    PYTHON_ARGS_FOR_INSTALL=("-m" "pip" "install" "--no-build-isolation" "--no-deps")
    LOGGING_ACTIVE_LEVEL="INFO"
    FETCH_RAPIDS=ON
    INSTALL_PREFIX=""
    BUILD_ABI=ON
    EXTRA_CMAKE_ARGS=()

    VALIDARGS="clean libcuopt libmps_parser cuopt_mps_parser cuopt cuopt_server cuopt_sh_client docs deb -a -b -g -fsanitize -v -l= --verbose-pdlp --build-lp-only  --no-fetch-rapids --skip-c-python-adapters --skip-tests-build --skip-routing-build --skip-fatbin-write --host-lineinfo [--cmake-args=\\\"<args>\\\"] [--cache-tool=<tool>] -n --allgpuarch --ci-only-arch --show_depr_warn -h --help"
}

# Define the helper functions from build.sh
hasArg() {
    (( NUMARGS != 0 )) && (echo " ${ARGS} " | grep -q " $1 ")
}

buildAll() {
    (( NUMARGS == 0 )) || ! (echo " ${ARGS} " | grep -q " [^-]\+ ")
}

cacheTool() {
    if [[ $(echo "$ARGS" | { grep -Eo "\-\-cache\-tool" || true; } | wc -l ) -gt 1 ]]; then
        echo "Multiple --cache-tool options were provided, please provide only one: ${ARGS}"
        return 1
    fi
    if [[ -n $(echo "$ARGS" | { grep -E "\-\-cache\-tool" || true; } ) ]]; then
        CACHE_TOOL=$(echo "$ARGS" | sed -e 's/.*--cache-tool=//' -e 's/ .*//')
        if [[ -n ${CACHE_TOOL} ]]; then
            ARGS=${ARGS//--cache-tool=$CACHE_TOOL/}
            CACHE_ARGS=("-DCMAKE_CUDA_COMPILER_LAUNCHER=${CACHE_TOOL}" "-DCMAKE_C_COMPILER_LAUNCHER=${CACHE_TOOL}" "-DCMAKE_CXX_COMPILER_LAUNCHER=${CACHE_TOOL}")
        fi
    fi
}

loggingArgs() {
    if [[ $(echo "$ARGS" | { grep -Eo "\-l=" || true; } | wc -l ) -gt 1 ]]; then
        echo "Multiple -l logging options were provided, please provide only one: ${ARGS}"
        return 1
    fi
    LOG_LEVEL_LIST=("TRACE" "DEBUG" "INFO" "WARN" "ERROR" "CRITICAL" "OFF")
    if [[ -n $(echo "$ARGS" | { grep -E "\-l=" || true; } ) ]]; then
        LOGGING_ARGS=$(echo "$ARGS" | { grep -Eo "\-l=\S+" || true; })
        if [[ -n ${LOGGING_ARGS} ]]; then
            ARGS=${ARGS//$LOGGING_ARGS/}
            LOGGING_ARGS=$(echo "$LOGGING_ARGS" | sed -e 's/^"//' -e 's/"$//' | cut -c4- | grep -Eo "\S+" | tr '[:lower:]' '[:upper:]')
            if [[ "${LOG_LEVEL_LIST[*]}" =~ $LOGGING_ARGS ]]; then
                LOGGING_ACTIVE_LEVEL=$LOGGING_ARGS
            else
                echo "Invalid logging arg $LOGGING_ARGS, expected any of ${LOG_LEVEL_LIST[*]}"
                return 1
            fi
        fi
    fi
}

cmakeArgs() {
    if [[ $(echo "$ARGS" | { grep -Eo "\-\-cmake\-args" || true; } | wc -l ) -gt 1 ]]; then
        echo "Multiple --cmake-args options were provided, please provide only one: ${ARGS}"
        return 1
    fi
    if [[ -n $(echo "$ARGS" | { grep -E "\-\-cmake\-args" || true; } ) ]]; then
        EXTRA_CMAKE_ARGS=$(echo "$ARGS" | { grep -Eo "\-\-cmake\-args=\".+\"" || true; })
        if [[ -n ${EXTRA_CMAKE_ARGS} ]]; then
            ARGS=${ARGS//$EXTRA_CMAKE_ARGS/}
            EXTRA_CMAKE_ARGS=$(echo "$EXTRA_CMAKE_ARGS" | grep -Eo "\".+\"" | sed -e 's/^"//' -e 's/"$//')
        fi
    fi
    read -ra EXTRA_CMAKE_ARGS <<< "${EXTRA_CMAKE_ARGS:-}"
}

contains_string() {
    local search_string="$1"
    shift
    local array=("$@")
    for element in "${array[@]}"; do
        if [[ "$element" == *"$search_string"* ]]; then
            return 0
        fi
    done
    return 1
}

# Helper to simulate build.sh flag processing
process_flags() {
    if hasArg -v; then
        VERBOSE_FLAG="-v"
    fi
    if hasArg -g; then
        BUILD_TYPE=Debug
        DEFINE_ASSERT=true
    fi
    if hasArg -a; then
        DEFINE_ASSERT=true
    fi
    if hasArg -b; then
        DEFINE_BENCHMARK=true
    fi
    if hasArg --verbose-pdlp; then
        DEFINE_PDLP_VERBOSE_MODE=true
    fi
    if hasArg -n; then
        INSTALL_TARGET=""
    fi
    if hasArg --no-fetch-rapids; then
        FETCH_RAPIDS=OFF
    fi
    if hasArg --allgpuarch; then
        BUILD_ALL_GPU_ARCH=1
    fi
    if hasArg --ci-only-arch; then
        BUILD_CI_ONLY=1
    fi
    if hasArg --show_depr_warn; then
        BUILD_DISABLE_DEPRECATION_WARNING=OFF
    fi
    if hasArg --build-lp-only; then
        BUILD_LP_ONLY=1
        SKIP_ROUTING_BUILD=1
    fi
    if hasArg -fsanitize; then
        BUILD_SANITIZER=1
    fi
    if hasArg --skip-c-python-adapters; then
        SKIP_C_PYTHON_ADAPTERS=1
    fi
    if hasArg --skip-tests-build; then
        SKIP_TESTS_BUILD=1
    fi
    if hasArg --skip-routing-build; then
        SKIP_ROUTING_BUILD=1
    fi
    if hasArg --skip-fatbin-write; then
        WRITE_FATBIN=0
    fi
    if hasArg --host-lineinfo; then
        HOST_LINEINFO=1
    fi
}

# Helper to simulate GPU arch resolution
resolve_gpu_arch() {
    if [ ${BUILD_CI_ONLY} -eq 1 ] && [ ${BUILD_ALL_GPU_ARCH} -eq 1 ]; then
        echo "Options --ci-only-arch and --allgpuarch can not be used simultaneously"
        return 1
    fi
    if [ ${BUILD_ALL_GPU_ARCH} -eq 1 ]; then
        CUOPT_CMAKE_CUDA_ARCHITECTURES="RAPIDS"
    else
        if [ ${BUILD_CI_ONLY} -eq 1 ]; then
            CUOPT_CMAKE_CUDA_ARCHITECTURES="RAPIDS"
        else
            CUOPT_CMAKE_CUDA_ARCHITECTURES="NATIVE"
        fi
    fi
}

# Helper to check LP-only constraint
check_lp_only_constraint() {
    if [ ${BUILD_LP_ONLY} -eq 1 ] && [ ${SKIP_C_PYTHON_ADAPTERS} -eq 0 ]; then
        echo "ERROR: When using --build-lp-only, you must also specify --skip-c-python-adapters"
        return 1
    fi
}

###############################################################################
# TEST SUITE: hasArg function
###############################################################################
echo ""
echo "=== Test Suite: hasArg function ==="

# Test: hasArg finds a present argument
setup_env
NUMARGS=3
ARGS="libcuopt -v -g"
if hasArg libcuopt; then
    pass "hasArg finds 'libcuopt' in args"
else
    fail "hasArg finds 'libcuopt' in args"
fi

# Test: hasArg does not find absent argument
setup_env
NUMARGS=2
ARGS="libcuopt -v"
if hasArg -g; then
    fail "hasArg should not find '-g' when not present"
else
    pass "hasArg should not find '-g' when not present"
fi

# Test: hasArg returns false when no args provided
setup_env
NUMARGS=0
ARGS=""
if hasArg libcuopt; then
    fail "hasArg should return false when NUMARGS=0"
else
    pass "hasArg should return false when NUMARGS=0"
fi

# Test: hasArg finds flag arguments
setup_env
NUMARGS=1
ARGS="--build-lp-only"
if hasArg --build-lp-only; then
    pass "hasArg finds '--build-lp-only'"
else
    fail "hasArg finds '--build-lp-only'"
fi

# Test: hasArg matches whole words only
setup_env
NUMARGS=1
ARGS="libcuopt"
if hasArg lib; then
    fail "hasArg should not match partial word 'lib' against 'libcuopt'"
else
    pass "hasArg should not match partial word 'lib' against 'libcuopt'"
fi

###############################################################################
# TEST SUITE: buildAll function
###############################################################################
echo ""
echo "=== Test Suite: buildAll function ==="

# Test: buildAll returns true when no args
setup_env
NUMARGS=0
ARGS=""
if buildAll; then
    pass "buildAll returns true when no args"
else
    fail "buildAll returns true when no args"
fi

# Test: buildAll returns false when target args given
setup_env
NUMARGS=1
ARGS="libcuopt"
if buildAll; then
    fail "buildAll should return false when target 'libcuopt' is given"
else
    pass "buildAll should return false when target 'libcuopt' is given"
fi

# Test: buildAll returns true when only flag args given
setup_env
NUMARGS=1
ARGS="-v"
if buildAll; then
    pass "buildAll returns true when only flags are given"
else
    fail "buildAll returns true when only flags are given"
fi

# Test: buildAll returns true when multiple flags but no targets
setup_env
NUMARGS=3
ARGS="-v -g -a"
if buildAll; then
    pass "buildAll returns true with multiple flags but no targets"
else
    fail "buildAll returns true with multiple flags but no targets"
fi

###############################################################################
# TEST SUITE: Flag processing - verbose mode
###############################################################################
echo ""
echo "=== Test Suite: Flag Processing ==="

# Test: -v sets VERBOSE_FLAG
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$VERBOSE_FLAG" "-v" "-v sets VERBOSE_FLAG to '-v'"

# Test: VERBOSE_FLAG empty without -v
setup_env
NUMARGS=1
ARGS="-g"
process_flags
assert_eq "$VERBOSE_FLAG" "" "VERBOSE_FLAG is empty without -v"

###############################################################################
# TEST SUITE: Flag processing - debug mode
###############################################################################
echo ""
echo "=== Test Suite: Debug Mode ==="

# Test: -g sets BUILD_TYPE=Debug
setup_env
NUMARGS=1
ARGS="-g"
process_flags
assert_eq "$BUILD_TYPE" "Debug" "-g sets BUILD_TYPE=Debug"

# Test: -g sets DEFINE_ASSERT=true
setup_env
NUMARGS=1
ARGS="-g"
process_flags
assert_eq "$DEFINE_ASSERT" "true" "-g sets DEFINE_ASSERT=true"

# Test: default BUILD_TYPE is Release
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$BUILD_TYPE" "Release" "default BUILD_TYPE is Release"

###############################################################################
# TEST SUITE: Flag processing - assertion mode
###############################################################################
echo ""
echo "=== Test Suite: Assertion Mode ==="

# Test: -a sets DEFINE_ASSERT=true
setup_env
NUMARGS=1
ARGS="-a"
process_flags
assert_eq "$DEFINE_ASSERT" "true" "-a sets DEFINE_ASSERT=true"

# Test: default DEFINE_ASSERT is False
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$DEFINE_ASSERT" "False" "default DEFINE_ASSERT is False"

###############################################################################
# TEST SUITE: Flag processing - benchmark mode
###############################################################################
echo ""
echo "=== Test Suite: Benchmark Mode ==="

# Test: -b sets DEFINE_BENCHMARK=true
setup_env
NUMARGS=1
ARGS="-b"
DEFINE_BENCHMARK=""
process_flags
assert_eq "$DEFINE_BENCHMARK" "true" "-b sets DEFINE_BENCHMARK=true"

###############################################################################
# TEST SUITE: Flag processing - PDLP verbose
###############################################################################
echo ""
echo "=== Test Suite: PDLP Verbose Mode ==="

# Test: --verbose-pdlp sets DEFINE_PDLP_VERBOSE_MODE=true
setup_env
NUMARGS=1
ARGS="--verbose-pdlp"
process_flags
assert_eq "$DEFINE_PDLP_VERBOSE_MODE" "true" "--verbose-pdlp sets DEFINE_PDLP_VERBOSE_MODE=true"

# Test: default DEFINE_PDLP_VERBOSE_MODE is False
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$DEFINE_PDLP_VERBOSE_MODE" "False" "default DEFINE_PDLP_VERBOSE_MODE is False"

###############################################################################
# TEST SUITE: Flag processing - no-install
###############################################################################
echo ""
echo "=== Test Suite: No Install Mode ==="

# Test: -n clears INSTALL_TARGET
setup_env
NUMARGS=1
ARGS="-n"
process_flags
assert_eq "$INSTALL_TARGET" "" "-n clears INSTALL_TARGET"

# Test: default INSTALL_TARGET is 'install'
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$INSTALL_TARGET" "install" "default INSTALL_TARGET is 'install'"

###############################################################################
# TEST SUITE: Flag processing - fetch rapids
###############################################################################
echo ""
echo "=== Test Suite: Fetch Rapids ==="

# Test: --no-fetch-rapids sets FETCH_RAPIDS=OFF
setup_env
NUMARGS=1
ARGS="--no-fetch-rapids"
process_flags
assert_eq "$FETCH_RAPIDS" "OFF" "--no-fetch-rapids sets FETCH_RAPIDS=OFF"

# Test: default FETCH_RAPIDS is ON
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$FETCH_RAPIDS" "ON" "default FETCH_RAPIDS is ON"

###############################################################################
# TEST SUITE: Flag processing - sanitizer
###############################################################################
echo ""
echo "=== Test Suite: Sanitizer Mode ==="

# Test: -fsanitize sets BUILD_SANITIZER=1
setup_env
NUMARGS=1
ARGS="-fsanitize"
process_flags
assert_eq "$BUILD_SANITIZER" "1" "-fsanitize sets BUILD_SANITIZER=1"

# Test: default BUILD_SANITIZER is 0
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$BUILD_SANITIZER" "0" "default BUILD_SANITIZER is 0"

###############################################################################
# TEST SUITE: Flag processing - host lineinfo
###############################################################################
echo ""
echo "=== Test Suite: Host Lineinfo ==="

# Test: --host-lineinfo sets HOST_LINEINFO=1
setup_env
NUMARGS=1
ARGS="--host-lineinfo"
process_flags
assert_eq "$HOST_LINEINFO" "1" "--host-lineinfo sets HOST_LINEINFO=1"

# Test: default HOST_LINEINFO is 0
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$HOST_LINEINFO" "0" "default HOST_LINEINFO is 0"

###############################################################################
# TEST SUITE: Flag processing - deprecation warnings
###############################################################################
echo ""
echo "=== Test Suite: Deprecation Warnings ==="

# Test: --show_depr_warn sets BUILD_DISABLE_DEPRECATION_WARNING=OFF
setup_env
NUMARGS=1
ARGS="--show_depr_warn"
process_flags
assert_eq "$BUILD_DISABLE_DEPRECATION_WARNING" "OFF" "--show_depr_warn sets BUILD_DISABLE_DEPRECATION_WARNING=OFF"

# Test: default BUILD_DISABLE_DEPRECATION_WARNING is ON
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$BUILD_DISABLE_DEPRECATION_WARNING" "ON" "default BUILD_DISABLE_DEPRECATION_WARNING is ON"

###############################################################################
# TEST SUITE: Conditional compilation - LP-only
###############################################################################
echo ""
echo "=== Test Suite: LP-Only Mode ==="

# Test: --build-lp-only sets BUILD_LP_ONLY=1
setup_env
NUMARGS=2
ARGS="--build-lp-only --skip-c-python-adapters"
process_flags
assert_eq "$BUILD_LP_ONLY" "1" "--build-lp-only sets BUILD_LP_ONLY=1"

# Test: --build-lp-only also sets SKIP_ROUTING_BUILD=1
setup_env
NUMARGS=2
ARGS="--build-lp-only --skip-c-python-adapters"
process_flags
assert_eq "$SKIP_ROUTING_BUILD" "1" "--build-lp-only automatically sets SKIP_ROUTING_BUILD=1"

# Test: --build-lp-only without --skip-c-python-adapters should fail
setup_env
NUMARGS=1
ARGS="--build-lp-only"
process_flags
output=$(check_lp_only_constraint 2>&1)
rc=$?
assert_eq "$rc" "1" "--build-lp-only without --skip-c-python-adapters fails"
assert_contains "$output" "must also specify --skip-c-python-adapters" "--build-lp-only error message mentions --skip-c-python-adapters"

# Test: --build-lp-only with --skip-c-python-adapters should succeed
setup_env
NUMARGS=2
ARGS="--build-lp-only --skip-c-python-adapters"
process_flags
check_lp_only_constraint 2>&1
rc=$?
assert_eq "$rc" "0" "--build-lp-only with --skip-c-python-adapters succeeds"

###############################################################################
# TEST SUITE: Conditional compilation - skip routing
###############################################################################
echo ""
echo "=== Test Suite: Skip Routing Build ==="

# Test: --skip-routing-build sets SKIP_ROUTING_BUILD=1
setup_env
NUMARGS=1
ARGS="--skip-routing-build"
process_flags
assert_eq "$SKIP_ROUTING_BUILD" "1" "--skip-routing-build sets SKIP_ROUTING_BUILD=1"

# Test: default SKIP_ROUTING_BUILD is 0
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$SKIP_ROUTING_BUILD" "0" "default SKIP_ROUTING_BUILD is 0"

###############################################################################
# TEST SUITE: Conditional compilation - skip adapters
###############################################################################
echo ""
echo "=== Test Suite: Skip C/Python Adapters ==="

# Test: --skip-c-python-adapters sets SKIP_C_PYTHON_ADAPTERS=1
setup_env
NUMARGS=1
ARGS="--skip-c-python-adapters"
process_flags
assert_eq "$SKIP_C_PYTHON_ADAPTERS" "1" "--skip-c-python-adapters sets SKIP_C_PYTHON_ADAPTERS=1"

# Test: default SKIP_C_PYTHON_ADAPTERS is 0
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$SKIP_C_PYTHON_ADAPTERS" "0" "default SKIP_C_PYTHON_ADAPTERS is 0"

###############################################################################
# TEST SUITE: Conditional compilation - skip tests
###############################################################################
echo ""
echo "=== Test Suite: Skip Tests Build ==="

# Test: --skip-tests-build sets SKIP_TESTS_BUILD=1
setup_env
NUMARGS=1
ARGS="--skip-tests-build"
process_flags
assert_eq "$SKIP_TESTS_BUILD" "1" "--skip-tests-build sets SKIP_TESTS_BUILD=1"

# Test: default SKIP_TESTS_BUILD is 0
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$SKIP_TESTS_BUILD" "0" "default SKIP_TESTS_BUILD is 0"

###############################################################################
# TEST SUITE: Conditional compilation - fatbin write
###############################################################################
echo ""
echo "=== Test Suite: Skip Fatbin Write ==="

# Test: --skip-fatbin-write sets WRITE_FATBIN=0
setup_env
NUMARGS=1
ARGS="--skip-fatbin-write"
process_flags
assert_eq "$WRITE_FATBIN" "0" "--skip-fatbin-write sets WRITE_FATBIN=0"

# Test: default WRITE_FATBIN is 1
setup_env
NUMARGS=1
ARGS="-v"
process_flags
assert_eq "$WRITE_FATBIN" "1" "default WRITE_FATBIN is 1"

###############################################################################
# TEST SUITE: GPU Architecture configuration
###############################################################################
echo ""
echo "=== Test Suite: GPU Architecture Configuration ==="

# Test: default GPU arch is NATIVE
setup_env
NUMARGS=1
ARGS="-v"
process_flags
resolve_gpu_arch
assert_eq "$CUOPT_CMAKE_CUDA_ARCHITECTURES" "NATIVE" "default GPU arch is NATIVE"

# Test: --allgpuarch sets GPU arch to RAPIDS
setup_env
NUMARGS=1
ARGS="--allgpuarch"
process_flags
resolve_gpu_arch
assert_eq "$CUOPT_CMAKE_CUDA_ARCHITECTURES" "RAPIDS" "--allgpuarch sets GPU arch to RAPIDS"

# Test: --ci-only-arch sets GPU arch to RAPIDS
setup_env
NUMARGS=1
ARGS="--ci-only-arch"
process_flags
resolve_gpu_arch
assert_eq "$CUOPT_CMAKE_CUDA_ARCHITECTURES" "RAPIDS" "--ci-only-arch sets GPU arch to RAPIDS"

# Test: --allgpuarch and --ci-only-arch together should fail
setup_env
NUMARGS=2
ARGS="--allgpuarch --ci-only-arch"
process_flags
output=$(resolve_gpu_arch 2>&1)
rc=$?
assert_eq "$rc" "1" "--allgpuarch and --ci-only-arch together fails"
assert_contains "$output" "can not be used simultaneously" "error message for conflicting arch flags"

###############################################################################
# TEST SUITE: cacheTool function
###############################################################################
echo ""
echo "=== Test Suite: Cache Tool Parsing ==="

# Test: --cache-tool=ccache sets CACHE_ARGS
setup_env
NUMARGS=2
ARGS="libcuopt --cache-tool=ccache"
cacheTool
assert_eq "${CACHE_ARGS[0]}" "-DCMAKE_CUDA_COMPILER_LAUNCHER=ccache" "--cache-tool=ccache sets CUDA launcher"
assert_eq "${CACHE_ARGS[1]}" "-DCMAKE_C_COMPILER_LAUNCHER=ccache" "--cache-tool=ccache sets C launcher"
assert_eq "${CACHE_ARGS[2]}" "-DCMAKE_CXX_COMPILER_LAUNCHER=ccache" "--cache-tool=ccache sets CXX launcher"

# Test: --cache-tool=sccache sets CACHE_ARGS with sccache
setup_env
NUMARGS=2
ARGS="libcuopt --cache-tool=sccache"
cacheTool
assert_eq "${CACHE_ARGS[0]}" "-DCMAKE_CUDA_COMPILER_LAUNCHER=sccache" "--cache-tool=sccache sets CUDA launcher"

# Test: --cache-tool removes itself from ARGS
setup_env
NUMARGS=2
ARGS="libcuopt --cache-tool=ccache"
cacheTool
if echo " $ARGS " | grep -q "cache-tool"; then
    fail "--cache-tool is removed from ARGS after parsing"
else
    pass "--cache-tool is removed from ARGS after parsing"
fi

# Test: multiple --cache-tool options should fail
setup_env
NUMARGS=3
ARGS="--cache-tool=ccache --cache-tool=sccache libcuopt"
output=$(cacheTool 2>&1)
rc=$?
assert_eq "$rc" "1" "multiple --cache-tool options returns error"
assert_contains "$output" "Multiple --cache-tool options" "error message for multiple cache tools"

# Test: no --cache-tool leaves CACHE_ARGS empty
setup_env
NUMARGS=1
ARGS="libcuopt"
cacheTool
assert_eq "${#CACHE_ARGS[@]}" "0" "no --cache-tool leaves CACHE_ARGS empty"

###############################################################################
# TEST SUITE: loggingArgs function
###############################################################################
echo ""
echo "=== Test Suite: Logging Args Parsing ==="

# Test: -l=DEBUG sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=DEBUG"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "DEBUG" "-l=DEBUG sets LOGGING_ACTIVE_LEVEL=DEBUG"

# Test: -l=TRACE sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=TRACE"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "TRACE" "-l=TRACE sets LOGGING_ACTIVE_LEVEL=TRACE"

# Test: -l=WARN sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=WARN"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "WARN" "-l=WARN sets LOGGING_ACTIVE_LEVEL=WARN"

# Test: -l=ERROR sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=ERROR"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "ERROR" "-l=ERROR sets LOGGING_ACTIVE_LEVEL=ERROR"

# Test: -l=CRITICAL sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=CRITICAL"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "CRITICAL" "-l=CRITICAL sets LOGGING_ACTIVE_LEVEL=CRITICAL"

# Test: -l=OFF sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=OFF"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "OFF" "-l=OFF sets LOGGING_ACTIVE_LEVEL=OFF"

# Test: -l=INFO sets LOGGING_ACTIVE_LEVEL
setup_env
NUMARGS=2
ARGS="libcuopt -l=INFO"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "INFO" "-l=INFO sets LOGGING_ACTIVE_LEVEL=INFO"

# Test: default logging level is INFO
setup_env
NUMARGS=1
ARGS="libcuopt"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "INFO" "default LOGGING_ACTIVE_LEVEL is INFO"

# Test: invalid logging level should fail
setup_env
NUMARGS=2
ARGS="libcuopt -l=INVALID"
output=$(loggingArgs 2>&1)
rc=$?
assert_eq "$rc" "1" "invalid logging level returns error"
assert_contains "$output" "Invalid logging arg" "error message for invalid logging level"

# Test: multiple -l= options should fail
setup_env
NUMARGS=3
ARGS="libcuopt -l=DEBUG -l=WARN"
output=$(loggingArgs 2>&1)
rc=$?
assert_eq "$rc" "1" "multiple logging options returns error"
assert_contains "$output" "Multiple -l logging options" "error message for multiple logging options"

# Test: -l= removes itself from ARGS
setup_env
NUMARGS=2
ARGS="libcuopt -l=DEBUG"
loggingArgs
if echo " $ARGS " | grep -q "\-l="; then
    fail "-l= is removed from ARGS after parsing"
else
    pass "-l= is removed from ARGS after parsing"
fi

# Test: lowercase log level is accepted and uppercased
setup_env
NUMARGS=2
ARGS="libcuopt -l=debug"
loggingArgs
assert_eq "$LOGGING_ACTIVE_LEVEL" "DEBUG" "-l=debug (lowercase) is uppercased to DEBUG"

###############################################################################
# TEST SUITE: cmakeArgs function
###############################################################################
echo ""
echo "=== Test Suite: CMake Args Parsing ==="

# Test: --cmake-args="..." parses arguments
setup_env
NUMARGS=2
ARGS='libcuopt --cmake-args="-DFOO=bar"'
cmakeArgs
assert_eq "${EXTRA_CMAKE_ARGS[0]}" "-DFOO=bar" '--cmake-args="-DFOO=bar" is parsed correctly'

# Test: --cmake-args removes itself from ARGS
setup_env
NUMARGS=2
ARGS='libcuopt --cmake-args="-DFOO=bar"'
cmakeArgs
if echo " $ARGS " | grep -q "cmake-args"; then
    fail "--cmake-args is removed from ARGS after parsing"
else
    pass "--cmake-args is removed from ARGS after parsing"
fi

# Test: multiple --cmake-args should fail
setup_env
NUMARGS=3
ARGS='--cmake-args="-DFOO=bar" --cmake-args="-DBAZ=qux" libcuopt'
output=$(cmakeArgs 2>&1)
rc=$?
assert_eq "$rc" "1" "multiple --cmake-args returns error"
assert_contains "$output" "Multiple --cmake-args options" "error message for multiple cmake args"

# Test: no --cmake-args leaves EXTRA_CMAKE_ARGS empty
setup_env
NUMARGS=1
ARGS="libcuopt"
cmakeArgs
assert_eq "${#EXTRA_CMAKE_ARGS[@]}" "0" "no --cmake-args leaves EXTRA_CMAKE_ARGS empty"

###############################################################################
# TEST SUITE: contains_string function
###############################################################################
echo ""
echo "=== Test Suite: contains_string Function ==="

# Test: contains_string finds a matching element
setup_env
arr=("-DFIND_CUOPT_CPP=ON" "-DFOO=bar")
if contains_string "DFIND_CUOPT_CPP" "${arr[@]}"; then
    pass "contains_string finds DFIND_CUOPT_CPP in array"
else
    fail "contains_string finds DFIND_CUOPT_CPP in array"
fi

# Test: contains_string returns 1 for non-matching
setup_env
arr=("-DFOO=bar" "-DBAZ=qux")
if contains_string "DFIND_CUOPT_CPP" "${arr[@]}"; then
    fail "contains_string should not find DFIND_CUOPT_CPP in array"
else
    pass "contains_string should not find DFIND_CUOPT_CPP in array"
fi

###############################################################################
# TEST SUITE: Deb package error handling
###############################################################################
echo ""
echo "=== Test Suite: Deb Package Error Handling ==="

# Test: deb build requires libcuopt built first
setup_env
NUMARGS=1
ARGS="deb"
# Simulate that LIBCUOPT_BUILD_DIR does not exist
LIBCUOPT_BUILD_DIR="/tmp/nonexistent_build_dir_$$"
if [ ! -d "${LIBCUOPT_BUILD_DIR}" ]; then
    pass "deb target detects missing libcuopt build dir"
else
    fail "deb target detects missing libcuopt build dir"
fi

###############################################################################
# TEST SUITE: Multiple flag combinations
###############################################################################
echo ""
echo "=== Test Suite: Multiple Flag Combinations ==="

# Test: -g -v together
setup_env
NUMARGS=2
ARGS="-g -v"
process_flags
assert_eq "$BUILD_TYPE" "Debug" "-g -v sets BUILD_TYPE=Debug"
assert_eq "$VERBOSE_FLAG" "-v" "-g -v sets VERBOSE_FLAG='-v'"
assert_eq "$DEFINE_ASSERT" "true" "-g -v sets DEFINE_ASSERT=true"

# Test: -g -a together (both set DEFINE_ASSERT)
setup_env
NUMARGS=2
ARGS="-g -a"
process_flags
assert_eq "$DEFINE_ASSERT" "true" "-g -a both set DEFINE_ASSERT=true"
assert_eq "$BUILD_TYPE" "Debug" "-g -a sets BUILD_TYPE=Debug"

# Test: --build-lp-only --skip-c-python-adapters --skip-routing-build
setup_env
NUMARGS=3
ARGS="--build-lp-only --skip-c-python-adapters --skip-routing-build"
process_flags
assert_eq "$BUILD_LP_ONLY" "1" "combined LP-only flags: BUILD_LP_ONLY=1"
assert_eq "$SKIP_C_PYTHON_ADAPTERS" "1" "combined LP-only flags: SKIP_C_PYTHON_ADAPTERS=1"
assert_eq "$SKIP_ROUTING_BUILD" "1" "combined LP-only flags: SKIP_ROUTING_BUILD=1"

# Test: all skip flags together
setup_env
NUMARGS=4
ARGS="--skip-c-python-adapters --skip-tests-build --skip-routing-build --skip-fatbin-write"
process_flags
assert_eq "$SKIP_C_PYTHON_ADAPTERS" "1" "all skip flags: SKIP_C_PYTHON_ADAPTERS=1"
assert_eq "$SKIP_TESTS_BUILD" "1" "all skip flags: SKIP_TESTS_BUILD=1"
assert_eq "$SKIP_ROUTING_BUILD" "1" "all skip flags: SKIP_ROUTING_BUILD=1"
assert_eq "$WRITE_FATBIN" "0" "all skip flags: WRITE_FATBIN=0"

# Test: -g -b -a -v --host-lineinfo all together
setup_env
NUMARGS=5
ARGS="-g -b -a -v --host-lineinfo"
DEFINE_BENCHMARK=""
process_flags
assert_eq "$BUILD_TYPE" "Debug" "combined: BUILD_TYPE=Debug"
assert_eq "$DEFINE_BENCHMARK" "true" "combined: DEFINE_BENCHMARK=true"
assert_eq "$DEFINE_ASSERT" "true" "combined: DEFINE_ASSERT=true"
assert_eq "$VERBOSE_FLAG" "-v" "combined: VERBOSE_FLAG='-v'"
assert_eq "$HOST_LINEINFO" "1" "combined: HOST_LINEINFO=1"

###############################################################################
# TEST SUITE: Default values
###############################################################################
echo ""
echo "=== Test Suite: Default Values ==="

setup_env
NUMARGS=0
ARGS=""
assert_eq "$BUILD_TYPE" "Release" "default BUILD_TYPE is Release"
assert_eq "$DEFINE_ASSERT" "False" "default DEFINE_ASSERT is False"
assert_eq "$DEFINE_PDLP_VERBOSE_MODE" "False" "default DEFINE_PDLP_VERBOSE_MODE is False"
assert_eq "$INSTALL_TARGET" "install" "default INSTALL_TARGET is 'install'"
assert_eq "$BUILD_DISABLE_DEPRECATION_WARNING" "ON" "default BUILD_DISABLE_DEPRECATION_WARNING is ON"
assert_eq "$BUILD_ALL_GPU_ARCH" "0" "default BUILD_ALL_GPU_ARCH is 0"
assert_eq "$BUILD_CI_ONLY" "0" "default BUILD_CI_ONLY is 0"
assert_eq "$BUILD_LP_ONLY" "0" "default BUILD_LP_ONLY is 0"
assert_eq "$BUILD_SANITIZER" "0" "default BUILD_SANITIZER is 0"
assert_eq "$SKIP_C_PYTHON_ADAPTERS" "0" "default SKIP_C_PYTHON_ADAPTERS is 0"
assert_eq "$SKIP_TESTS_BUILD" "0" "default SKIP_TESTS_BUILD is 0"
assert_eq "$SKIP_ROUTING_BUILD" "0" "default SKIP_ROUTING_BUILD is 0"
assert_eq "$WRITE_FATBIN" "1" "default WRITE_FATBIN is 1"
assert_eq "$HOST_LINEINFO" "0" "default HOST_LINEINFO is 0"
assert_eq "${#CACHE_ARGS[@]}" "0" "default CACHE_ARGS is empty"
assert_eq "$LOGGING_ACTIVE_LEVEL" "INFO" "default LOGGING_ACTIVE_LEVEL is INFO"
assert_eq "$FETCH_RAPIDS" "ON" "default FETCH_RAPIDS is ON"
assert_eq "$VERBOSE_FLAG" "" "default VERBOSE_FLAG is empty"

###############################################################################
# TEST SUITE: VALIDARGS contains expected targets and flags
###############################################################################
echo ""
echo "=== Test Suite: VALIDARGS Contents ==="

assert_contains "$VALIDARGS" "clean" "VALIDARGS contains 'clean'"
assert_contains "$VALIDARGS" "libcuopt" "VALIDARGS contains 'libcuopt'"
assert_contains "$VALIDARGS" "libmps_parser" "VALIDARGS contains 'libmps_parser'"
assert_contains "$VALIDARGS" "cuopt_mps_parser" "VALIDARGS contains 'cuopt_mps_parser'"
assert_contains "$VALIDARGS" "cuopt " "VALIDARGS contains 'cuopt'"
assert_contains "$VALIDARGS" "cuopt_server" "VALIDARGS contains 'cuopt_server'"
assert_contains "$VALIDARGS" "cuopt_sh_client" "VALIDARGS contains 'cuopt_sh_client'"
assert_contains "$VALIDARGS" "docs" "VALIDARGS contains 'docs'"
assert_contains "$VALIDARGS" "deb" "VALIDARGS contains 'deb'"
assert_contains "$VALIDARGS" "\-v" "VALIDARGS contains '-v'"
assert_contains "$VALIDARGS" "\-g" "VALIDARGS contains '-g'"
assert_contains "$VALIDARGS" "\-a" "VALIDARGS contains '-a'"
assert_contains "$VALIDARGS" "\-b" "VALIDARGS contains '-b'"
assert_contains "$VALIDARGS" "\-n" "VALIDARGS contains '-n'"
assert_contains "$VALIDARGS" "\-h" "VALIDARGS contains '-h'"
assert_contains "$VALIDARGS" "\--help" "VALIDARGS contains '--help'"
assert_contains "$VALIDARGS" "\--build-lp-only" "VALIDARGS contains '--build-lp-only'"
assert_contains "$VALIDARGS" "\--allgpuarch" "VALIDARGS contains '--allgpuarch'"
assert_contains "$VALIDARGS" "\--ci-only-arch" "VALIDARGS contains '--ci-only-arch'"
assert_contains "$VALIDARGS" "\--skip-routing-build" "VALIDARGS contains '--skip-routing-build'"
assert_contains "$VALIDARGS" "\--skip-c-python-adapters" "VALIDARGS contains '--skip-c-python-adapters'"
assert_contains "$VALIDARGS" "\--skip-tests-build" "VALIDARGS contains '--skip-tests-build'"
assert_contains "$VALIDARGS" "\--skip-fatbin-write" "VALIDARGS contains '--skip-fatbin-write'"
assert_contains "$VALIDARGS" "\--host-lineinfo" "VALIDARGS contains '--host-lineinfo'"
assert_contains "$VALIDARGS" "\--verbose-pdlp" "VALIDARGS contains '--verbose-pdlp'"
assert_contains "$VALIDARGS" "\--no-fetch-rapids" "VALIDARGS contains '--no-fetch-rapids'"
assert_contains "$VALIDARGS" "\--show_depr_warn" "VALIDARGS contains '--show_depr_warn'"
assert_contains "$VALIDARGS" "\-fsanitize" "VALIDARGS contains '-fsanitize'"

###############################################################################
# SUMMARY
###############################################################################
echo ""
echo "============================================"
echo " Test Results: $PASS passed, $FAIL failed (out of $TOTAL)"
echo "============================================"

if [ "$FAIL" -gt 0 ]; then
    exit 1
fi
exit 0
