Map<String, dynamic> buildProviderConnectProfile({
  required String fullName,
  required String cpf,
  required String addressLine1,
  required String addressNumber,
  required String addressComplement,
  required String city,
  required String state,
  required String postalCode,
  required bool consent,
}) {
  final nameParts = fullName.trim().split(RegExp(r'\s+'));
  return {
    'givenName': nameParts.first,
    'surname': nameParts.skip(1).join(' '),
    'cpf': cpf,
    'address': {
      'line1': addressLine1,
      'number': addressNumber,
      'complement': addressComplement,
      'city': city,
      'state': state,
      'postalCode': postalCode,
    },
    'consent': consent,
  };
}
