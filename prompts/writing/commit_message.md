---
id: commit_message
title: Conventional Commit Message
category: writing
mode: chat
strategy: display
model_role: chat
tools: [run_shell]
description: Gera mensagem no padrão Conventional Commits a partir do diff.
variables:
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.15
---
Generate a concise Conventional Commit message (`<type>(<scope>): <summary>`) plus up to 3 bullet points describing why the change was made, based on the diff below:

{{input}}
