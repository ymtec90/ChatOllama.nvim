---
id: fix_diagnostic
title: Fix LSP Diagnostic
category: diagnostics
mode: edit
strategy: diff_inline
model_role: edit
tools: []
description: Corrige um erro/aviso específico reportado pelo LSP.
variables:
  - name: filetype
    source: buffer_filetype
  - name: diagnostic
    source: current_diagnostic
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Fix the following diagnostic in the {{filetype}} code.

Diagnostic:
{{diagnostic}}

Code:
{{input}}

Respond with ONLY the fixed code (no markdown fences, no explanations).
