class AssetImpact {
  final String symbol;
  final String impact;
  final int severity;
  final String reason;

  const AssetImpact({
    required this.symbol,
    required this.impact,
    required this.severity,
    required this.reason,
  });

  factory AssetImpact.fromJson(Map<String, dynamic> json) => AssetImpact(
        symbol: json['symbol'] as String,
        impact: json['impact'] as String,
        severity: json['severity'] as int,
        reason: json['reason'] as String? ?? '',
      );
}

/// One outlet's report of a story, the story's own article first.
class ArticleSource {
  final String title;
  final String url;
  final String? source;
  final String? publishedAt;

  const ArticleSource({
    required this.title,
    required this.url,
    this.source,
    this.publishedAt,
  });

  factory ArticleSource.fromJson(Map<String, dynamic> json) => ArticleSource(
        title: json['title'] as String,
        url: json['url'] as String,
        source: json['source'] as String?,
        publishedAt: json['published_at'] as String?,
      );
}

/// A feed the backend reads news from, shown on the sources screen.
class NewsSource {
  final String outlet;
  final String section;

  const NewsSource({required this.outlet, required this.section});

  factory NewsSource.fromJson(Map<String, dynamic> json) => NewsSource(
        outlet: json['outlet'] as String,
        section: json['section'] as String,
      );
}

class FeedArticle {
  final String id;
  final String title;
  final String url;
  final String? source;
  final String? summary;
  final String? sentimentLabel;
  final int? severity;
  final List<String> relatedCategories;
  final List<String> relatedAssets;
  final List<AssetImpact> assetImpacts;
  final String? publishedAt;

  /// Key of the AI provider that produced the shown analysis, e.g. "gemini".
  final String? analyzedBy;

  /// Human readable name of that provider, e.g. "Gemini".
  final String? analyzedByName;

  /// True when the user's chosen provider had no analysis and another was used.
  final bool isFallback;
  final bool read;

  /// Every outlet that reported this story; one entry when only one did.
  final List<ArticleSource> sources;

  /// "package" for the shared news, "manual" for the user's own sources.
  final String mode;

  /// Every model of the user failed on this story, so it has no analysis.
  final bool analysisFailed;

  /// The user's followed topics that brought the story to their feed.
  final List<String> matchedTopics;

  const FeedArticle({
    required this.id,
    required this.title,
    required this.url,
    this.source,
    this.summary,
    this.sentimentLabel,
    this.severity,
    required this.relatedCategories,
    required this.relatedAssets,
    required this.assetImpacts,
    this.publishedAt,
    this.analyzedBy,
    this.analyzedByName,
    this.isFallback = false,
    required this.read,
    this.sources = const [],
    this.mode = 'package',
    this.analysisFailed = false,
    this.matchedTopics = const [],
  });

  bool get isManual => mode == 'manual';

  FeedArticle copyWith({bool? read}) => FeedArticle(
        id: id,
        title: title,
        url: url,
        source: source,
        summary: summary,
        sentimentLabel: sentimentLabel,
        severity: severity,
        relatedCategories: relatedCategories,
        relatedAssets: relatedAssets,
        assetImpacts: assetImpacts,
        publishedAt: publishedAt,
        analyzedBy: analyzedBy,
        analyzedByName: analyzedByName,
        isFallback: isFallback,
        read: read ?? this.read,
        sources: sources,
        mode: mode,
        analysisFailed: analysisFailed,
        matchedTopics: matchedTopics,
      );

  factory FeedArticle.fromJson(Map<String, dynamic> json) {
    List<String> toStringList(dynamic v) {
      if (v == null) return [];
      return (v as List<dynamic>).map((e) => e.toString()).toList();
    }

    List<AssetImpact> toImpacts(dynamic v) {
      if (v == null) return [];
      return (v as List<dynamic>)
          .map((e) => AssetImpact.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    return FeedArticle(
      id: json['id'] as String,
      title: json['title'] as String,
      url: json['url'] as String,
      source: json['source'] as String?,
      summary: json['summary'] as String?,
      sentimentLabel: json['sentiment_label'] as String?,
      severity: json['severity'] as int?,
      relatedCategories: toStringList(json['related_categories']),
      relatedAssets: toStringList(json['related_assets']),
      assetImpacts: toImpacts(json['asset_impacts']),
      publishedAt: json['published_at'] as String?,
      analyzedBy: json['analyzed_by'] as String?,
      analyzedByName: json['analyzed_by_name'] as String?,
      isFallback: json['is_fallback'] as bool? ?? false,
      read: json['read'] as bool? ?? false,
      sources: (json['sources'] as List<dynamic>? ?? [])
          .map((e) => ArticleSource.fromJson(e as Map<String, dynamic>))
          .toList(),
      mode: json['mode'] as String? ?? 'package',
      analysisFailed: json['analysis_failed'] as bool? ?? false,
      matchedTopics: toStringList(json['matched_topics']),
    );
  }
}

class FeedCategory {
  final String name;
  final bool followed;

  const FeedCategory({required this.name, required this.followed});

  factory FeedCategory.fromJson(Map<String, dynamic> json) => FeedCategory(
        name: json['name'] as String,
        followed: json['followed'] as bool? ?? false,
      );
}

class FeedResponse {
  final List<FeedArticle> articles;
  final int total;
  final int offset;
  final int limit;

  /// Everything the user follows, then the other categories in the feed. Only the first page has it.
  final List<FeedCategory>? categories;

  /// Unread stories in the whole view, not just this page. Only the first page has it.
  final int? unread;

  const FeedResponse({
    required this.articles,
    required this.total,
    required this.offset,
    required this.limit,
    this.categories,
    this.unread,
  });

  factory FeedResponse.fromJson(Map<String, dynamic> json) => FeedResponse(
        articles: (json['articles'] as List<dynamic>)
            .map((e) => FeedArticle.fromJson(e as Map<String, dynamic>))
            .toList(),
        total: json['total'] as int,
        offset: json['offset'] as int,
        limit: json['limit'] as int,
        categories: (json['categories'] as List<dynamic>?)
            ?.map((e) => FeedCategory.fromJson(e as Map<String, dynamic>))
            .toList(),
        unread: json['unread'] as int?,
      );
}

/// One model's analysis of a story, for comparing models on the same article.
class ArticleAnalysis {
  final String provider;
  final String providerName;
  final String? summary;
  final String? sentimentLabel;
  final int? severity;
  final List<AssetImpact> assetImpacts;

  const ArticleAnalysis({
    required this.provider,
    required this.providerName,
    this.summary,
    this.sentimentLabel,
    this.severity,
    this.assetImpacts = const [],
  });

  factory ArticleAnalysis.fromJson(Map<String, dynamic> json) => ArticleAnalysis(
        provider: json['provider'] as String,
        providerName: json['provider_name'] as String,
        summary: json['summary'] as String?,
        sentimentLabel: json['sentiment_label'] as String?,
        severity: json['severity'] as int?,
        assetImpacts: (json['asset_impacts'] as List<dynamic>? ?? [])
            .map((e) => AssetImpact.fromJson(e as Map<String, dynamic>))
            .toList(),
      );
}
