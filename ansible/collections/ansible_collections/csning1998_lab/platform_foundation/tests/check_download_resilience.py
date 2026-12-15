#!/usr/bin/env python3
"""Verify get_url tasks declare timeout and retry guards."""

from __future__ import annotations

import argparse
import json
import sys
from pathlib import Path

import yaml


MIN_TIMEOUT_SECONDS = 60
MIN_RETRIES = 3
MIN_DELAY_SECONDS = 5
ROLE_PATTERNS = ("base_*", "foundation_*")


def _is_int_at_least(value: object, minimum: int) -> bool:
    return (
        isinstance(value, int)
        and not isinstance(value, bool)
        and value >= minimum
    )


def walk_tasks(tasks: object, rel_path: str, violations: list[str]) -> None:
    """Recursively inspect Ansible tasks for get_url resilience guards."""
    if not isinstance(tasks, list):
        return
    for task in tasks:
        if not isinstance(task, dict):
            continue
        for container_key in ("block", "rescue", "always"):
            if container_key in task:
                walk_tasks(task[container_key], rel_path, violations)
        module_args = task.get("ansible.builtin.get_url") or task.get("get_url")
        if not isinstance(module_args, dict):
            continue
        missing: list[str] = []
        if not _is_int_at_least(
            module_args.get("timeout"), MIN_TIMEOUT_SECONDS
        ):
            missing.append(f"timeout>={MIN_TIMEOUT_SECONDS}")
        if not _is_int_at_least(task.get("retries"), MIN_RETRIES):
            missing.append(f"retries>={MIN_RETRIES}")
        if not _is_int_at_least(task.get("delay"), MIN_DELAY_SECONDS):
            missing.append(f"delay>={MIN_DELAY_SECONDS}")
        if not task.get("register"):
            missing.append("register")
        if not task.get("until"):
            missing.append("until")
        if missing:
            task_name = task.get("name", "<unnamed>")
            detail = ", ".join(missing)
            violations.append(f"{rel_path} [{task_name}]: missing {detail}")


def find_violations(roles_dir: Path) -> list[str]:
    """Scan base_* and foundation_* role task files for get_url violations."""
    violations: list[str] = []
    for pattern in ROLE_PATTERNS:
        task_files = sorted(
            {
                p
                for ext in ("yaml", "yml")
                for p in roles_dir.glob(f"{pattern}/tasks/**/*.{ext}")
            }
        )
        for task_file in task_files:
            rel_path = str(task_file.relative_to(roles_dir))
            with task_file.open(encoding="utf-8") as handle:
                walk_tasks(yaml.safe_load(handle), rel_path, violations)
    return violations


def main(argv: list[str] | None = None) -> int:
    """Run the download resilience check and return a process exit code."""
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "roles_dir",
        nargs="?",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "roles",
        help="Path to the collection roles directory.",
    )
    parser.add_argument(
        "--json",
        action="store_true",
        dest="as_json",
        help="Emit violations as a JSON array.",
    )
    args = parser.parse_args(argv)

    violations = find_violations(args.roles_dir)
    if args.as_json:
        print(json.dumps(violations))
    else:
        for entry in violations:
            print(entry, file=sys.stderr)
    return 1 if violations else 0


if __name__ == "__main__":
    raise SystemExit(main())
