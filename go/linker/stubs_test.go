package linker

import (
	"testing"

	"github.com/lmullen/legal-modernism/go/citations"
	"github.com/stretchr/testify/assert"
)

func TestStubIndexLookup(t *testing.T) {
	ix := stubIndex{"1 Toth 123": {}, "34 L.T. 100": {}}

	// The first matching form wins, in the order given.
	cite, ok := ix.lookup([]string{"Toth 123", "1 Toth 123"})
	assert.True(t, ok)
	assert.Equal(t, "1 Toth 123", cite)

	_, ok = ix.lookup([]string{"34 L.T. 101"})
	assert.False(t, ok)

	_, ok = ix.lookup(nil)
	assert.False(t, ok)

	// A nil index holds no identified stubs; it must be safe to probe and must
	// never match.
	var none stubIndex
	_, ok = none.lookup([]string{"34 L.T. 100"})
	assert.False(t, ok)
}

func TestLinkStub(t *testing.T) {
	r := &citations.LinkResult{}
	got := linkStub(r, "34 L.T. 100")
	assert.Same(t, r, got)
	assert.Equal(t, citations.StatusLinkedStub, got.Status)
	assert.Equal(t, citations.TierStubDirect, got.MatchTier)
	if assert.NotNil(t, got.StubCite) {
		assert.Equal(t, "34 L.T. 100", *got.StubCite)
	}
	if assert.NotNil(t, got.CiteLinked) {
		assert.Equal(t, "34 L.T. 100", *got.CiteLinked)
	}
}

func TestStubFor(t *testing.T) {
	lt, toth, kb := "L.T.", "Toth", "K.B."
	multi := &citations.WhitelistEntry{ReporterStandard: &lt, UK: true}
	single := &citations.WhitelistEntry{ReporterStandard: &toth, UK: true, SingleVol: true}
	byYear := &citations.WhitelistEntry{ReporterStandard: &kb, UK: true, CitedByYearFrom: 1901}

	tests := []struct {
		name  string
		cite  citations.UnlinkedCitation
		entry *citations.WhitelistEntry
		want  *citations.StubCase
	}{
		{"a volume and a page",
			citations.UnlinkedCitation{Volume: ptr(34), Page: 100}, multi,
			&citations.StubCase{Cite: "34 L.T. 100", ReporterStandard: "L.T.", Volume: ptr(34), Page: 100}},
		{"no volume, on a reporter of several volumes, names no case",
			citations.UnlinkedCitation{Page: 100}, multi, nil},
		{"no page names no case",
			citations.UnlinkedCitation{Volume: ptr(34)}, multi, nil},
		// A leading zero is a misread digit and is recorded as no volume
		// (issue #484), so a zero here would be a detector's bug; the
		// registry's check constraint refuses it either way.
		{"volume zero names no case",
			citations.UnlinkedCitation{Volume: ptr(0), Page: 100}, multi, nil},
		{"no volume, on a single-volume reporter, is volume 1",
			citations.UnlinkedCitation{Page: 123}, single,
			&citations.StubCase{Cite: "1 Toth 123", ReporterStandard: "Toth", Volume: ptr(1), Page: 123}},
		{"volume 1 of a single-volume reporter is the same case",
			citations.UnlinkedCitation{Volume: ptr(1), Page: 123}, single,
			&citations.StubCase{Cite: "1 Toth 123", ReporterStandard: "Toth", Volume: ptr(1), Page: 123}},
		{"a year from cited_by_year_from on is part of the key",
			citations.UnlinkedCitation{Year: ptr(1905), Volume: ptr(2), Page: 1}, byYear,
			&citations.StubCase{Cite: "[1905] 2 K.B. 1", ReporterStandard: "K.B.", VolYear: ptr(1905), Volume: ptr(2), Page: 1}},
		{"and is the whole key of a citation by year alone",
			citations.UnlinkedCitation{Year: ptr(1905), Page: 22}, byYear,
			&citations.StubCase{Cite: "[1905] K.B. 22", ReporterStandard: "K.B.", VolYear: ptr(1905), Page: 22}},
		{"an earlier year is decoration",
			citations.UnlinkedCitation{Year: ptr(1890), Volume: ptr(2), Page: 1}, byYear,
			&citations.StubCase{Cite: "2 K.B. 1", ReporterStandard: "K.B.", Volume: ptr(2), Page: 1}},
		{"and with no volume names no case",
			citations.UnlinkedCitation{Year: ptr(1890), Page: 1}, byYear, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			got, ok := stubFor(&tt.cite, tt.entry)
			assert.Equal(t, tt.want != nil, ok)
			assert.Equal(t, tt.want, got)
			// The key is the string the cascade probes and records for the
			// citation, so a stub is found under its own cite_cleaned.
			if ok && tt.cite.Volume != nil {
				assert.Equal(t, buildStandardCite(&tt.cite, tt.entry), got.Cite)
			}
		})
	}
}

func TestLinkNewStub(t *testing.T) {
	stub := &citations.StubCase{Cite: "34 L.T. 100", ReporterStandard: "L.T.", Volume: ptr(34), Page: 100}
	got := linkNewStub(&citations.LinkResult{}, stub)
	assert.Equal(t, citations.StatusLinkedStub, got.Status)
	assert.Equal(t, citations.TierStubDirect, got.MatchTier)
	assert.Same(t, stub, got.Stub)
	if assert.NotNil(t, got.StubCite) {
		assert.Equal(t, "34 L.T. 100", *got.StubCite)
	}
}
