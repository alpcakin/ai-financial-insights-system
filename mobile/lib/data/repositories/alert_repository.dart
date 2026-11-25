import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/alert_models.dart';
import '../../core/constants.dart';

class AlertException implements Exception {
  final String message;
  const AlertException(this.message);
}

class AlertRepository {
  static const _timeout = Duration(seconds: 15);

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Map<String, dynamic> _decode(http.Response r) {
    try {
      return jsonDecode(r.body) as Map<String, dynamic>;
    } on FormatException {
      throw const AlertException('Server error. Please try again.');
    }
  }

  Future<AlertsResponse> getAlerts(
    String token, {
    int limit = 20,
    int offset = 0,
  }) async {
    final params = {'limit': '$limit', 'offset': '$offset'};
    final uri = Uri.parse('${AppConstants.baseUrl}/alerts')
        .replace(queryParameters: params);

    final response = await http
        .get(uri, headers: _headers(token))
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) {
      return AlertsResponse.fromJson(body);
    }

    throw AlertException(body['detail'] as String? ?? 'Failed to load alerts');
  }

  Future<void> markAllRead(String token) async {
    final response = await http
        .patch(
          Uri.parse('${AppConstants.baseUrl}/alerts/read-all'),
          headers: _headers(token),
        )
        .timeout(_timeout);

    if (response.statusCode == 200) return;

    final body = _decode(response);
    throw AlertException(body['detail'] as String? ?? 'Failed to mark alerts as read');
  }

  Future<List<AlertSetting>> getSettings(String token) async {
    final response = await http
        .get(
          Uri.parse('${AppConstants.baseUrl}/alerts/settings'),
          headers: _headers(token),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) {
      return (body['settings'] as List<dynamic>)
          .map((e) => AlertSetting.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    throw AlertException(
        body['detail'] as String? ?? 'Failed to load alert settings');
  }

  Future<UsualMove> getUsualMove(String token, String symbol) async {
    final response = await http
        .get(
          Uri.parse('${AppConstants.baseUrl}/alerts/usual-move/${Uri.encodeComponent(symbol)}'),
          headers: _headers(token),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) return UsualMove.fromJson(body);

    throw AlertException(body['detail'] as String? ?? 'Failed to load the usual move');
  }

  Future<AlertSetting> updateSetting(
    String token,
    String symbol, {
    required String mode,
    double? thresholdPct,
  }) async {
    final response = await http
        .put(
          Uri.parse(
              '${AppConstants.baseUrl}/alerts/settings/${Uri.encodeComponent(symbol)}'),
          headers: _headers(token),
          body: jsonEncode({
            'mode': mode,
            if (thresholdPct != null) 'threshold_pct': thresholdPct,
          }),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) return AlertSetting.fromJson(body);

    final detail = body['detail'];
    throw AlertException(
        detail is String ? detail : 'Failed to save alert setting');
  }

  Future<void> registerToken(String token, String fcmToken) async {
    final response = await http
        .post(
          Uri.parse('${AppConstants.baseUrl}/alerts/register-token'),
          headers: _headers(token),
          body: jsonEncode({'fcm_token': fcmToken}),
        )
        .timeout(_timeout);

    if (response.statusCode == 200) return;

    final body = _decode(response);
    throw AlertException(
        body['detail'] as String? ?? 'Failed to register token');
  }
}
