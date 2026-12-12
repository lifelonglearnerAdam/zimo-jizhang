import 'dart:convert';
import 'dart:typed_data';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zimo_jizhang/core/csv_parser.dart';
import 'package:zimo_jizhang/features/import/bill_review.dart';
import 'package:zimo_jizhang/features/import/wechat_parser.dart';

void main() {
  test('GBK, preamble, LF, leading zeros and quoted fields', () async {
    const text =
        'statement\n交易时间,金额(元),交易单号,商品,收/支\n'
        '2026/03/08,10.01,000023,"a,b",支出\n';
    for (final bytes in [gbk.encode(text), utf8.encode('\uFEFF$text')]) {
      final csv = await CsvParser.parse(Uint8List.fromList(bytes));
      final row = WechatParser.parse(csv).single;
      expect(row.amountFen, 1001);
      expect(row.externalId, '000023');
      expect(row.description, 'a,b');
    }
  });

  test('parse integer cents, reject ambiguous amounts and non-ledger rows', () {
    expect(CsvParser.parseFen('-1,090.05'), 109005);
    expect(CsvParser.parseFen('￥0.1'), 10);
    for (final value in ['1.234', '12,34', 'Infinity', 'NaN', '0']) {
      expect(CsvParser.parseFen(value), isNull);
    }
    expect(CsvParser.direction('不计收支'), isNull);
    expect(CsvParser.direction('借方'), 'expense');
    expect(CsvParser.direction('贷方'), 'income');
  });

  test('all rows remain visible, order IDs distinguish matching payments', () {
    ParsedBillEntry item(String? id, {String type = 'expense'}) =>
        ParsedBillEntry(
          date: '2026-03-08',
          type: type,
          amountFen: 123,
          externalId: id,
        );
    final rows = BillReview.build([
      item('0001'),
      item('0002'),
      item('0001'),
      item(null, type: 'income'),
    ], []);
    expect(rows.map((e) => e.isDuplicate), [false, false, true, false]);
    expect(rows[0].externalId, 'wechat:0001');
    expect(rows[3].index, 3);
    expect(BillReview.canSelect(rows[2]), isFalse);
    final uncertain = BillReview.build([item(null), item(null)], []).last;
    expect(uncertain.isDuplicate, isTrue);
    expect(BillReview.canSelect(uncertain), isTrue);
  });
}
