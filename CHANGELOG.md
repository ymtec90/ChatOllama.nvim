<!-- markdownlint-disable MD024 -->
# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](http://keepachangelog.com/en/1.0.0/) and this project adheres to [Semantic Versioning](http://semver.org).

## [2.2.0](https://github.com/ymtec90/ChatOllama.nvim/compare/v2.1.0...v2.2.0) (2026-12-10)

### Added

* **Native Context Basket (`@basket`):** Workspace-confined multi-file context accumulator (`lua/chatollama/context/basket.lua`) and zero-dependency native floating manager (`lua/chatollama/ui/basket.lua`) with line/byte/token metrics and `num_ctx` budget warnings (`:ChatOllama basket`).
* **Persistent Project Memory & Compaction:** Per-workspace JSON session storage under `stdpath("data")/chatollama/sessions/` (`lua/chatollama/memory/init.lua`), sliding-window + character-cap trimming, `/compact` summarization (`:ChatOllama session compact`), Markdown export, and non-destructive auto/manual import of `.pm-agent-history.json`.
* **Active Personas & PM / Tech Lead Pack:** Six built-in offline templates in `prompts/persona/*.md` (`pm_tech_lead`, `pm_code_review`, `pm_architecture`, `pm_task_breakdown`, `pm_tdd_planning`, `pm_tech_debt`), session persona activation (`:ChatOllama persona`), winbar badge (`@<persona>` + `basket:<N>`), and unified `:ChatOllama pm` workflows (`chat`, `review`, `basket`, `action`, `project`).
* **Project-Scope RAG Evolution:** Native `vim.uv.fs_scandir` traversal (`scan_project_files`), batched async indexing (`rag.index_project` / `:ChatOllama rag index`), cancellation, and Level C `rg`/`grep` fallback calibrated for `edge_8gb` (`project_max_files = 25`) and `balanced_16gb` (`60`).
* **Public Extension API & Optional `pm-agent.nvim` Bridge:** `chatollama.register_extension(spec)` (`lua/chatollama/extensions.lua`) supporting a 4th `"extension"` prompt layer, custom personas, `@context` sources, non-core subcommands, and `on_health` hooks, plus `lua/chatollama/integrations/pm_agent.lua` with opt-in `:PM*` aliases and `pm_agent.basket` import.

### Changed

* Updated `config.lua`, `presets/edge_8gb.lua`, `presets/balanced_16gb.lua`, `ui/sidebar.lua`, `ui/winbar.lua`, `commands.lua`, `health.lua`, and documentation for v2.2.0 while preserving zero mandatory dependencies and `< 15 ms` lazy startup.

## [2.1.0](https://github.com/ymtec90/ChatOllama.nvim/compare/v2.0.0...v2.1.0) (2026-12-10)

### Removed

* Removed deprecated v1 user commands (`:ChatOllamaActAs`, `:ChatOllamaEditWithInstructions`, `:ChatOllamaRun`, `:ChatOllamaCompleteCode`) in favor of `:ChatOllama <subcommand>`.
* Removed deprecated v1 Lua methods (`openChat`, `selectAwesomePrompt`, `edit_with_instructions`, `run_action`, `complete_code`).
* Removed deprecated v1 configuration migration shims (`openai_params`, `openai_edit_params`) and unused `utils.collapsed_openai_params`.

### Documentation & Tests

* Updated `README.md`, `docs/README.pt-BR.md`, and `doc/chatollama.txt` to remove v1 deprecation/migration notices.
* Updated headless `mini.test` specs to verify deprecated v1 commands, Lua methods, and legacy config keys are no longer exposed or migrated.

## [2.0.0](https://github.com/ymtec90/ChatOllama.nvim/compare/v0.1.0...v2.0.0) (2026-12-09)


### ⚠ BREAKING CHANGES

* removed `use_openai_functions_for_edits` config option
* **multiline prompt:** use Ctrl+Enter to submit

### Features

* **actions:** add validation logic for action arguments ([4dd2e61](https://github.com/ymtec90/ChatOllama.nvim/commit/4dd2e61dea743acd79ec880483520ef9e79d40c2))
* **actions:** implement a new feature that allows apply actions to a selected fragment ([c1198dd](https://github.com/ymtec90/ChatOllama.nvim/commit/c1198dd914bfe7af1754c67beff441b0475e51ee))
* **actions:** make actions dynamic, allow users define own actions ([dac83f6](https://github.com/ymtec90/ChatOllama.nvim/commit/dac83f630fc6aafd256b149a2c2ae0d4466ec85e)), closes [#60](https://github.com/ymtec90/ChatOllama.nvim/issues/60)
* Add "Stop Generating" feature ([#264](https://github.com/ymtec90/ChatOllama.nvim/issues/264)) ([a6368d7](https://github.com/ymtec90/ChatOllama.nvim/commit/a6368d71dc5d320e271c0911a9c1e9e9d2502612))
* add `filepath` to action variables ([#424](https://github.com/ymtec90/ChatOllama.nvim/issues/424)) ([b24eefe](https://github.com/ymtec90/ChatOllama.nvim/commit/b24eefea98632a437a82df39d27a9435c06adac7))
* Add actions of type "chat" so gpt-3.5-turbo can be used in actions.json ([#131](https://github.com/ymtec90/ChatOllama.nvim/issues/131)) ([b1d0ec2](https://github.com/ymtec90/ChatOllama.nvim/commit/b1d0ec290e0b6506b9c608c02462d6c4568120f0))
* add close keymap to all window in ChatGPT command ([#171](https://github.com/ymtec90/ChatOllama.nvim/issues/171)) ([f4723d5](https://github.com/ymtec90/ChatOllama.nvim/commit/f4723d5af98490c871d549de63dfa53fcfbb0163))
* add close keymap to edit windows ([#172](https://github.com/ymtec90/ChatOllama.nvim/issues/172)) ([#193](https://github.com/ymtec90/ChatOllama.nvim/issues/193)) ([2476a64](https://github.com/ymtec90/ChatOllama.nvim/commit/2476a640f36ada8c6e8f86ca5ded8387cdc1304e))
* add compact mode for right-side layout ([bd7d704](https://github.com/ymtec90/ChatOllama.nvim/commit/bd7d7047e48b47a967190d16a5d28f092b2d3283))
* add config options to replace all nerd font icons ([#297](https://github.com/ymtec90/ChatOllama.nvim/issues/297)) ([0e93095](https://github.com/ymtec90/ChatOllama.nvim/commit/0e93095c0eaef425e3f3f891221afe0e0b17ceae))
* add context system for LSP and project awareness ([94e04b7](https://github.com/ymtec90/ChatOllama.nvim/commit/94e04b7f5a437fbe430cd83f12eb587c5b1b7746))
* add diagnostic actions and modernize prompts for multi-provider support ([fc56770](https://github.com/ymtec90/ChatOllama.nvim/commit/fc5677069a62f2df5826d8fc396810a856f2334e))
* add diff view as a strategy ([#141](https://github.com/ymtec90/ChatOllama.nvim/issues/141)) ([3ff8403](https://github.com/ymtec90/ChatOllama.nvim/commit/3ff8403136e3298f45ff9d11456f922da5b9fc50))
* add filetype for chat window ([6f60214](https://github.com/ymtec90/ChatOllama.nvim/commit/6f602143d64b506fa8fcfa349df54ddb289360f2)), closes [#7](https://github.com/ymtec90/ChatOllama.nvim/issues/7)
* add funcy welcome screen ([0576dfa](https://github.com/ymtec90/ChatOllama.nvim/commit/0576dfa49074a8a7fc83107a24f29fdf234832a0))
* add git diff as context option ([692f9cc](https://github.com/ymtec90/ChatOllama.nvim/commit/692f9cc711e27280999c1c419157d24a287b0ae2))
* add option to set nonumbers for popup windows ([#385](https://github.com/ymtec90/ChatOllama.nvim/issues/385)) ([ff458cb](https://github.com/ymtec90/ChatOllama.nvim/commit/ff458cbbd4333560eb9c5093c03f38de19470bc5))
* add option to wrap lines ([acbad19](https://github.com/ymtec90/ChatOllama.nvim/commit/acbad1936aa1cd4f02f9b83dc901b9fedb203223))
* add support for Azure OpenAI deployment ([#293](https://github.com/ymtec90/ChatOllama.nvim/issues/293)) ([aa8a969](https://github.com/ymtec90/ChatOllama.nvim/commit/aa8a96901662199857e93dd9a93e262e0d36be4c))
* add support for ChatGPT 4 in code edits. ([#393](https://github.com/ymtec90/ChatOllama.nvim/issues/393)) ([34a3e49](https://github.com/ymtec90/ChatOllama.nvim/commit/34a3e491ca5536830488525fcb78ace9176b6990))
* add the ability to use additional parameters in requests ([#372](https://github.com/ymtec90/ChatOllama.nvim/issues/372)) ([589961b](https://github.com/ymtec90/ChatOllama.nvim/commit/589961b880bd59036e68945bf3cd9d9cf6748759))
* add yank action to code edits ([#418](https://github.com/ymtec90/ChatOllama.nvim/issues/418)) ([a254f6c](https://github.com/ymtec90/ChatOllama.nvim/commit/a254f6c030d1640543eac851e3adb953a24862c9))
* allow configure yank register ([954f8e3](https://github.com/ymtec90/ChatOllama.nvim/commit/954f8e334f3dea7b3140db9771c44cc38afb9ea7)), closes [#13](https://github.com/ymtec90/ChatOllama.nvim/issues/13)
* allow multiple close keymaps (&lt;C-c&gt; and &lt;Esc&gt;) by default ([abbcceb](https://github.com/ymtec90/ChatOllama.nvim/commit/abbcceb054d040c8eb73a8bb1a3d1a40febeaf49))
* **api:** added api_key_cmd configuration option ([#185](https://github.com/ymtec90/ChatOllama.nvim/issues/185)) ([402ec31](https://github.com/ymtec90/ChatOllama.nvim/commit/402ec31e589ce6f65ae486ad903a41403446b279))
* **api:** support custom api host from env variable ([#210](https://github.com/ymtec90/ChatOllama.nvim/issues/210)) ([4444359](https://github.com/ymtec90/ChatOllama.nvim/commit/444435941446671e2f47e31713d4c1c6896bf8d7))
* **awesome_prompts:** add option to start ChatGPT with "Act as..." behaviour ([7a7165f](https://github.com/ymtec90/ChatOllama.nvim/commit/7a7165f506aaefe82ac39baf59680561c1fdc009))
* better handle invalid actions ([#362](https://github.com/ymtec90/ChatOllama.nvim/issues/362)) ([65ca1e3](https://github.com/ymtec90/ChatOllama.nvim/commit/65ca1e3919758af43582c3927569006701a2d275))
* better selection of code ([#169](https://github.com/ymtec90/ChatOllama.nvim/issues/169)) ([8f1f362](https://github.com/ymtec90/ChatOllama.nvim/commit/8f1f3622f4a88550c4d74e0eb9985d76ed588a25))
* change default windows config ([10364d7](https://github.com/ymtec90/ChatOllama.nvim/commit/10364d701f83507d1d36fdd35a64e316106784b6))
* change model from davinci to gpt-turbo for code completion ([#373](https://github.com/ymtec90/ChatOllama.nvim/issues/373)) ([5e8f900](https://github.com/ymtec90/ChatOllama.nvim/commit/5e8f9004ee88d6c02fe428031d3b598d5dfc7cf2))
* change model on the fly ([#415](https://github.com/ymtec90/ChatOllama.nvim/issues/415)) ([a8b5520](https://github.com/ymtec90/ChatOllama.nvim/commit/a8b5520b25cb3a9ccf1fb614f2de4e0fc7457802))
* change the render message function to be able to copy question/answer as it is ([a5e4dfa](https://github.com/ymtec90/ChatOllama.nvim/commit/a5e4dfa1b1f2542108b9b133c4233d0cd2fd6334))
* **chat_window:** add option to scroll up and down using keyboard ([ac9b373](https://github.com/ymtec90/ChatOllama.nvim/commit/ac9b3739c23775668802d43a926a5578d504d509))
* **chat:** add &lt;Enter&gt; as default submit in normal mode ([53978ec](https://github.com/ymtec90/ChatOllama.nvim/commit/53978ec9ae458e587f14994342ab6889166deb87))
* **chat:** add option to switch center and stick to right mode ([3ba3023](https://github.com/ymtec90/ChatOllama.nvim/commit/3ba3023c7fa88e4df1004801309786bc77c2cfd4))
* **chat:** allow delete messages ([b73a36b](https://github.com/ymtec90/ChatOllama.nvim/commit/b73a36b4fd9da33e6c488dc5588c1dcd27b9aea9))
* **chat:** display number of total tokens and price for each answer ([7c35e68](https://github.com/ymtec90/ChatOllama.nvim/commit/7c35e6897f977953d89e3a1338ba04dab1230be8))
* **chat:** enable support for gpt 4 vision api ([#332](https://github.com/ymtec90/ChatOllama.nvim/issues/332)) ([fc0a13f](https://github.com/ymtec90/ChatOllama.nvim/commit/fc0a13f803653051801cfcf7acfd600ce44454a9))
* **chat:** introducting system messages, allow predefine flow using draft messages before submit ([a625e69](https://github.com/ymtec90/ChatOllama.nvim/commit/a625e69bd439cae426d1f1c1e8bb2ad093a2930a))
* **chat:** make show/hide default behaviour for open/close ([2f42d0f](https://github.com/ymtec90/ChatOllama.nvim/commit/2f42d0fd69ba202c2f783faae4aed162014f1416))
* Clean up, documentation, and updates to old code and `actions.json` ([#137](https://github.com/ymtec90/ChatOllama.nvim/issues/137)) ([3ea19ba](https://github.com/ymtec90/ChatOllama.nvim/commit/3ea19ba666e226ac33c8e00c7bf99e81931d7c86))
* **code completion:** add Inital version of code completion ([ee7f528](https://github.com/ymtec90/ChatOllama.nvim/commit/ee7f528702bc7199f322b605cca76a2ae34717c9))
* **code_readibility_analysis action:** add new code readibility analysis action ([7a65824](https://github.com/ymtec90/ChatOllama.nvim/commit/7a65824f99597a13871d9c773c85f7a4b784f8c5))
* **config:** add ability to configure plugin ([2afbca5](https://github.com/ymtec90/ChatOllama.nvim/commit/2afbca5ea936615c2a2e429965bef04d43341a64))
* **copy code:** add option to copy code from last answer ([8fee853](https://github.com/ymtec90/ChatOllama.nvim/commit/8fee853d3162fa868a2d315b003832a57a111064))
* **custom_actions:** add custom code action command ([a0972d6](https://github.com/ymtec90/ChatOllama.nvim/commit/a0972d612825db7eea9327b236bc5ea36120daa5))
* **cycle panes:** move to chat window using cycle panes ([#117](https://github.com/ymtec90/ChatOllama.nvim/issues/117)) ([e04d8b5](https://github.com/ymtec90/ChatOllama.nvim/commit/e04d8b56905fc2874d44ec024eb7aa79aa69a3cb))
* display spinner and total tokens ([fb47b4c](https://github.com/ymtec90/ChatOllama.nvim/commit/fb47b4c64ba021f890ce2b36d031c429ca80196d))
* display total tokens and price ([c33babb](https://github.com/ymtec90/ChatOllama.nvim/commit/c33babb015005cda6042f908ac587e4bc498d041))
* edit inline [WIP] ([e9feafe](https://github.com/ymtec90/ChatOllama.nvim/commit/e9feafe55e3b42f2b23dff74c5f975a93cc9967a))
* edit with instructions using OpenAI functions ([#251](https://github.com/ymtec90/ChatOllama.nvim/issues/251)) ([e79489f](https://github.com/ymtec90/ChatOllama.nvim/commit/e79489ffbeea23962741a103a948aa510b7b6e96))
* **edits:** selected text/whole file using new interactive window ([ca98901](https://github.com/ymtec90/ChatOllama.nvim/commit/ca989015fa29d79a3320bd202ef774a27cf37993))
* enable api host to use http ([#319](https://github.com/ymtec90/ChatOllama.nvim/issues/319)) ([b50fdaf](https://github.com/ymtec90/ChatOllama.nvim/commit/b50fdaf7836c18e0de2f1def0c1f39d56ef8bced))
* enable configuration of predefined chatgpt prompts. ([#134](https://github.com/ymtec90/ChatOllama.nvim/issues/134)) ([64f35c7](https://github.com/ymtec90/ChatOllama.nvim/commit/64f35c7fbb4f527ff368bf9668a72b49ae3a12c2))
* enhance message rendering with rich markdown and styled code blocks ([afdb0d1](https://github.com/ymtec90/ChatOllama.nvim/commit/afdb0d1610acfe9e10b789ff7ffb9146f5f051df))
* Function and non-function system message for ChatGPTEditWithInstructions ([#281](https://github.com/ymtec90/ChatOllama.nvim/issues/281)) ([62443c9](https://github.com/ymtec90/ChatOllama.nvim/commit/62443c9eb261e641d20af143357b157e3f542bb5))
* help panel in chat and edit ([#336](https://github.com/ymtec90/ChatOllama.nvim/issues/336)) ([1f69ba2](https://github.com/ymtec90/ChatOllama.nvim/commit/1f69ba297388bccc604a76d9c940cb26156c5cd1))
* **hlgroups:** do not override existing hlgroups ([3f6fd34](https://github.com/ymtec90/ChatOllama.nvim/commit/3f6fd348df53b9d15aa0a58709562cf0a3b4636a))
* implement core architecture and Ollama API integration for ChatOllama.nvim ([4c02957](https://github.com/ymtec90/ChatOllama.nvim/commit/4c0295700163481de2ee10f1e89c2f207e9f28bd))
* improve input UX with inline [@refs](https://github.com/refs), history, and token counter ([c10fccf](https://github.com/ymtec90/ChatOllama.nvim/commit/c10fccf034e3c937e7352e2c7da03e440dda5844))
* improve sessions panel with date grouping and visible icons ([cde4c8b](https://github.com/ymtec90/ChatOllama.nvim/commit/cde4c8bf88ca35c334335bc516f5959b3cf5bb4f))
* improve sessions panel with date grouping and visible icons ([017158e](https://github.com/ymtec90/ChatOllama.nvim/commit/017158e522a116b0f8a90d40e2b4c71d8dc76d06))
* improve UX with contextual hints bar and revised keybindings ([556bf53](https://github.com/ymtec90/ChatOllama.nvim/commit/556bf53188642a7af5236d665f46c6d4ea3c5c2d))
* initial commit ([19e3f19](https://github.com/ymtec90/ChatOllama.nvim/commit/19e3f193c38dcc9be56eff71716b7ac2b582f49b))
* initialize core project structure and base Ollama API client implementation ([5b669d7](https://github.com/ymtec90/ChatOllama.nvim/commit/5b669d7da71d81e3c687a7f31d05760f79365950))
* **keymaps:** allow rebinding sessions pane mappings ([#87](https://github.com/ymtec90/ChatOllama.nvim/issues/87)) ([1ebbec2](https://github.com/ymtec90/ChatOllama.nvim/commit/1ebbec2053a5d79bfbffc5291396fdbeea41329b))
* **keymaps:** customise keymaps ([262ec04](https://github.com/ymtec90/ChatOllama.nvim/commit/262ec042d872616d7b1d2efbdece192d2c991535)), closes [#11](https://github.com/ymtec90/ChatOllama.nvim/issues/11)
* Limit Visible Lines in Input Popup ([#253](https://github.com/ymtec90/ChatOllama.nvim/issues/253)) ([5e30c7b](https://github.com/ymtec90/ChatOllama.nvim/commit/5e30c7be815d7f79fda650fd57a723724b646d8c))
* make diff mode more readable. ([#197](https://github.com/ymtec90/ChatOllama.nvim/issues/197)) ([f189c51](https://github.com/ymtec90/ChatOllama.nvim/commit/f189c51d03316b4ab02766c5fed6f876f5d57cbb))
* make several highlights configurable ([#416](https://github.com/ymtec90/ChatOllama.nvim/issues/416)) ([4cf2bf6](https://github.com/ymtec90/ChatOllama.nvim/commit/4cf2bf6e2d9dc76fde1f1a72c16709a213fa401f))
* make trouble.nvim optional ([#450](https://github.com/ymtec90/ChatOllama.nvim/issues/450)) ([a54716b](https://github.com/ymtec90/ChatOllama.nvim/commit/a54716b8dd573350379588c065e4b2cc070f8d9c))
* modularise the openAi calls ([#61](https://github.com/ymtec90/ChatOllama.nvim/issues/61)) ([d529fc2](https://github.com/ymtec90/ChatOllama.nvim/commit/d529fc291472e8595a8ef35523a7f39341532a8b))
* **multiline prompt:** make Prompt Multiline ([28ac3ba](https://github.com/ymtec90/ChatOllama.nvim/commit/28ac3ba0e90a6aa765967a2b238491d96666e16b)), closes [#84](https://github.com/ymtec90/ChatOllama.nvim/issues/84)
* read-only settings panel and window resize handling ([d8753aa](https://github.com/ymtec90/ChatOllama.nvim/commit/d8753aa4fd5a54aa34562964cb24e2f08baa1b6e))
* **sessions:** add option to manage sessions (select, delete) ([49f714c](https://github.com/ymtec90/ChatOllama.nvim/commit/49f714c9f77a33b986e7176db53386487f5c1b80))
* **sessions:** allow renaming sessions add fix windows issues ([a4f32a5](https://github.com/ymtec90/ChatOllama.nvim/commit/a4f32a599bb8532bee199b5f6d0e4a19ecdb740d))
* **sessions:** introducing persistant sessions ([e37527f](https://github.com/ymtec90/ChatOllama.nvim/commit/e37527f1e2567ee205d4cae0f8ea11d2f1be5eba))
* set filetype for input window ([#277](https://github.com/ymtec90/ChatOllama.nvim/issues/277)) ([156c1a0](https://github.com/ymtec90/ChatOllama.nvim/commit/156c1a0bce74da23574d1422f936cebfa0868676))
* set markdown as chat window filetype ([95598c6](https://github.com/ymtec90/ChatOllama.nvim/commit/95598c64d93509a38e14f2d9bcf7b1670c1021eb))
* **settings:** add settings window with api options ([ed6e3aa](https://github.com/ymtec90/ChatOllama.nvim/commit/ed6e3aa0dddd1a53c16442a8cdbbd484626a3c5a))
* **stream:** start using stream response ([4ac97f7](https://github.com/ymtec90/ChatOllama.nvim/commit/4ac97f7e6d8d950528be8282a770f1b0c47f373c))
* Support dynamic model display in settings panel ([351eee0](https://github.com/ymtec90/ChatOllama.nvim/commit/351eee0bc95bb8929c9a267849fa8e109d12c8f7))
* switch to real chat-gpt using gpt-3.5-turbo model by default ([8765cce](https://github.com/ymtec90/ChatOllama.nvim/commit/8765ccedcfd9eea978108a289a9194e066ceb750))
* update grammar_correction action to support custom language ([#177](https://github.com/ymtec90/ChatOllama.nvim/issues/177)) ([c073f0f](https://github.com/ymtec90/ChatOllama.nvim/commit/c073f0f8f8cf27cacc79bdcd612fe769814dab0c))
* **v2:** complete phases 0-3 (CI/CD, edge presets, embedded prompts, zero-dep UI) ([f0566fc](https://github.com/ymtec90/ChatOllama.nvim/commit/f0566fcf99586172cc0a7cc915a7e94c539596e9))
* **v2:** complete phases 4-5, audit hardening, and bilingual README refactor ([aa28a2f](https://github.com/ymtec90/ChatOllama.nvim/commit/aa28a2f375124f8cdc324b1804f5f0e08ba88f3d))


### Bug Fixes

* `<C-u>` and `<C-d` scrolling for specific window sizes ([#130](https://github.com/ymtec90/ChatOllama.nvim/issues/130)) ([369f677](https://github.com/ymtec90/ChatOllama.nvim/commit/369f6778677f0cc69d9a7003097620de0ebcb373))
* `cycle_windows` when settings are closed ([#129](https://github.com/ymtec90/ChatOllama.nvim/issues/129)) ([9ac58d4](https://github.com/ymtec90/ChatOllama.nvim/commit/9ac58d475ac11dfcb3f9c8e3e7f98f9772b350c2))
* 🔒 localize TMP_MSG_FILENAME to prevent race conditions ([320d31a](https://github.com/ymtec90/ChatOllama.nvim/commit/320d31a55a6e8261c30f632a77f97628853c296d))
* 303: curl error ([#305](https://github.com/ymtec90/ChatOllama.nvim/issues/305)) ([a5448ee](https://github.com/ymtec90/ChatOllama.nvim/commit/a5448eed0c3d72630ae9809383c21c5a31c5c8b4))
* **act_as:** handling the awesome_prompts csv ([5f25563](https://github.com/ymtec90/ChatOllama.nvim/commit/5f25563f1a9d4c47ff6742791a47bfb00233b666))
* actions ([#146](https://github.com/ymtec90/ChatOllama.nvim/issues/146)) ([a18b19c](https://github.com/ymtec90/ChatOllama.nvim/commit/a18b19cbb3e20b91d7bf9b662bf29dd66158112c))
* **acts_as:** bug introduced by settings window ([ce75993](https://github.com/ymtec90/ChatOllama.nvim/commit/ce7599398d8a5e3427d0344861006ed03b737fe4))
* add argument validation to action init ([b1ee3ad](https://github.com/ymtec90/ChatOllama.nvim/commit/b1ee3adc17d17d4f8a206ba5fb32441ba6c3d6e4))
* add missing default close code edit window keymap to config ([87ad837](https://github.com/ymtec90/ChatOllama.nvim/commit/87ad837c8f870648e98c02da60727db6aae1b1ab))
* another issue related to unexpected push ([d6bc6d8](https://github.com/ymtec90/ChatOllama.nvim/commit/d6bc6d82d30a3dc2c8f475a88bc153c16aab3d1b))
* **api:** error handling when calling API ([682591c](https://github.com/ymtec90/ChatOllama.nvim/commit/682591cb5936a8d86a62a42977b48f8ec303a033)), closes [#10](https://github.com/ymtec90/ChatOllama.nvim/issues/10)
* **api:** fix issue loading Azure OpenAI configuration ([#364](https://github.com/ymtec90/ChatOllama.nvim/issues/364)) ([dc6f76e](https://github.com/ymtec90/ChatOllama.nvim/commit/dc6f76efcf8db15d21c9554d5da2211990ba4099))
* **api:** warn instead of crash in unconfigured environments ([#202](https://github.com/ymtec90/ChatOllama.nvim/issues/202)) ([af509fc](https://github.com/ymtec90/ChatOllama.nvim/commit/af509fceb70cab1867a611f3d8fad6d3e7760fb0))
* better newline handling in interactive code edits and edit actions ([#103](https://github.com/ymtec90/ChatOllama.nvim/issues/103)) ([8797871](https://github.com/ymtec90/ChatOllama.nvim/commit/8797871b5d11d256834b1c474ca9016dd0137dcb))
* buffer is not 'modifiable' error ([9dfe972](https://github.com/ymtec90/ChatOllama.nvim/commit/9dfe9721fa7f9e95c90e541c7161e4aec97aee41)), closes [#340](https://github.com/ymtec90/ChatOllama.nvim/issues/340)
* change create draft message keybinding ([f1453f5](https://github.com/ymtec90/ChatOllama.nvim/commit/f1453f588eb47e49e57fa34ac1776b795d71e2f1))
* **chat_window:** invalid layout size ([c5a200f](https://github.com/ymtec90/ChatOllama.nvim/commit/c5a200fd4d8be80476dfe0716a809c14ca7a5283)), closes [#2](https://github.com/ymtec90/ChatOllama.nvim/issues/2)
* **chat:** fix chat init on modes change ([ceb0ebf](https://github.com/ymtec90/ChatOllama.nvim/commit/ceb0ebfc48de748a94275c272f5c1f76adcd05b6))
* **chat:** fix message selection ([5a6287c](https://github.com/ymtec90/ChatOllama.nvim/commit/5a6287cdd90838c727cb8ac8dbd4787702445680))
* **chat:** fix scrolling ([be2c629](https://github.com/ymtec90/ChatOllama.nvim/commit/be2c62986ef3223a61d2f1dcf41915a70307afca))
* **chat:** fix window redraw ([f4befd1](https://github.com/ymtec90/ChatOllama.nvim/commit/f4befd13fe9552aaa88212f30da63201f2dec0c9))
* **ci:** add required StyLua version and configure LuaLS job ([ab131b9](https://github.com/ymtec90/ChatOllama.nvim/commit/ab131b9d04b606a02535005ef64ddb253c870317))
* **ci:** serialize macos-latest matrix to prevent runner queue timeouts ([6624af3](https://github.com/ymtec90/ChatOllama.nvim/commit/6624af310456b9bd3fa51095462a008c3bb7711c))
* cleanup prompts finder job on close ([10298bf](https://github.com/ymtec90/ChatOllama.nvim/commit/10298bfd2edb7f33542fc2826a1168706170f07f))
* cleanup prompts finder job on close ([16bfe95](https://github.com/ymtec90/ChatOllama.nvim/commit/16bfe9502d8161c6053e7e96be42a6fc3a85c72b))
* **code_completion:** fix issue with missing model for code completion ([5a0fdf6](https://github.com/ymtec90/ChatOllama.nvim/commit/5a0fdf6c408a53924081aff0b7379e765c7edc1b))
* **code_edits:** paste issue when whole text is selected ([6c7e326](https://github.com/ymtec90/ChatOllama.nvim/commit/6c7e326add8fbb8c6662d92dd6bd9e1eb15f7c5a))
* **config:** fix issue with read config ([1e3e0a3](https://github.com/ymtec90/ChatOllama.nvim/commit/1e3e0a3c3c9b6e07cf46a7d5c57a08720199d9f0))
* Convert table value to string ([#378](https://github.com/ymtec90/ChatOllama.nvim/issues/378)) ([0b2ea8e](https://github.com/ymtec90/ChatOllama.nvim/commit/0b2ea8ef1036a7b6318b12747098c7ea92d4d9c2))
* cursor position outside buffer ([#217](https://github.com/ymtec90/ChatOllama.nvim/issues/217)) ([98764f0](https://github.com/ymtec90/ChatOllama.nvim/commit/98764f0ff4858b354923ecd17eeb7be09cc95b64))
* default window hl groups ([d1f480b](https://github.com/ymtec90/ChatOllama.nvim/commit/d1f480b83653ab88327d583876c250e0a27e0cce))
* **edits:** bug introduced by adding settings window ([ededcfe](https://github.com/ymtec90/ChatOllama.nvim/commit/ededcfee3b65c65732b9ec7a2748447bbb4548bc))
* error "curl: no URL specified" ([#266](https://github.com/ymtec90/ChatOllama.nvim/issues/266)) ([1e16948](https://github.com/ymtec90/ChatOllama.nvim/commit/1e169483711266c6b74be6df414079fd7b17708e))
* explicit resource cleanup for background jobs in prompts finder ([ea7c64c](https://github.com/ymtec90/ChatOllama.nvim/commit/ea7c64c7c65d0b8ece16f7e48f9e3975a2cc749d))
* Fix an error that prevents the plugin from opening after renaming a session ([#100](https://github.com/ymtec90/ChatOllama.nvim/issues/100)) ([e123fc7](https://github.com/ymtec90/ChatOllama.nvim/commit/e123fc7bc077b70906b87a8ece91461836a84ded))
* fix bug with cycle remaping and session load ([3ad20ae](https://github.com/ymtec90/ChatOllama.nvim/commit/3ad20aeee036378478bfb75788c6e287964ece8e))
* fix checking trouble installed ([#469](https://github.com/ymtec90/ChatOllama.nvim/issues/469)) ([5b6d296](https://github.com/ymtec90/ChatOllama.nvim/commit/5b6d296eefc75331e2ff9f0adcffbd7d27862dd6))
* fix issue with actions ([62d10e4](https://github.com/ymtec90/ChatOllama.nvim/commit/62d10e47bc096db732c6c62307c6c26e5e708f8d)), closes [#155](https://github.com/ymtec90/ChatOllama.nvim/issues/155)
* fix issue with code edits after chat refactor ([d845b4a](https://github.com/ymtec90/ChatOllama.nvim/commit/d845b4a57e4e9ade1c26ee48c846cbbac6624095))
* fix issue with displaying loading message in actions ([cd0ae3f](https://github.com/ymtec90/ChatOllama.nvim/commit/cd0ae3f865fb89d87c904c3de14502dd7dcee5af))
* fix issue with missing module ([4cca045](https://github.com/ymtec90/ChatOllama.nvim/commit/4cca045c95495f52340b953e2380e68b44d9f02e))
* fix issue with missing module (still in development) ([39ff544](https://github.com/ymtec90/ChatOllama.nvim/commit/39ff544391d78b4c0486a76cdfe61ea6527bed40))
* fix issue with rendering price + remove some debug messages ([d656818](https://github.com/ymtec90/ChatOllama.nvim/commit/d656818c6968b25b68db94bd4abbd37330cbd3f0))
* fix loading spaces ([467954f](https://github.com/ymtec90/ChatOllama.nvim/commit/467954fbbdb3188e7e1f021a18b746df3fd611bc))
* fix session auto name + don't allow to draft a empty message ([e6982ab](https://github.com/ymtec90/ChatOllama.nvim/commit/e6982ab985d42a294625ea4634fa0003306380a2))
* fix styling ([b5f35e4](https://github.com/ymtec90/ChatOllama.nvim/commit/b5f35e479c23f0d67ddd62958bee224081d10798))
* Hide tokens price if it covers the input text ([#133](https://github.com/ymtec90/ChatOllama.nvim/issues/133)) ([03aa617](https://github.com/ymtec90/ChatOllama.nvim/commit/03aa617513f1d41497369b3f651c791be83ec3d9))
* issue with cycling panes in edit_with_instructions ([#388](https://github.com/ymtec90/ChatOllama.nvim/issues/388)) ([aadb607](https://github.com/ymtec90/ChatOllama.nvim/commit/aadb607038d53d97be4da368b07355f65ad3f047))
* issue with edit with instructions window ([#390](https://github.com/ymtec90/ChatOllama.nvim/issues/390)) ([451197a](https://github.com/ymtec90/ChatOllama.nvim/commit/451197a376410b88d417f215a3fcdd6cbbc20d95))
* issue with non-existing buffer ([f2541d5](https://github.com/ymtec90/ChatOllama.nvim/commit/f2541d58a9818ef576854bbadfd42a7ea1625095))
* json decode ([#396](https://github.com/ymtec90/ChatOllama.nvim/issues/396)) ([df53728](https://github.com/ymtec90/ChatOllama.nvim/commit/df53728e05129278d6ea26271ec086aa013bed90))
* **keymaps:** change default keymap for cycle modes ([7fdf94b](https://github.com/ymtec90/ChatOllama.nvim/commit/7fdf94b5b037367a5f2564b92df294ddd266545f))
* **lint:** resolve Selene diagnostics for CI ([1ca5659](https://github.com/ymtec90/ChatOllama.nvim/commit/1ca56595b8f708f7aa03b6822180fb83425e6543))
* make it compatible with windows  ([#148](https://github.com/ymtec90/ChatOllama.nvim/issues/148)) ([f842eb1](https://github.com/ymtec90/ChatOllama.nvim/commit/f842eb1d9f65ec689754ca9753fab4da28755666))
* minor fixes of chat behaviour ([5348ec4](https://github.com/ymtec90/ChatOllama.nvim/commit/5348ec4c5c664cfd48ee72213efc785e520d93a2))
* move token price to not hide last line ([60b4824](https://github.com/ymtec90/ChatOllama.nvim/commit/60b4824f34603d1553374e1a4873bc0ea0dc6ee3))
* nil value for API key [#299](https://github.com/ymtec90/ChatOllama.nvim/issues/299) ([#301](https://github.com/ymtec90/ChatOllama.nvim/issues/301)) ([7db348d](https://github.com/ymtec90/ChatOllama.nvim/commit/7db348d7b45a84d6144354d90d5d16315c422e5a))
* Optimize user experience ([#204](https://github.com/ymtec90/ChatOllama.nvim/issues/204)) ([3ea58d0](https://github.com/ymtec90/ChatOllama.nvim/commit/3ea58d0b460753ddae6ebfa6033e85599153b0f1))
* Pass callback function for all Config load from env ([#306](https://github.com/ymtec90/ChatOllama.nvim/issues/306)) ([9f8062c](https://github.com/ymtec90/ChatOllama.nvim/commit/9f8062c7c40ec082c49f10e20818333a972b8063))
* permit ChatGPTEditWithInstructions to work with visual range ([#273](https://github.com/ymtec90/ChatOllama.nvim/issues/273)) ([1de23df](https://github.com/ymtec90/ChatOllama.nvim/commit/1de23df2e5707eb09ed6a3e66df97a697dde5deb))
* properly apply input/output settings on panel toggles ([d068fed](https://github.com/ymtec90/ChatOllama.nvim/commit/d068fedba4302abf39774ad5abc8c4517e4e1c95))
* question highlighting ([5c8d37d](https://github.com/ymtec90/ChatOllama.nvim/commit/5c8d37de8d04049df4461cb83cadd3a9e0d04f9f))
* **quit:** fix error occured when closing plugin with :q ([c00eab3](https://github.com/ymtec90/ChatOllama.nvim/commit/c00eab31efe7aa850a796974e90a446df4b00f73))
* remove margin from input window when border style is 'none'. ([#321](https://github.com/ymtec90/ChatOllama.nvim/issues/321)) ([800f24c](https://github.com/ymtec90/ChatOllama.nvim/commit/800f24c5d86799a8cd04176a2e15f841310da9f0))
* replace deprecated OpenAI edit models with chat completions ([70c24d6](https://github.com/ymtec90/ChatOllama.nvim/commit/70c24d6babbdc8308afc38d13d3e09293c7db5ed))
* replace insecure os.tmpname with vim.fn.tempname ([c4fe678](https://github.com/ymtec90/ChatOllama.nvim/commit/c4fe678823e1cccff7f172c20e292dc4323f897d))
* restore input and output settings when toggling help or settings panels in code_edits ([698da96](https://github.com/ymtec90/ChatOllama.nvim/commit/698da9632053e9092e10ed32eea08cd760d0009d))
* restrict close keybinding to normal mode only ([5c54a7e](https://github.com/ymtec90/ChatOllama.nvim/commit/5c54a7e9de67e2f8f8c3ed60f872f4a34a3e65ff))
* set input and output settings on panel toggle ([b977ebe](https://github.com/ymtec90/ChatOllama.nvim/commit/b977ebe718eca605b94d88334b162258f5209aa4))
* set input and output settings on panel toggle ([9920a5c](https://github.com/ymtec90/ChatOllama.nvim/commit/9920a5c836bfce0d5cbd9cdb8c864be00f2c1a16))
* settings saving. The filename is not properly created ([#174](https://github.com/ymtec90/ChatOllama.nvim/issues/174)) ([cd060d2](https://github.com/ymtec90/ChatOllama.nvim/commit/cd060d2dd9abb72e24d7921cdbcf3f57cc720105))
* spelling error in Question Sign highlight ([#274](https://github.com/ymtec90/ChatOllama.nvim/issues/274)) ([8f35df3](https://github.com/ymtec90/ChatOllama.nvim/commit/8f35df3a274e7309c2d8a2f7ddb2f2a6cc137f5b))
* **stylua:** fix stylua issue ([f499559](https://github.com/ymtec90/ChatOllama.nvim/commit/f499559f636676498692a2f19e74b077cbf52839))
* type error on stream after window close ([#325](https://github.com/ymtec90/ChatOllama.nvim/issues/325)) ([#326](https://github.com/ymtec90/ChatOllama.nvim/issues/326)) ([4e34343](https://github.com/ymtec90/ChatOllama.nvim/commit/4e34343cd01e796c235f5760e59f99a025711efa))
* typo in README.md for ChatGPTEditWithInstructions command mapping ([#219](https://github.com/ymtec90/ChatOllama.nvim/issues/219)) ([7843d23](https://github.com/ymtec90/ChatOllama.nvim/commit/7843d239f6b9e457467370870ba3aff6c0c4ea05))
* typos in code ([89902b0](https://github.com/ymtec90/ChatOllama.nvim/commit/89902b04f932571579883ad61c74061c08c36e02))
* Use Add `local` to `M` definition so that it does not pollute global namespace ([#161](https://github.com/ymtec90/ChatOllama.nvim/issues/161)) ([1ca4211](https://github.com/ymtec90/ChatOllama.nvim/commit/1ca4211880375dbd7be888da0f50dd2bf7c93a30))
* Use temp file to workaround cURL message encoding issue ([#119](https://github.com/ymtec90/ChatOllama.nvim/issues/119)) ([4d345b9](https://github.com/ymtec90/ChatOllama.nvim/commit/4d345b90a082e8e71d95dd16721ebefe6641110a))
* Windows adding whitespace at the end of the key ([#188](https://github.com/ymtec90/ChatOllama.nvim/issues/188)) ([da445ce](https://github.com/ymtec90/ChatOllama.nvim/commit/da445ce3fbfe3d657090a621940123bba5eff034))


### Performance Improvements

* eliminate blocking I/O in API call ([a8ce09d](https://github.com/ymtec90/ChatOllama.nvim/commit/a8ce09d8db51bd15f0bde15399817e6e34de1b49))
* optimize Chat:toString using table.concat ([a2fe1d2](https://github.com/ymtec90/ChatOllama.nvim/commit/a2fe1d2e34fa1d98a9d2dfe57e661124fce7b0c7))
* optimize string concatenation in chat streaming ([6aecf3d](https://github.com/ymtec90/ChatOllama.nvim/commit/6aecf3d15be4d08c8b0b03e8249d7604b50faa04))
* optimize Tokens.calculate_tokens string concatenation ([7a217b9](https://github.com/ymtec90/ChatOllama.nvim/commit/7a217b9592ab712cec80e13f4d80cc431c168471))
* optimize word count iteration ([c6791cf](https://github.com/ymtec90/ChatOllama.nvim/commit/c6791cf8f12357cbd5255c7338d8aa4b3267666b))
* remove blocking file I/O in Api.make_call ([bfeda91](https://github.com/ymtec90/ChatOllama.nvim/commit/bfeda9180aad778faea124b9ad2b444d4e260af3))


### Miscellaneous Chores

* **release:** prepare v2.0.0 ([617d6f8](https://github.com/ymtec90/ChatOllama.nvim/commit/617d6f8c46710808d160c30834e7f9360aca5aab))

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
