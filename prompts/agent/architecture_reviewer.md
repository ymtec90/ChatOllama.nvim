---
id: architecture_reviewer
title: Architecture Reviewer
category: agent
mode: agent
strategy: display
model_role: agent
tools: [read_file, search_grep, list_files]
description: Audita aderência de módulos à arquitetura modular e limites de hardware.
variables:
  - name: input
    source: user_input
params:
  temperature: 0.15
---
Audit the target module(s) strictly read-only against project architecture invariants (zero mandatory dependencies, offline-first, context budget, security boundaries).
Cite exact file paths and line numbers for each finding.

Scope:
{{input}}
