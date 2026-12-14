import 'package:supabase_flutter/supabase_flutter.dart';

/// Supabase project address and publishable (public) key. Both are safe to ship in
/// the app: data is protected by the rules in supabase/schema.sql.
/// Can be overridden at build time with --dart-define=SUPABASE_URL=... etc.
const supabaseUrl = String.fromEnvironment(
  'SUPABASE_URL',
  defaultValue: 'https://exrgkuzxswwpqsjjooed.supabase.co',
);
const supabaseKey = String.fromEnvironment(
  'SUPABASE_KEY',
  defaultValue: 'sb_publishable_CoguOcwwtafICMxZnlauXA_icps_rkI',
);

/// Where friends download the courier app, added to "invite a friend"
/// messages. Leave empty until the app has a public download page.
const courierAppDownloadUrl = String.fromEnvironment('COURIER_APP_URL');

Future<void> initAlBab() =>
    Supabase.initialize(url: supabaseUrl, publishableKey: supabaseKey);
