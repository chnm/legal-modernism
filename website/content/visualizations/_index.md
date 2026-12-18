---
title: Visualizations
# The home page lists the visualizations; the section has no page of its own.
build:
  render: never
# Of the files in a visualization's directory, only those a template asks for
# are published: the sizes it makes of a picture, and the dataset.
cascade:
  - target:
      kind: page
    build:
      publishResources: false
---
