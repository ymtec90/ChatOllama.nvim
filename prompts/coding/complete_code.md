---
id: complete_code
title: Complete Code
category: coding
mode: edit
strategy: replace
model_role: edit
tools: []
description: Continua a implementação do trecho de código atual.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.15
---
Complete the following {{filetype}} code by continuing it naturally. Respond with ONLY the complete code (existing + continuation), without markdown fences or explanations.

{{input}}
