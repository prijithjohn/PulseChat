import 'package:flutter_test/flutter_test.dart';
import 'package:pulsechat/features/auth/domain/models/auth_tokens.dart';

void main() {
  group('AuthTokens', () {
    test('fromJson deserializes correctly', () {
      final json = {
        'access_token': 'acc_token_xyz',
        'refresh_token': 'ref_token_abc',
        'token_type': 'bearer',
        'expires_in': 900,
      };

      final tokens = AuthTokens.fromJson(json);
      expect(tokens.accessToken, 'acc_token_xyz');
      expect(tokens.refreshToken, 'ref_token_abc');
      expect(tokens.tokenType, 'bearer');
      expect(tokens.expiresIn, 900);

      final out = tokens.toJson();
      expect(out['access_token'], 'acc_token_xyz');
      expect(out['refresh_token'], 'ref_token_abc');
    });
  });
}
