---
id: grammar_correction
title: Grammar Correction
category: writing
mode: edit
strategy: replace
model_role: edit
tools: []
description: Corrige ortografia e gramática preservando o sentido original.
variables:
  - name: lang
    source: user_arg
    default: english
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.15
---
Correct spelling and grammar to standard {{lang}}. Return ONLY the corrected text without explanations:

{{input}}
