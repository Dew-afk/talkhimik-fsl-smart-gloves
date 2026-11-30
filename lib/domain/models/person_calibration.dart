import 'dart:convert';

import 'package:meta/meta.dart';

import 'cal_info_packet.dart';

/// One person's own flex calibration of one glove, kept on the phone so
/// several people can share a glove: the app redoes the finger angles from
/// the raw readings with it (the glove keeps only its last calibration).
@immutable
class PersonCalibration {
  const PersonCalibration(this.packet, this.savedAt);

  final CalInfoPacket packet;
  final DateTime savedAt;

  String encode() => jsonEncode({
        'savedAt': savedAt.millisecondsSinceEpoch,
        'cal': packet.toJson(),
      });

  /// Null for a missing or unreadable entry (treated as "not calibrated").
  static PersonCalibration? decode(String? json) {
    if (json == null) return null;
    try {
      final m = jsonDecode(json) as Map<String, Object?>;
      return PersonCalibration(
        CalInfoPacket.fromJson(m['cal'] as Map<String, Object?>),
        DateTime.fromMillisecondsSinceEpoch(m['savedAt'] as int),
      );
    } catch (_) {
      return null;
    }
  }
}
