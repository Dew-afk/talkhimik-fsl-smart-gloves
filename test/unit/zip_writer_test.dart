import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:talkhimik_app/data/dataset/zip_writer.dart';

void main() {
  test('crc32 matches the standard check value', () {
    expect(crc32(ascii.encode('123456789')), 0xCBF43926);
  });

  test('zip holds every file inside one folder, byte for byte', () async {
    final tmp = await Directory.systemTemp.createTemp('zip_test');
    addTearDown(() => tmp.delete(recursive: true));
    final csv = File('${tmp.path}/talkhimik_L_S-1_cal3.csv')
      ..writeAsStringSync('label,angle\n' * 500);
    final side = File('${tmp.path}/talkhimik_L_S-1_cal3_sidecar.json')
      ..writeAsStringSync('{"label":"Ñ"}');
    final zip = await writeZip('${tmp.path}/out.zip', 'set', [csv, side]);

    // Read it back through the central directory, as unzip tools do.
    final b = ByteData.sublistView(await zip.readAsBytes());
    final bytes = await zip.readAsBytes();
    final end = bytes.length - 22;
    expect(b.getUint32(end, Endian.little), 0x06054b50);
    expect(b.getUint16(end + 10, Endian.little), 2);
    var p = b.getUint32(end + 16, Endian.little);
    final got = <String, List<int>>{};
    for (var i = 0; i < 2; i++) {
      expect(b.getUint32(p, Endian.little), 0x02014b50);
      final crc = b.getUint32(p + 16, Endian.little);
      final size = b.getUint32(p + 24, Endian.little); // uncompressed
      final nameLen = b.getUint16(p + 28, Endian.little);
      final local = b.getUint32(p + 42, Endian.little);
      final name = utf8.decode(bytes.sublist(p + 46, p + 46 + nameLen));
      final dataAt = local + 30 + b.getUint16(local + 26, Endian.little);
      final packed = b.getUint32(local + 18, Endian.little);
      final data = ZLibDecoder(raw: true)
          .convert(bytes.sublist(dataAt, dataAt + packed));
      expect(data.length, size);
      expect(crc32(data), crc);
      got[name] = data;
      p += 46 + nameLen;
    }
    expect(got.keys, [
      'set/talkhimik_L_S-1_cal3.csv',
      'set/talkhimik_L_S-1_cal3_sidecar.json',
    ]);
    expect(got['set/talkhimik_L_S-1_cal3.csv'], csv.readAsBytesSync());
    expect(
      utf8.decode(got['set/talkhimik_L_S-1_cal3_sidecar.json']!),
      '{"label":"Ñ"}',
    );
  });
}
