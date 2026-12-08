---
id: explain_diagnostic
title: Explain LSP Diagnostic
category: diagnostics
mode: chat
strategy: display
model_role: chat
tools: []
description: Explica a causa raiz do diagnóstico LSP e como corrigir.
variables:
  - name: filetype
    source: buffer_filetype
  - name: diagnostic
    source: current_diagnostic
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.2
---
Explain the root cause of this {{filetype}} diagnostic and show a minimal fix in markdown:

Diagnostic:
{{diagnostic}}

Code:
{{input}}
