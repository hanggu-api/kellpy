# Plano: documentos digitais no cadastro de motoristas

## Objetivo

Permitir que motoristas enviem CNH e CRLV-e digitais (PDF ou imagem) e capturem fotos guiadas do veículo. Usar Google Cloud Vision OCR para ler a placa e um classificador visual para identificar frente/traseira e estimar a cor; automatizar aprovações somente quando regras e autenticidade forem verificáveis.

## Estado atual e decisões

- O app Flutter seleciona apenas imagens para CNH; o backend aceita PDF para `ID_FRONT` e `ID_BACK`, mas exige os dois tipos.
- O cadastro exige frente/verso da identidade, uma foto e um vídeo do veículo. A foto não distingue dianteira de traseira nem extrai placa/cor. Ainda não existe tipo de documento CRLV-e.
- Os arquivos são enviados diretamente para um bucket S3 privado. O painel administrativo já permite consultar casos e revisar documentos.
- A disponibilidade do motorista depende de `VerificationCase.status = APPROVED`.
- Decidido: CNH e CRLV-e em PDF ou imagem; comparar a placa extraída do CRLV-e com a placa do veículo cadastrada; usar regras para aprovação automática.
- Nova necessidade: na captura, reconhecer se a foto mostra a frente ou a traseira, ler a placa e estimar a cor predominante do veículo. O motorista deve enquadrar o veículo inteiro e manter a placa legível; leitura incerta pede nova foto ou revisão.
- Limite de segurança: OCR do Vision não comprova autenticidade. Sem validação de assinatura/QR ou outra fonte oficial confiável, o caso deve ir para revisão humana.

## Tarefas

- [ ] Definir as regras: CNH contra identidade, validade e categoria; placa OCR das fotos contra CRLV-e e placa cadastrada; cor estimada nas fotos contra cor declarada no CRLV-e. Definir categorias de cor, confiança mínima e quando divergências exigem revisão. → Matriz de regras aprovada antes de automatizar decisões.
- [ ] Adaptar modelo e API para CNH digital em arquivo único ou imagens frente/verso, CRLV-e e fotos separadas de frente/traseira; persistir campos extraídos, origem, confiança, versão das regras e autenticidade sem guardar dados desnecessários. → Migração aditiva validada e submissão bloqueia se faltar documento ou vista obrigatória.
- [ ] Atualizar o cadastro Flutter para selecionar PDF/imagem para documentos e abrir captura guiada para frente/traseira do veículo. Após cada foto, mostrar placa/cor reconhecidas para conferência e permitir repetir ou reenviar. → Testes cobrem permissões, cancelamento, baixa confiança, formatos inválidos e retomada.
- [ ] Integrar Google Cloud Vision somente no backend, com identidade de serviço e permissões mínimas. Definir o caminho seguro para PDFs, pois os originais estão no S3 privado e a análise de PDF pode exigir um objeto acessível via Google Cloud Storage; limitar retenção e apagar cópias temporárias. → Teste de integração processa amostras sem credenciais no app, logs ou respostas da API.
- [ ] Criar processamento assíncrono e idempotente: usar Vision OCR para placa nas fotos e dados do CRLV-e; classificar vista e cor predominante por modelo visual; comparar placa/cor extraídas com o CRLV-e e cadastro. → Retry não duplica resultados; baixa confiança, divergência ou falha de serviço pede nova captura/revisão, nunca aprovação automática.
- [ ] Adicionar validação de autenticidade adequada ao documento digital e exibir no painel os campos extraídos, confiança, divergências e evidência da validação; manter aprovação/rejeição manual como fallback. → Só casos com autenticidade validada e todas as regras aprovadas podem receber `APPROVED` automaticamente; demais ficam `IN_REVIEW`.
- [ ] Cobrir API, regras, permissões e fluxo Flutter; verificar que o bloqueio de disponibilidade continua eficaz e auditar decisões automáticas e manuais. → Testes incluem documento expirado, identidade divergente, placa divergente, arquivo adulterado/ilegível, falso positivo, indisponibilidade da Vision e repetição de envio.

## Concluído quando

- CNH e CRLV-e digitais podem ser enviados do app sem exigir impressão ou captura de documento físico.
- O app identifica a vista do veículo, lê a placa e estima a cor; placa/cor podem ser conferidas contra os dados do CRLV-e.
- Os dados extraídos são conferíveis e as decisões são explicáveis/auditáveis.
- OCR isolado nunca aprova identidade ou propriedade/autenticidade documental.
- Toda incerteza cai em revisão humana; somente verificação aprovada libera o motorista para ficar disponível.
- Documentos e resultados têm acesso restrito, retenção definida e nenhum segredo Google no cliente.

## Decisão técnica pendente

Escolher e testar a validação oficial de autenticidade do QR/assinatura dos documentos aceitos. Google Cloud Vision fará OCR da placa/textos, não classificação confiável de orientação/cor nem validação governamental. Escolher o runtime do classificador visual (no aparelho ou backend) após medir precisão, latência e custo; qualquer dado usado para aprovação deve ser validado no backend.