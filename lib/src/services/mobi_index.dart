import 'dart:typed_data';

/// An entry in a MOBI file's navigation index (NCX).
class MobiIndexEntry {
  const MobiIndexEntry({
    required this.position,
    required this.title,
    this.level = 0,
  });

  /// Byte position in the uncompressed text.
  final int position;
  final String title;
  final int level;
}

/// Reads the navigation index that starts at [indexRecord].
///
/// The first record describes the fields. The following records contain the
/// entries, and the last ones (CNCX) the titles that entries refer to. Throws a
/// [RangeError] or [FormatException] when the index is damaged.
List<MobiIndexEntry> readMobiNavigation({
  required int indexRecord,
  required Uint8List Function(int index) record,
  required String Function(Uint8List bytes) decode,
}) {
  final header = record(indexRecord);
  _expectSignature(header, 0, 'INDX');
  final headerData = ByteData.sublistView(header);
  final entryRecordCount = headerData.getUint32(24);
  final titleRecordCount = headerData.getUint32(52);
  final fields = _readFields(header, headerData.getUint32(4));

  String readTitle(int offset) {
    // The upper bits select the record and the lower ones the place in it.
    final recordNumber = offset >> 16;
    if (recordNumber >= titleRecordCount) return '';
    final titles = record(indexRecord + 1 + entryRecordCount + recordNumber);
    final reader = _VariableWidthReader(titles, offset & 0xffff);
    final length = reader.read();
    return decode(
      Uint8List.sublistView(titles, reader.offset, reader.offset + length),
    );
  }

  final entries = <({MobiIndexEntry entry, int? parent})?>[];
  for (var number = 1; number <= entryRecordCount; number++) {
    final bytes = record(indexRecord + number);
    _expectSignature(bytes, 0, 'INDX');
    final data = ByteData.sublistView(bytes);
    final offsetTable = data.getUint32(20);
    final count = data.getUint32(24);
    _expectSignature(bytes, offsetTable, 'IDXT');
    for (var index = 0; index < count; index++) {
      final start = data.getUint16(offsetTable + 4 + index * 2);
      final values = fields.readValues(bytes, start + 1 + bytes[start]);
      final position = values[_positionTag]?.firstOrNull;
      final titleOffset = values[_titleTag]?.firstOrNull;
      // Keep unusable entries in the list, because parents are list indexes.
      entries.add(
        position == null || titleOffset == null
            ? null
            : (
                entry: MobiIndexEntry(
                  position: position,
                  title: readTitle(titleOffset),
                  level: values[_levelTag]?.firstOrNull ?? 0,
                ),
                parent: values[_parentTag]?.firstOrNull,
              ),
      );
    }
  }

  // The file lists entries level by level. Put children below their parents.
  final children = <int, List<int>>{};
  final roots = <int>[];
  for (final (index, item) in entries.indexed) {
    if (item == null) continue;
    final parent = item.parent;
    if (parent != null && parent < index && entries[parent] != null) {
      children.putIfAbsent(parent, () => []).add(index);
    } else {
      roots.add(index);
    }
  }
  final result = <MobiIndexEntry>[];
  void add(int index) {
    result.add(entries[index]!.entry);
    children[index]?.forEach(add);
  }

  roots.forEach(add);
  return result;
}

const _positionTag = 1;
const _titleTag = 3;
const _levelTag = 4;
const _parentTag = 21;

_IndexFields _readFields(Uint8List header, int offset) {
  _expectSignature(header, offset, 'TAGX');
  final data = ByteData.sublistView(header);
  final length = data.getUint32(offset + 4);
  return _IndexFields(
    controlByteCount: data.getUint32(offset + 8),
    fields: [
      for (var field = offset + 12; field + 4 <= offset + length; field += 4)
        (
          tag: header[field],
          valuesPerEntry: header[field + 1],
          mask: header[field + 2],
          endsControlByte: header[field + 3] == 1,
        ),
    ],
  );
}

class _IndexFields {
  const _IndexFields({required this.controlByteCount, required this.fields});

  final int controlByteCount;
  final List<({int tag, int valuesPerEntry, int mask, bool endsControlByte})>
  fields;

  Map<int, List<int>> readValues(Uint8List bytes, int start) {
    final reader = _VariableWidthReader(bytes, start + controlByteCount);
    final present = <({int tag, int? valueCount, int byteCount})>[];
    var controlByte = start;
    for (final field in fields) {
      if (field.endsControlByte) {
        controlByte++;
        continue;
      }
      var mask = field.mask;
      var value = bytes[controlByte] & mask;
      if (value == 0) continue;
      if (value == mask && mask & (mask - 1) != 0) {
        // All bits of a wider mask mean that a byte length follows instead.
        present.add((
          tag: field.tag,
          valueCount: null,
          byteCount: reader.read(),
        ));
        continue;
      }
      while (mask & 1 == 0) {
        mask >>= 1;
        value >>= 1;
      }
      present.add((
        tag: field.tag,
        valueCount: value * field.valuesPerEntry,
        byteCount: 0,
      ));
    }

    final values = <int, List<int>>{};
    for (final field in present) {
      final fieldValues = values[field.tag] = [];
      final valueCount = field.valueCount;
      if (valueCount != null) {
        for (var index = 0; index < valueCount; index++) {
          fieldValues.add(reader.read());
        }
      } else {
        final end = reader.offset + field.byteCount;
        while (reader.offset < end) {
          fieldValues.add(reader.read());
        }
      }
    }
    return values;
  }
}

/// Reads numbers stored as seven bits per byte. The last byte has its top bit
/// set.
class _VariableWidthReader {
  _VariableWidthReader(this._bytes, this.offset);

  final Uint8List _bytes;
  int offset;

  int read() {
    var value = 0;
    for (var count = 0; count < 5; count++) {
      final byte = _bytes[offset++];
      value = (value << 7) | (byte & 0x7f);
      if (byte & 0x80 != 0) return value;
    }
    throw const FormatException('MOBI 索引数值无效');
  }
}

void _expectSignature(Uint8List bytes, int offset, String signature) {
  for (var index = 0; index < signature.length; index++) {
    if (bytes[offset + index] != signature.codeUnitAt(index)) {
      throw const FormatException('MOBI 索引无效');
    }
  }
}
