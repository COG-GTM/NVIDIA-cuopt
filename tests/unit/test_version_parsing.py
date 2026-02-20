"""Unit tests for version parsing logic used in cmake/rapids_config.cmake.

Tests verify that VERSION and RAPIDS_VERSION files are correctly parsed
and that invalid formats are properly detected.
"""

import os
import re
import tempfile

import pytest

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))


VERSION_REGEX = re.compile(r"^(\d{2})\.(\d{2})\.(\d{2})\s*$")


def parse_version_file(path):
    """Parse a version file matching the cmake regex pattern:
    ^([0-9][0-9])\\.([0-9][0-9])\\.([0-9][0-9])
    Returns (major, minor, patch) tuple or raises ValueError.
    """
    with open(path, "r") as f:
        content = f.read()
    m = VERSION_REGEX.match(content)
    if not m:
        raise ValueError(
            f"Could not determine version. Contents of file:\n  {content}"
        )
    return m.group(1), m.group(2), m.group(3)


class TestVersionFileParsing:
    """Tests for the VERSION file at the repo root."""

    def test_version_file_exists(self):
        path = os.path.join(REPO_ROOT, "VERSION")
        assert os.path.isfile(path), "VERSION file should exist at repo root"

    def test_version_file_format(self):
        path = os.path.join(REPO_ROOT, "VERSION")
        major, minor, patch = parse_version_file(path)
        assert len(major) == 2, f"Major version should be 2 digits, got '{major}'"
        assert len(minor) == 2, f"Minor version should be 2 digits, got '{minor}'"
        assert len(patch) == 2, f"Patch version should be 2 digits, got '{patch}'"

    def test_version_file_parseable(self):
        path = os.path.join(REPO_ROOT, "VERSION")
        major, minor, patch = parse_version_file(path)
        assert major == "25"
        assert minor == "10"
        assert patch == "00"

    def test_version_components_are_numeric(self):
        path = os.path.join(REPO_ROOT, "VERSION")
        major, minor, patch = parse_version_file(path)
        int(major)
        int(minor)
        int(patch)

    def test_version_major_minor_string(self):
        path = os.path.join(REPO_ROOT, "VERSION")
        major, minor, _ = parse_version_file(path)
        major_minor = f"{major}.{minor}"
        assert major_minor == "25.10"


class TestRapidsVersionFileParsing:
    """Tests for the RAPIDS_VERSION file at the repo root."""

    def test_rapids_version_file_exists(self):
        path = os.path.join(REPO_ROOT, "RAPIDS_VERSION")
        assert os.path.isfile(path), "RAPIDS_VERSION file should exist at repo root"

    def test_rapids_version_file_format(self):
        path = os.path.join(REPO_ROOT, "RAPIDS_VERSION")
        major, minor, patch = parse_version_file(path)
        assert len(major) == 2
        assert len(minor) == 2
        assert len(patch) == 2

    def test_rapids_version_file_parseable(self):
        path = os.path.join(REPO_ROOT, "RAPIDS_VERSION")
        major, minor, patch = parse_version_file(path)
        assert major == "25"
        assert minor == "10"
        assert patch == "00"

    def test_rapids_version_major_minor_string(self):
        path = os.path.join(REPO_ROOT, "RAPIDS_VERSION")
        major, minor, _ = parse_version_file(path)
        major_minor = f"{major}.{minor}"
        assert major_minor == "25.10"


class TestVersionParsingEdgeCases:
    """Tests for version parsing with synthetic inputs."""

    def test_valid_version_format(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("12.34.56\n")
            f.flush()
            major, minor, patch = parse_version_file(f.name)
        os.unlink(f.name)
        assert major == "12"
        assert minor == "34"
        assert patch == "56"

    def test_single_digit_components_rejected(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("1.2.3\n")
            f.flush()
            with pytest.raises(ValueError, match="Could not determine version"):
                parse_version_file(f.name)
        os.unlink(f.name)

    def test_three_digit_components_rejected(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("123.456.789\n")
            f.flush()
            with pytest.raises(ValueError, match="Could not determine version"):
                parse_version_file(f.name)
        os.unlink(f.name)

    def test_empty_file_rejected(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("")
            f.flush()
            with pytest.raises(ValueError, match="Could not determine version"):
                parse_version_file(f.name)
        os.unlink(f.name)

    def test_non_numeric_rejected(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("ab.cd.ef\n")
            f.flush()
            with pytest.raises(ValueError, match="Could not determine version"):
                parse_version_file(f.name)
        os.unlink(f.name)

    def test_missing_patch_rejected(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("25.10\n")
            f.flush()
            with pytest.raises(ValueError, match="Could not determine version"):
                parse_version_file(f.name)
        os.unlink(f.name)

    def test_extra_prefix_rejected(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("v25.10.00\n")
            f.flush()
            with pytest.raises(ValueError, match="Could not determine version"):
                parse_version_file(f.name)
        os.unlink(f.name)

    def test_trailing_whitespace_accepted(self):
        with tempfile.NamedTemporaryFile(mode="w", suffix=".txt", delete=False) as f:
            f.write("25.10.00  \n")
            f.flush()
            major, minor, patch = parse_version_file(f.name)
        os.unlink(f.name)
        assert major == "25"
        assert minor == "10"
        assert patch == "00"

    def test_version_consistency(self):
        """VERSION and RAPIDS_VERSION should both be parseable."""
        ver_path = os.path.join(REPO_ROOT, "VERSION")
        rapids_path = os.path.join(REPO_ROOT, "RAPIDS_VERSION")
        v_major, v_minor, v_patch = parse_version_file(ver_path)
        r_major, r_minor, r_patch = parse_version_file(rapids_path)
        assert all(len(c) == 2 for c in [v_major, v_minor, v_patch])
        assert all(len(c) == 2 for c in [r_major, r_minor, r_patch])
