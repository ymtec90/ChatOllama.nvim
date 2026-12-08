---
id: pr_reviewer
title: Diff & PR Reviewer
category: coding
mode: chat
strategy: display
model_role: chat
tools: [read_file, search_grep]
description: Revisa um git diff focando em bugs, segurança e edge cases.
variables:
  - name: input
    source: selection_or_buffer
params:
  temperature: 0.15
---
Review the diff below focusing strictly on correctness bugs, security risks, edge cases, and regressions. Group findings as Critical, Important, or Suggestion with concrete fixes.

{{input}}
