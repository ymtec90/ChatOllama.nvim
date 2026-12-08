---
id: summarize
title: Summarize Text
category: writing
mode: chat
strategy: display
model_role: chat
tools: []
description: Resume textos ou trechos de documentação em pontos diretos.
variables:
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.2
---
Summarize the text below concisely using bullet points:

{{input}}
