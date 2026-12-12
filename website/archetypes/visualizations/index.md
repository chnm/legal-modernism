---
title: "{{ replace .File.ContentBaseName "-" " " | title }}"
date: {{ .Date }}
draft: true
# One sentence for search engines and link previews.
description: ""
# Names from data/contributors.yaml. Leave out for the two lead researchers.
# authors:
#   - Kellen Funk
#   - Lincoln Mullen
# One or two paragraphs under the title: what the visualization shows and what
# to notice in it. Markdown.
lede: ""
# The sentence under the stage. A visualization that draws itself rewrites it
# as the selection changes.
caption: ""
# The picture of the visualization, a file in this directory (16:9 suits the
# home page), and its text alternative. A visualization that draws itself
# (assets/viz/<name>/index.js) shows it until it has drawn.
still: still.png
alt: ""
# The published figure this visualization remakes, if any. Markdown.
original_visualization: ""
# How to read the visualization, and how it was made. Markdown.
notes: ""
# The data: a file in this directory, the visualization's own `data.json`, or
# an address; and the words that follow "Download the dataset".
dataset: ""
dataset_description: ""
# The visualization's DOI. Until it has one, its citation gives its address.
doi: ""
# Items of content/work to show under "Related work", by directory name.
related: []
---

The free text below the visualization. Write your own subheadings (`##`).
