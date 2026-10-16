import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/stripe_requirement_label.dart';

void main() {
  test('shows a Portuguese explanation for known Stripe requirements', () {
    expect(
      stripeRequirementLabel(
        'identity.individual.verification.proof_of_liveness',
      ),
      'Confirme sua identidade pela verificação facial da Stripe.',
    );
  });

  test('does not expose unknown technical requirement identifiers', () {
    const requirement = 'identity.individual.future_requirement';

    final label = stripeRequirementLabel(requirement);

    expect(label, contains('A Stripe solicitou informações adicionais.'));
    expect(label, isNot(contains(requirement)));
  });

  test('explains pending Stripe Connect profile requirements', () {
    expect(
      stripeRequirementLabel('configuration.merchant.support.phone'),
      'Confira o telefone de suporte cadastrado na sua conta Stripe.',
    );
    expect(
      stripeRequirementLabel('defaults.profile.product_description'),
      'Confira a descrição dos serviços prestados na sua conta Stripe.',
    );
    expect(
      stripeRequirementLabel(
        'identity.attestations.terms_of_service.account.date',
      ),
      'Aceite novamente os termos da Stripe para concluir o cadastro.',
    );
    expect(
      stripeRequirementLabel(
        'identity.attestations.terms_of_service.account.ip',
      ),
      'Aceite novamente os termos da Stripe usando uma conexão válida.',
    );
  });

  test('preserves a human-readable Stripe description', () {
    const description = 'Envie um documento de identificação válido.';

    expect(stripeRequirementLabel(description), description);
  });
}
