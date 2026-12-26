const _stateNames = <String, String>{
  'acre': 'AC',
  'alagoas': 'AL',
  'amapa': 'AP',
  'amazonas': 'AM',
  'bahia': 'BA',
  'ceara': 'CE',
  'distrito federal': 'DF',
  'espirito santo': 'ES',
  'goias': 'GO',
  'maranhao': 'MA',
  'mato grosso': 'MT',
  'mato grosso do sul': 'MS',
  'minas gerais': 'MG',
  'para': 'PA',
  'paraiba': 'PB',
  'parana': 'PR',
  'pernambuco': 'PE',
  'piaui': 'PI',
  'rio de janeiro': 'RJ',
  'rio grande do sul': 'RS',
  'rondonia': 'RO',
  'roraima': 'RR',
  'santa catarina': 'SC',
  'sao paulo': 'SP',
  'sergipe': 'SE',
  'tocantins': 'TO',
};

/// Abreviacoes de via; o ponto e opcional, mas a sigla precisa terminar a
/// palavra — assim "Avstandards" nao vira "Avenidastandards".
const _streetAbbreviations = <String, String>{
  'av': 'Avenida',
  'alam': 'Alameda',
  'al': 'Alameda',
  'r': 'Rua',
  'tr': 'Travessa',
  'tv': 'Travessa',
  'pc': 'Praça',
  'pr': 'Praça',
  'praca': 'Praça',
  'rod': 'Rodovia',
  'est': 'Estrada',
  'vl': 'Vila',
  'beco': 'Beco',
  'bc': 'Beco',
  'qd': 'Quadra',
  'lt': 'Lote',
  'cj': 'Conjunto',
  'cond': 'Condomínio',
  'marginal': 'Marginal',
};

final _streetPattern = RegExp(
  r'(^|[\s,(\[])([A-Za-zçÇ]{1,7})\.?(?=[\s,;)\]]|$)',
);
final _cepPattern = RegExp(r'^(\d{5})-?(\d{3})$');
final _numberPattern = RegExp(
  r'^(?:n?º?\.?\s*)?(\d{1,5}(?:\s*[-–/,]\s*[A-Za-z0-9]{1,4})?)$',
);
final _numberBairroPattern = RegExp(
  r'^(\d{1,5}(?:\s*[-–/]\s*[A-Za-z0-9]{1,4})?)\s*[-–]\s*(.+)$',
);
final _cityStatePattern = RegExp(r'^(.+?)\s*[-–]\s*([A-Za-zÀ-ÿ]{2,})$');
final _streetNumberSuffixPattern = RegExp(
  r'^(.+?[\p{L}\d])\s+(\d{1,5}\s*(?:[-–/]\s*[A-Za-z0-9]{1,4})?)$',
  unicode: true,
);
final _streetHintPattern = RegExp(
  r'^(rua|avenida|alameda|travessa|pra[cç]a|rodovia|estrada|beco|vila|quadra|lote|'
  r'conjunto|condom[ií]nio|marginal|r|av|al|tr|tv|pc|pr|rod|est|vl|bc|qd|lt|cj|cond)\b',
  caseSensitive: false,
);

String _collapse(String? value) =>
    (value ?? '').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Remove acentos (Dart nao normaliza para NFD, entao a troca e por tabela).
String _stripAccents(String value) {
  const table = <String, String>{
    'á': 'a',
    'à': 'a',
    'ã': 'a',
    'â': 'a',
    'ä': 'a',
    'é': 'e',
    'è': 'e',
    'ê': 'e',
    'ë': 'e',
    'í': 'i',
    'ì': 'i',
    'î': 'i',
    'ï': 'i',
    'ó': 'o',
    'ò': 'o',
    'õ': 'o',
    'ô': 'o',
    'ö': 'o',
    'ú': 'u',
    'ù': 'u',
    'û': 'u',
    'ü': 'u',
    'ç': 'c',
    'ñ': 'n',
  };
  var out = value;
  table.forEach((from, to) => out = out.replaceAll(from, to));
  return out;
}

String _key(String value) => _stripAccents(
  value,
).toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

bool _isState(String? value) =>
    _stateNames.values.contains(normalizeState(value));

/// "Maranhão" -> "MA"; "ma" -> "MA".
String normalizeState(String? value) {
  final raw = _collapse(value).replaceFirst(RegExp(r'\.$'), '');
  if (raw.isEmpty) return '';
  if (RegExp(r'^[A-Za-zÀ-ÿ]{2}$').hasMatch(raw)) return raw.toUpperCase();
  return _stateNames[_key(raw)] ?? raw;
}

String? extractAddressCity(String? text) {
  for (final segment in _collapse(text).split(',')) {
    final match = _cityStatePattern.firstMatch(_collapse(segment));
    if (match == null) continue;
    if (_isState(match.group(2))) return _collapse(match.group(1));
  }
  return null;
}

/// "R. Duque de Caxias" -> "Rua Duque de Caxias".
String expandStreetType(String value) {
  var out = _collapse(value);
  out = out.replaceAllMapped(_streetPattern, (match) {
    final key = match.group(2)!.toLowerCase();
    final full = _streetAbbreviations[key];
    if (full == null) return match.group(0)!;
    return '${match.group(1)}$full';
  });
  return _collapse(out);
}

/// "65910150" -> "65910-150".
String formatPostalCode(String? value) {
  final raw = _collapse(value).replaceAll(' ', '');
  final match = _cepPattern.firstMatch(raw);
  return match != null ? '${match.group(1)}-${match.group(2)}' : raw;
}

/// Endereco digitado em minusculas ("av. brasil") vira "Av. Brasil"; nomes
/// proprios que ja chegam capitalizados sao preservados.
String _titleCaseIfLower(String value) {
  if (value.isEmpty || value != value.toLowerCase()) return value;
  return value.replaceAllMapped(
    RegExp(r'(^|[\s(\[])(\p{Ll})', unicode: true),
    (match) => '${match.group(1)}${match.group(2)!.toUpperCase()}',
  );
}

bool _isSimilar(String a, String b) {
  final left = _key(a).split(' ').where((t) => t.length > 2).toSet();
  final right = _key(b).split(' ').where((t) => t.length > 2).toSet();
  if (left.isEmpty || right.isEmpty) return false;
  final shared = left.where(right.contains).length;
  return shared / (left.length > right.length ? left.length : right.length) >=
      0.6;
}

/// Formata um endereco em partes no padrao do projeto:
/// via + nome, numero, bairro, cidade e CEP.
///
/// Espelha `backend/src/lib/addressFormat.ts` para que enderecos gravados
/// antes do padrao novo (ou texto digitado a mao) continuem legiveis.
String formatAddressParts({
  String? name,
  String? street,
  String? number,
  String? neighborhood,
  String? city,
  String? state,
  String? postalCode,
  bool includeCity = false,
  bool includePostalCode = true,
}) {
  final chunks = <String>[];
  final placeName = _collapse(name);
  if (placeName.isNotEmpty) chunks.add(placeName);
  final streetText = expandStreetType(_titleCaseIfLower(_collapse(street)));
  final numberText = _collapse(number);
  final bairroText = _collapse(neighborhood);
  if (streetText.isNotEmpty) {
    final withNumber = numberText.isNotEmpty
        ? '$streetText, $numberText'
        : streetText;
    chunks.add(
      bairroText.isNotEmpty ? '$withNumber - $bairroText' : withNumber,
    );
  } else if (includeCity && bairroText.isNotEmpty) {
    chunks.add(bairroText);
  }
  final cityText = _collapse(city);
  if (includeCity && cityText.isNotEmpty) chunks.add(cityText);
  if (includePostalCode) {
    final cep = formatPostalCode(postalCode);
    if (cep.isNotEmpty) chunks.add(cep);
  }
  return chunks.join(', ');
}

/// Normaliza um endereco em texto livre para o padrao do projeto.
///
/// Aceita o que os provedores devolvem ("R. Duque de Caxias, 310 - Vila Lobão,
/// Imperatriz - MA, 65910-150", "Rodovia Pedro Neiva de Santana 220,
/// Imperatriz - Maranhão, 65914-730, Brasil") e devolve sempre:
///
///   Rua Duque de Caxias, 310 - Vila Lobão, 65910-150
///
/// Cidade e estado sao lidos mas NAO exibidos: o app atende uma unica
/// cidade, entao eles so poluem a leitura. Entradas sem partes reconheciveis
/// voltam quase como chegaram.
String normalizeAddressText(
  String? text, {
  bool includePlaceName = true,
  bool includePostalCode = true,
  bool includeCity = false,
  String? fallbackCity,
}) {
  final raw = _collapse(text);
  if (raw.isEmpty) return '';

  final segments = raw
      .split(',')
      .map(_collapse)
      .where(
        (segment) =>
            segment.isNotEmpty &&
            _key(segment) != 'brasil' &&
            !(includeCity && _isState(segment)),
      )
      .toList();

  String? name;
  String? street;
  String? number;
  String? neighborhood;
  String? city;
  String? postalCode;
  final leftovers = <String>[];
  final leftoverIndexes = <int>[];
  int? streetIndex;

  for (var i = 0; i < segments.length; i++) {
    final segment = segments[i];
    if (postalCode == null &&
        _cepPattern.hasMatch(segment.replaceAll(' ', ''))) {
      postalCode = segment;
      continue;
    }
    if (number == null) {
      final numeroBairro = _numberBairroPattern.firstMatch(segment);
      if (numeroBairro != null && (numeroBairro.group(2) ?? '').length > 3) {
        number = numeroBairro.group(1);
        neighborhood ??= numeroBairro.group(2);
        continue;
      }
      final numero = _numberPattern.firstMatch(segment);
      if (numero != null) {
        number = numero.group(1);
        continue;
      }
    }
    final cityState = _cityStatePattern.firstMatch(segment);
    if (cityState != null) {
      // Sem sigla conhecida ("Vila Lobão - Centro") cai no resto do fluxo,
      // para nao trocar bairro por cidade.
      if (_isState(cityState.group(2))) {
        city ??= cityState.group(1);
        continue;
      }
    }
    if (street == null && _streetHintPattern.hasMatch(segment)) {
      street = segment;
      streetIndex = i;
      continue;
    }
    leftovers.add(segment);
    leftoverIndexes.add(i);
  }

  // Logadouro com numero colado: "Rodovia Pedro Neiva de Santana 220".
  if (street != null && number == null) {
    final suffix = _streetNumberSuffixPattern.firstMatch(street);
    if (suffix != null) {
      street = suffix.group(1);
      number = suffix.group(2);
    }
  }

  // Trechos restantes: os que vem ANTES do logradouro sao o nome do POI
  // ("Padaria do Ze, Rua Teste"); os que vem DEPOIS sao cidade
  // ("Rua Teste, Imperatriz"). Deduplica variantes repetidas
  // ("POI X, Laboratory X").
  if (leftovers.isNotEmpty) {
    final seen = <({String text, int index})>[];
    for (var i = 0; i < leftovers.length; i++) {
      if (!seen.any((entry) => _isSimilar(entry.text, leftovers[i]))) {
        seen.add((text: leftovers[i], index: leftoverIndexes[i]));
      }
    }
    if (streetIndex != null) {
      final before = seen
          .where((entry) => entry.index < streetIndex!)
          .firstOrNull;
      final after = seen.where((entry) => entry.index > streetIndex!).toList();
      name = before?.text;
      // Depois do logradouro: bairro quando ha mais de um trecho e nenhum
      // bairro ainda ("Rua X, 10, Centro, Imperatriz"); o resto e cidade.
      if (neighborhood == null &&
          after.length > 1 &&
          !RegExp(r'\d').hasMatch(after.last.text)) {
        neighborhood = after.first.text;
        city ??= after.last.text;
      } else if (includeCity && after.length == 1) {
        city ??= after.single.text;
      }
    } else if (includeCity) {
      final addressParts = seen
          .where((entry) => !_cityStatePattern.hasMatch(entry.text))
          .toList();
      if (addressParts.length > 1) {
        neighborhood ??= addressParts.first.text;
        city ??= addressParts.last.text;
      } else {
        neighborhood ??= addressParts.firstOrNull?.text;
      }
    } else {
      name = seen.first.text;
    }
  }

  if (includeCity && _collapse(fallbackCity).isNotEmpty) {
    city = _collapse(fallbackCity);
  }
  final formatted = formatAddressParts(
    name: includePlaceName ? name : null,
    street: street,
    number: number,
    neighborhood: neighborhood,
    city: city,
    postalCode: postalCode,
    includeCity: includeCity,
    includePostalCode: includePostalCode,
  );
  if (formatted.isNotEmpty) return formatted;
  if (includeCity && !includePostalCode) {
    final filtered = segments
        .where(
          (segment) =>
              !_cepPattern.hasMatch(segment.replaceAll(' ', '')) &&
              !_cityStatePattern.hasMatch(segment),
        )
        .join(', ');
    return expandStreetType(filtered);
  }
  return expandStreetType(raw);
}
