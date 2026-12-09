<!-- markdownlint-disable MD024 -->
# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.0.0/) and this project adheres to [Semantic Versioning](http://semver.org).

## [Unreleased]

### Added

- Zero-dependency native Neovim (`>= 0.10.0`) UI (`ui/sidebar.lua`, `ui/diff.lua`, `ui/winbar.lua`, `ui/picker.lua`) removing `nui.nvim`, `plenary.nvim`, and `telescope.nvim` from required dependencies.
- 100% offline-first embedded prompt templates (`prompts/**/*.md`) in Markdown + YAML frontmatter with 3 precedence layers, copy-on-write, CRUD (`:ChatOllama prompt`), and `BufWritePost` hot-reload.
- Edge hardware preset `edge_8gb` (alias `hackintosh_i5_7300u_8gb`), `balanced_16gb`, `custom`, and `:checkhealth chatollama` diagnostics.
- Native Ollama HTTP transport via `vim.system()` (`/api/chat`, `/api/embed`, `/api/tags`, `/api/ps`, `/api/show`, `keep_alive = 0`), `openai_compat`, opt-in `decision` router (`d1` / `LFM2.5-encoder`), on-demand vector RAG (`LFM2.5-embedding`), and graceful Level A/B/C fallbacks.
- Low-footprint Code Agent with 6 MVP tools, 3-level security policy, and proportional `Context Budget`.
- Native Vimdoc documentation (`doc/chatollama.txt`) and temporary `vim.deprecate()` shims for v1 config/commands/APIs.

### Changed

- Unified root command `:ChatOllama <subcmd>` and v2.0 configuration schema (`config.lua`).

## [v0.1.0-alpha](https://github.com/jackMort/ChatOllama.nvim/tree/v0.1.0-alpha) - 2022-12-30

[Full Changelog](https://github.com/jackMort/ChatOllama.nvim/compare/19e3f193c38dcc9be56eff71716b7ac2b582f49b...v0.1.0-alpha)
