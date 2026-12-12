package main

import (
	"os"
	"path/filepath"
	"testing"

	"github.com/stretchr/testify/require"
)

// TestSharedVizModules checks that the modules the public visualizations
// share, the look and feel (style.js) and the regions (census.js), are the
// same in chambers and on the website. Each build reads only its own tree
// (go:embed here, Hugo's assets there), so the modules are kept in two
// copies; a change to one must be made to the other, or a chart would look
// different in the two places.
func TestSharedVizModules(t *testing.T) {
	for _, name := range []string{"style.js", "census.js"} {
		ours, err := staticFS.ReadFile("static/viz/" + name)
		require.NoError(t, err)
		theirs, err := os.ReadFile(filepath.Join("..", "website", "assets", "viz", "lib", name))
		require.NoError(t, err)
		require.Equal(t, string(theirs), string(ours),
			"chambers/static/viz/%s and website/assets/viz/lib/%s differ: copy the change to both", name, name)
	}
}
