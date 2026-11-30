// lib/core/services/account_service.dart

import 'supabase_service.dart';
import 'session_service.dart';

class AccountService {
  static final _db = SupabaseService.client;

  /// Permanently deletes the signed-in person's login, profile and
  /// team memberships (server step `delete_my_account`), then signs
  /// out. Past work records stay with the employer.
  static Future<void> deleteMyAccount() async {
    await _db.rpc('delete_my_account');
    try {
      await _db.auth.signOut();
    } catch (_) {
      // The login no longer exists; clearing local state is enough.
    }
    await SessionService.clear();
  }
}
