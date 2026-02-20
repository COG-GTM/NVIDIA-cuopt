"""Unit tests for CMake configuration files.

Tests verify that CMakeLists.txt files have correct build options,
conditional module inclusion, and logging level configuration.
"""

import os
import re

import pytest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
CPP_CMAKE = os.path.join(REPO_ROOT, "cpp", "CMakeLists.txt")
SRC_CMAKE = os.path.join(REPO_ROOT, "cpp", "src", "CMakeLists.txt")
RAPIDS_CONFIG = os.path.join(REPO_ROOT, "cmake", "rapids_config.cmake")


def read_file(path):
    with open(path, "r") as f:
        return f.read()


class TestCppCMakeListsBuildOptions:
    """Tests for build options defined in cpp/CMakeLists.txt."""

    def test_cmake_file_exists(self):
        assert os.path.isfile(CPP_CMAKE)

    def test_build_tests_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(BUILD_TESTS\s+"[^"]*"\s+ON\)', content
        ), "BUILD_TESTS option should be defined with default ON"

    def test_build_lp_only_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(BUILD_LP_ONLY\s+"[^"]*"\s+OFF\)', content
        ), "BUILD_LP_ONLY option should be defined with default OFF"

    def test_skip_c_python_adapters_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(SKIP_C_PYTHON_ADAPTERS\s+"[^"]*"\s+OFF\)', content
        ), "SKIP_C_PYTHON_ADAPTERS option should be defined with default OFF"

    def test_skip_routing_build_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(SKIP_ROUTING_BUILD\s+"[^"]*"\s+OFF\)', content
        ), "SKIP_ROUTING_BUILD option should be defined with default OFF"

    def test_write_fatbin_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(WRITE_FATBIN\s+"[^"]*"\s+ON\)', content
        ), "WRITE_FATBIN option should be defined with default ON"

    def test_host_lineinfo_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(HOST_LINEINFO\s+"[^"]*"\s+OFF\)', content
        ), "HOST_LINEINFO option should be defined with default OFF"

    def test_disable_openmp_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(DISABLE_OPENMP\s+"[^"]*"\s+OFF\)', content
        ), "DISABLE_OPENMP option should be defined with default OFF"

    def test_cuda_static_runtime_option_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'option\(CUDA_STATIC_RUNTIME\s+"[^"]*"\s+OFF\)', content
        ), "CUDA_STATIC_RUNTIME option should be defined with default OFF"


class TestCppCMakeListsLoggingLevel:
    """Tests for logging level configuration in cpp/CMakeLists.txt."""

    def test_logging_level_default_is_info(self):
        content = read_file(CPP_CMAKE)
        match = re.search(
            r'set\(LIBCUOPT_LOGGING_LEVEL\s*\n\s*"(\w+)"', content
        )
        assert match, "LIBCUOPT_LOGGING_LEVEL should be set"
        assert match.group(1) == "INFO", "Default logging level should be INFO"

    def test_logging_level_valid_values(self):
        content = read_file(CPP_CMAKE)
        expected_values = {"TRACE", "DEBUG", "INFO", "WARN", "ERROR", "CRITICAL", "OFF"}
        match = re.search(
            r'set_property\(\s*CACHE\s+LIBCUOPT_LOGGING_LEVEL\s+PROPERTY\s+STRINGS\s+(.*?)\)',
            content,
            re.DOTALL,
        )
        assert match, "Logging level STRINGS property should be defined"
        values_str = match.group(1)
        found_values = set(re.findall(r'"(\w+)"', values_str))
        assert found_values == expected_values, (
            f"Expected logging values {expected_values}, got {found_values}"
        )

    def test_logging_level_compile_definition(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'CUOPT_LOG_ACTIVE_LEVEL=RAPIDS_LOGGER_LOG_LEVEL_\$\{LIBCUOPT_LOGGING_LEVEL\}',
            content,
        ), "Logging level should be passed as compile definition"


class TestCppCMakeListsConditionalBuild:
    """Tests for conditional build logic in cpp/CMakeLists.txt."""

    def test_build_tests_conditional(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(BUILD_TESTS\)', content
        ), "BUILD_TESTS conditional should be present"

    def test_build_lp_only_excludes_cli(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(NOT BUILD_LP_ONLY\)\s*\nadd_executable\(cuopt_cli', content
        ), "cuopt_cli should only be built when NOT BUILD_LP_ONLY"

    def test_mip_benchmarks_excluded_in_lp_only(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'BUILD_MIP_BENCHMARKS AND NOT BUILD_LP_ONLY', content
        ), "MIP benchmarks should be excluded in LP-only mode"

    def test_define_assert_mode(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(DEFINE_ASSERT\)\s*\n\s*add_definitions\(-DASSERT_MODE\)',
            content,
        ), "DEFINE_ASSERT should add -DASSERT_MODE"

    def test_define_benchmark_mode(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(DEFINE_BENCHMARK\)\s*\n\s*add_definitions\(-DBENCHMARK\)',
            content,
        ), "DEFINE_BENCHMARK should add -DBENCHMARK"

    def test_define_pdlp_verbose_mode(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(DEFINE_PDLP_VERBOSE_MODE\)\s*\n\s*add_definitions\(-DPDLP_VERBOSE_MODE\)',
            content,
        ), "DEFINE_PDLP_VERBOSE_MODE should add -DPDLP_VERBOSE_MODE"

    def test_build_sanitizer_flags(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(BUILD_SANITIZER\)', content
        ), "BUILD_SANITIZER conditional should be present"
        assert re.search(
            r'-fsanitize=address,undefined', content
        ), "Sanitizer flags should include address and undefined"

    def test_write_fatbin_conditional(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\(WRITE_FATBIN\)', content
        ), "WRITE_FATBIN conditional should be present"

    def test_host_lineinfo_conditional(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\s*\(HOST_LINEINFO\)', content
        ), "HOST_LINEINFO conditional should be present"

    def test_fetch_rapids_conditional(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'if\s*\(FETCH_RAPIDS\)', content
        ), "FETCH_RAPIDS conditional should be present"


class TestSrcCMakeListsModuleInclusion:
    """Tests for module inclusion in cpp/src/CMakeLists.txt."""

    def test_src_cmake_file_exists(self):
        assert os.path.isfile(SRC_CMAKE)

    def test_linear_programming_always_included(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'add_subdirectory\(linear_programming\)', content
        ), "linear_programming module should always be included"

    def test_math_optimization_always_included(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'add_subdirectory\(math_optimization\)', content
        ), "math_optimization module should always be included"

    def test_mip_always_included(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'add_subdirectory\(mip\)', content
        ), "mip module should always be included"

    def test_dual_simplex_always_included(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'add_subdirectory\(dual_simplex\)', content
        ), "dual_simplex module should always be included"

    def test_routing_conditionally_included(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'if\(NOT SKIP_ROUTING_BUILD\)\s*\n\s*add_subdirectory\(routing\)',
            content,
        ), "routing module should be conditionally included based on SKIP_ROUTING_BUILD"

    def test_core_modules_before_routing(self):
        """Core modules should be added before the routing conditional."""
        content = read_file(SRC_CMAKE)
        lp_pos = content.find("add_subdirectory(linear_programming)")
        mo_pos = content.find("add_subdirectory(math_optimization)")
        mip_pos = content.find("add_subdirectory(mip)")
        routing_pos = content.find("if(NOT SKIP_ROUTING_BUILD)")
        assert lp_pos < routing_pos, "linear_programming should come before routing conditional"
        assert mo_pos < routing_pos, "math_optimization should come before routing conditional"
        assert mip_pos < routing_pos, "mip should come before routing conditional"

    def test_util_src_files_defined(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'set\(UTIL_SRC_FILES', content
        ), "UTIL_SRC_FILES should be defined"

    def test_cuopt_src_files_propagated(self):
        content = read_file(SRC_CMAKE)
        assert re.search(
            r'set\(CUOPT_SRC_FILES.*PARENT_SCOPE\)', content
        ), "CUOPT_SRC_FILES should be propagated to parent scope"


class TestRapidsConfigCmake:
    """Tests for cmake/rapids_config.cmake."""

    def test_rapids_config_exists(self):
        assert os.path.isfile(RAPIDS_CONFIG)

    def test_rapids_version_file_read(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'file\(READ.*RAPIDS_VERSION.*_rapids_version\)', content
        ), "rapids_config.cmake should read RAPIDS_VERSION file"

    def test_cuopt_version_file_read(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'file\(READ.*VERSION.*_cuopt_version\)', content
        ), "rapids_config.cmake should read VERSION file"

    def test_rapids_version_regex_pattern(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'_rapids_version MATCHES', content
        ), "Should have regex matching for RAPIDS version"

    def test_cuopt_version_regex_pattern(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'_cuopt_version MATCHES', content
        ), "Should have regex matching for cuOpt version"

    def test_rapids_version_components_set(self):
        content = read_file(RAPIDS_CONFIG)
        assert "RAPIDS_VERSION_MAJOR" in content
        assert "RAPIDS_VERSION_MINOR" in content
        assert "RAPIDS_VERSION_PATCH" in content
        assert "RAPIDS_VERSION_MAJOR_MINOR" in content

    def test_cuopt_version_components_set(self):
        content = read_file(RAPIDS_CONFIG)
        assert "CUOPT_VERSION_MAJOR" in content
        assert "CUOPT_VERSION_MINOR" in content
        assert "CUOPT_VERSION_PATCH" in content
        assert "CUOPT_VERSION_MAJOR_MINOR" in content

    def test_rapids_version_error_on_invalid(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'FATAL_ERROR[\s\S]*?Could not determine RAPIDS version', content
        ), "Should have FATAL_ERROR for invalid RAPIDS version"

    def test_cuopt_version_error_on_invalid(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'FATAL_ERROR[\s\S]*?Could not determine cuOpt version', content
        ), "Should have FATAL_ERROR for invalid cuOpt version"

    def test_rapids_cmake_version_set(self):
        content = read_file(RAPIDS_CONFIG)
        assert re.search(
            r'set\(rapids-cmake-version "\$\{RAPIDS_VERSION_MAJOR_MINOR\}"\)',
            content,
        ), "rapids-cmake-version should be set from RAPIDS_VERSION_MAJOR_MINOR"


class TestCppCMakeListsCPackConfig:
    """Tests for CPack (deb packaging) configuration in cpp/CMakeLists.txt."""

    def test_cpack_deb_component_install(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'set\(CPACK_DEB_COMPONENT_INSTALL ON\)', content
        ), "CPACK_DEB_COMPONENT_INSTALL should be ON"

    def test_cpack_components_defined(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'set\(CPACK_COMPONENTS_ALL runtime dev\)', content
        ), "CPACK_COMPONENTS_ALL should include runtime and dev"

    def test_cpack_generator_is_deb(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'set\(CPACK_GENERATOR "DEB"\)', content
        ), "CPACK_GENERATOR should be set to DEB"

    def test_cpack_package_name(self):
        content = read_file(CPP_CMAKE)
        assert re.search(
            r'set\(CPACK_DEBIAN_PACKAGE_NAME "cuOpt"\)', content
        ), "CPACK_DEBIAN_PACKAGE_NAME should be 'cuOpt'"

    def test_runtime_and_dev_install_targets(self):
        content = read_file(CPP_CMAKE)
        assert content.count("COMPONENT runtime") >= 1
        assert content.count("COMPONENT dev") >= 1

    def test_cpack_is_last_in_cmake(self):
        content = read_file(CPP_CMAKE)
        cpack_pos = content.rfind("include(CPack)")
        assert cpack_pos > 0, "include(CPack) should be present"
        remaining = content[cpack_pos:].strip()
        assert remaining == "include(CPack)", (
            "include(CPack) should be the last meaningful line in CMakeLists.txt"
        )
