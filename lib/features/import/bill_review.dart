import '../../data/models.dart';
import 'wechat_parser.dart';

/// Only an actual order number is conclusive. A cash purchase with the same
/// date and price can be a second transaction. Keep ambiguous rows visible.
class BillReview {
  // A duplicate without a provider order number can be explicitly reviewed.
  // Automatic categorization skips every flagged row.
  static bool canSelect(ImportPreviewEntry row) =>
      !row.isDuplicate || row.externalId == null;

  static List<ImportPreviewEntry> build(
    List<ParsedBillEntry> entries,
    Iterable<TransactionModel> ledger,
  ) {
    final known = <String>{};
    final signatures = <(String, String, int, String, String)>{};
    for (final tx in ledger) {
      if (tx.isDeleted) continue;
      if (tx.externalId?.isNotEmpty == true) known.add(tx.externalId!);
      signatures.add((
        tx.transactionDate,
        tx.type,
        tx.amountFen,
        tx.counterparty ?? '',
        tx.description ?? '',
      ));
    }
    final preview = <ImportPreviewEntry>[];
    for (final (index, bill) in entries.indexed) {
      final raw = bill.externalId?.trim() ?? '';
      final id = raw.isEmpty || raw == '/' || raw == '-'
          ? null
          : '${bill.source}:$raw';
      final signature = (
        bill.date,
        bill.type,
        bill.amountFen,
        bill.counterparty,
        bill.description.isEmpty ? bill.counterparty : bill.description,
      );
      final repeated = id != null
          ? !known.add(id)
          : signatures.contains(signature);
      signatures.add(signature);
      preview.add(
        ImportPreviewEntry(
          index: index,
          date: bill.date,
          type: bill.type,
          amountFen: bill.amountFen,
          description: bill.description,
          counterparty: bill.counterparty,
          paymentMethod: bill.paymentMethod,
          externalId: id,
          isDuplicate: repeated,
        ),
      );
    }
    return preview;
  }
}
