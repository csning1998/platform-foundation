package packerfactory

import (
	"path/filepath"
	"testing"
)

func TestResolveBuildDirs_KeepsSocketPathUnderUnixLimit(t *testing.T) {
	spec := ImageSpec{
		Name:         "ubuntu-24.04-example-RELEASE.2025-10-15T17-29-55Z",
		OutputSubdir: "services/ubuntu-24.04",
		VMName:       "example-RELEASE.2025-10-15T17-29-55Z.qcow2",
	}
	relBuildDir, finalDir, staged := resolveBuildDirs("/tmp/out", spec)
	if !staged {
		t.Fatal("resolveBuildDirs staged = false, want true")
	}
	if wantFinal := filepath.Join("/tmp/out", "services", "ubuntu-24.04"); finalDir != wantFinal {
		t.Errorf("finalDir = %q, want %q", finalDir, wantFinal)
	}
	const maxUnixSocketPath = 107
	socketPathLen := len(relBuildDir) + 1 + len(spec.VMName) + len(".qmp")
	if socketPathLen > maxUnixSocketPath {
		t.Errorf("QMP socket path length = %d (%q), exceeds Linux UNIX_PATH_MAX (%d)", socketPathLen, relBuildDir, maxUnixSocketPath)
	}

	other := spec
	other.Name = "ubuntu-24.04-other-RELEASE.2025-10-15T17-29-55Z"
	otherRel, _, _ := resolveBuildDirs("/tmp/out", other)
	if otherRel == relBuildDir {
		t.Errorf("distinct spec names produced identical staging dir %q", relBuildDir)
	}
}
