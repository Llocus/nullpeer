import 'package:flutter_test/flutter_test.dart';
import 'package:nullpeer/features/calls/services/peer_volumes.dart';

void main() {
  test('each friend keeps a voice and a stream volume from silent up to double', () {
    String? saved;
    final volumes = PeerVolumes(save: (encoded) => saved = encoded);
    expect(volumes.of('bob'), PeerVolumes.normal);
    volumes.setVoice('bob', 1.5);
    volumes.setStream('bob', 0.25);
    volumes.setVoice('carol', 7);
    volumes.setStream('dave', -1);
    expect(volumes.of('bob'), (voice: 1.5, stream: 0.25));
    expect(volumes.voice('carol'), 2.0);
    expect(volumes.stream('dave'), 0.0);
    expect(volumes.of('erin'), PeerVolumes.normal);

    final restored = PeerVolumes(saved: saved);
    expect(restored.of('bob'), (voice: 1.5, stream: 0.25));
    expect(restored.voice('carol'), 2.0);
    expect(restored.stream('dave'), 0.0);
  });

  test('going back to normal forgets the friend and only real changes are announced', () async {
    String? saved;
    final volumes = PeerVolumes(save: (encoded) => saved = encoded);
    final changes = <String>[];
    volumes.changes.listen(changes.add);
    volumes.setVoice('bob', 1.2);
    volumes.setVoice('bob', 1.2);
    volumes.setVoice('bob', 1.0);
    volumes.setVoice('', 2.0);
    await Future<void>.delayed(Duration.zero);
    expect(changes, ['bob', 'bob']);
    expect(saved, '{}');
    await volumes.dispose();
  });

  test('broken or tampered saved data falls back to normal volumes', () {
    expect(PeerVolumes(saved: 'not json').of('bob'), PeerVolumes.normal);
    expect(PeerVolumes(saved: '[1, 2]').of('bob'), PeerVolumes.normal);
    final volumes = PeerVolumes(saved: '{"bob": {"v": 99, "s": "loud"}, "carol": 3, "dave": {"v": -4}}');
    expect(volumes.of('bob'), (voice: 2.0, stream: 1.0));
    expect(volumes.of('carol'), PeerVolumes.normal);
    expect(volumes.of('dave'), (voice: 0.0, stream: 1.0));
  });
}
