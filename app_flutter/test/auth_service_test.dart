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
    'becomeProvider sends no payment-provider data and saves the provider session',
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
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/providers/become');
        expect(jsonDecode(request.body), {});
        return http.Response(
          jsonEncode({'role': 'PROVIDER', 'token': 'provider-token'}),
          201,
          headers: {'content-type': 'application/json'},
        );
      });
      final authService = AuthService(preferences, client: client);

      await authService.becomeProvider();

      expect(authService.token, 'provider-token');
      expect(authService.user?.role, 'PROVIDER');
      client.close();
    },
  );

  test(
    'registerProvider uses the atomic provider registration endpoint',
    () async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      const providerUser = {
        'id': 'driver-2',
        'name': 'Maria Silva',
        'email': 'maria@example.test',
        'phone': '+5598912345678',
        'role': 'PROVIDER',
        'active': true,
        'createdAt': '2026-10-16T12:00:00.000Z',
      };
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/v1/auth/register/provider');
        expect(jsonDecode(request.body), {
          'name': 'Maria Silva',
          'phone': '+5598912345678',
          'email': 'maria@example.test',
          'password': 'a-secure-password',
        });
        return http.Response(
          jsonEncode({'token': 'provider-token', 'user': providerUser}),
          201,
          headers: {'content-type': 'application/json'},
        );
      });
      final authService = AuthService(preferences, client: client);

      final user = await authService.registerProvider(
        name: 'Maria Silva',
        phone: '+5598912345678',
        email: 'maria@example.test',
        password: 'a-secure-password',
      );

      expect(user.role, 'PROVIDER');
      expect(authService.user?.role, 'PROVIDER');
      expect(authService.token, 'provider-token');
      client.close();
    },
  );

  test('registerProvider does not save a client-shaped response', () async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final client = MockClient(
      (_) async => http.Response(
        jsonEncode({
          'token': 'wrong-role-token',
          'user': {
            'id': 'user-1',
            'name': 'Maria Silva',
            'role': 'CLIENT',
            'active': true,
            'createdAt': '2026-10-16T12:00:00.000Z',
          },
        }),
        201,
      ),
    );
    final authService = AuthService(preferences, client: client);

    await expectLater(
      authService.registerProvider(
        name: 'Maria Silva',
        phone: '+5598912345678',
        email: 'maria@example.test',
        password: 'a-secure-password',
      ),
      throwsFormatException,
    );

    expect(authService.token, isNull);
    expect(authService.user, isNull);
    client.close();
  });
}
