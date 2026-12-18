import 'package:flutter_webrtc/flutter_webrtc.dart';

Future<void> releasePeerConnection(RTCPeerConnection connection) async {
  try {
    await connection.dispose();
  } on Object {
    return;
  }
  try {
    await connection.close();
  } on Object {
    return;
  }
}

Future<String?> localSdp(RTCPeerConnection connection) async {
  try {
    return (await connection.getLocalDescription())?.sdp;
  } on Object {
    return null;
  }
}
