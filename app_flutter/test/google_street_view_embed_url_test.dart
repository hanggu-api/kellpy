import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/google_street_view_embed_url.dart';

void main() {
  test('builds the Google Street View embed URL for the requested point', () {
    final uri = googleStreetViewEmbedUri(-5.5266, -47.4797);

    expect(uri.scheme, 'https');
    expect(uri.host, 'maps.google.com');
    expect(uri.path, '/maps');
    expect(uri.queryParameters, {
      'q': '',
      'layer': 'c',
      'cbll': '-5.5266,-47.4797',
      'cbp': '12,0,0,0,5',
      'output': 'svembed',
    });
  });

  test('rejects coordinates outside valid latitude and longitude ranges', () {
    expect(() => googleStreetViewEmbedUri(91, 0), throwsArgumentError);
    expect(() => googleStreetViewEmbedUri(0, -181), throwsArgumentError);
  });
}
