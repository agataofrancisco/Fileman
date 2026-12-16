# Conformidade Google Play — LIVRE

## MANAGE_EXTERNAL_STORAGE
- **Não usada.** A LIVRE funciona com MediaStore + SAF + intents oficiais do SO,
  sem esta permissão especial. Variante sem ela implementada e compilada.
- Mesmo que fosse usada, não acederia a diretórios internos privados nem a
  `/Android/data` de outras apps.

## Permissões declaradas (escopo mínimo)
- `READ_MEDIA_IMAGES/VIDEO/AUDIO` (Android 13+) + `READ_EXTERNAL_STORAGE`
  (maxSdk 32, legado): listagem de média partilhada via MediaStore.
- `INTERNET`: gateway Jev/TypeSafe (opcional, opt-in) e download do modelo OCR
  do ML Kit na primeira utilização.
- `PACKAGE_USAGE_STATS` (opcional): declarada apenas para medir cache/dados de
  outras apps. É uma permissão especial que o utilizador concede manualmente nas
  Definições do Android; a app deteta a ausência do acesso e mostra
  **Indisponível** em vez de zero. Nunca lê conteúdo privado de outras apps.
- **Não usadas (por princípio de least privilege e política Play):**
  `QUERY_ALL_PACKAGES`, `AccessibilityService`. Visibilidade de apps via
  `<queries>` (MAIN/LAUNCHER) apenas.

## Políticas a verificar — estado
- Acesso a fotos/vídeos: via MediaStore com permissão just-in-time. ✅
- Visibilidade de aplicações: `<queries>` MAIN/LAUNCHER, sem `QUERY_ALL_PACKAGES`. ✅
- Uso de dados / Data Safety do console Play: documentado em
  `docs/privacy-policy-pt-AO.md`. ✅
- Descrição honesta, privacy policy, disclosures e procedimento de remoção de
  dados próprios: privacy policy criada em pt-AO. ✅
- Consentimento Jev opt-in divulgado: feature flag desligada por defeito,
  consentimento por escopo (texto/imagem), orçamento por sessão. ✅
- Não prometer limpeza impossível (cache privada do Chrome, base de dados do
  WhatsApp): comunicado nos ecrãs e docs. ✅

## APK externo vs Play
- Mesmo conjunto de permissões para release externa e Play. Não promover trabalho
  que burle políticas do Google Play. ✅

## Declarações necessárias
- Justificativa de `MANAGE_EXTERNAL_STORAGE`: não usada (variante sem ela).
- Textos de privacidade em pt-AO: `docs/privacy-policy-pt-AO.md`.
- Consentimento Jev opt-in divulgado: docs + ecrã `/classification`.

