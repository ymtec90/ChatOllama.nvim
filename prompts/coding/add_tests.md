---
id: add_tests
title: Add Unit Tests
category: coding
mode: edit
strategy: append
model_role: edit
tools: []
description: Gera testes unitários focados para o trecho selecionado.
variables:
  - name: filetype
    source: buffer_filetype
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.15
---
Implement focused unit tests for the following {{filetype}} code. Respond with ONLY the test code (no markdown fences, no explanations).

{{input}}
