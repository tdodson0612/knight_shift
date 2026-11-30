// lib/core/services/export_service.dart

import 'dart:io';

import 'package:path_provider/path_provider.dart';

class ExportService {
  /// Builds the payroll CSV text. Each row needs: name, hours, rate,
  /// total; regular / overtime are optional.
  static String payrollCsv(
    List<Map<String, dynamic>> rows, {
    String? periodLabel,
  }) {
    final buffer = StringBuffer();
    if (periodLabel != null) buffer.writeln(_cell('Pay period: $periodLabel'));
    buffer.writeln(
      'Employee,Hours,Regular hours,Overtime hours,Rate,Total pay',
    );
    for (final r in rows) {
      final hours = (r['hours'] as num?)?.toDouble() ?? 0;
      buffer.writeln(
        [
          _cell(r['name']?.toString() ?? ''),
          hours.toStringAsFixed(2),
          ((r['regular'] as num?)?.toDouble() ?? hours).toStringAsFixed(2),
          ((r['overtime'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
          ((r['rate'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
          ((r['total'] as num?)?.toDouble() ?? 0).toStringAsFixed(2),
        ].join(','),
      );
    }
    return buffer.toString();
  }

  /// Quotes a CSV cell when it contains a comma, quote or line break.
  static String _cell(String value) {
    if (value.contains(RegExp(r'[",\n\r]'))) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  /// Saves [csv] in the app's documents folder and returns the file.
  static Future<File> saveCsv(String csv, {String name = 'payroll.csv'}) async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/$name');
    await file.writeAsString(csv);
    return file;
  }
}
