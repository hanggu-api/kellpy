import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/screens/provider/provider_home.dart';

void main() {
  group('shouldStartDriverOfferAudio', () {
    test('does not restart the same offer while it is playing', () {
      expect(
        shouldStartDriverOfferAudio(
          currentOfferId: 'offer-1',
          offerId: 'offer-1',
          offerModalVisible: true,
          isPlaying: true,
          isPreparing: false,
        ),
        isFalse,
      );
    });

    test('restarts the same offer after playback stops', () {
      expect(
        shouldStartDriverOfferAudio(
          currentOfferId: 'offer-1',
          offerId: 'offer-1',
          offerModalVisible: true,
          isPlaying: false,
          isPreparing: false,
        ),
        isTrue,
      );
    });

    test('does not duplicate audio setup while preparing', () {
      expect(
        shouldStartDriverOfferAudio(
          currentOfferId: 'offer-1',
          offerId: 'offer-1',
          offerModalVisible: true,
          isPlaying: false,
          isPreparing: true,
        ),
        isFalse,
      );
    });

    test('starts audio for a new offer', () {
      expect(
        shouldStartDriverOfferAudio(
          currentOfferId: 'offer-1',
          offerId: 'offer-2',
          offerModalVisible: true,
          isPlaying: true,
          isPreparing: false,
        ),
        isTrue,
      );
    });

    test('does not start while the offer modal is hidden', () {
      expect(
        shouldStartDriverOfferAudio(
          currentOfferId: null,
          offerId: 'offer-1',
          offerModalVisible: false,
          isPlaying: false,
          isPreparing: false,
        ),
        isFalse,
      );
    });
  });
}
