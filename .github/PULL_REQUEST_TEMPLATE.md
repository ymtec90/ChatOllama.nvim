## Resumo

<!-- Descreva brevemente o objetivo deste PR e a fase/issue relacionada em docs/PRD.md. -->

## Preset & Ambiente Alvo

- Preset testado (`edge_8gb` / `hackintosh_i5_7300u_8gb` / `balanced_16gb` / `custom`):
- Saída de `:checkhealth chatollama` (se aplicável):

## Checklist de Qualidade

- [ ] Código formatado com `stylua --check lua tests plugin`
- [ ] Lint estático aprovado (`selene lua tests plugin`)
- [ ] Testes headless aprovados (`nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run()"`)
- [ ] Higiene verificada (`bash tests/check_hygiene.sh` e `nvim --headless -u NONE -l tests/validate_prompts.lua`)
- [ ] Zero dependências obrigatórias adicionadas e zero chamadas HTTP externas em runtime
