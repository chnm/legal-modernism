---
title: "The Migration of the Field Code"
date: 2026-12-06
description: "The codes of civil procedure of the nineteenth-century United States as a network, each connected to the codes it borrowed its sections from, and colored by its distance from New York's Field Code."
lede: >-
  New York's Field Code, first enacted in 1848, was borrowed by legislatures
  across the United States. This network joins each nineteenth-century code
  of civil procedure to the codes it took its sections from. Most of the codes
  that descend from the Field Code did not borrow from New York itself, but
  from another code that already had.
caption: >-
  Of the 186 codes and statutes of civil procedure enacted between 1821 and
  1908, 7 are the drafts of New York's Field Code, 18 borrowed from one
  directly and 93 more through another code; 68 took nothing from one.
still: still.png
alt: "Network of codes of civil procedure, each a labeled dot colored by its distance from New York's Field Code, joined by arrows from the code borrowed from to the borrower"
# The legend as the page is first drawn; the script redraws it when the
# coloring changes. The colors are those of the registry in
# chambers/VISUALIZATIONS.md.
legend:
  - label: Field code
    color: "#e41a1c"
  - label: Original borrower
    color: "#377eb8"
  - label: Subsequent borrower
    color: "#4daf4a"
  - label: Did not borrow
    color: "#984ea3"
original_visualization: >-
  This is an interactive version of figure 5 in Kellen Funk and Lincoln A. Mullen,
  "The Spine of American Law: Digital Text Analysis and U.S. Legal Practice,"
  *American Historical Review* 123, no. 1 (2018): 132--164,
  <a class="doi" href="https://doi.org/10.1093/ahr/123.1.132">https://doi.org/10.1093/ahr/123.1.132</a>.
notes: >-
  Each circle is a code or statute of civil procedure, labeled by its
  jurisdiction and the year it was enacted. An arrow runs from the code
  borrowed from to the code that borrowed, and is wider the more sections it
  carried. Hover over a code to see its borrowings; click it, or choose a
  state, to trace a line of descent. Drag the background to move the network,
  and use the buttons to zoom.
dataset: data.json
dataset_description: >-
  of the codes and their borrowings, derived from the article's
  [research compendium](https://academic.oup.com/ahr/article/123/1/132/4840258#supplementary-data).
# The bare DOI (e.g. 10.31835/legalmodernism.field-code-network). Until it is
# assigned, the citation gives the page's address.
doi: ""
related:
  - spine-of-american-law
  - servile-copy
  - migration-field-code
---
