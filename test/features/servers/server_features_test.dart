import 'dart:typed_data';

import 'package:nullpeer/features/servers/models/server.dart';
import 'package:nullpeer/features/servers/protocol/certificate.dart';
import 'package:nullpeer/features/servers/protocol/server_state.dart';
import 'package:nullpeer/features/servers/providers/servers_providers.dart';
import 'package:nullpeer/features/servers/services/server_node.dart';
import 'package:nullpeer/features/servers/services/server_photo.dart';
import 'package:nullpeer/features/servers/widgets/server_admin.dart';
import 'package:nullpeer/features/servers/widgets/server_panels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class FakeServerNode implements ServerNode {
  FakeServerNode({required this.myId, required this.members, required this.roles});

  @override
  final String myId;

  @override
  final List<ServerMember> members;

  final Map<String, ServerRole> roles;

  @override
  ServerRole roleOf(String userId) => roles[userId] ?? ServerRole.member;

  @override
  CustomRole? customRoleOf(String userId) => null;

  @override
  ServerMember? memberOf(String userId) {
    for (final m in members) {
      if (m.userId == userId) return m;
    }
    return null;
  }

  @override
  int? mutedUntil(String userId) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('Server banner encoding', () {
    test('encodeServerBanner crops to wide ratio and produces valid base64', () {
      final image = img.Image(width: 900, height: 600);
      img.fill(image, color: img.ColorRgb8(0, 150, 255));
      final pngBytes = Uint8List.fromList(img.encodePng(image));

      final encoded = encodeServerBanner(pngBytes);
      expect(encoded, isNotNull);
      expect(encoded!.isNotEmpty, isTrue);

      final decoded = photoFrom(encoded);
      expect(decoded, isNotNull);
      final bannerImage = img.decodeImage(decoded!);
      expect(bannerImage, isNotNull);
      expect(bannerImage!.width, greaterThan(bannerImage.height));
    });
  });

  group('ConfirmDeleteServerDialog', () {
    testWidgets('requires exact server name to confirm deletion', (tester) async {
      bool? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  result = await showDialog<bool>(
                    context: context,
                    builder: (_) => const ConfirmDeleteServerDialog(serverName: 'Cyber Room'),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Delete Cyber Room?'), findsOneWidget);
      final confirmBtn = find.byKey(const ValueKey('srv_config_excluir_ok'));
      expect(confirmBtn, findsOneWidget);
      expect(tester.widget<FilledButton>(confirmBtn).enabled, isFalse);

      await tester.enterText(find.byKey(const ValueKey('srv_config_excluir_nome')), 'Cyber');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmBtn).enabled, isFalse);

      await tester.enterText(find.byKey(const ValueKey('srv_config_excluir_nome')), 'Cyber Room');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(confirmBtn).enabled, isTrue);

      await tester.tap(confirmBtn);
      await tester.pumpAndSettle();
      expect(result, isTrue);
    });
  });

  group('MemberList grouping', () {
    testWidgets('groups members by owner, admin, moderator, connected, and no-direct', (tester) async {
      final members = [
        const ServerMember(userId: 'u_owner', owner: true, online: true, nickname: 'Alice', publicKey: 'pk1'),
        const ServerMember(userId: 'u_admin', owner: false, online: true, nickname: 'Bob', publicKey: 'pk2'),
        const ServerMember(userId: 'u_mod', owner: false, online: false, nickname: 'Charlie', publicKey: 'pk3'),
        const ServerMember(userId: 'u_online', owner: false, online: true, nickname: 'David', publicKey: 'pk4'),
        const ServerMember(userId: 'u_offline', owner: false, online: false, nickname: 'Eve', publicKey: 'pk5'),
      ];
      final fakeNode = FakeServerNode(
        myId: 'u_owner',
        members: members,
        roles: {
          'u_owner': ServerRole.owner,
          'u_admin': ServerRole.admin,
          'u_mod': ServerRole.moderator,
          'u_online': ServerRole.member,
          'u_offline': ServerRole.member,
        },
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [serverNodeProvider('test_srv').overrideWithValue(fakeNode)],
          child: const MaterialApp(
            home: Scaffold(body: MemberList(serverId: 'test_srv')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('srv_membros_lista')), findsOneWidget);
      expect(find.text('OWNER — 1'), findsOneWidget);
      expect(find.text('ADMIN — 1'), findsOneWidget);
      expect(find.text('MODERATORS — 1'), findsOneWidget);
      expect(find.text('CONNECTED — 1'), findsOneWidget);
      expect(find.text('NO DIRECT CONNECTION — 1'), findsOneWidget);
    });
  });
}
