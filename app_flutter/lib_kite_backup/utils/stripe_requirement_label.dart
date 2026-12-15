String stripeRequirementLabel(String requirement) {
  const knownRequirements = {
    'identity.individual.verification.proof_of_liveness':
        'Confirme sua identidade pela verificação facial da Stripe.',
    'identity.attestations.terms_of_service.account.date':
        'Aceite novamente os termos da Stripe para concluir o cadastro.',
    'identity.attestations.terms_of_service.account.ip':
        'Aceite novamente os termos da Stripe usando uma conexão válida.',
    'identity.individual.documents.primary_verification':
        'Envie um documento oficial com foto para confirmar sua identidade.',
    'identity.individual.id_numbers[0].value':
        'Confira o CPF informado no cadastro.',
    'identity.individual.date_of_birth': 'Confira sua data de nascimento.',
    'identity.individual.address': 'Confira seu endereço residencial.',
    'configuration.merchant.support.phone':
        'Confira o telefone de suporte cadastrado na sua conta Stripe.',
    'defaults.profile.product_description':
        'Confira a descrição dos serviços prestados na sua conta Stripe.',
    'external_account': 'Confira os dados da conta bancária cadastrada.',
  };
  final knownLabel = knownRequirements[requirement];
  if (knownLabel != null) return knownLabel;

  if (RegExp(r'^[a-z][a-z0-9_.\[\]]+$').hasMatch(requirement)) {
    return 'A Stripe solicitou informações adicionais. Confira seus dados e salve novamente; se a pendência continuar, fale com o suporte.';
  }
  return requirement;
}
