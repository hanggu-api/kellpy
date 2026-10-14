String stripeRequirementLabel(String requirement) {
  const knownRequirements = {
    'identity.individual.verification.proof_of_liveness':
        'Confirme sua identidade pela verificação facial da Stripe.',
    'identity.individual.documents.primary_verification':
        'Envie um documento oficial com foto para confirmar sua identidade.',
    'identity.individual.id_numbers[0].value':
        'Confira o CPF informado no cadastro.',
    'identity.individual.date_of_birth': 'Confira sua data de nascimento.',
    'identity.individual.address': 'Confira seu endereço residencial.',
    'external_account': 'Confira os dados da conta bancária cadastrada.',
  };
  final knownLabel = knownRequirements[requirement];
  if (knownLabel != null) return knownLabel;

  if (RegExp(r'^[a-z][a-z0-9_.\[\]]+$').hasMatch(requirement)) {
    return 'A Stripe solicitou informações adicionais. Confira seus dados e salve novamente; se a pendência continuar, fale com o suporte.';
  }
  return requirement;
}
