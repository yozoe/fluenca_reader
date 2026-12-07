import 'dart:typed_data';

/// Reads the pixel size from a PNG, JPEG, GIF, WebP, or BMP header.
///
/// Returns null for other formats and for damaged headers. JPEG sizes take the
/// EXIF orientation into account, because decoding applies it as well.
({int width, int height})? readImageSize(Uint8List bytes) {
  try {
    final size = _readSize(bytes, ByteData.sublistView(bytes));
    if (size == null || size.width <= 0 || size.height <= 0) return null;
    return size;
  } on RangeError {
    return null;
  }
}

({int width, int height})? _readSize(Uint8List bytes, ByteData data) {
  if (bytes.length < 12) return null;

  if (data.getUint32(0) == 0x89504e47) {
    return (width: data.getUint32(16), height: data.getUint32(20));
  }
  if (_matches(bytes, 0, 'GIF8')) {
    return (
      width: data.getUint16(6, Endian.little),
      height: data.getUint16(8, Endian.little),
    );
  }
  if (_matches(bytes, 0, 'BM')) {
    return (
      width: data.getInt32(18, Endian.little).abs(),
      height: data.getInt32(22, Endian.little).abs(),
    );
  }
  if (_matches(bytes, 0, 'RIFF') && _matches(bytes, 8, 'WEBP')) {
    return _readWebpSize(bytes, data);
  }
  if (data.getUint16(0) == 0xffd8) return _readJpegSize(bytes, data);
  return null;
}

({int width, int height})? _readWebpSize(Uint8List bytes, ByteData data) {
  if (_matches(bytes, 12, 'VP8X')) {
    int uint24(int offset) =>
        data.getUint16(offset, Endian.little) | (bytes[offset + 2] << 16);
    return (width: uint24(24) + 1, height: uint24(27) + 1);
  }
  if (_matches(bytes, 12, 'VP8L')) {
    final bits = data.getUint32(21, Endian.little);
    return (width: (bits & 0x3fff) + 1, height: ((bits >> 14) & 0x3fff) + 1);
  }
  if (_matches(bytes, 12, 'VP8 ')) {
    return (
      width: data.getUint16(26, Endian.little) & 0x3fff,
      height: data.getUint16(28, Endian.little) & 0x3fff,
    );
  }
  return null;
}

({int width, int height})? _readJpegSize(Uint8List bytes, ByteData data) {
  var offset = 2;
  var swapsAxes = false;
  while (offset + 4 <= bytes.length) {
    if (bytes[offset] != 0xff) return null;
    final marker = bytes[offset + 1];
    if (marker == 0xff) {
      offset++;
      continue;
    }
    if (marker == 0x01 || (marker >= 0xd0 && marker <= 0xd8)) {
      offset += 2;
      continue;
    }
    final isFrameHeader =
        marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc;
    if (isFrameHeader) {
      final height = data.getUint16(offset + 5);
      final width = data.getUint16(offset + 7);
      return swapsAxes
          ? (width: height, height: width)
          : (width: width, height: height);
    }
    final length = data.getUint16(offset + 2);
    if (length < 2) return null;
    if (marker == 0xe1 && _matches(bytes, offset + 4, 'Exif')) {
      swapsAxes = _exifOrientation(data, offset + 10) >= 5;
    }
    offset += 2 + length;
  }
  return null;
}

int _exifOrientation(ByteData data, int tiffStart) {
  try {
    final endian = data.getUint16(tiffStart) == 0x4949
        ? Endian.little
        : Endian.big;
    final directory = tiffStart + data.getUint32(tiffStart + 4, endian);
    final entryCount = data.getUint16(directory, endian);
    for (var index = 0; index < entryCount; index++) {
      final entry = directory + 2 + index * 12;
      if (data.getUint16(entry, endian) == 0x0112) {
        return data.getUint16(entry + 8, endian);
      }
    }
  } on RangeError {
    // Damaged EXIF data does not affect the image itself.
  }
  return 1;
}

bool _matches(Uint8List bytes, int offset, String signature) {
  if (offset + signature.length > bytes.length) return false;
  for (var index = 0; index < signature.length; index++) {
    if (bytes[offset + index] != signature.codeUnitAt(index)) return false;
  }
  return true;
}
