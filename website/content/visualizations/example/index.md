---
title: "An example visualization"
date: 2026-12-11
# A draft: `make preview` shows it and the site as published does not. It is
# the pattern for a visualization's page and the specimen of the site's
# styles for running text: every key the template reads is set here, and the
# body uses each kind of figure, table, quotation and note.
draft: true
description: "A specimen of a visualization's page: the stage, its caption, and the styles for text, figures and tables."
lede: >-
  The lede says what the visualization shows and what to notice in it, in one
  or two paragraphs. This page is a specimen: its picture is the network of
  the codes of civil procedure that borrowed from New York's Field Code.
caption: >-
  Of the 186 codes and statutes of civil procedure enacted between 1821 and
  1908, 7 are the drafts of New York's Field Code, 18 borrowed from one
  directly and 93 more through another code; 68 took nothing from one.
still: still.webp
alt: >-
  Network diagram of 186 codes of civil procedure. Arrows run from each code
  borrowed from to the code that borrowed. The seven New York Field Code
  drafts sit at the center, with direct borrowers around them and later
  borrowers spreading west and south; codes that did not borrow form small
  clusters at the right.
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
  Kellen Funk and Lincoln A. Mullen, "The Spine of American Law: Digital Text
  Analysis and U.S. Legal Practice," *American Historical Review* 123, no. 1
  (2018): 132--164, <a class="doi" href="https://doi.org/10.1093/ahr/123.1.132">https://doi.org/10.1093/ahr/123.1.132</a>,
  figure 5, and the article's research compendium.
notes: |-
  Each node is a code or statute of civil procedure, labelled by its
  jurisdiction and the year of its enactment; an arrow runs from the code
  borrowed from to the code that borrowed.

  Notes are Markdown, and may run to several paragraphs: how to read the
  visualization, and how it was made.
dataset: "https://academic.oup.com/ahr/article/123/1/132/4840258#supplementary-data"
dataset_description: "of the codes and their borrowings."
related:
  - spine-of-american-law
---

The body of the page is free text below the visualization, set on a measure of 600 pixels. Authors write their own subheadings; there is no fixed heading. A note is a footnote in Markdown.[^1]

## A subheading in the text

> A block quotation is set in the serif, indented, with no rule beside it. Oral pleadings and oracular judges gave way to published decisions and codified statutes.

A picture is a figure, with its caption beside it on a wide screen and below it on a narrow one.

{{< figure src="map.jpg" alt="Map of the United States shaded by each state's date of enacting the Field Code, reformed procedure, or traditional common law" caption="Field Code states by date of enactment. The map separates states that adopted the Field Code from states with reformed procedure and states that kept traditional common-law pleading." source="Funk and Mullen, \"The Migration of the Field Code\" (working paper, 2016)." />}}

A table has its caption above it, and its numbers are aligned to the right.

{{< table caption="Codes and statutes of civil procedure in the project corpus, by decade." total="true" >}}
| Decade | Files | Share |
| ------ | ----: | ----: |
| 1800s  |     2 |  0.9% |
| 1810s  |     1 |  0.5% |
| 1820s  |     7 |  3.2% |
| 1830s  |     9 |  4.1% |
| 1840s  |    19 |  8.6% |
| 1850s  |    48 | 21.6% |
| 1860s  |    28 | 12.6% |
| 1870s  |    37 | 16.7% |
| 1880s  |    31 | 14.0% |
| 1890s  |    31 | 14.0% |
| 1900s  |     8 |  3.6% |
| 1930s  |     1 |  0.5% |
| Total  |   222 |  100% |
{{< /table >}}

[^1]: Kellen Funk and Lincoln Mullen, "The Spine of American Law: Digital Text Analysis and U.S. Legal Practice," *American Historical Review* 123, no. 1 (2018): 132--164.
