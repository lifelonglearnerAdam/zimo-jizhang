import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:zimo_jizhang/data/database.dart';
import 'package:zimo_jizhang/data/models.dart';

void main() {
  late Database db;
  setUp(() async {
    sqfliteFfiInit();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY, amount_fen INTEGER NOT NULL, type TEXT NOT NULL,
        category_id INTEGER, transaction_date TEXT NOT NULL, description TEXT,
        counterparty TEXT, payment_method TEXT, source TEXT, import_batch_id TEXT,
        external_id TEXT, is_deleted INTEGER DEFAULT 0, created_at TEXT, updated_at TEXT
      )
    ''');
  });
  tearDown(() => db.close());

  TransactionModel bill(String id, String order) => TransactionModel(
    id: id,
    transactionDate: '2026-03-01',
    amountFen: 1099,
    externalId: order,
    source: 'import',
    createdAt: DateTime.utc(2026),
    updatedAt: DateTime.utc(2026),
  );

  test('concurrent confirmations cannot reinsert an order', () async {
    final counts = await Future.wait([
      TransactionDao.commitBills(db, [bill('a', 'wechat:001')]),
      TransactionDao.commitBills(db, [bill('b', 'wechat:001')]),
    ]);
    expect(counts.reduce((a, b) => a + b), 1);
    final rows = await db.query('transactions');
    expect(rows.single['source'], 'import');
    expect(rows.single['external_id'], 'wechat:001');
  });

  test('a failed batch cannot leave a partial ledger', () async {
    await expectLater(
      TransactionDao.commitBills(db, [bill('a', 'one'), bill('a', 'two')]),
      throwsA(isA<DatabaseException>()),
    );
    expect(await db.query('transactions'), isEmpty);
  });
}
