import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Writes [files] into one .zip at [zipPath], all inside the folder
/// [folder] (deflate, UTF-8 names). No package: dart:io's raw deflate plus
/// the standard zip headers.
Future<File> writeZip(String zipPath, String folder, List<File> files) async {
  final out = BytesBuilder(copy: false);
  final central = BytesBuilder(copy: false);
  final (time, date) = _dosTime(DateTime.now());
  for (final f in files) {
    final data = await f.readAsBytes();
    final packed = ZLibEncoder(raw: true).convert(data);
    final name = utf8.encode('$folder/${f.uri.pathSegments.last}');
    final crc = crc32(data);
    final offset = out.length;
    out
      ..add(_u32(0x04034b50))
      ..add(_u16(20)) // version needed
      ..add(_u16(0x0800)) // UTF-8 names
      ..add(_u16(8)) // deflate
      ..add(_u16(time))
      ..add(_u16(date))
      ..add(_u32(crc))
      ..add(_u32(packed.length))
      ..add(_u32(data.length))
      ..add(_u16(name.length))
      ..add(_u16(0))
      ..add(name)
      ..add(packed);
    central
      ..add(_u32(0x02014b50))
      ..add(_u16(20)) // made by
      ..add(_u16(20))
      ..add(_u16(0x0800))
      ..add(_u16(8))
      ..add(_u16(time))
      ..add(_u16(date))
      ..add(_u32(crc))
      ..add(_u32(packed.length))
      ..add(_u32(data.length))
      ..add(_u16(name.length))
      ..add(_u16(0)) // extra
      ..add(_u16(0)) // comment
      ..add(_u16(0)) // disk
      ..add(_u16(0)) // internal attributes
      ..add(_u32(0)) // external attributes
      ..add(_u32(offset))
      ..add(name);
  }
  final cdOffset = out.length;
  final cd = central.takeBytes();
  out
    ..add(cd)
    ..add(_u32(0x06054b50))
    ..add(_u16(0))
    ..add(_u16(0))
    ..add(_u16(files.length))
    ..add(_u16(files.length))
    ..add(_u32(cd.length))
    ..add(_u32(cdOffset))
    ..add(_u16(0));
  return File(zipPath).writeAsBytes(out.takeBytes(), flush: true);
}

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = c & 1 != 0 ? 0xEDB88320 ^ (c >> 1) : c >> 1;
  }
  return c;
});

/// Standard zip/PNG CRC-32.
int crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFF;
}

(int, int) _dosTime(DateTime t) => (
  (t.hour << 11) | (t.minute << 5) | (t.second ~/ 2),
  ((t.year - 1980) << 9) | (t.month << 5) | t.day,
);

Uint8List _u16(int v) =>
    Uint8List(2)..buffer.asByteData().setUint16(0, v, Endian.little);
Uint8List _u32(int v) =>
    Uint8List(4)..buffer.asByteData().setUint32(0, v, Endian.little);
