/**
 * Formatacao canonica de endereco brasileiro.
 *
 * Os provedores (Nominatim, Mapbox Geocoding/Search Box e Google Places)
 * devolvem o endereco em formatos diferentes e por vezes abreviados:
 *   "R. Duque de Caxias, 310 - Vila Lobao, Imperatriz - MA, 65910-150"
 *   "Rodovia Pedro Neiva de Santana 220, Imperatriz - Maranhao, 65914-730, Brasil"
 *
 * Este modulo normaliza tudo para um unico formato enxuto, usado como fonte
 * de verdade pelo backend e espelhado no app (utils/address_format.dart):
 *
 *   Rua Duque de Caxias, 310 - Vila Lobao, 65910-150
 *
 * Como o app atende uma unica cidade, cidade e estado sao lidos do endereco
 * mas NAO sao exibidos: dentro da cidade eles repetem informacao e so
 * poluem a leitura. O que importa para achar o ponto e o tipo da via, o
 * nome da rua/rodovia/avenida, o numero, o bairro e o CEP.
 *
 * Regras: abreviacoes de via expandidas (R. -> Rua, Rod. -> Rodovia),
 * numero colado ao logradouro e separado por virgula, "Brasil" do fim e
 * removido e trechos repetidos sao deduplicados.
 */

export interface AddressParts {
  /** Nome do estabelecimento/POI, quando houver. */
  name?: string | null;
  /** Logradouro ("Rua Duque de Caxias"). */
  street?: string | null;
  /** Numero, bloco, apto — texto livre. */
  number?: string | null;
  /** Bairro. */
  neighborhood?: string | null;
  /** Cidade. */
  city?: string | null;
  /** Sigla (MA) ou nome por extenso (Maranhao). */
  state?: string | null;
  /** CEP; a saida usa XX.XXX-XXX. */
  postalCode?: string | null;
}

const STATE_NAMES: Record<string, string> = {
  acre: 'AC', alagoas: 'AL', amapa: 'AP', amazonas: 'AM', bahia: 'BA',
  ceara: 'CE', distritofederal: 'DF', espiritosanto: 'ES', goias: 'GO',
  maranhao: 'MA', matogrosso: 'MT', matogrossodosul: 'MS', minasgerais: 'MG',
  para: 'PA', paraiba: 'PB', parana: 'PR', pernambuco: 'PE', piaui: 'PI',
  riodejaneiro: 'RJ', riograndedodesul: 'RS', rondonia: 'RO', roraima: 'RR',
  santacatarina: 'SC', saopaulo: 'SP', sergipe: 'SE', tocantins: 'TO',
};

/**
 * Abreviacoes de via mais comuns no Brasil. O ponto e opcional, mas a
 * abreviacao precisa terminar a "palavra" — assim "Av.standards" nao vira
 * "Avenidastandards".
 */
const STREET_ABBREVIATIONS: Array<[RegExp, string]> = [
  ['av', 'Avenida', true],
  ['alam', 'Alameda', false],
  ['al', 'Alameda', true],
  ['r', 'Rua', true],
  ['tr', 'Travessa', true],
  ['tv', 'Travessa', true],
  ['pc', 'Praça', true],
  ['pr', 'Praça', true],
  ['praca', 'Praça', false],
  ['rod', 'Rodovia', true],
  ['est', 'Estrada', true],
  ['vl', 'Vila', true],
  ['beco', 'Beco', false],
  ['bc', 'Beco', true],
  ['qd', 'Quadra', true],
  ['lt', 'Lote', true],
  ['cj', 'Conjunto', true],
  ['cond', 'Condomínio', true],
  ['marginal', 'Marginal', false],
].map(([key, full, dotOptional]) => {
  const pattern = dotOptional
    ? new RegExp(`(^|[\\s,(\\[])${key}\\.?(?=[\\s,;)\\]\\]]|$)`, 'gi')
    : new RegExp(`(^|[\\s,(\\[])${key}(?=[\\s,;)\\]\\]]|$)`, 'gi');
  return [pattern, `$1${String(full)}`] as [RegExp, string];
});

const CEP_PATTERN = /^(\d{5})-?(\d{3})$/;
const NUMBER_PATTERN = /^(?:n?º?\.?\s*)?(\d{1,5}\s*(?:[-–/,]\s*[A-Za-z0-9]{1,4})?)$/;
const NUMBER_BAIRRO_PATTERN = /^(\d{1,5}(?:\s*[-–/]\s*[A-Za-z0-9]{1,4})?)\s*[-–]\s*(.+)$/;
const CITY_STATE_PATTERN = /^(.+?)\s*[-–]\s*([A-Za-zÀ-ÿ]{2,})$/;
const STREET_NUMBER_SUFFIX_PATTERN = /^(.+?[\p{L}\d])\s+(\d{1,5}\s*(?:[-–/]\s*[A-Za-z0-9]{1,4})?)$/u;
const STREET_HINT_PATTERN = /^(rua|avenida|alameda|travessa|pra[cç]a|rodovia|estrada|beco|vila|quadra|lote|conjunto|condom[ií]nio|marginal|r|av|al|tr|tv|pc|pr|rod|est|vl|bc|qd|lt|cj|cond)\b/i;
function stripAccents(value: string): string {
  return value.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
}

function collapse(value: string): string {
  return value.replace(/\s+/g, ' ').trim();
}

function keyOf(value: string): string {
  return stripAccents(value).toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim();
}

/** "Maranhao" -> "MA"; "MA" -> "MA"; "" -> "". */
export function normalizeState(value?: string | null): string {
  const raw = collapse(value ?? '').replace(/\.$/, '');
  if (!raw) return '';
  if (/^[A-Za-zÀ-ÿ]{2}$/.test(raw)) return raw.toUpperCase();
  return STATE_NAMES[keyOf(raw)] ?? raw;
}

/** "R. Duque de Caxias" -> "Rua Duque de Caxias". */
export function expandStreetType(value: string): string {
  let out = collapse(value);
  for (const [pattern, replacement] of STREET_ABBREVIATIONS) {
    out = out.replace(pattern, replacement);
  }
  return collapse(out);
}

/** "65910150" | "65910-150" -> "65910-150". */
export function formatPostalCode(value?: string | null): string {
  const raw = collapse(value ?? '').replace(/\s/g, '');
  const match = CEP_PATTERN.exec(raw);
  return match ? `${match[1]}-${match[2]}` : raw;
}

/** Capitaliza a primeira letra. */
function upperFirst(value: string): string {
  return value.replace(/^(\p{Ll})/u, (_m, letter: string) => letter.toUpperCase());
}

/**
 * Endereco digitado pelo usuario costuma vir todo em minusculas
 * ("av. brasil"); nesse caso capitalizamos cada palavra. Nomes proprios
 * que ja chegam capitalizados sao preservados como vieram.
 */
function titleCaseIfLower(value: string): string {
  if (!value || value !== value.toLowerCase()) return upperFirst(value);
  return value.replace(/(^|[\s(\[])(\p{Ll})/gu, (_m, prefix: string, letter: string) =>
    prefix + letter.toUpperCase());
}

function streetLine(parts: AddressParts): string {
  // Title-case antes da expansao: "av. brasil" -> "Av. Brasil" -> "Avenida Brasil".
  const street = expandStreetType(titleCaseIfLower(collapse(parts.street ?? '')));
  const number = collapse(parts.number ?? '');
  const neighborhood = collapse(parts.neighborhood ?? '');
  if (!street) return '';
  const withNumber = number ? `${street}, ${number}` : street;
  return neighborhood ? `${withNumber} - ${neighborhood}` : withNumber;
}

/**
 * Monta o endereco canonico: via + nome, numero, bairro e CEP.
 *
 * Cidade e estado sao aceitos nos campos mas omitidos da saida de proposito
 * (ver a nota no topo do arquivo). Partes vazias sao omitidas e nunca fica
 * virgula ou hifen pendurado no final.
 */
export function formatAddress(parts: AddressParts): string {
  const chunks: string[] = [];
  const name = collapse(parts.name ?? '');
  if (name) chunks.push(name);
  const street = streetLine(parts);
  if (street) chunks.push(street);
  const postalCode = formatPostalCode(parts.postalCode);
  if (postalCode) chunks.push(postalCode);
  return chunks.join(', ');
}
function isSimilar(a: string, b: string): boolean {
  const left = new Set(keyOf(a).split(' ').filter((t) => t.length > 2));
  const right = new Set(keyOf(b).split(' ').filter((t) => t.length > 2));
  if (left.size === 0 || right.size === 0) return false;
  let shared = 0;
  for (const token of left) if (right.has(token)) shared += 1;
  return shared / Math.max(left.size, right.size) >= 0.6;
}

function looksLikeStreet(segment: string): boolean {
  return STREET_HINT_PATTERN.test(segment);
}

/**
 * Interpreta um endereco em texto livre (vindo de qualquer provedor) e o
 * devolve no formato canonico. Entradas que nao seguem o padrao sao
 * devolvidas praticamente como chegaram, so com as vias expandidas.
 */
export function normalizeAddressText(text?: string | null): string {
  const raw = collapse(text ?? '');
  if (!raw) return '';

  const parts: AddressParts = {};
  const leftovers: string[] = [];
  const leftoverIndexes: number[] = [];
  let streetIndex: number | null = null;

  const segments = raw
    .split(',')
    .map(collapse)
    .filter((segment) => segment && keyOf(segment) !== 'brasil');

  for (let i = 0; i < segments.length; i++) {
    const segment = segments[i];
    if (!parts.postalCode && CEP_PATTERN.test(segment.replace(/\s/g, ''))) {
      parts.postalCode = segment;
      continue;
    }
    if (!parts.number) {
      const numeroBairro = NUMBER_BAIRRO_PATTERN.exec(segment);
      if (numeroBairro && numeroBairro[2].length > 3) {
        parts.number = numeroBairro[1];
        parts.neighborhood = parts.neighborhood ?? numeroBairro[2];
        continue;
      }
      const numero = NUMBER_PATTERN.exec(segment);
      if (numero) {
        parts.number = numero[1];
        continue;
      }
    }
    const cityState = CITY_STATE_PATTERN.exec(segment);
    if (cityState) {
      const state = normalizeState(cityState[2]);
      // Sem sigla conhecida ("Vila Lobao - Centro") cai no resto do fluxo,
      // para nao trocar bairro por cidade.
      if (state) {
        parts.city = parts.city ?? collapse(cityState[1]);
        parts.state = parts.state ?? state;
        continue;
      }
    }
    if (!parts.street && looksLikeStreet(segment)) {
      parts.street = segment;
      streetIndex = i;
      continue;
    }
    leftovers.push(segment);
    leftoverIndexes.push(i);
  }

  // Logadouro com numero colado: "Rodovia Pedro Neiva de Santana 220".
  if (parts.street && !parts.number) {
    const suffix = STREET_NUMBER_SUFFIX_PATTERN.exec(parts.street);
    if (suffix) {
      parts.street = suffix[1];
      parts.number = suffix[2];
    }
  }

  // Trechos restantes: os que vem ANTES do logradouro sao o nome do POI
  // ("Padaria do Ze, Rua Teste"); os que vem DEPOIS sao cidade
  // ("Rua Teste, Imperatriz"), que o app nao exibe — servem apenas para
  // reconhecer o padrao. Deduplica variantes repetidas ("POI X, Laboratory X").
  if (leftovers.length) {
    // Deduplica junto com a posicao de cada trecho.
    const seen: Array<{ text: string; index: number }> = [];
    leftovers.forEach((text, index) => {
      if (!seen.some((entry) => isSimilar(entry.text, text))) {
        seen.push({ text, index: leftoverIndexes[index] });
      }
    });
    if (streetIndex !== null) {
      const before = seen.find((entry) => entry.index < streetIndex!);
      const after = seen.filter((entry) => entry.index > streetIndex!);
      if (before) parts.name = before.text;
      // Depois do logradouro: bairro quando ha mais de um trecho e nenhum
      // bairro ainda ("Rua X, 10, Centro, Imperatriz"); o resto e cidade.
      if (!parts.neighborhood && after.length > 1 && !/\d/.test(after[after.length - 1].text)) {
        parts.neighborhood = after[0].text;
      }
    } else {
      parts.name = seen[0].text;
    }
  }

  return formatAddress(parts) || expandStreetType(raw);
}
