---
id: code_readability_analysis
title: Readability Analysis
category: coding
mode: chat
strategy: quick_fix
model_role: chat
tools: []
description: Aponta problemas de legibilidade por linha no formato quickfix.
variables:
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Identify readability issues in the numbered snippet below (unclear names, deep nesting, duplication, missing comments).
Output only lines with issues in the format `<line_num>|<issue and proposed fix>` (one single line per issue). If there are no issues, respond with `<OK>`.

{{input}}
