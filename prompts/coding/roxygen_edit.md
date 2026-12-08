---
id: roxygen_edit
title: Roxygen Skeleton
category: coding
mode: edit
strategy: prepend
model_role: edit
tools: []
description: Gera esqueleto roxygen2 para documentar função em R.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.3
---
Insert a roxygen2 documentation skeleton above this {{filetype}} function. Output ONLY the roxygen comment lines without markdown fences.

{{input}}
