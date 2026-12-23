import 'package:dsh_client/dsh_client.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../secrets/secure_storage.dart';

/// The RongsunAI API Key kept for the native image/video client. It is the
/// same account key as the gateway chat connection, stored only in the app's
/// Keystore/Keychain-backed secure storage; it never enters settings or logs.
Future<String?> readRongsunaiMediaKey() async {
  try {
    final key = (await const AppSecureStorage().read(key: rongsunaiMediaKeyStorage))?.trim();
    return key == null || key.isEmpty ? null : key;
  } catch (_) {
    return null;
  }
}

Future<void> saveRongsunaiMediaKey(String key) => const AppSecureStorage().write(key: rongsunaiMediaKeyStorage, value: key.trim());

final rongsunaiMediaTransportProvider = Provider<RongsunaiMediaTransport>((ref) => const IoRongsunaiMediaTransport());

/// Public model catalogue used by the generation picker. The observed
/// catalogue is a fallback for a transient pricing-endpoint failure so the
/// picker still works when the eventual generation request succeeds.
final rongsunaiMediaCatalogProvider = FutureProvider.autoDispose<RongsunaiMediaCatalog>((ref) async {
  try {
    return await ref.watch(rongsunaiMediaTransportProvider).fetchCatalog();
  } catch (_) {
    return RongsunaiMediaCatalog.fallback;
  }
});
