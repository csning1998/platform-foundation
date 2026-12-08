package config

import (
	"path/filepath"
	"testing"
)

func TestDiscoverTerraformLayers_ReturnsNilWhenDirMissing(t *testing.T) {
	got, err := DiscoverTerraformLayers(filepath.Join(t.TempDir(), "no-such-terraform-dir"))
	if err != nil {
		t.Fatalf("DiscoverTerraformLayers: %v", err)
	}
	if got != nil {
		t.Errorf("DiscoverTerraformLayers on missing dir = %v, want nil", got)
	}
}

func TestDiscoverTerraformLayers_HandlesEmptyAndMixedDirectories(t *testing.T) {
	t.Run("empty layers dir yields nil", func(t *testing.T) {
		dir := t.TempDir()
		mustMkdirAll(t, filepath.Join(dir, "layers"))

		got, err := DiscoverTerraformLayers(dir)
		if err != nil {
			t.Fatalf("DiscoverTerraformLayers: %v", err)
		}
		if got != nil {
			t.Errorf("DiscoverTerraformLayers on empty dir = %v, want nil", got)
		}
	})

	t.Run("files are not counted as layers", func(t *testing.T) {
		dir := t.TempDir()
		mustMkdirAll(t, filepath.Join(dir, "layers", "networking"))
		mustWriteFile(t, filepath.Join(dir, "layers", "README.md"), "")

		got, err := DiscoverTerraformLayers(dir)
		if err != nil {
			t.Fatalf("DiscoverTerraformLayers: %v", err)
		}
		if len(got) != 1 || got[0] != "networking" {
			t.Errorf("DiscoverTerraformLayers = %v, want [networking]", got)
		}
	})
}
