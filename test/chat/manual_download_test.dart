import 'dart:convert';
import 'dart:typed_data';

import 'package:nullpeer/features/chat/models/attachment.dart';
import 'package:nullpeer/features/chat/providers/chat_providers.dart';
import 'package:nullpeer/features/chat/widgets/attachments.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

final photo = Attachment(
  blobId: 'a'.padRight(32, '0'),
  key: base64Encode(List.filled(32, 1)),
  digest: 'b' * 64,
  name: 'a.gif',
  mime: 'image/gif',
  size: 2048,
  kind: AttachmentKind.image,
);

Future<int Function()> show(WidgetTester tester, {required Uint8List? local, bool manual = true}) async {
  var downloads = 0;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        localAttachmentProvider(photo).overrideWith((ref) async => local),
        attachmentBytesProvider(BlobRequest(photo, const [])).overrideWith((ref) async {
          downloads++;
          return _png;
        }),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: AttachmentView(attachment: photo, mine: false, manualDownload: manual),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return () => downloads;
}

void main() {
  testWidgets('a server image waits for a tap before downloading', (tester) async {
    final downloads = await show(tester, local: null);
    expect(downloads(), 0);
    expect(find.text('Download 2.0 KB'), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('download_attachment_${photo.blobId}')));
    await tester.pumpAndSettle();
    expect(downloads(), 1);
    expect(find.byKey(const ValueKey('full')), findsOneWidget);
  });

  testWidgets('an image already on this device shows without a tap', (tester) async {
    await show(tester, local: _png);
    expect(find.byKey(ValueKey('download_attachment_${photo.blobId}')), findsNothing);
    expect(find.byKey(const ValueKey('full')), findsOneWidget);
  });

  testWidgets('direct messages still load images on their own', (tester) async {
    final downloads = await show(tester, local: null, manual: false);
    expect(downloads(), 1);
  });
}
