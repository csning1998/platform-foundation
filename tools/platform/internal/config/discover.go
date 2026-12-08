package config

import (
	"fmt"
	"os"
	"path/filepath"
	"sort"
)

// DiscoverTerraformLayers lists subdirectories within terraformDir/layers and returns
// a lexicographically sorted slice of layer identifiers.
func DiscoverTerraformLayers(terraformDir string) ([]string, error) {
	entries, err := os.ReadDir(filepath.Join(terraformDir, "layers"))
	if os.IsNotExist(err) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("config: read %s/layers: %w", terraformDir, err)
	}

	var layers []string
	for _, entry := range entries {
		if entry.IsDir() {
			layers = append(layers, entry.Name())
		}
	}
	sort.Strings(layers)
	return layers, nil
}
