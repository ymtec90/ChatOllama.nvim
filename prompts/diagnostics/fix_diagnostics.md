---
id: fix_diagnostics
title: Fix All LSP Diagnostics
category: diagnostics
mode: edit
strategy: diff_inline
model_role: edit
tools: [diagnostics_lsp]
description: Corrige múltiplos diagnósticos LSP no trecho selecionado.
variables:
  - name: filetype
    source: buffer_filetype
  - name: diagnostics
    source: buffer_diagnostics
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Fix all the following diagnostics in the {{filetype}} code.

Diagnostics:
{{diagnostics}}

Code:
{{input}}

Respond with ONLY the fixed code (no markdown fences, no explanations).
