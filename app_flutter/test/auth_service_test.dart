import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/auth_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('login sends identifier and password to the Express API', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    Map<String, dynamic>? requestBody;
    final client = MockClient((request) async {
      requestBody = jsonDecode(request.body) as Map<String, dynamic>;
      return http.Response(
        jsonEncode({'error': 'Credenciais invalidas'}),
        401,
        headers: {'content-type': 'application/json'},
      );
    });
    final authService = AuthService(preferences, client: client);

    await expectLater(
      authService.login(
        identifier: 'probe@example.invalid',
        password: 'not-a-real-password',
      ),
      throwsException,
    );

    expect(requestBody, {
      'identifier': 'probe@example.invalid',
      'password': 'not-a-real-password',
    });
    client.close();
  });

  test(
    'login accepts a phone number and sends it to the Express API',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      Map<String, dynamic>? requestBody;
      final client = MockClient((request) async {
        requestBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({'error': 'Credenciais invalidas'}),
          401,
          headers: {'content-type': 'application/json'},
        );
      });
      final authService = AuthService(preferences, client: client);

      await expectLater(
        authService.login(
          identifier: '+55 99 99123-4567',
          password: 'not-a-real-password',
        ),
        throwsException,
      );

      expect(requestBody, {
        'identifier': '+55 99 99123-4567',
        'password': 'not-a-real-password',
      });
      client.close();
    },
  );

  test(
    'keeps cached login when user validation gets a temporary server error',
    () async {
      const cachedUser = {
        'id': 'user-1',
        'name': 'Motorista',
        'email': 'driver@example.invalid',
        'role': 'PROVIDER',
        'active': true,
        'createdAt': '2026-09-30T10:00:00.000Z',
      };
      SharedPreferences.setMockInitialValues({
        'cloudflare_auth_token': 'saved-token',
        'auth_user': jsonEncode(cachedUser),
      });
      final preferences = await SharedPreferences.getInstance();
      Uri? requestedUri;
      final client = MockClient((request) async {
        requestedUri = request.url;
        return http.Response('Unavailable', 503);
      });
      final authService = AuthService(preferences, client: client);

      final restored = await authService.loadCurrentUser();

      expect(requestedUri?.path, '/api/v1/auth/me');
      expect(restored?.id, 'user-1');
      expect(authService.token, 'saved-token');
      expect(preferences.getString('auth_user'), isNotNull);
      client.close();
    },
  );

  test('clears cached login when the server rejects the saved token', () async {
    const cachedUser = {
      'id': 'user-1',
      'name': 'Motorista',
      'email': 'driver@example.invalid',
      'role': 'PROVIDER',
      'active': true,
      'createdAt': '2026-09-30T10:00:00.000Z',
    };
    SharedPreferences.setMockInitialValues({
      'cloudflare_auth_token': 'expired-token',
      'auth_user': jsonEncode(cachedUser),
    });
    final preferences = await SharedPreferences.getInstance();
    final client = MockClient(
      (_) async => http.Response('{"error":"Sessao expirada"}', 401),
    );
    final authService = AuthService(preferences, client: client);

    final restored = await authService.loadCurrentUser();

    expect(restored, isNull);
    expect(authService.token, isNull);
    expect(preferences.getString('auth_user'), isNull);
    client.close();
  });

  test('changePassword posts the current and new password', () async {
    SharedPreferences.setMockInitialValues({'cloudflare_auth_token': 'token'});
    final preferences = await SharedPreferences.getInstance();
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/v1/auth/change-password');
      expect(request.headers['authorization'], 'Bearer token');
      expect(jsonDecode(request.body), {
        'currentPassword': 'old-password',
        'newPassword': 'new-password-123',
      });
      return http.Response('', 204);
    });
    final authService = AuthService(preferences, client: client);

    await authService.changePassword(
      currentPassword: 'old-password',
      newPassword: 'new-password-123',
    );
    client.close();
  });

  test(
    'deleteAccount sends password to the authenticated delete endpoint',
    () async {
      SharedPreferences.setMockInitialValues({
        'cloudflare_auth_token': 'token',
      });
      final preferences = await SharedPreferences.getInstance();
      final client = MockClient((request) async {
        expect(request.method, 'DELETE');
        expect(request.url.path, '/api/v1/auth/me');
        expect(request.headers['authorization'], 'Bearer token');
        expect(jsonDecode(request.body), {'password': 'current-password'});
        return http.Response('', 204);
      });
      final authService = AuthService(preferences, client: client);

      await authService.deleteAccount('current-password');
      client.close();
    },
  );

  test(
    'becomeProvider sends registration profile and saves the provider session',
    () async {
      const user = {
        'id': 'driver-1',
        'name': 'Maria Silva',
        'email': 'maria@example.test',
        'phone': '+5511999999999',
        'role': 'CLIENT',
        'active': true,
        'createdAt': '2026-10-15T10:00:00.000Z',
      };
      SharedPreferences.setMockInitialValues({
        'cloudflare_auth_token': 'client-token',
        'auth_user': jsonEncode(user),
      });
      final preferences = await SharedPreferences.getInstance();
      final profile = {
        'cpf': '52998224725',
        'address': {
          'line1': 'Rua das Flores',
          'number': '123',
          'complement': '',
          'city': 'São Paulo',
          'state': 'SP',
          'postalCode': '01001000',
        },
        'consent': true,
      };
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/providers/become');
        expect(jsonDecode(request.body), {'connectProfile': profile});
        return http.Response(
          jsonEncode({'role': 'PROVIDER', 'token': 'provider-token'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      });
      final authService = AuthService(preferences, client: client);

      await authService.becomeProvider(connectProfile: profile);

      expect(authService.token, 'provider-token');
      expect(authService.user?.role, 'PROVIDER');
      client.close();
    },
  );
}
