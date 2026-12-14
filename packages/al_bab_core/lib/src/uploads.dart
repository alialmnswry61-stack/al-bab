import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';

/// Uploads image bytes into the signed-in user's own folder and returns the
/// Storage path (the server only accepts paths under uploads/{uid}/).
Future<String> uploadImage(Uint8List bytes, String name, {String folder = '', String contentType = 'image/jpeg'}) async {
  final uid = FirebaseAuth.instance.currentUser!.uid;
  final ts = DateTime.now().millisecondsSinceEpoch;
  final path = 'uploads/$uid/${folder.isEmpty ? '' : '$folder/'}${name}_$ts';
  await FirebaseStorage.instance.ref(path).putData(bytes, SettableMetadata(contentType: contentType));
  return path;
}

Future<String> downloadUrl(String path) => FirebaseStorage.instance.ref(path).getDownloadURL();
