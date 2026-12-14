package packerops

import (
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func assertUbuntu26DistroSpec(t *testing.T) {
	t.Helper()
	distro, err := LoadEmbeddedSpec("distro/ubuntu-26.04")
	if err != nil {
		t.Errorf("LoadEmbeddedSpec(distro/ubuntu-26.04): %v", err)
		return
	}
	if distro.Stage != packerfactory.StageDistro || distro.OS.Distro != "ubuntu" || distro.OS.Version != "26.04" {
		t.Errorf("ubuntu-26.04 stage/os = (%q, %q, %q), want (distro, ubuntu, 26.04)", distro.Stage, distro.OS.Distro, distro.OS.Version)
	}
	if distro.OutputSubdir != "distro/ubuntu-26.04" || distro.VMName != "base.qcow2" {
		t.Errorf("ubuntu-26.04 output/vm_name = (%q, %q), want (distro/ubuntu-26.04, base.qcow2)", distro.OutputSubdir, distro.VMName)
	}
	if distro.OS.ISOURL == "" || distro.OS.ISOChecksum == "" {
		t.Errorf("ubuntu-26.04 iso_url/iso_checksum must be non-empty")
	}
}

func TestEmbeddedSpecs_HAProxyUsesUbuntu26Distro(t *testing.T) {
	assertUbuntu26DistroSpec(t)

	haproxy, err := LoadEmbeddedSpec("services/ubuntu-26.04/haproxy")
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(services/ubuntu-26.04/haproxy): %v", err)
	}
	if haproxy.Stage != packerfactory.StageServices || haproxy.OS.Distro != "ubuntu" || haproxy.OS.Version != "26.04" {
		t.Errorf("haproxy stage/os = (%q, %q, %q), want (services, ubuntu, 26.04)", haproxy.Stage, haproxy.OS.Distro, haproxy.OS.Version)
	}
	if haproxy.AnsibleGroup != "baremetal-haproxy" || haproxy.OutputSubdir != "services/ubuntu-26.04" || haproxy.VMName != "haproxy.qcow2" {
		t.Errorf("haproxy group/output/vm_name = (%q, %q, %q), want (baremetal-haproxy, services/ubuntu-26.04, haproxy.qcow2)", haproxy.AnsibleGroup, haproxy.OutputSubdir, haproxy.VMName)
	}
	const wantSource = "packer/output/distro/ubuntu-26.04/base.qcow2"
	if haproxy.SourceImage != wantSource {
		t.Errorf("haproxy source_image = %q, want %q", haproxy.SourceImage, wantSource)
	}
}
