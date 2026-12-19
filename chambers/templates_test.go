package main

import (
	"bytes"
	"io/fs"
	"strings"
	"testing"

	"github.com/stretchr/testify/require"
)

// TestParseTemplates parses every page under templates/ with the base layout
// and the partials, as the server does, so a template that does not parse
// fails here rather than at the first request. It also checks that the pages
// the routes render exist, and that no page still defines the removed nav
// block or shows SQL.
func TestParseTemplates(t *testing.T) {
	tmpls := parseTemplates()

	for _, page := range []string{
		"home.html", "error.html", "works.html", "work.html", "work_cases.html", "editions.html", "edition.html", "edition_cases.html",
		"page.html", "cases.html", "case.html", "reporters.html", "reporter.html",
		"citations.html", "citation.html", "linking.html", "linking_tiers.html", "linking_whitelist.html",
		"cap_graph_case.html", "cap_graph_reporter.html", "viz_jurisdictions.html", "viz_field_code.html",
		"viz_stephen.html",
	} {
		require.Contains(t, tmpls, page)
	}

	entries, err := fs.ReadDir(templateFS, "templates")
	require.NoError(t, err)
	for _, e := range entries {
		name := e.Name()
		if name == "baseof.html" || strings.HasPrefix(name, "_") {
			continue
		}
		require.Contains(t, tmpls, name, "every page template is served")
		b, err := fs.ReadFile(templateFS, "templates/"+name)
		require.NoError(t, err)
		src := string(b)
		require.NotContains(t, src, `{{define "nav"}}`, "%s: the nav block was replaced by the navbar", name)
		require.NotContains(t, src, "Show SQL", "%s: the SQL blocks were removed", name)
		require.NotContains(t, src, "SQL queries", "%s: the SQL blocks were removed", name)
	}
}

// TestRenderPages executes the pages whose data needs no database with
// representative data, so a missing field or a wrong pipeline fails here.
func TestRenderPages(t *testing.T) {
	tmpls := parseTemplates()
	render := func(t *testing.T, page string, data any) string {
		t.Helper()
		var buf bytes.Buffer
		require.NoError(t, tmpls[page].ExecuteTemplate(&buf, "baseof", data))
		return buf.String()
	}

	t.Run("home", func(t *testing.T) {
		out := render(t, "home.html", struct{ Page }{Page{Title: "Chambers", Section: "home"}})
		require.Contains(t, out, `href="/works"`)
		require.Contains(t, out, `href="/linking/whitelist"`)
		require.Contains(t, out, `href="/linking/cap"`)
		require.Contains(t, out, `<a href="/works/1107/cases">Stephen on Pleading</a>`)
		require.Contains(t, out, `href="/viz/jurisdictions"`)
		require.Contains(t, out, `href="/viz/field-code"`)
		require.Contains(t, out, `href="/viz/stephen"`)
		require.Contains(t, out, `<a href="/editions">Editions: pipeline &amp; LLM</a>`)
	})

	t.Run("editions dashboard", func(t *testing.T) {
		author := "Stephen, Henry John"
		d := editionListPage{
			Page:    Page{Title: "Editions: pipeline and LLM citations", Section: "works"},
			Sort:    "llm",
			Summary: &EditionListSummary{Editions: 16138, Pipeline: 16020, LLM: 19, Both: 19, Neither: 118},
			Items: []EditionListItem{
				// Read in full by both methods.
				{BiblioID: "hathi00013", Title: "Principles of pleading", Author: &author, Year: ptr(1901), Jurisdiction: "US", Pages: 688,
					Cites: 3539, Linked: 1449, Cases: 1261, LLMPages: 688, LLMCites: 3741, LLMLinked: 3640, LLMCases: 2469},
				// Partly read by the LLM.
				{BiblioID: "ed2", Title: "A treatise on pleading", Jurisdiction: "UK", Pages: 500,
					Cites: 100, Linked: 25, Cases: 20, LLMPages: 30, LLMCites: 12, LLMLinked: 6, LLMCases: 6},
				// The pipeline only.
				{BiblioID: "ed3", Title: "Commentaries", Year: ptr(1913), Jurisdiction: "US", Pages: 8018, Cites: 279405, Linked: 207703, Cases: 78730},
				// Neither.
				{BiblioID: "ed4", Title: "A pamphlet", Jurisdiction: "UK", Pages: 60},
			},
			Nav: Pagination{Page: 1, PageSize: 100, Shown: 4, Total: 16138, HasNext: true, NextURL: "/editions?page=2"},
		}
		out := render(t, "editions.html", d)
		require.Contains(t, out, "<strong>16,138</strong> editions")
		require.Contains(t, out, "<strong>19</strong> with LLM citations")
		require.Contains(t, out, `<a href="/editions/hathi00013">Principles of pleading</a>`)
		require.Contains(t, out, `<a href="/editions?sort=llm&q=&jur=&show=" class="btn btn-primary">LLM first</a>`)
		require.Contains(t, out, `class="nav-link active" href="/works"`)
		// Both methods: counts and the share linked, 41% and 97%.
		require.Contains(t, out, "<td class=\"num\">3,539</td>\n                <td class=\"num\">41%</td>")
		require.Contains(t, out, "<td class=\"num\">3,741</td>\n                <td class=\"num\">97%</td>")
		require.Contains(t, out, `<td class="num">688</td>`, "a complete reading shows no total")
		require.Contains(t, out, `<td class="num">30 <span class="text-secondary small">of 500</span></td>`)
		// Two editions lack an LLM reading and one lacks pipeline citations.
		require.Equal(t, 3, strings.Count(out, `<span class="chip chip-junk has">none</span>`))
		require.Equal(t, 5, strings.Count(out, `<span class="chip chip-linked has">citations</span>`))
		require.Contains(t, out, `href="/editions?page=2"`)
		require.Contains(t, out, "1&ndash;4 of 16,138")

		// The filters keep their values, and clear appears with one set.
		require.NotContains(t, out, ">clear</a>")
		d.Show, d.Jur, d.Sort = "llm", "uk", "year"
		out = render(t, "editions.html", d)
		require.Contains(t, out, `<option value="llm" selected>With LLM citations</option>`)
		require.Contains(t, out, `<option value="uk" selected>UK editions</option>`)
		require.Contains(t, out, `<a href="/editions?sort=year&q=&jur=uk&show=llm" class="btn btn-primary">Earliest</a>`)
		require.Contains(t, out, `<a href="/editions?sort=year" class="small">clear</a>`)

		// Nothing matches.
		d.Items = nil
		require.Contains(t, render(t, "editions.html", d), "No editions match.")

		// The view or the LLM tables are missing: a notice and no table.
		missing := editionListPage{Page: Page{Title: "Editions", Section: "works"}, Sort: "llm"}
		missing.Page.unavailable("moml_citations.edition_citation_counts or moml_citations.llm_links")
		out = render(t, "editions.html", missing)
		require.Contains(t, out, "make db-maintenance")
		require.NotContains(t, out, "<table")
	})

	t.Run("viz jurisdictions", func(t *testing.T) {
		out := render(t, "viz_jurisdictions.html", vizPage{Page{Title: "Citations between jurisdictions", Section: "viz"}})
		require.Contains(t, out, `const API = "/api/viz/jurisdictions"`)
		require.Contains(t, out, `from "/static/viz/jurisdictions.js"`)
		require.Contains(t, out, `from "/static/viz/style.js"`)
		require.Contains(t, out, `class="viz-source"`)
		require.Contains(t, out, `class="viz-notes"`)
		require.Contains(t, out, `id="m-share"`)
		require.Contains(t, out, `href="/#viz"`)
	})

	t.Run("viz field code", func(t *testing.T) {
		out := render(t, "viz_field_code.html", vizPage{Page{Title: "The migration of the Field Code", Section: "viz"}})
		require.Contains(t, out, `const API = "/api/viz/field-code"`)
		require.Contains(t, out, `const VERSION = "`+assetVersion+`"`)
		require.Contains(t, out, `from "/static/viz/field-code.js"`)
		require.Contains(t, out, `from "/static/viz/style.js"`)
		require.Contains(t, out, `class="viz-source"`)
		require.Contains(t, out, `class="viz-notes"`)
		require.Contains(t, out, `id="code"`)
		require.Contains(t, out, `id="color-region"`)
		require.Contains(t, out, `id="zoom-in"`)
		require.Contains(t, out, `href="/#viz"`)
	})

	t.Run("viz stephen", func(t *testing.T) {
		out := render(t, "viz_stephen.html", vizPage{Page{Title: "Stephen on Pleading", Section: "viz"}})
		require.Contains(t, out, `const API = "/api/viz/stephen"`)
		require.Contains(t, out, `from "/static/viz/stephen.js"`)
		require.Contains(t, out, `from "/static/viz/style.js"`)
		require.Contains(t, out, `id="viz-counts"`)
		require.Contains(t, out, `id="viz-shares"`)
		require.Contains(t, out, `class="viz-source"`)
		require.Contains(t, out, `class="viz-notes"`)
		require.Contains(t, out, `href="/#viz"`)
	})

	t.Run("work cases matrix", func(t *testing.T) {
		eds := matrixTestEditions()
		eds[0].HasCounts, eds[0].Cites, eds[0].Linked = true, 994, 243
		name := "Hesketh v Lee"
		cases := []matrixCase{
			{CaseRef: CaseRef{Source: "er", ID: "100", Name: &name, Year: ptr(1670), Cite: ptr("85 E.R. 756")},
				Editions: 2, Cites: 4, Span: ptr(7), First: 1, Last: 3, Positions: []int{1, 3}, Counts: []int{3, 1}},
			{CaseRef: CaseRef{Source: "cap", ID: "7", Year: ptr(1828)},
				Editions: 1, Cites: 1, First: 2, Last: 2, Positions: []int{2}, Counts: []int{1}},
		}
		d := WorkCasesPage{
			Page:   Page{Title: "Cases across the editions of A treatise on pleading", Section: "works"},
			WorkID: 1107, Title: "A treatise on pleading", Author: ptr("Stephen, Henry John"),
			Editions: eds, Outside: 1, US: 1, UK: 2, Cites: 994, Linked: 243, Sort: "entered",
			Rows: matrixRows(cases, eds, "entered"), Total: 2,
		}
		out := render(t, "work_cases.html", d)

		// The heading and the totals.
		require.Contains(t, out, `Cases across the editions of <a href="/works/1107">A treatise on pleading</a>`)
		require.Contains(t, out, `<span class="label">Author</span><span>Stephen, Henry John</span>`)
		require.Contains(t, out, "All 3 editions (2 UK, 1 US), 1824–1831; 1 outside the treatise view, never shown")
		require.Contains(t, out, `<span class="label">Cases cited</span><span>2</span>`)
		require.Contains(t, out, "24% of the 994 found in these editions")
		require.Contains(t, out, "The pipeline (the detector and linker) for all 3 editions")
		require.NotContains(t, out, `class="src`, "no method marks when no column is the LLM reading")

		// The editions shown and the order, each link keeping the other.
		require.Contains(t, out, `<a href="/works/1107/cases?sort=entered" class="btn btn-primary">All editions</a>`)
		require.Contains(t, out, `<a href="/works/1107/cases?jur=us&amp;sort=entered" class="btn btn-outline-secondary">US editions</a>`)
		require.Contains(t, out, `<a href="/works/1107/cases?jur=uk&amp;sort=entered" class="btn btn-outline-secondary">UK editions</a>`)
		require.Contains(t, out, `<a href="/works/1107/cases?sort=entered" class="btn btn-primary">First cited</a>`)
		require.Contains(t, out, `<a href="/works/1107/cases" class="btn btn-outline-secondary">Most editions</a>`)
		require.Contains(t, out, `<a href="/works/1107/cases?sort=span" class="btn btn-outline-secondary">Longest span</a>`)

		// A column for each edition, coloured by jurisdiction and linked to it.
		require.Contains(t, out, `<col class="uk"><col class="us"><col class="uk">`)
		require.Contains(t, out, `<a href="/editions/ed1">1824</a>`)
		require.Contains(t, out, `<a href="/editions/ed3">n.d.</a>`)
		require.Contains(t, out, `Philadelphia<br><span class="st">2nd American ed.</span>`)
		require.Contains(t, out, `<td class="m">24%</td><td class="m">&mdash;</td>`)

		// A row for each case under its group, linked to the case, with a cell
		// for each edition: cited, not cited, and older than the case.
		require.Contains(t, out, `<tr class="group"><th colspan="9" scope="colgroup"><span>First cited in 1824, London: 3 cases</span></th></tr>`)
		require.Contains(t, out, `<a href="/cases/er/100" title="Hesketh v Lee">Hesketh v Lee</a>`)
		// The editions that cite the case and the years they span, a dash
		// where no citing edition is dated.
		require.Contains(t, out, "<td class=\"num\">2</td>\n<td class=\"num\">7</td>")
		require.Contains(t, out, "<td class=\"num\">1</td>\n<td class=\"num\">&mdash;</td>")
		require.NotContains(t, out, "to a page", "one page holds every case")
		require.Contains(t, out, `<td class="x uk"><a href="/citations?case=er%3A100&amp;edition=ed1" title="3 citations">3</a></td><td></td>`+
			`<td class="x uk"><a href="/citations?case=er%3A100&amp;edition=ed3" title="1 citation"></a></td></tr>`)
		require.Contains(t, out, `<td class="b"></td><td class="x us"><a href="/citations?case=cap%3A7&amp;edition=ed2" title="1 citation"></a></td><td></td></tr>`)

		// Narrowed to the US editions: one column, the order kept in the links,
		// and a key without the UK swatches.
		us := d
		us.Jur, us.Editions = "us", eds[1:2]
		us.Rows = matrixRows(cases[1:], us.Editions, "entered")
		out = render(t, "work_cases.html", us)
		require.Contains(t, out, "The 1 US edition, of 3, 1831")
		require.Contains(t, out, `<a href="/works/1107/cases?jur=us&amp;sort=entered" class="btn btn-primary">US editions</a>`)
		require.Contains(t, out, `<a href="/works/1107/cases?jur=us&amp;sort=year" class="btn btn-outline-secondary">Oldest case</a>`)
		require.Contains(t, out, `<col class="us">`)
		require.NotContains(t, out, `<col class="uk">`)
		require.NotContains(t, out, "A UK edition cites the case")
		require.Contains(t, out, "A US edition cites the case")

		// A work with more cases than a page holds says so and pages.
		paged := d
		paged.Total = 21083
		paged.Nav = Pagination{Page: 2, PageSize: 2100, Shown: 2, Total: 21083, HasPrev: true, HasNext: true,
			PrevURL: "/works/1107/cases?page=1", NextURL: "/works/1107/cases?page=3"}
		out = render(t, "work_cases.html", paged)
		require.Contains(t, out, "21,083, 2,100 to a page in the order chosen")
		require.Contains(t, out, `href="/works/1107/cases?page=3"`)
		require.Contains(t, out, "2,101&ndash;2,102 of 21,083")

		// A work whose editions are all on one side has nothing to narrow to.
		one := d
		one.UK, one.Editions = 0, eds[1:2]
		out = render(t, "work_cases.html", one)
		require.NotContains(t, out, ">US editions</a>")
		require.NotContains(t, out, "A UK edition cites the case")
		require.Contains(t, out, ">First cited</a>")

		// Nothing linked, and no editions to show.
		d.Rows = nil
		require.Contains(t, render(t, "work_cases.html", d), "No linked citations in these editions.")
		d.Editions = nil
		out = render(t, "work_cases.html", d)
		require.Contains(t, out, "There are no such editions in the treatise view.")
		require.Contains(t, out, ">All editions</a>", "the filter stays, to get back")
		require.NotContains(t, out, `<table class="matrix">`)
	})

	t.Run("linking dashboard, treatises", func(t *testing.T) {
		out := render(t, "linking.html", newLinkingPage(momlCorpus, "dashboard", "Linking dashboard", "Dashboard"))
		require.Contains(t, out, `fetch("/api/linking-dashboard")`)
		require.Contains(t, out, "REPORTER_PAGES =  true")
		require.Contains(t, out, "<code>cite-linker</code>")
		require.Contains(t, out, `<a href="/linking" class="btn btn-primary">MOML treatises</a>`)
		require.Contains(t, out, `id="names-container"`)
		require.Contains(t, out, "renderNames(d.Names)")
		require.NotContains(t, out, `id="graph"`)
	})

	t.Run("linking dashboard, CAP opinions", func(t *testing.T) {
		name, cite, jur := "State v. Buck", "186 Mo. 15", "Mo."
		year := 1905
		data := newLinkingPage(capCorpus, "dashboard", "Linking dashboard: CAP opinions", "Dashboard")
		data.Graph = &capGraph{
			Available:     true,
			Total:         newGraphRow(0, "All years", "", agreement{InBoth: 3884023, OursOnly: 1153832, TheirsOnly: 2376036}),
			Years:         []graphRow{newGraphRow(1905, "1905", "", agreement{InBoth: 10, OursOnly: 2, TheirsOnly: 5})},
			Reporters:     []graphRow{{Key: 7, Label: "Mo.", OursURL: capGraphReporterURL(7, "ours"), TheirsURL: capGraphReporterURL(7, "theirs")}},
			ReporterCount: 226,
			Jurisdictions: []graphRow{newGraphRow(3, "Mo.", "Missouri", agreement{InBoth: 1})},
			Cases:         &caseDistribution{Cases: 1058387, InBoth: [4]int{2, 9, 40, 300}},
			TopTheirs:     []graphCase{{CaseRef: CaseRef{Source: "cap", ID: "1343497", Name: &name, Year: &year, Cite: &cite}, Jurisdiction: &jur, agreement: agreement{TheirsOnly: 9}}},
			Spellings:     []UnwhitelistedReporter{{ReporterAbbr: "Mo. l. c.", Count: 14080, CitingCases: 9000}},
			SpellingsURL:  capCorpus.WhitelistURL(),
		}
		out := render(t, "linking.html", data)
		require.Contains(t, out, `fetch("/api/linking-dashboard?corpus=cap")`)
		require.Contains(t, out, "REPORTER_PAGES =  false")
		require.Contains(t, out, "<code>cite-linker-cap</code>")
		require.Contains(t, out, `<a href="/linking/cap" class="btn btn-primary">CAP opinions</a>`)
		require.Contains(t, out, `id="graph"`)
		require.Contains(t, out, "3,884,023")
		require.Contains(t, out, "1,058,387 cases")
		require.Contains(t, out, "62%")
		require.Contains(t, out, `href="/linking/cap/cases/1343497"`)
		require.Contains(t, out, `href="/linking/cap/reporters/7?side=theirs"`)
		require.Contains(t, out, "<code>Mo. l. c.</code>")
		require.Contains(t, out, `href="/linking/whitelist?corpus=cap"`)
		require.Contains(t, out, `"oursURL":"/linking/cap/reporters/7?side=ours"`)
	})

	t.Run("CAP case against CAP's graph", func(t *testing.T) {
		name, cite, raw := "State v. Buck", "186 Mo. 15", "186 Mo. l. c. 118"
		year, other := 1905, 1853
		inScope := false
		chunn := "State v. Chunn"
		p := &capCasePage{
			Page:       Page{Title: "State v. Buck: against CAP's graph", Section: "linking"},
			Case:       &CaseDetail{CaseRef: CaseRef{Source: "cap", ID: "1343497", Name: &name, Year: &year, Cite: &cite}, Cites: []string{cite}},
			InMetadata: true, OpinionsN: 1, InScope: &inScope,
			Counts: agreement{TheirsOnly: 1},
			TheirsOnly: []capEdge{{
				Cited: CaseRef{Source: "cap", ID: "315565", Name: &chunn, Year: &other}, Cites: []string{"19 Mo. 233"}, InTheirs: true,
				Explanation: explanation{Kind: explainProbable, Citations: []capCitation{{ID: "x", Opinion: "majority", Raw: raw, Chip: Chip{Status: "skipped_not_whitelisted"}}}},
			}},
			Unexplained: []capCitation{{ID: "y", Opinion: "majority", Raw: "2 Ed.), 805", Chip: Chip{Status: "skipped_not_whitelisted"}}},
		}
		out := render(t, "cap_graph_case.html", p)
		require.Contains(t, out, "Outside the comparison")
		require.Contains(t, out, `href="/cases/cap/315565"`)
		require.Contains(t, out, "Probably detected under another spelling")
		require.Contains(t, out, "<code>186 Mo. l. c. 118</code>")
		require.Contains(t, out, "2 Ed.), 805")
		require.Contains(t, out, `href="/cases/cap/1343497"`)
	})

	t.Run("CAP reporter against CAP's graph", func(t *testing.T) {
		name := "State v. Buck"
		p := &capReporterPage{
			Page: Page{Title: "Mo.: edges only we have", Section: "linking"}, ID: 7, ShortName: "Mo.", Side: "ours",
			Totals:   &agreement{InBoth: 4, OursOnly: 2, TheirsOnly: 1},
			TopCases: []capReporterCase{{CaseRef: CaseRef{Source: "cap", ID: "1343458", Name: &name}, Edges: 12}},
			Edges: []capReporterEdge{{Citing: CaseRef{Source: "cap", ID: "1343497", Name: &name}, Cited: CaseRef{Source: "cap", ID: "1343458"},
				Raws: []string{"186 Mo. 25"}}},
			OursURL: capGraphReporterURL(7, "ours"), TheirsURL: capGraphReporterURL(7, "theirs"),
		}
		out := render(t, "cap_graph_reporter.html", p)
		require.Contains(t, out, "Edges only we have")
		require.Contains(t, out, `href="/linking/cap/cases/1343497"`)
		require.Contains(t, out, "<code class=\"me-2\">186 Mo. 25</code>")
		require.Contains(t, out, `<a href="/linking/cap/reporters/7?side=ours" class="btn btn-primary">Only ours</a>`)
	})

	t.Run("error", func(t *testing.T) {
		out := render(t, "error.html", errorPage{Page: Page{Title: "Not found"}, Status: 404, Message: "No such work."})
		require.Contains(t, out, "No such work.")
		require.Contains(t, out, "HTTP 404")
	})

	t.Run("citations form", func(t *testing.T) {
		data := struct {
			Page
			Filter   CitationFilter
			Shape    string
			Note     string
			Items    []CitationRow
			More     bool
			Ordered  bool
			Statuses []string
			Tiers    []TierInfo
			Names    []string
		}{Page: Page{Title: "Citations", Section: "citations"}, Statuses: statusOrder, Tiers: tierVocabulary, Names: namesOptions}
		out := render(t, "citations.html", data)
		require.Contains(t, out, `name="cite"`)
		require.Contains(t, out, `<option value="cap_direct"`)
		require.NotContains(t, out, `<option value="no_match" selected`)
		require.Contains(t, out, `name="name"`)
		require.Contains(t, out, `<option value="disagree"`)

		no := false
		name := "Marbury v. Madison"
		data.Shape = "case"
		data.Items = []CitationRow{
			{Raw: "1 Cranch 137", Chip: Chip{Status: "linked_cap", Tier: "cap_direct"}, PSMID: "p", PageID: "00010",
				Case: &CaseRef{Source: "cap", ID: "1", Name: &name}, Name: &DetectedName{Name: "Marbury v. Madison", Source: "parallel", Agrees: &no}},
			{Raw: "2 Mass. 420", PSMID: "p", PageID: "00011"},
		}
		out = render(t, "citations.html", data)
		require.Contains(t, out, `<span class="cname name-disagree" title="does not name the linked case; inherited from the preceding parallel cite`)
		require.Contains(t, out, `<span class="cname-src">parallel</span>`)
	})

	t.Run("page with names", func(t *testing.T) {
		yes := true
		v := &PageView{Page: Page{Title: "P", Section: "works"}, PSMID: "p", PageID: "00010", VolumeTitle: "T",
			Text: "Smith v. Jones, 2 Mass. 420"}
		v.Citations = locateCitations(v.Text, []PageCitation{
			{orig: "2 Mass. 420", Chip: Chip{Status: "linked_cap", Tier: "cap_direct"}, Name: &DetectedName{Name: "Smith v. Jones", Source: "direct", Agrees: &yes}},
		})
		v.Highlighted = highlightSpans(v.Text, v.Citations)
		out := render(t, "page.html", v)
		require.Contains(t, out, "1 with a case name")
		require.Contains(t, out, `<mark class="name" id="name-1">Smith v. Jones</mark>`)
		require.Contains(t, out, `href="#name-1"`)
		require.Contains(t, out, `<span class="cname name-agree"`)
		require.Contains(t, out, "names the linked case")
	})

	t.Run("case page named as", func(t *testing.T) {
		yes, no := true, false
		name := "Young v. Gibson"
		d := &CaseDetail{Page: Page{Title: "C", Section: "cases"}, CaseRef: CaseRef{Source: "cap", ID: "1", Name: &name},
			CitedAsTotal: 10, NamedTotal: 8, NamedAgree: 6, Unnamed: 2,
			NamedAs: []NamedAs{
				{Name: DetectedName{Name: "Young v. Gibson", Source: "direct", Agrees: &yes}, N: 6},
				{Name: DetectedName{Name: "Stivers v. Cherryvale", Source: "direct", Agrees: &no}, N: 2},
			}}
		out := render(t, "case.html", d)
		require.Contains(t, out, "<strong>75%</strong>")
		require.Contains(t, out, "2 have none")
		require.Contains(t, out, `<span class="cname name-disagree">Stivers v. Cherryvale</span>`)
		require.Contains(t, out, `href="/citations?case=cap%3A1&amp;names=disagree"`)
	})

	t.Run("case page opinion citations", func(t *testing.T) {
		name, citing, cited := "Young v. Gibson", "Smith v. Jones", "Doe v. Roe"
		year := 1890
		d := &CaseDetail{Page: Page{Title: "C", Section: "cases"}, CaseRef: CaseRef{Source: "cap", ID: "1", Name: &name},
			CitedByOpinions: OpinionCases{Total: 3, TotalCites: 7, Cases: []OpinionCase{
				{CaseRef: CaseRef{Source: "cap", ID: "22", Name: &citing, Year: &year}, Cites: 4, Opinions: 2},
			}},
			OpinionsCite: OpinionCases{Total: 1, TotalCites: 2, Cases: []OpinionCase{
				{CaseRef: CaseRef{Source: "er", ID: "er-9", Name: &cited}, Cites: 2, Opinions: 1},
			}}}
		out := render(t, "case.html", d)
		require.Contains(t, out, "Cited by CAP opinions")
		require.Contains(t, out, "3 cases make 7 citations; the 1 that make the most are shown")
		require.Contains(t, out, `href="/cases/cap/22"`)
		require.Contains(t, out, "Cited in its opinions")
		require.Contains(t, out, `href="/cases/er/er-9"`)

		// Another source's case has no opinions of its own.
		d.Source = "er"
		out = render(t, "case.html", d)
		require.Contains(t, out, "Cited by CAP opinions")
		require.NotContains(t, out, "Cited in its opinions")
	})

	t.Run("citation detail with name", func(t *testing.T) {
		yes := true
		name := "Smith v. Jones"
		c := &CitationDetail{Page: Page{Title: "C", Section: "citations"}, Raw: "2 Mass. 420", ReporterAbbr: "Mass.", PageNo: 420,
			PSMID: "p", PageID: "00010", Chip: Chip{Status: "linked_cap", Tier: "cap_direct"},
			Case: &CaseRef{Source: "cap", ID: "1", Name: &name},
			Name: &DetectedName{Name: "Smith v. Jones", Source: "direct", Agrees: &yes}}
		text := "Smith v. Jones, 2 Mass. 420"
		c.OCRText = &text
		c.Highlighted, c.NameFound = highlightCitation(text, c.Raw, c.Name)
		out := render(t, "citation.html", c)
		require.Contains(t, out, "it <strong>names the linked case</strong>")
		require.Contains(t, out, `<mark class="name">Smith v. Jones</mark>, <mark>2 Mass. 420</mark>`)
		require.Contains(t, out, "the case name read before it")
	})

	t.Run("notices and crumbs", func(t *testing.T) {
		page := Page{Title: "T", Section: "works", Crumbs: []Crumb{{Label: "Treatises", URL: "/works"}, {Label: "Here"}}}
		page.unavailable("moml_citations.work_citation_counts")
		out := render(t, "error.html", errorPage{Page: page, Status: 500, Message: "m"})
		require.Contains(t, out, "make db-maintenance")
		require.Contains(t, out, `<a href="/works">Treatises</a>`)
		require.Contains(t, out, `class="nav-link active" href="/works"`)
	})

	t.Run("top cases partial", func(t *testing.T) {
		name := "Bradberry v. Hooks"
		cite := "1 N.C. 1"
		year := 1816
		data := WorkDetail{
			Page: Page{Title: "W", Section: "works"}, WorkID: 103, Title: "Commentaries",
			TopCases: TopCasesView{
				Rows:          []TopCase{{CaseRef: CaseRef{Source: "cap", ID: "6754004", Name: &name, Year: &year, Cite: &cite}, Editions: 12, Cites: 40}},
				ShowEditions:  true,
				TotalEditions: 119,
			},
		}
		out := render(t, "work.html", data)
		require.Contains(t, out, `href="/cases/cap/6754004"`)
		require.Contains(t, out, "of 119")
	})

	t.Run("a gloss is flagged on its work and on its editions", func(t *testing.T) {
		badge := `>gloss</span>`
		work := WorkDetail{Page: Page{Title: "W", Section: "works"}, WorkID: 16060, Title: "The law of slander and libel"}
		require.NotContains(t, render(t, "work.html", work), badge)
		work.Gloss = true
		require.Contains(t, render(t, "work.html", work), badge)

		edition := EditionDetail{Page: Page{Title: "E", Section: "works"}, BiblioID: "ocm32145276", Title: "The law of slander and libel",
			WorkID: 16060, WorkTitle: "The law of slander and libel"}
		require.NotContains(t, render(t, "edition.html", &edition), badge)
		edition.WorkGloss = true
		require.Contains(t, render(t, "edition.html", &edition), badge)

		list := struct {
			Page
			Q, Jur, Sort string
			Items        []WorkListItem
			Nav          Pagination
		}{Page: Page{Title: "Treatises", Section: "works"}, Sort: "cites",
			Items: []WorkListItem{{WorkID: 16060, Title: "The law of slander and libel", Gloss: true}, {WorkID: 539, Title: "A treatise on the law of slander"}}}
		require.Equal(t, 1, strings.Count(render(t, "works.html", list), badge))
	})
}
