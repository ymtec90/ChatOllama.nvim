---
id: explain_code
title: Explain Code
category: coding
mode: chat
strategy: display
model_role: chat
tools: []
description: Explica o código selecionado em seções objetivas em Markdown.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.2
---
Explain the following {{filetype}} code using concise markdown sections (purpose, control flow, edge cases):

{{input}}
