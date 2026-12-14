import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

const uploadsBucket = 'uploads';

/// Uploads image bytes into the signed-in user's own folder and returns the
/// path inside the bucket ({user id}/...). The database only accepts such paths.
Future<String> uploadImage(
  Uint8List bytes,
  String name, {
  String folder = '',
  String contentType = 'image/jpeg',
}) async {
  final client = Supabase.instance.client;
  final uid = client.auth.currentUser!.id;
  final ts = DateTime.now().millisecondsSinceEpoch;
  final path = '$uid/${folder.isEmpty ? '' : '$folder/'}${name}_$ts';
  await client.storage
      .from(uploadsBucket)
      .uploadBinary(
        path,
        bytes,
        fileOptions: FileOptions(contentType: contentType),
      );
  return path;
}

/// Temporary link (1 hour) to view a private photo.
Future<String> photoUrl(String path) => Supabase.instance.client.storage
    .from(uploadsBucket)
    .createSignedUrl(path, 3600);
