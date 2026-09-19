# Busca contextual com Cloudflare e Google Places

Objetivo: interpretar linguagem natural, consultar primeiro o catálogo local e buscar no Google apenas quando não houver resposta local adequada, oferecendo destino e contatos reais.

- [ ] Implementar interpretação estruturada Cloudflare com memória de frases, validação e fallback explícito.
- [ ] Unificar autocomplete com/sem sessão; consultar catálogo, produtos e serviços locais por intenção e proximidade.
- [ ] Buscar estabelecimentos via Google Text Search e endereços via Autocomplete; persistir IDs antes da resposta e conteúdo apenas sob retenção configurada/licenciada.
- [ ] Atualizar painel Flutter: intenção, locais, horário conhecido/desconhecido, ir até o local e contatos/links cadastrados.
- [ ] Testar hospital, pet shop, restaurante, dentista, endereço numerado, cache, falhas e respostas assíncronas fora de ordem.

Escopo excluído: cadastro, login social, release de lojas, checkout novo e alterações gerais de autenticação.
Aprendizado significa memória/recuperação de interpretações e confirmação de seleção; não treinamento dos pesos do modelo.
