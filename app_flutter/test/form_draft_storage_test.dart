import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/form_draft_storage.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('persists and restores form drafts across screen changes', () async {
    SharedPreferences.setMockInitialValues({});

    await FormDraftStorage.save('client_profile', 'name', 'Maria');
    await FormDraftStorage.save('client_profile', 'email', 'maria@teste.com');

    expect(await FormDraftStorage.read('client_profile', 'name'), 'Maria');
    expect(await FormDraftStorage.readScreen('client_profile'), {
      'name': 'Maria',
      'email': 'maria@teste.com',
    });

    await FormDraftStorage.clearScreen('client_profile');
    expect(await FormDraftStorage.read('client_profile', 'name'), isNull);
  });
}
