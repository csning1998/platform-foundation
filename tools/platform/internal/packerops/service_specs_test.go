package packerops

import (
	"testing"

	"gitlab.com/csning1998-lab/platform-engineering-lab/platform-foundation/tools/platform/pkg/packerfactory"
)

func TestEmbeddedSpecs_HAProxyUsesUbuntu26Distro(t *testing.T) {
	distro, err := LoadEmbeddedSpec("ubuntu-26-updated")
	if err != nil {
		t.Errorf("LoadEmbeddedSpec(ubuntu-26-updated): %v", err)
	} else {
		if distro.Stage != packerfactory.StageDistro || distro.OS.Distro != "ubuntu" || distro.OS.Version != "26" {
			t.Errorf("ubuntu-26-updated stage/os = (%q, %q, %q), want (distro, ubuntu, 26)", distro.Stage, distro.OS.Distro, distro.OS.Version)
		}
		if distro.OS.ISOURL == "" || distro.OS.ISOChecksum == "" {
			t.Errorf("ubuntu-26-updated iso_url/iso_checksum must be non-empty")
		}
	}

	haproxy, err := LoadEmbeddedSpec("base-baremetal-haproxy")
	if err != nil {
		t.Fatalf("LoadEmbeddedSpec(base-baremetal-haproxy): %v", err)
	}
	if haproxy.Stage != packerfactory.StageServices || haproxy.OS.Distro != "ubuntu" || haproxy.OS.Version != "26" {
		t.Errorf("base-baremetal-haproxy stage/os = (%q, %q, %q), want (services, ubuntu, 26)", haproxy.Stage, haproxy.OS.Distro, haproxy.OS.Version)
	}
	const wantSource = "packer/output/ubuntu-26-updated/ubuntu-26-updated.qcow2"
	if haproxy.SourceImage != wantSource {
		t.Errorf("base-baremetal-haproxy source_image = %q, want %q", haproxy.SourceImage, wantSource)
	}
}
