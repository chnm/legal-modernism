---
title: "{{ replace .File.ContentBaseName "-" " " | title }}"
date: {{ .Date }}
draft: true
# One sentence: what the chart shows. It is the page's description, its entry
# in the list of visualizations, and the caption until the chart loads.
description: ""
# Markdown for the home page's list of publications, visualizations and talks.
listing: ""
viz:
  # The directory under assets/viz/ with index.js and, if any, data.json.
  name: {{ .File.ContentBaseName }}
  # fullscreen (the chart is the page) or viewport (the site's column).
  size: viewport
  # The published work this derives from, if any, and where the data is from.
  original: ""
  source: ""
  # How to cite the visualization, and its DOI.
  citation: ""
  doi: ""
---

Notes: what a careful reader needs to read the chart, briefly.
