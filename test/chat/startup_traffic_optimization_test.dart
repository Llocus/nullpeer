import 'package:nullpeer/core/api_client.dart';
import 'package:nullpeer/features/chat/services/key_directory.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeKeyApiClient implements ApiClient {
  _FakeKeyApiClient({required this.response});

  final Map<String, dynamic> response;
  int getCount = 0;

  @override
  Future<Map<String, dynamic>> getJson(String path, {Map<String, dynamic>? query, String? bearer}) async {
    getCount++;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    return response;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('Startup Traffic Optimization', () {
    test('KeyDirectory deduplicates concurrent in-flight requests for the same user', () async {
      final fakeApi = _FakeKeyApiClient(response: {'master_public_key': 'masterKey123', 'devices': <Map<String, dynamic>>[]});

      final directory = KeyDirectory(fakeApi, ownerId: 'owner1', preferences: () async => SharedPreferences.getInstance());

      final results = await Future.wait<UserKeys>([directory.keysFor('contactA'), directory.keysFor('contactA'), directory.keysFor('contactA')]);

      expect(results.length, 3);
      expect(results[0].masterPublicKey, 'masterKey123');
      expect(fakeApi.getCount, 1);
    });
  });
}
