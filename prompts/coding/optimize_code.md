---
id: optimize_code
title: Optimize Code
category: coding
mode: edit
strategy: diff_inline
model_role: edit
tools: []
description: Otimiza desempenho e legibilidade mantendo o comportamento.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Optimize the following {{filetype}} code for better performance and readability without changing external behavior. Respond with ONLY the optimized code (no markdown fences, no explanations).

{{input}}
