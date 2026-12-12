import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
import 'package:fast_gbk/fast_gbk.dart';

class CsvParseResult {
  final List<String> headers;
  final List<List<String>> rows;
  final String encoding;
  final String delimiter;

  const CsvParseResult({
    required this.headers,
    required this.rows,
    this.encoding = 'UTF-8',
    this.delimiter = ',',
  });
}

class CsvParser {
  static Future<CsvParseResult> parse(
    Uint8List bytes, {
    String? fileName,
  }) async {
    String text;
    String encoding;
    try {
      text = utf8.decode(bytes);
      encoding =
          bytes.length >= 3 &&
              bytes[0] == 239 &&
              bytes[1] == 187 &&
              bytes[2] == 191
          ? 'UTF-8-BOM'
          : 'UTF-8';
    } on FormatException {
      text = gbk.decode(bytes);
      encoding = 'GBK';
    }
    final normalized = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    // Statements often start with account information and a summary. Only
    // strip those lines when an actual date + amount header is present.
    var offset = 0;
    var start = 0;
    for (final line in const LineSplitter().convert(normalized).take(100)) {
      if ((line.contains('交易时间') || line.contains('交易日期')) &&
          line.contains('金额')) {
        start = offset;
        break;
      }
      offset += line.length + 1;
    }
    final content = normalized.substring(start);
    final end = content.indexOf('\n');
    final header = end < 0 ? content : content.substring(0, end);
    final delimiter =
        '\t'.allMatches(header).length > ','.allMatches(header).length
        ? '\t'
        : ',';
    final records = CsvToListConverter(
      fieldDelimiter: delimiter,
      eol: '\n',
      shouldParseNumbers: false,
      allowInvalid: false,
    ).convert(content);
    if (records.isEmpty) throw const FormatException('账单为空');
    final rows = records.map(
      (record) => record.map((v) => v.toString().trim()).toList(),
    );
    return CsvParseResult(
      headers: rows.first,
      rows: rows.skip(1).where((r) => r.any((v) => v.isNotEmpty)).toList(),
      encoding: encoding,
      delimiter: delimiter,
    );
  }

  /// Statements carry direction in a separate column. Keep the magnitude
  /// exact and reject malformed grouping or fractional cents.
  static int? parseFen(String raw) {
    final match = RegExp(
      r'^[+-]?[¥￥]?\s*(\d{1,3}(?:,\d{3})+|\d+)(?:\.(\d{1,2}))?$',
    ).firstMatch(raw.trim());
    if (match == null) return null;
    final whole = match[1]!.replaceAll(',', '');
    final fraction = (match[2] ?? '').padRight(2, '0');
    final amount = int.tryParse('$whole$fraction');
    return amount != null && amount > 0 && amount <= 9007199254740991
        ? amount
        : null;
  }

  static String? direction(String? raw) {
    return switch (raw?.trim()) {
      '支' || '支出' || '借' || '借方' || '消费' => 'expense',
      '收' || '收入' || '贷' || '贷方' => 'income',
      _ => null,
    };
  }

  static String? getField(
    List<String> headers,
    List<String> row,
    String fieldKey,
    Map<String, String> fieldMapping,
  ) {
    final header = fieldMapping[fieldKey];
    if (header == null) return null;
    final idx = headers.indexOf(header);
    if (idx < 0 || idx >= row.length || row[idx].isEmpty) return null;
    return row[idx];
  }
}
