import 'dart:convert';

import 'package:http/http.dart' as http;

/// Where live exchange rates come from. The service is free without a key
/// and asks for a visible credit, which the currency screen shows.
const ratesSourceName = 'Exchange Rate API';
const ratesSourceUrl = 'https://www.exchangerate-api.com';
const _endpoint = 'https://open.er-api.com/v6/latest/USD';

/// Downloads the latest rates as units of each currency per one US dollar.
Future<Map<String, double>> fetchLatestRates({http.Client? client}) async {
  final c = client ?? http.Client();
  try {
    final response = await c.get(Uri.parse(_endpoint)).timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw Exception('Rate service answered ${response.statusCode}');
    }
    return parseRatesResponse(response.body);
  } finally {
    if (client == null) c.close();
  }
}

Map<String, double> parseRatesResponse(String body) {
  final json = jsonDecode(body);
  if (json is! Map || json['result'] != 'success' || json['rates'] is! Map) {
    throw const FormatException('Unexpected answer from the rate service');
  }
  return {
    for (final e in (json['rates'] as Map).entries)
      if (e.key is String && e.value is num && (e.value as num) > 0)
        e.key as String: (e.value as num).toDouble(),
  };
}
