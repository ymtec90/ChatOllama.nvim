---
id: fix_bugs
title: Fix Bugs
category: coding
mode: edit
strategy: diff_inline
model_role: edit
tools: []
description: Identifica e corrige bugs preservando estilo e assinatura.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Analyze the {{filetype}} code below, identify logical flaws or edge cases, and return ONLY the fixed code preserving original indentation without markdown fences.

{{input}}
