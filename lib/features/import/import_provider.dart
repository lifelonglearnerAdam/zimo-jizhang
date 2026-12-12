import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'dart:typed_data';
import '../../data/models.dart';
import '../../providers/database_provider.dart';
import '../../core/csv_parser.dart';
import 'wechat_parser.dart';
import 'alipay_parser.dart';
import 'bank_parser.dart';
import 'bill_review.dart';

/// 导入状态
class ImportState {
  final bool isParsing;
  final bool isImporting;
  final String? source; // 'wechat' | 'alipay' | 'bank_csv'
  final String? fileName;
  final List<ImportPreviewEntry> previewEntries;
  final int totalCount;
  final int importedCount;
  final int skippedCount;
  final String? error;

  const ImportState({
    this.isParsing = false,
    this.isImporting = false,
    this.source,
    this.fileName,
    this.previewEntries = const [],
    this.totalCount = 0,
    this.importedCount = 0,
    this.skippedCount = 0,
    this.error,
  });

  ImportState copyWith({
    bool? isParsing,
    bool? isImporting,
    String? source,
    String? fileName,
    List<ImportPreviewEntry>? previewEntries,
    int? totalCount,
    int? importedCount,
    int? skippedCount,
    String? error,
  }) {
    return ImportState(
      isParsing: isParsing ?? this.isParsing,
      isImporting: isImporting ?? this.isImporting,
      source: source ?? this.source,
      fileName: fileName ?? this.fileName,
      previewEntries: previewEntries ?? this.previewEntries,
      totalCount: totalCount ?? this.totalCount,
      importedCount: importedCount ?? this.importedCount,
      skippedCount: skippedCount ?? this.skippedCount,
      error: error,
    );
  }
}

/// 导入 Notifier
class ImportNotifier extends StateNotifier<ImportState> {
  final Ref _ref;

  ImportNotifier(this._ref) : super(const ImportState());

  /// 解析文件（从字节数据）
  Future<void> parseFile(
    Uint8List bytes,
    String fileName,
    String source,
  ) async {
    if (state.isParsing || state.isImporting) return;
    state = ImportState(isParsing: true, source: source);

    try {
      final csv = await CsvParser.parse(bytes, fileName: fileName);

      List<ParsedBillEntry> entries;
      switch (source) {
        case 'wechat':
          entries = WechatParser.parse(csv);
          break;
        case 'alipay':
          entries = AlipayParser.parse(csv);
          break;
        case 'bank_csv':
          entries = BankParser.parse(csv);
          break;
        default:
          throw Exception('不支持的账单来源: $source');
      }

      if (entries.isEmpty) {
        throw const FormatException('未识别出交易，请检查账单来源、表头和日期列。');
      }
      final ledger = await _ref.read(transactionDaoProvider).getAll();
      final previews = BillReview.build(entries, ledger);

      state = state.copyWith(
        isParsing: false,
        fileName: fileName,
        previewEntries: previews,
        totalCount: csv.rows.length,
        skippedCount: csv.rows.length - previews.length,
      );
    } catch (e) {
      state = state.copyWith(isParsing: false, error: e.toString());
    }
  }

  /// 确认导入（批量写入数据库）
  Future<void> confirmImport({
    required Map<int, int> categoryAssignments, // index -> categoryId
  }) async {
    if (state.isImporting || state.previewEntries.isEmpty) return;
    state = state.copyWith(isImporting: true);

    try {
      final txDao = _ref.read(transactionDaoProvider);
      final now = DateTime.now();
      final bills = <TransactionModel>[];
      for (final entry in state.previewEntries) {
        final categoryId = categoryAssignments[entry.index];
        if (!BillReview.canSelect(entry) || categoryId == null) continue;
        bills.add(
          TransactionModel(
            id: '${now.microsecondsSinceEpoch}_${entry.index}',
            amountFen: entry.amountFen,
            categoryId: categoryId,
            transactionDate: entry.date,
            source: 'import',
            counterparty: entry.counterparty,
            externalId: entry.externalId,
            createdAt: now,
            updatedAt: now,
            description: entry.description.isNotEmpty
                ? entry.description
                : entry.counterparty,
            paymentMethod: entry.paymentMethod.isNotEmpty
                ? entry.paymentMethod
                : null,
            type: entry.type,
          ),
        );
      }
      if (bills.isEmpty) throw const FormatException('请先选择分类');
      final imported = await txDao.importBills(bills);
      _ref.invalidate(transactionDaoProvider);
      state = state.copyWith(
        isImporting: false,
        importedCount: imported,
        skippedCount: state.totalCount - imported,
        previewEntries: [], // 清空预览
      );
    } catch (e) {
      state = state.copyWith(isImporting: false, error: e.toString());
    }
  }

  /// 批量设置分类
  void batchSetCategory(int categoryId, List<int> indices) {
    // 在 preview 页面处理
  }

  void reset() {
    state = const ImportState();
  }
}

/// Provider
final importProvider = StateNotifierProvider<ImportNotifier, ImportState>((
  ref,
) {
  return ImportNotifier(ref);
});
