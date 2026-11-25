class AlertItem {
  final String id;
  final String userId;
  final String? articleId;
  final String? assetSymbol;
  final String alertType;
  final int? severity;
  final String? message;
  final bool notificationSent;
  final bool isRead;

  /// Key of the AI provider whose analysis raised this alert (impact alerts only).
  final String? aiProvider;
  final String createdAt;

  const AlertItem({
    required this.id,
    required this.userId,
    this.articleId,
    this.assetSymbol,
    required this.alertType,
    this.severity,
    this.message,
    required this.notificationSent,
    this.isRead = false,
    this.aiProvider,
    required this.createdAt,
  });

  /// Display label for [aiProvider], mirroring the backend's names.
  String? get aiProviderName {
    switch (aiProvider) {
      case null:
        return null;
      case 'openai':
        return 'GPT';
      case 'gemini':
        return 'Gemini';
      case 'grok':
        return 'Grok';
      case 'claude':
        return 'Claude';
      default:
        return aiProvider;
    }
  }

  factory AlertItem.fromJson(Map<String, dynamic> json) => AlertItem(
        id: json['id'] as String,
        userId: json['user_id'] as String,
        articleId: json['article_id'] as String?,
        assetSymbol: json['asset_symbol'] as String?,
        alertType: json['alert_type'] as String,
        severity: json['severity'] as int?,
        message: json['message'] as String?,
        notificationSent: json['notification_sent'] as bool? ?? false,
        isRead: json['is_read'] as bool? ?? false,
        aiProvider: json['ai_provider'] as String?,
        createdAt: json['created_at'] as String,
      );
}

class AlertsResponse {
  final List<AlertItem> alerts;
  final int total;
  final int offset;
  final int limit;

  const AlertsResponse({
    required this.alerts,
    required this.total,
    required this.offset,
    required this.limit,
  });

  factory AlertsResponse.fromJson(Map<String, dynamic> json) => AlertsResponse(
        alerts: (json['alerts'] as List<dynamic>)
            .map((e) => AlertItem.fromJson(e as Map<String, dynamic>))
            .toList(),
        total: json['total'] as int,
        offset: json['offset'] as int,
        limit: json['limit'] as int,
      );
}

/// Volatility alert choice for one portfolio or watchlist asset. Assets
/// without a stored choice use the default threshold ([isAutomatic]).
class AlertSetting {
  final String assetSymbol;

  /// 'auto', 'percent' or 'off'.
  final String mode;
  final double? thresholdPct;

  const AlertSetting({
    required this.assetSymbol,
    required this.mode,
    this.thresholdPct,
  });

  const AlertSetting.automatic(this.assetSymbol)
      : mode = 'auto',
        thresholdPct = null;

  bool get isAutomatic => mode == 'auto';

  /// [thresholdPct] without trailing zeros, e.g. "5" or "2.5".
  String? get thresholdText =>
      thresholdPct?.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

  String get label {
    switch (mode) {
      case 'percent':
        return '±$thresholdText%';
      case 'off':
        return 'Off';
      default:
        return 'Automatic';
    }
  }

  factory AlertSetting.fromJson(Map<String, dynamic> json) => AlertSetting(
        assetSymbol: json['asset_symbol'] as String,
        mode: json['mode'] as String,
        thresholdPct: (json['threshold_pct'] as num?)?.toDouble(),
      );
}

/// An asset's usual daily move and the move that raises an automatic price
/// alert now, in percent. Both are null without enough price history.
class UsualMove {
  final double? usualMovePct;
  final double? thresholdPct;

  const UsualMove({this.usualMovePct, this.thresholdPct});

  factory UsualMove.fromJson(Map<String, dynamic> json) => UsualMove(
        usualMovePct: (json['usual_move_pct'] as num?)?.toDouble(),
        thresholdPct: (json['threshold_pct'] as num?)?.toDouble(),
      );
}
