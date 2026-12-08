---
id: keywords
title: Extract Keywords
category: writing
mode: chat
strategy: display
model_role: chat
tools: []
description: Extrai palavras-chave principais do texto selecionado.
variables:
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.1
---
Extract the main keywords from the text below as a concise comma-separated list:

{{input}}
