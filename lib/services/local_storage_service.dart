// =============================================================================
// LOCAL STORAGE SERVICE (`services/local_storage_service.dart`)
// Kya karta hai: Bill history aur bill sequence counter ko SQLite (`DBHelper`) ke zariye save aur load karta hai.
// Kaise kaam karta hai: Seedha `DBHelper` ke SQLite methods call karta hai.
// =============================================================================

import '../models/bill.dart';
import 'db_helper.dart';

class LocalStorageService {
  /// Agle banne wale bill ka sequence number (Invoice No) SQLite se lata hai.
  Future<int> getNextBillSequence() async {
    try {
      return await DBHelper.getNextBillSequence();
    } catch (_) {
      return 1;
    }
  }

  /// Naya bill banne ke baad updated sequence counter SQLite me save karta hai.
  Future<void> saveNextBillSequence(int seq) async {
    try {
      await DBHelper.saveNextBillSequence(seq);
    } catch (_) {}
  }

  /// Bills ki list ko SQLite database me batch transaction ke andar save/update karta hai.
  Future<void> saveHistory(List<Bill> history) async {
    try {
      await DBHelper.saveAllBills(history);
    } catch (_) {}
  }

  /// SQLite database se saare saved bills (`date DESC` order me) load karta hai.
  Future<List<Bill>> loadHistory() async {
    try {
      return await DBHelper.getBills();
    } catch (_) {
      return [];
    }
  }
}
