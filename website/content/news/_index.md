---
title: Legal Modernism
description: Updates from the Legal Modernism project.
# The news is a feed and a section of the home page. The section publishes
# only its feed, and an item is never a page: `render: link` keeps the address
# it would have had, which is its <guid> in the feed.
outputs:
  - rss
sitemap:
  disable: true
cascade:
  - target:
      kind: page
    build:
      render: link
      list: always
    sitemap:
      disable: true
---
