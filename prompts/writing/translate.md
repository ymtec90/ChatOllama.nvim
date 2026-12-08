---
id: translate
title: Translate Text
category: writing
mode: edit
strategy: replace
model_role: edit
tools: []
description: Traduz o trecho selecionado para o idioma desejado.
variables:
  - name: lang
    source: user_arg
    default: english
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.25
---
Translate the following text into {{lang}}. Preserve formatting and return ONLY the translated text:

{{input}}
