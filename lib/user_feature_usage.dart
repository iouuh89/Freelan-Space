import 'package:supabase_flutter/supabase_flutter.dart';

/// Analytics must never interrupt a user action or its result.
Future<void> recordUserFeatureUsage(SupabaseClient client, String key) async {
  try {
    await client.rpc('record_user_feature_usage', params: {'p_key': key});
  } catch (_) {
    // Older servers and offline clients may not record an interaction.
  }
}
