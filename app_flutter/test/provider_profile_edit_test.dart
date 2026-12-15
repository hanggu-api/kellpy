import 'dart:convert';

import 'package:flowai/models/user_model.dart';
import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/screens/provider/provider_profile.dart';
import 'package:flowai/services/provider_api.dart';
import 'package:flowai/widgets/driver_profile_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    PackageInfo.setMockInitialValues(
      appName: 'Flowai',
      packageName: 'com.flowai.app',
      version: '1.1.0',
      buildNumber: '4',
      buildSignature: '',
    );
  });

  testWidgets(
    'edits public driver name and account phone without exposing vehicle fields',
    (tester) async {
      final requests = <http.Request>[];
      final apiClient = MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/providers/me') &&
            request.method == 'GET') {
          return http.Response(
            jsonEncode({
              'displayName': 'Nome público atual',
              'name': 'Nome da conta',
              'phone': '+5599999999997',
              'bio': 'Minha apresentação',
              'vehicleModel': 'Carro atual',
              'vehiclePlate': 'ABC1234',
            }),
            200,
          );
        }
        if (request.url.path.endsWith('/providers/me') &&
            request.method == 'PUT') {
          return http.Response(jsonEncode({}), 200);
        }
        if (request.url.path.endsWith('/providers/readiness')) {
          return http.Response(jsonEncode({'ready': true, 'checks': []}), 200);
        }
        if (request.url.path.endsWith('/provider/status')) {
          return http.Response(
            jsonEncode({
              'configured': false,
              'connected': false,
              'pointReady': false,
              'pointDeviceId': null,
            }),
            200,
          );
        }
        return http.Response(jsonEncode({}), 200);
      });
      final layoutClient = MockClient((_) async {
        return http.Response(
          jsonEncode({
            'key': 'provider_profile',
            'title': 'Perfil do motorista',
            'version': 1,
            'source': 'db',
            'blocks': [
              {
                'id': 'remote-note',
                'type': 'text_block',
                'props': {'text': 'Configuração remota do perfil'},
              },
              {'id': 'native-profile', 'type': 'native_content', 'props': {}},
            ],
          }),
          200,
        );
      });
      final auth = _ProfileAuthProvider(
        User(
          id: 'driver-1',
          name: 'Nome da conta',
          phone: '+5599999999997',
          role: 'PROVIDER',
          active: true,
          createdAt: DateTime.utc(2026),
        ),
      );
      addTearDown(auth.dispose);

      await tester.pumpWidget(
        ChangeNotifierProvider<AuthProvider>.value(
          value: auth,
          child: MaterialApp(
            home: ProviderProfileScreen(
              api: ProviderApi(token: () => auth.token, client: apiClient),
              layoutClient: layoutClient,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));

      final profileAvatar = find.descendant(
        of: find.byType(DriverProfileHeader),
        matching: find.byType(CircleAvatar),
      );
      expect(tester.widget<CircleAvatar>(profileAvatar).radius, 76);
      expect(
        requests.any(
          (request) =>
              request.url.path.endsWith('/providers/me') &&
              request.method == 'GET',
        ),
        isTrue,
      );
      expect(find.text('Perfil público'), findsOneWidget);
      expect(find.text('Nome público'), findsOneWidget);
      expect(find.text('Telefone da conta'), findsOneWidget);
      expect(find.text('Sobre você'), findsOneWidget);
      expect(find.text('Configuração remota do perfil'), findsOneWidget);
      expect(find.text('Placa'), findsNothing);
      expect(find.text('Trocar veículo'), findsNothing);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Novo nome público');
      await tester.enterText(fields.at(1), '+5599999999998');
      await tester.enterText(fields.at(2), 'Nova apresentação');
      await tester.ensureVisible(find.text('Salvar alterações'));
      await tester.tap(find.text('Salvar alterações'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pump(const Duration(milliseconds: 250));

      final profileUpdate = requests.singleWhere(
        (request) =>
            request.url.path.endsWith('/providers/me') &&
            request.method == 'PUT',
      );
      final body = jsonDecode(profileUpdate.body) as Map<String, dynamic>;
      expect(body['displayName'], 'Novo nome público');
      expect(body['bio'], 'Nova apresentação');
      expect(body.containsKey('name'), isFalse);
      expect(body.containsKey('phone'), isFalse);
      expect(body.containsKey('vehicleModel'), isFalse);
      expect(auth.updatedName, 'Nome da conta');
      expect(auth.updatedPhone, '+5599999999998');
      expect(tester.takeException(), isNull);
    },
  );
}

class _ProfileAuthProvider extends AuthProvider {
  _ProfileAuthProvider(this._user);

  final User _user;
  String? updatedName;
  String? updatedPhone;

  @override
  User? get user => _user;

  @override
  String? get token => 'profile-test-token';

  @override
  Future<void> updateProfile({
    required String name,
    String? phone,
    String? email,
    bool? pushNotificationsEnabled,
  }) async {
    updatedName = name;
    updatedPhone = phone;
  }
}
