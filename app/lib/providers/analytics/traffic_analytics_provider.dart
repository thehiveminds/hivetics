import 'package:dio/dio.dart';

import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/rate_limiter.dart';
import '../../core/network/retry_interceptor.dart';
import '../../core/result.dart';
import '../../models/credential.dart';
import '../../models/service_ref.dart';
import '../hosting/hosting_provider.dart' show ValidatedAccount;
import 'analytics_provider.dart';

class TrafficSummary {
  const TrafficSummary(this.period, this.metrics);

  final String period;
  final Map<String, int> metrics;
}

class TrafficAnalyticsProvider implements AnalyticsProvider {
  const TrafficAnalyticsProvider(this.id, {String? baseUrl}) : _baseUrl = baseUrl;

  @override
  final AnalyticsProviderId id;
  final String? _baseUrl;

  @override
  String get displayName => id.displayName;

  String? get targetLabel => switch (id) {
    AnalyticsProviderId.ga4 => 'GA4 property ID',
    AnalyticsProviderId.plausible => 'Plausible site ID',
    AnalyticsProviderId.umami => 'Umami Cloud website ID',
    _ => null,
  };

  @override
  Future<Result<ValidatedAccount>> validate(
    Credential credential, {
    String? target,
  }) async => (await getSummary(credential, target)).map(
    (_) => ValidatedAccount(
      accountId: target?.trim() ?? id.name,
      displayName: displayName,
    ),
  );

  Future<Result<TrafficSummary>> getSummary(
    Credential credential,
    String? target,
  ) async {
    final input = target?.trim() ?? '';
    final label = targetLabel;
    if (label != null && input.isEmpty) {
      return Err(UnknownException('Enter the $label'));
    }
    final token = switch (credential) {
      BearerCredential(:final token) => token.trim(),
      OAuthCredential(:final accessToken) => accessToken.trim(),
      KeyPairCredential() => '',
    };
    if (token.isEmpty) return const Err(UnauthorizedException());
    final property = input.replaceFirst('properties/', '');
    if (id == AnalyticsProviderId.ga4 && !RegExp(r'^\d+$').hasMatch(property)) {
      return const Err(UnknownException('Enter a numeric GA4 property ID'));
    }
    if (id == AnalyticsProviderId.umami &&
        !RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
          caseSensitive: false).hasMatch(input)) {
      return const Err(UnknownException('Enter an Umami website UUID'));
    }
    final baseUrl = _baseUrl ?? switch (id) {
      AnalyticsProviderId.ga4 => 'https://analyticsdata.googleapis.com/v1beta',
      AnalyticsProviderId.clarity => 'https://www.clarity.ms/export-data/api/v1',
      AnalyticsProviderId.plausible => 'https://plausible.io/api/v2',
      AnalyticsProviderId.umami => 'https://api.umami.is/v1',
      AnalyticsProviderId.gsc => throw StateError('Use GscProvider'),
    };
    final dio = buildClient(
      baseUrl: baseUrl,
      credential: credential,
      extraHeaders: {'Accept': 'application/json', 'Authorization':
        token.startsWith('Bearer ') ? token : 'Bearer $token'},
      rateLimit: ProviderRateLimit.analytics,
      retry: id != AnalyticsProviderId.clarity,
    );
    try {
      final summary = switch (id) {
        AnalyticsProviderId.ga4 => await _ga4(dio, property),
        AnalyticsProviderId.clarity => await _clarity(dio),
        AnalyticsProviderId.plausible => await _plausible(dio, input),
        AnalyticsProviderId.umami => await _umami(dio, input),
        AnalyticsProviderId.gsc => throw StateError('Use GscProvider'),
      };
      return Ok(summary);
    } on DioException catch (error) {
      return Err(dioExceptionToApiException(error));
    } catch (_) {
      return Err(UnknownException('Invalid $displayName analytics response'));
    } finally {
      dio.close();
    }
  }

  Future<TrafficSummary> _ga4(Dio dio, String property) async {
    const metrics = {
      'screenPageViews': 'Views',
      'activeUsers': 'Active users',
      'sessions': 'Sessions',
    };
    final response = await dio.post<Map<String, dynamic>>(
      '/properties/$property:runReport',
      data: {
        'dateRanges': [{'startDate': '7daysAgo', 'endDate': 'yesterday'}],
        'metrics': [for (final name in metrics.keys) {'name': name}],
      },
    );
    final data = response.data!;
    final rows = data['rows'] as List? ?? [];
    if (rows.isEmpty) {
      if (data['metricHeaders'] is! List) throw const FormatException();
      return const TrafficSummary('Last 7 complete days', {});
    }
    final values = (rows.single as Map)['metricValues'] as List;
    final headers = data['metricHeaders'] as List;
    return TrafficSummary('Last 7 complete days', {
      for (var i = 0; i < headers.length; i++)
        metrics[(headers[i] as Map)['name']]!: _integer((values[i] as Map)['value']),
    });
  }

  Future<TrafficSummary> _clarity(Dio dio) async {
    final response = await dio.get<List<dynamic>>(
      '/project-live-insights',
      queryParameters: {'numOfDays': 1},
    );
    final traffic = response.data!.cast<Map<String, dynamic>>().where(
      (entry) => entry['metricName'] == 'Traffic',
    ).firstOrNull;
    final rows = traffic?['information'] as List? ?? [];
    if (rows.isEmpty) return const TrafficSummary('Last 24 hours', {});
    final row = rows.single as Map;
    return TrafficSummary('Last 24 hours', {
      'Sessions': _integer(row['totalSessionCount']),
      'Bot sessions': _integer(row['totalBotSessionCount']),
    });
  }

  Future<TrafficSummary> _plausible(Dio dio, String site) async {
    final response = await dio.post<Map<String, dynamic>>('/query', data: {
      'site_id': site,
      'metrics': ['pageviews', 'visitors', 'visits'],
      'date_range': '7d',
    });
    final rows = response.data!['results'] as List;
    if (rows.isEmpty) return const TrafficSummary('Last 7 days', {});
    final values = (rows.single as Map)['metrics'] as List;
    return TrafficSummary('Last 7 days', {
      'Page views': _integer(values[0]),
      'Visitors': _integer(values[1]),
      'Visits': _integer(values[2]),
    });
  }

  Future<TrafficSummary> _umami(Dio dio, String site) async {
    final now = DateTime.now().toUtc();
    final response = await dio.get<Map<String, dynamic>>(
      '/websites/$site/stats',
      queryParameters: {
        'startAt': now.subtract(const Duration(days: 7)).millisecondsSinceEpoch,
        'endAt': now.millisecondsSinceEpoch,
      },
    );
    final data = response.data!;
    return TrafficSummary('Last 7 days', {
      'Page views': _integer(data['pageviews']),
      'Visitors': _integer(data['visitors']),
      'Visits': _integer(data['visits']),
    });
  }

  int _integer(Object? value) => switch (value) {
    int() => value,
    String() => int.parse(value),
    {'value': final int current} => current,
    _ => throw const FormatException('Expected an integer metric'),
  };
}
