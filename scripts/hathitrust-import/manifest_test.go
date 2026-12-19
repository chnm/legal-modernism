package main

import (
	"regexp"
	"testing"

	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

// TestStephenManifest reads the manifest in the repository, so that an entry
// the importer would refuse fails here and not at the import.
func TestStephenManifest(t *testing.T) {
	m, err := readManifest("stephen-on-pleading.json")
	require.NoError(t, err)

	assert.Equal(t, 1107, m.WorkID)
	assert.Len(t, m.Volumes, 14)

	psmid := regexp.MustCompile(`^hathi\d{5}$`)
	for _, v := range m.Volumes {
		assert.Regexp(t, psmid, v.PSMID)
		if v.Relation != nil {
			assert.Contains(t, []string{"same_printing", "same_edition"}, *v.Relation, v.PSMID)
		}
	}
}
