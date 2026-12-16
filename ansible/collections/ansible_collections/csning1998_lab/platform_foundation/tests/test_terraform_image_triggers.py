"""Contract tests for location-independent Terraform image triggers."""

import re
import unittest
from pathlib import Path


REPO_ROOT = Path(__file__).resolve().parents[6]
KVM_MODULES = REPO_ROOT / "terraform" / "modules" / "kvm-provisioning"
DOMAIN_RESOURCES = (
    KVM_MODULES / "configure" / "linux-generic-domain" / "resources.tf"
)
CLUSTER_MAIN = KVM_MODULES / "orchestrate" / "linux-generic-cluster" / "main.tf"


class TestTerraformImageTriggers(unittest.TestCase):
    """Verify Terraform triggers omit checkout-local abspath calls."""

    def test_node_base_image_trigger_omits_abspath(self) -> None:
        """node_base_image input must not embed abspath()."""
        text = DOMAIN_RESOURCES.read_text(encoding="utf-8")
        pattern = r'resource\s+"terraform_data"\s+"node_base_image"\s*\{[^}]+\}'
        match = re.search(pattern, text)
        self.assertIsNotNone(match, "node_base_image block missing")
        assert match is not None
        self.assertNotIn("abspath(", match.group(0))

    def test_guest_image_trigger_omits_abspath(self) -> None:
        """guest_image_trigger input must not embed abspath()."""
        text = CLUSTER_MAIN.read_text(encoding="utf-8")
        pattern = (
            r'resource\s+"terraform_data"\s+"guest_image_trigger"\s*\{[^}]+\}'
        )
        match = re.search(pattern, text)
        self.assertIsNotNone(match, "guest_image_trigger block missing")
        assert match is not None
        self.assertNotIn("abspath(", match.group(0))

    def test_ansible_runner_status_trigger_omits_abspath(self) -> None:
        """ansible_runner status_trigger must not embed abspath()."""
        text = CLUSTER_MAIN.read_text(encoding="utf-8")
        match = re.search(r"status_trigger\s*=\s*\{[^}]+\}", text)
        self.assertIsNotNone(match, "status_trigger block missing")
        assert match is not None
        self.assertNotIn("abspath(", match.group(0))


if __name__ == "__main__":
    unittest.main()
