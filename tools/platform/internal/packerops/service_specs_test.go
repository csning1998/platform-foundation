package packerops

import (
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func TestEmbeddedSpecs_HAProxyUsesUbuntu26Distro(t *testing.T) {
	distro, err := LoadEmbeddedSpec("distro/ubuntu/ubuntu-26.04")
	if err != nil {
		t.Errorf("LoadEmbeddedSpec(distro/ubuntu/ubuntu-26.04): %v", err)
	} else {
		if distro.Stage != packerfactory.StageDistro || distro.OS.Distro != "ubuntu" || distro.OS.Version != "26.04" {
			t.Errorf("ubuntu-26.04 stage/os = (%q, %q, %q), want (distro, ubuntu, 26.04)", distro.Stage, distro.OS.Distro, distro.OS.Version)
		}
		if distro.OS.ISOURL == "" || distro.OS.ISOChecksum == "" {
			t.Errorf("ubuntu-26.04 iso_url/iso_checksum must be non-empty")
		}
	}

	haproxy, err := LoadEmbeddedSpec("services/ubuntu/26.04/baremetal/baremetal-haproxy")
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(services/ubuntu/26.04/baremetal/baremetal-haproxy): %v", err)
	}
	if haproxy.Stage != packerfactory.StageServices || haproxy.OS.Distro != "ubuntu" || haproxy.OS.Version != "26.04" {
		t.Errorf("haproxy stage/os = (%q, %q, %q), want (services, ubuntu, 26.04)", haproxy.Stage, haproxy.OS.Distro, haproxy.OS.Version)
	}
	if haproxy.AnsibleGroup != "baremetal-haproxy" || haproxy.VMName != "ubuntu-26.04-baremetal-haproxy.qcow2" {
		t.Errorf("haproxy group/vm_name = (%q, %q), want (baremetal-haproxy, ubuntu-26.04-baremetal-haproxy.qcow2)", haproxy.AnsibleGroup, haproxy.VMName)
	}
	const wantSource = "packer/output/distro/ubuntu/ubuntu-26.04/ubuntu-26.04.qcow2"
	if haproxy.SourceImage != wantSource {
		t.Errorf("haproxy source_image = %q, want %q", haproxy.SourceImage, wantSource)
	}
}
