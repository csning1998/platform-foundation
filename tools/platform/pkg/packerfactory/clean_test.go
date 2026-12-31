package packerfactory

import (
	"os"
	"path/filepath"
	"testing"
)

func TestClean_RemovesTargetOutputsAndSweepsCachePreservingISOs(t *testing.T) {
	outputRoot := t.TempDir()
	cacheDir := t.TempDir()
	for _, p := range []string{
		filepath.Join(outputRoot, "base-a"),
		filepath.Join(outputRoot, "base-b"),
	} {
		if err := os.MkdirAll(p, 0o755); err != nil {
			t.Fatalf("mkdir %s: %v", p, err)
		}
	}
	if err := os.WriteFile(filepath.Join(cacheDir, "keep.iso"), []byte("iso"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(cacheDir, "junk.txt"), []byte("junk"), 0o600); err != nil {
		t.Fatal(err)
	}

	if err := Clean(outputRoot, "base-a", nil, cacheDir, noopLogger{}); err != nil {
		t.Fatalf("Clean: %v", err)
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "base-a")); !os.IsNotExist(err) {
		t.Error("base-a output should have been removed")
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "base-b")); err != nil {
		t.Error("base-b output should have survived Clean")
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "keep.iso")); err != nil {
		t.Error(".iso entry must be preserved")
	}
	if _, err := os.Stat(filepath.Join(cacheDir, "junk.txt")); !os.IsNotExist(err) {
		t.Error("junk.txt should have been swept")
	}
}

func TestClean_HandlesAllTargetsAndEmptyBases(t *testing.T) {
	outputRoot := t.TempDir()
	for _, b := range []string{"base-a", "base-b", "keep-c"} {
		if err := os.MkdirAll(filepath.Join(outputRoot, b), 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if err := Clean(outputRoot, "all", nil, "", noopLogger{}); err != nil {
		t.Fatalf("Clean(all, nil): %v", err)
	}
	if err := Clean(outputRoot, "all", []string{"base-a", "base-b"}, "", noopLogger{}); err != nil {
		t.Fatalf("Clean(all, bases): %v", err)
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "base-a")); !os.IsNotExist(err) {
		t.Error("base-a should have been removed")
	}
	if _, err := os.Stat(filepath.Join(outputRoot, "keep-c")); err != nil {
		t.Error("keep-c should have survived Clean(all)")
	}
}

func TestSweepHostCache_LogsWhenEntryUnremovable(t *testing.T) {
	if os.Geteuid() == 0 {
		t.Skip("skipping read-only directory test when running as root")
	}
	cacheDir := t.TempDir()
	locked := filepath.Join(cacheDir, "locked")
	if err := os.MkdirAll(locked, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(locked, "inside"), []byte("x"), 0o600); err != nil {
		t.Fatal(err)
	}
	if err := os.Chmod(cacheDir, 0o500); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = os.Chmod(cacheDir, 0o700) })

	sweepHostCache(cacheDir, noopLogger{})
}

func TestClean_RejectsPathTraversalTargets(t *testing.T) {
	parent := t.TempDir()
	outputRoot := filepath.Join(parent, "output")
	validDir := filepath.Join(outputRoot, "valid-base")
	if err := os.MkdirAll(validDir, 0o755); err != nil {
		t.Fatal(err)
	}
	keepFile := filepath.Join(parent, "keep.txt")
	if err := os.WriteFile(keepFile, []byte("keep"), 0o600); err != nil {
		t.Fatal(err)
	}

	for _, tc := range []string{"", ".", "..", "../keep.txt", "a/b", `a\b`} {
		t.Run("target_"+tc, func(t *testing.T) {
			if err := Clean(outputRoot, tc, nil, "", noopLogger{}); err == nil {
				t.Errorf("Clean(%q) = nil, want invalid target error", tc)
			}
		})
	}
	t.Run("all_with_traversal_preserves_valid_base", func(t *testing.T) {
		if err := Clean(outputRoot, "all", []string{"valid-base", "../keep.txt"}, "", noopLogger{}); err == nil {
			t.Error("Clean(all, [valid-base ../keep.txt]) = nil, want invalid target error")
		}
		if _, err := os.Stat(validDir); err != nil {
			t.Errorf("valid-base was deleted before rejecting invalid sibling target: %v", err)
		}
	})
	if _, err := os.Stat(keepFile); err != nil {
		t.Fatalf("sentinel file removed on invalid Clean: %v", err)
	}
}

func TestCleanArtifact_RemovesOnlyTargetAndRejectsInvalidPaths(t *testing.T) {
	outputRoot := t.TempDir()
	svcDir := filepath.Join(outputRoot, "services", "ubuntu-26.04")
	if err := os.MkdirAll(svcDir, 0o755); err != nil {
		t.Fatal(err)
	}
	targetImg := filepath.Join(svcDir, "etcd.qcow2")
	targetSum := filepath.Join(svcDir, "etcd.qcow2.sha256")
	siblingImg := filepath.Join(svcDir, "vault.qcow2")
	for _, p := range []string{targetImg, targetSum, siblingImg} {
		if err := os.WriteFile(p, []byte("x"), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	if err := CleanArtifact(outputRoot, "services/ubuntu-26.04", "etcd.qcow2", "", noopLogger{}); err != nil {
		t.Fatalf("CleanArtifact: %v", err)
	}
	if _, err := os.Stat(targetImg); !os.IsNotExist(err) {
		t.Errorf("target %s should be removed", targetImg)
	}
	if _, err := os.Stat(targetSum); !os.IsNotExist(err) {
		t.Errorf("target checksum %s should be removed", targetSum)
	}
	if _, err := os.Stat(siblingImg); err != nil {
		t.Errorf("sibling %s must be preserved: %v", siblingImg, err)
	}
	if err := CleanArtifact(outputRoot, "../bad", "etcd.qcow2", "", noopLogger{}); err == nil {
		t.Error("CleanArtifact(../bad) = nil, want error")
	}
	if err := CleanArtifact(outputRoot, "services/ubuntu-26.04", "../etcd.qcow2", "", noopLogger{}); err == nil {
		t.Error("CleanArtifact(../etcd.qcow2) = nil, want error")
	}
}
