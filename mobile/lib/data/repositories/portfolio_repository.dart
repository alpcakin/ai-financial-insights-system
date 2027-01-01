import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/portfolio_models.dart';
import '../../core/constants.dart';

class PortfolioException implements Exception {
  final String message;
  const PortfolioException(this.message);
}

class PortfolioRepository {
  static const _timeout = Duration(seconds: 15);

  Map<String, String> _headers(String token) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      };

  Map<String, dynamic> _decode(http.Response r) {
    try {
      return jsonDecode(r.body) as Map<String, dynamic>;
    } on FormatException {
      throw const PortfolioException('Server error. Please try again.');
    }
  }

  Future<PortfolioResponse> getPortfolio(String token) async {
    final response = await http
        .get(
          Uri.parse('${AppConstants.baseUrl}/portfolio'),
          headers: _headers(token),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) {
      return PortfolioResponse.fromJson(body);
    }

    throw PortfolioException(body['detail'] as String? ?? 'Failed to load portfolio');
  }

  /// The portfolio's value at each daily close of the last [days] days, oldest first.
  Future<List<PortfolioPoint>> getHistory(String token, {int days = 30}) async {
    final response = await http
        .get(
          Uri.parse('${AppConstants.baseUrl}/portfolio/history').replace(queryParameters: {'days': '$days'}),
          headers: _headers(token),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) {
      return (body['points'] as List<dynamic>)
          .map((p) => PortfolioPoint.fromJson(p as Map<String, dynamic>))
          .toList();
    }

    throw PortfolioException(body['detail'] as String? ?? 'Failed to load the portfolio history');
  }

  /// A price in another [currency] needs its [purchaseDate]: the server stores it
  /// in dollars at the rate of that day.
  Future<PortfolioAsset> addAsset(
    String token, {
    required String symbol,
    required double quantity,
    required double purchasePrice,
    String currency = 'USD',
    DateTime? purchaseDate,
  }) async {
    final response = await http
        .post(
          Uri.parse('${AppConstants.baseUrl}/portfolio'),
          headers: _headers(token),
          body: jsonEncode({
            'asset_symbol': symbol,
            'quantity': quantity,
            'purchase_price': purchasePrice,
            'currency': currency,
            if (purchaseDate != null) 'purchase_date': purchaseDate.toIso8601String().substring(0, 10),
          }),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 201) {
      return PortfolioAsset.fromJson(body);
    }

    throw PortfolioException(body['detail'] as String? ?? 'Failed to add asset');
  }

  Future<PortfolioAsset> updateAsset(
    String token, {
    required String id,
    required double quantity,
    required double purchasePrice,
  }) async {
    final response = await http
        .put(
          Uri.parse('${AppConstants.baseUrl}/portfolio/$id'),
          headers: _headers(token),
          body: jsonEncode({
            'quantity': quantity,
            'purchase_price': purchasePrice,
          }),
        )
        .timeout(_timeout);

    final body = _decode(response);

    if (response.statusCode == 200) {
      return PortfolioAsset.fromJson(body);
    }

    throw PortfolioException(body['detail'] as String? ?? 'Failed to update asset');
  }

  Future<void> deleteAsset(String token, {required String id}) async {
    final response = await http
        .delete(
          Uri.parse('${AppConstants.baseUrl}/portfolio/$id'),
          headers: _headers(token),
        )
        .timeout(_timeout);

    if (response.statusCode == 204) return;

    final body = _decode(response);
    throw PortfolioException(body['detail'] as String? ?? 'Failed to delete asset');
  }
}
