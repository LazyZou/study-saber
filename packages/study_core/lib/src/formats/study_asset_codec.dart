import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

/// Supported raster image types in study JSON attachments.
const Map<String, String> studyAssetExtensions = {
  'image/png': '.png',
  'image/jpeg': '.jpg',
  'image/webp': '.webp',
  'image/gif': '.gif',
  'image/bmp': '.bmp',
};

/// Decodes canonical standard Base64. Returns `null` for malformed,
/// whitespace-containing, URL-safe, unpadded or non-canonical input.
Uint8List? decodeCanonicalBase64(String input) {
  if (input.isEmpty || input.length % 4 != 0) return null;
  if (!RegExp(r'^[A-Za-z0-9+/]+={0,2}$').hasMatch(input)) return null;
  try {
    final bytes = base64Decode(input);
    if (base64Encode(bytes) != input) return null;
    return bytes;
  } on FormatException {
    return null;
  }
}

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Checks the file signature against the declared MIME type. This deliberately
/// does not attempt OCR, PDF parsing or any content interpretation.
bool assetBytesMatchMime(List<int> bytes, String mime) {
  bool startsWith(List<int> prefix, [int offset = 0]) {
    if (bytes.length < offset + prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[offset + i] != prefix[i]) return false;
    }
    return true;
  }

  bool asciiAt(String text, int offset) {
    final codeUnits = text.codeUnits;
    if (bytes.length < offset + codeUnits.length) return false;
    for (var i = 0; i < codeUnits.length; i++) {
      if (bytes[offset + i] != codeUnits[i]) return false;
    }
    return true;
  }

  switch (mime) {
    case 'image/png':
      return startsWith(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    case 'image/jpeg':
      return startsWith(const [0xFF, 0xD8, 0xFF]);
    case 'image/gif':
      return asciiAt('GIF87a', 0) || asciiAt('GIF89a', 0);
    case 'image/webp':
      return asciiAt('RIFF', 0) && asciiAt('WEBP', 8);
    case 'image/bmp':
      return asciiAt('BM', 0);
    default:
      return false;
  }
}

String extensionForAssetMime(String mime) =>
    studyAssetExtensions[mime] ?? '.bin';
