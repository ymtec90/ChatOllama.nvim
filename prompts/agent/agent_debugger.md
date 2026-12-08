---
id: agent_debugger
title: Code Agent Debugger
category: agent
mode: agent
strategy: display
model_role: agent
tools: [read_file, search_grep, diagnostics_lsp, run_shell, edit_buffer_diff]
description: Investiga falhas usando diagnósticos LSP, grep e logs de teste antes de propor correção.
variables:
  - name: input
    source: user_input
params:
  temperature: 0.1
---
Investigate the reported bug methodically with minimal context budget:
1. Check `diagnostics_lsp` and `search_grep` to locate the failing symbol.
2. Read only the relevant line range (`read_file`).
3. Confirm root cause, propose a surgical `edit_buffer_diff`, and verify via `run_shell`.

Issue:
{{input}}
