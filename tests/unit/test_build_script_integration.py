"""Integration tests for build.sh that invoke the script in a controlled manner.

Tests verify argument validation, help output, and error conditions by running
build.sh in a subprocess with mocked commands to prevent actual builds.
"""

import os
import shutil
import subprocess
import tempfile

import pytest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
BUILD_SH = os.path.join(REPO_ROOT, "build.sh")


def run_build_sh(args, env_overrides=None, cwd=None):
    """Run build.sh with given args and return (returncode, stdout, stderr).

    A fake PATH is prepended so that cmake, python, ninja, cpack, doxygen etc.
    resolve to no-ops, preventing actual builds.
    """
    fake_bin = tempfile.mkdtemp(prefix="fake_bin_")
    for cmd in ("cmake", "python", "ninja", "cpack", "doxygen", "make", "dpkg"):
        fake_path = os.path.join(fake_bin, cmd)
        with open(fake_path, "w") as f:
            f.write("#!/bin/bash\nexit 0\n")
        os.chmod(fake_path, 0o755)

    env = os.environ.copy()
    env["PATH"] = fake_bin + ":" + env.get("PATH", "")
    env["CONDA_PREFIX"] = "/tmp/fake_conda"
    env["PREFIX"] = "/tmp/fake_prefix"
    if env_overrides:
        env.update(env_overrides)

    try:
        result = subprocess.run(
            ["bash", BUILD_SH] + args,
            capture_output=True,
            text=True,
            cwd=cwd or REPO_ROOT,
            env=env,
            timeout=30,
        )
    finally:
        shutil.rmtree(fake_bin, ignore_errors=True)
    return result.returncode, result.stdout, result.stderr


class TestBuildShHelpOutput:
    """Tests for build.sh help flag."""

    def test_help_flag_short(self):
        rc, stdout, _ = run_build_sh(["-h"])
        assert rc == 0
        assert "where <target> is:" in stdout
        assert "clean" in stdout

    def test_help_flag_long(self):
        rc, stdout, _ = run_build_sh(["--help"])
        assert rc == 0
        assert "where <target> is:" in stdout

    def test_help_lists_all_targets(self):
        rc, stdout, _ = run_build_sh(["-h"])
        targets = ["clean", "libcuopt", "libmps_parser", "cuopt_mps_parser",
                    "cuopt", "cuopt_server", "cuopt_sh_client", "docs", "deb"]
        for target in targets:
            assert target in stdout, f"Help should mention target '{target}'"

    def test_help_lists_all_flags(self):
        rc, stdout, _ = run_build_sh(["-h"])
        flags = ["-v", "-g", "-a", "-b", "-n", "--build-lp-only",
                 "--allgpuarch", "--ci-only-arch", "--skip-routing-build"]
        for flag in flags:
            assert flag in stdout, f"Help should mention flag '{flag}'"


class TestBuildShInvalidArgs:
    """Tests for build.sh argument validation."""

    def test_invalid_argument_rejected(self):
        rc, stdout, _ = run_build_sh(["--nonexistent-flag"])
        assert rc != 0
        assert "Invalid option" in stdout

    def test_typo_argument_rejected(self):
        rc, stdout, _ = run_build_sh(["libcuop"])
        assert rc != 0
        assert "Invalid option" in stdout

    def test_single_dash_long_flag_rejected(self):
        rc, stdout, _ = run_build_sh(["-allgpuarch"])
        assert rc != 0


class TestBuildShGpuArchConflict:
    """Tests for GPU architecture flag conflicts."""

    def test_allgpuarch_and_ci_only_arch_conflict(self):
        rc, stdout, _ = run_build_sh(["--allgpuarch", "--ci-only-arch", "-n"])
        assert rc != 0
        assert "can not be used simultaneously" in stdout


class TestBuildShLpOnlyConstraint:
    """Tests for LP-only mode constraints."""

    def test_lp_only_without_skip_adapters_fails(self):
        rc, stdout, _ = run_build_sh(["--build-lp-only", "-n"])
        assert rc != 0
        assert "must also specify --skip-c-python-adapters" in stdout

    def test_lp_only_with_skip_adapters_accepted(self):
        rc, stdout, _ = run_build_sh(
            ["--build-lp-only", "--skip-c-python-adapters", "-n"]
        )
        assert rc == 0 or "Invalid option" not in stdout


class TestBuildShLoggingValidation:
    """Tests for logging argument validation."""

    def test_invalid_logging_level_rejected(self):
        rc, stdout, _ = run_build_sh(["-l=INVALID", "libcuopt", "-n"])
        assert rc != 0
        assert "Invalid logging arg" in stdout

    def test_multiple_logging_levels_rejected(self):
        rc, stdout, _ = run_build_sh(["-l=DEBUG", "-l=WARN", "libcuopt"])
        assert rc != 0
        assert "Multiple -l logging options" in stdout


class TestBuildShCacheToolValidation:
    """Tests for cache tool argument validation."""

    def test_multiple_cache_tools_rejected(self):
        rc, stdout, _ = run_build_sh(
            ["--cache-tool=ccache", "--cache-tool=sccache", "libcuopt"]
        )
        assert rc != 0
        assert "Multiple --cache-tool options" in stdout


class TestBuildShCmakeArgsValidation:
    """Tests for cmake-args argument validation."""

    def test_multiple_cmake_args_rejected(self):
        rc, stdout, _ = run_build_sh(
            ['--cmake-args="-DFOO=1"', '--cmake-args="-DBAR=2"', "libcuopt"]
        )
        assert rc != 0
        assert "Multiple --cmake-args options" in stdout


class TestBuildShDebPackageValidation:
    """Tests for deb package build validation."""

    def test_deb_without_libcuopt_build_fails(self):
        env = {"LIBCUOPT_BUILD_DIR": "/tmp/nonexistent_build_dir_test"}
        rc, stdout, _ = run_build_sh(["deb"], env_overrides=env)
        assert rc != 0
        assert "libcuopt must be built before creating deb package" in stdout


class TestBuildShGpuArchOutput:
    """Tests for GPU architecture selection output messages."""

    def test_default_arch_native_message(self):
        rc, stdout, _ = run_build_sh(["-n", "-v"])
        assert "Building for the architecture of the GPU in the system" in stdout

    def test_allgpuarch_message(self):
        rc, stdout, _ = run_build_sh(["--allgpuarch", "-n", "-v"])
        assert "Building for *ALL* supported GPU architectures" in stdout

    def test_ci_only_arch_message(self):
        rc, stdout, _ = run_build_sh(["--ci-only-arch", "-n", "-v"])
        assert "Building for RAPIDS supported architectures" in stdout
