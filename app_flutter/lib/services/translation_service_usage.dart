// Exemplo de uso do TranslationService no Flutter
//
// Este arquivo demonstra como migrar strings hardcoded para usar o sistema
// de tradução dinâmica (backend + cache local + fallback ARB).

import 'package:flutter/material.dart';
import 'package:flowai/services/translation_service.dart';
import 'package:flowai/l10n/generated/app_localizations.dart';

// ❌ ANTES: String hardcoded
// Text('Bem-vindo ao Flowai')

// ✅ DEPOIS: Usando TranslationService (em widgets com BuildContext)
class ExemploWidget extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // Opção 1: Extension .tr() no BuildContext (recomendado)
    // Tenta: cache remoto → ARB local → key
    return Column(
      children: [
        Text(context.tr('welcomeBack')),  // "Bem-vindo de volta"
        Text(context.tr('createYourAccount')),  // "Crie sua conta"
      ],
    );
  }
}

// ✅ DEPOIS: Função global tr() (para contextos sem BuildContext)
class ExemploSemContext {
  void exemplo(BuildContext context) {
    final service = TranslationService();
    // Com fallback ARB
    final arb = AppLocalizations.of(context);
    if (arb != null) {
      print(service.translateWithFallback('login', arb));
    }
    // Sem fallback (apenas cache remoto → key)
    print(service.translate('login'));
  }
}

// ✅ Mudança de idioma em tempo de execução
class LanguageSelector extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final service = TranslationService();
    
    return DropdownButton<String>(
      value: service.currentLocale,
      items: TranslationService.supportedLocales.map((locale) {
        return DropdownMenuItem(
          value: locale,
          child: Text(locale),
        );
      }).toList(),
      onChanged: (locale) async {
        if (locale != null) {
          await service.setLocale(locale);
          // UI atualiza automaticamente via StreamBuilder ouvindo localeChanges
        }
      },
    );
  }
}

// ✅ Sincronização manual (ex: botão "Atualizar traduções")
class SyncButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final service = TranslationService();
    
    return ElevatedButton(
      onPressed: () async {
        final result = await service.syncTranslations(force: true);
        if (result.success) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${result.synced} traduções atualizadas')),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro: ${result.error}')),
          );
        }
      },
      child: Text('Atualizar Traduções'),
    );
  }
}

// ✅ StreamBuilder para reagir a mudança de idioma
class LocalizedText extends StatelessWidget {
  final String translationKey;
  final List<String>? args;
  
  const LocalizedText(this.translationKey, {this.args, super.key});
  
  @override
  Widget build(BuildContext context) {
    final service = TranslationService();
    
    return StreamBuilder<String>(
      stream: service.localeChanges,
      initialData: service.currentLocale,
      builder: (context, snapshot) {
        return Text(context.tr(translationKey, args: args));
      },
    );
  }
}

// ✅ Verificar atualizações disponíveis (para mostrar badge de "novo")
class UpdateChecker {
  static Future<bool> checkForUpdates() async {
    final service = TranslationService();
    return await service.hasUpdates();
  }
}