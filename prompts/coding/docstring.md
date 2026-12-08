---
id: docstring
title: Add Docstring
category: coding
mode: edit
strategy: diff_inline
model_role: edit
tools: []
description: Adiciona docstrings idiomáticas com tipos de entrada e retorno.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Add an idiomatic docstring to the following {{filetype}} code (include parameter types, return values, and raised errors). Respond with ONLY the complete code including the docstring (no markdown fences, no explanations).

{{input}}
