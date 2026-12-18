package linker

import (
	"testing"

	"github.com/stretchr/testify/assert"
)

// These pin the rules TestWhitelistProbe decides by, which need no database.

func TestNearSpelling(t *testing.T) {
	tests := []struct {
		a, b string
		want string
	}{
		{"qb", "QB", "case"},
		{"Boav", "Beav", "fold"},      // o for e
		{"Sannd", "Saund", "fold"},    // n for u
		{"Ambl", "Amb", "edit"},       // a letter more
		{"Vent", "Vern", ""},          // two letters apart in four
		{"Cromp&Mees", "Cromp&M", ""}, // too much longer
		{"QB", "CB", "fold"},          // Q for C
		{"KB", "CB", ""},              // too short to be one edit from anything
		{"Barn&Cress", "Barn&Cres", "edit"},
	}
	for _, tt := range tests {
		t.Run(tt.a+"/"+tt.b, func(t *testing.T) {
			assert.Equal(t, tt.want, nearSpelling(tt.a, foldSpelling(tt.a), tt.b, foldSpelling(tt.b)))
		})
	}
}

func TestAbbreviates(t *testing.T) {
	tests := []struct {
		spelling, title string
		want            bool
	}{
		{"Carrington & Payne", "Carrington & Payne's Nisi Prius Reports", true},
		{"J. & W.", "Jacob & Walker’s Chancery Reports", true},
		{"Hurl. & N.", "Hurlstone & Norman’s Exchequer Reports", true},
		{"Federal Reporter", "Federal Reporter", true},
		// The first word of the spelling must be the first of the title.
		{"Prec. Chan.", "Finch’s Precedents in Chancery", false},
		// In order.
		{"N. & Hurl.", "Hurlstone & Norman’s Exchequer Reports", false},
		// One short word names nothing.
		{"Ph.", "Phillips' Chancery", false},
	}
	for _, tt := range tests {
		t.Run(tt.spelling, func(t *testing.T) {
			words := spellingWords(tt.spelling)
			got := len(words) > 0 && abbreviates(words, titleWords(tt.title))
			assert.Equal(t, tt.want, got)
		})
	}
}

func TestAboveChance(t *testing.T) {
	tests := []struct {
		name        string
		hit, chance int
		want        bool
	}{
		{"a reporter's cites", 30, 3, true},
		{"a dense registry, well clear of it", 30, 12, true},
		{"a dense registry, not clear of it", 30, 25, false}, // "Ch. PI." read as the Chancery Division
		{"a treatise", 20, 17, false},
		{"nothing", 0, 0, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, probeTally{n: 40, hit: tt.hit, chance: tt.chance}.aboveChance())
		})
	}
}

func TestJudgeProbe(t *testing.T) {
	sourced := probeBaseline{n: 1000, src: 700}
	unsourced := probeBaseline{n: 1000, stub: 800}
	tests := []struct {
		name         string
		best, second probeTally
		base         probeBaseline
		want         string
	}{
		{
			name: "names agree",
			best: probeTally{std: "Exch", how: "case", n: 40, src: 28, verified: 15, hit: 25, chance: 9},
			base: sourced, want: "PROPOSED",
		},
		{
			name: "names disagree too often",
			best: probeTally{std: "Ves Jun", how: "fold", n: 40, src: 19, verified: 9, mismatch: 4, hit: 14, chance: 10},
			base: sourced, want: "WEAK",
		},
		{
			name:   "another reporter does nearly as well",
			best:   probeTally{std: "Gilb Rep", how: "edit", n: 40, src: 18, verified: 6, hit: 16, chance: 6},
			second: probeTally{std: "Gilb Cas", how: "edit", n: 40, src: 16, verified: 4, hit: 16, chance: 6},
			base:   sourced, want: "WEAK",
		},
		{
			name: "links too seldom for the reporter",
			best: probeTally{std: "Ill.", how: "fold", n: 40, src: 9, verified: 5, hit: 9, chance: 2},
			base: sourced, want: "WEAK",
		},
		{
			name: "no names, first pages",
			best: probeTally{std: "Mass.", how: "edit", n: 40, src: 28, verified: 1, hit: 28, chance: 6},
			base: sourced, want: "PROPOSED_UNNAMED",
		},
		{
			name: "no names, and no more first pages than chance",
			best: probeTally{std: "Phil. Eq.", how: "edit", n: 40, src: 24, hit: 25, chance: 25},
			base: sourced, want: "WEAK",
		},
		{
			name: "stubs",
			best: probeTally{std: "T.L.R.", how: "title", n: 40, stub: 30, hit: 30, chance: 10},
			base: unsourced, want: "STUBONLY",
		},
		{
			name: "stubs no more than chance",
			best: probeTally{std: "Chit.", how: "edit", n: 40, stub: 20, hit: 20, chance: 17},
			base: unsourced, want: "WEAK",
		},
		{
			name:   "stubs, but a sourced reporter fits as well",
			best:   probeTally{std: "N.B.R.", how: "edit", n: 40, stub: 29, hit: 29, chance: 10},
			second: probeTally{std: "A.B.R.", how: "edit", n: 40, stub: 30, hit: 30, chance: 20},
			base:   unsourced, want: "WEAK",
		},
		{
			name: "nothing sampled",
			best: probeTally{std: "Exch"}, base: sourced, want: "WEAK",
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			assert.Equal(t, tt.want, judgeProbe(tt.best, tt.second, tt.base))
		})
	}
}
