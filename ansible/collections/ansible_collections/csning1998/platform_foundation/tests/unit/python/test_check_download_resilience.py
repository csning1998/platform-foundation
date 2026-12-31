"""Unit tests for check_download_resilience task file discovery."""

from __future__ import annotations

import importlib.util
import tempfile
import unittest
from pathlib import Path


def _load_checker():
    path = Path(__file__).resolve().parent / "check_download_resilience.py"
    spec = importlib.util.spec_from_file_location(
        "check_download_resilience", path
    )
    if spec is None or spec.loader is None:
        raise ImportError(f"cannot load spec for {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class TestCheckDownloadResilience(unittest.TestCase):
    """Verify check_download_resilience scans yml and nested task files."""

    def test_detects_violations_in_yml_and_nested_task_files(self) -> None:
        """Report unguarded get_url tasks in .yml and nested directories."""
        with tempfile.TemporaryDirectory() as tmp_dir:
            roles_dir = Path(tmp_dir)
            yml_path = roles_dir / "base_demo" / "tasks" / "legacy.yml"
            yml_path.parent.mkdir(parents=True)
            yml_path.write_text(
                "- name: Download legacy\n"
                "  ansible.builtin.get_url:\n"
                "    url: https://example.invalid/a.tar.gz\n"
                "    dest: /tmp/a.tar.gz\n",
                encoding="utf-8",
            )

            nested_path = (
                roles_dir
                / "foundation_demo"
                / "tasks"
                / "nested"
                / "download.yaml"
            )
            nested_path.parent.mkdir(parents=True)
            nested_path.write_text(
                "- name: Download nested\n"
                "  get_url:\n"
                "    url: https://example.invalid/b.tar.gz\n"
                "    dest: /tmp/b.tar.gz\n",
                encoding="utf-8",
            )

            checker = _load_checker()
            violations = checker.find_violations(roles_dir)
            self.assertEqual(len(violations), 2)
            self.assertTrue(
                any("base_demo/tasks/legacy.yml" in v for v in violations)
            )
            self.assertTrue(
                any(
                    "foundation_demo/tasks/nested/download.yaml" in v
                    for v in violations
                )
            )


if __name__ == "__main__":
    unittest.main()
