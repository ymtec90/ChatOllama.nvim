---
id: refactor_minimal
title: Minimal Surgical Refactor
category: coding
mode: edit
strategy: diff_inline
model_role: edit
tools: []
description: Refatoração cirúrgica e mínima otimizada para modelos edge ~2B.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Apply the smallest safe refactor to simplify control flow and remove duplication in this {{filetype}} code. Preserve all public signatures and unrelated lines. Output ONLY the modified code without markdown fences.

{{input}}
