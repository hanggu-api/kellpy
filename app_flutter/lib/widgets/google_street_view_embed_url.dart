Uri googleStreetViewEmbedUri(double latitude, double longitude) {
  if (!latitude.isFinite ||
      !longitude.isFinite ||
      latitude < -90 ||
      latitude > 90 ||
      longitude < -180 ||
      longitude > 180) {
    throw ArgumentError('Coordenadas inválidas para o Street View.');
  }

  return Uri.https('maps.google.com', '/maps', {
    'q': '',
    'layer': 'c',
    'cbll': '$latitude,$longitude',
    'cbp': '12,0,0,0,5',
    'output': 'svembed',
  });
}
