import 'package:dio/dio.dart';
import 'package:intl/intl.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_exception.dart';
import '../../core/network/rate_limiter.dart';
import '../../core/network/retry_interceptor.dart';
import '../../core/result.dart';
import '../../models/credential.dart';
import '../../models/gsc_models.dart';
import '../../models/project_analytics.dart';
import '../../models/service_ref.dart';
import '../hosting/hosting_provider.dart' show ValidatedAccount;
import 'analytics_provider.dart';

class GscProvider implements AnalyticsProvider {
  GscProvider({String? baseUrl, String? inspectBaseUrl})
      : _baseUrl = baseUrl ?? 'https://www.googleapis.com/webmasters/v3',
        _inspectBaseUrl =
            inspectBaseUrl ?? 'https://searchconsole.googleapis.com/v1';

  final String _baseUrl;
  final String _inspectBaseUrl;

  @override
  AnalyticsProviderId get id => AnalyticsProviderId.gsc;

  @override
  String get displayName => 'Google Search Console';

  Dio _client(Credential credential, {bool isInspect = false}) {
    return buildClient(
      baseUrl: isInspect ? _inspectBaseUrl : _baseUrl,
      credential: credential,
      rateLimit: ProviderRateLimit.vercel, // 100 req/min
      extraHeaders: const {
        'Accept': 'application/json',
        'Content-Type': 'application/json',
      },
    );
  }

  @override
  Future<Result<ValidatedAccount>> validate(
    Credential credential, {
    String? target,
  }) async => (await listSites(credential)).map(
    (_) => ValidatedAccount(accountId: 'gsc_account', displayName: displayName),
  );

  Future<Result<List<GscSite>>> listSites(Credential credential) async {
    final dio = _client(credential);
    try {
      final res = await dio.get<Map<String, dynamic>>('/sites');
      final rawList = (res.data!['siteEntry'] as List?) ?? [];
      final sites = rawList
          .map((raw) => GscSite.fromJson(raw as Map<String, dynamic>))
          .where((site) => site.isVerified && site.siteUrl.isNotEmpty)
          .toList();
      return Ok(sites);
    } on DioException catch (e) {
      return Err(dioExceptionToApiException(e));
    } catch (e) {
      return Err(UnknownException.fromError(e));
    } finally {
      dio.close();
    }
  }

  Future<Result<GscPerformanceReport>> queryPerformance(
    Credential credential,
    String siteUrl, {
    DateTime? startDate,
    DateTime? endDate,
    GscSearchType searchType = GscSearchType.web,
    GscAggregationType aggregationType = GscAggregationType.auto,
  }) async {
    final dio = _client(credential);
    final encodedSite = Uri.encodeComponent(siteUrl);

    final end = endDate ?? DateTime.now().subtract(const Duration(days: 2));
    final start = startDate ?? end.subtract(const Duration(days: 27));
    final dateFormat = DateFormat('yyyy-MM-dd');

    try {
      // 1. Fetch Date Timeseries
      final dateRes = await dio.post<Map<String, dynamic>>(
        '/sites/$encodedSite/searchAnalytics/query',
        data: {
          'startDate': dateFormat.format(start),
          'endDate': dateFormat.format(end),
          'dimensions': ['date'],
          'type': searchType.id,
          'aggregationType': aggregationType.id,
          'dataState': 'all',
          'rowLimit': 100,
        },
      );

      final dateRows = (dateRes.data?['rows'] as List?) ?? [];
      final clicksPoints = <TimeSeriesPoint>[];
      final impressionsPoints = <TimeSeriesPoint>[];
      final ctrPoints = <TimeSeriesPoint>[];
      final positionPoints = <TimeSeriesPoint>[];
      int totalClicks = 0;
      int totalImpressions = 0;
      double weightedPosition = 0;

      for (final raw in dateRows) {
        if (raw is Map<String, dynamic>) {
          final row = GscPerformanceRow.fromJson(raw);
          final dt = DateTime.parse(row.primaryKey);
          clicksPoints.add(TimeSeriesPoint(timestamp: dt, value: row.clicks.toDouble()));
          impressionsPoints.add(TimeSeriesPoint(timestamp: dt, value: row.impressions.toDouble()));
          ctrPoints.add(TimeSeriesPoint(timestamp: dt, value: (row.ctr * 100)));
          positionPoints.add(TimeSeriesPoint(timestamp: dt, value: row.position));

          totalClicks += row.clicks;
          totalImpressions += row.impressions;
          weightedPosition += row.position * row.impressions;
        }
      }

      // 2. Fetch Top Queries
      final queryRes = await dio.post<Map<String, dynamic>>(
        '/sites/$encodedSite/searchAnalytics/query',
        data: {
          'startDate': dateFormat.format(start),
          'endDate': dateFormat.format(end),
          'dimensions': ['query'],
          'type': searchType.id,
          'dataState': 'all',
          'rowLimit': 25,
        },
      );
      final queryRows = ((queryRes.data?['rows'] as List?) ?? [])
          .map((r) => GscPerformanceRow.fromJson(r as Map<String, dynamic>))
          .toList();

      // 3. Fetch Top Pages
      final pageRes = await dio.post<Map<String, dynamic>>(
        '/sites/$encodedSite/searchAnalytics/query',
        data: {
          'startDate': dateFormat.format(start),
          'endDate': dateFormat.format(end),
          'dimensions': ['page'],
          'type': searchType.id,
          'dataState': 'all',
          'rowLimit': 25,
        },
      );
      final pageRows = ((pageRes.data?['rows'] as List?) ?? [])
          .map((r) => GscPerformanceRow.fromJson(r as Map<String, dynamic>))
          .toList();

      // 4. Fetch Countries & Devices
      final countryRes = await dio.post<Map<String, dynamic>>(
        '/sites/$encodedSite/searchAnalytics/query',
        data: {
          'startDate': dateFormat.format(start),
          'endDate': dateFormat.format(end),
          'dimensions': ['country'],
          'type': searchType.id,
          'dataState': 'all',
          'rowLimit': 10,
        },
      );
      final countryRows = ((countryRes.data?['rows'] as List?) ?? [])
          .map((r) => GscPerformanceRow.fromJson(r as Map<String, dynamic>))
          .toList();

      final deviceRes = await dio.post<Map<String, dynamic>>(
        '/sites/$encodedSite/searchAnalytics/query',
        data: {
          'startDate': dateFormat.format(start),
          'endDate': dateFormat.format(end),
          'dimensions': ['device'],
          'type': searchType.id,
          'dataState': 'all',
          'rowLimit': 5,
        },
      );
      final deviceRows = ((deviceRes.data?['rows'] as List?) ?? [])
          .map((r) => GscPerformanceRow.fromJson(r as Map<String, dynamic>))
          .toList();

      final avgCtr = totalImpressions > 0 ? (totalClicks / totalImpressions) * 100 : 0.0;
      final avgPos = totalImpressions > 0
          ? weightedPosition / totalImpressions
          : 0.0;

      return Ok(
        GscPerformanceReport(
          siteUrl: siteUrl,
          totalClicks: totalClicks,
          totalImpressions: totalImpressions,
          avgCtr: avgCtr,
          avgPosition: avgPos,
          clicksTimeseries: clicksPoints,
          impressionsTimeseries: impressionsPoints,
          ctrTimeseries: ctrPoints,
          positionTimeseries: positionPoints,
          topQueries: queryRows,
          topPages: pageRows,
          topCountries: countryRows,
          topDevices: deviceRows,
          fetchedAt: DateTime.now().toUtc(),
        ),
      );
    } on DioException catch (e) {
      return Err(dioExceptionToApiException(e));
    } catch (e) {
      return Err(UnknownException.fromError(e));
    }
  }

  Future<Result<List<GscSitemap>>> listSitemaps(
    Credential credential,
    String siteUrl,
  ) async {
    final dio = _client(credential);
    final encodedSite = Uri.encodeComponent(siteUrl);
    try {
      final res = await dio.get<Map<String, dynamic>>('/sites/$encodedSite/sitemaps');
      final rawList = (res.data?['sitemap'] as List?) ?? [];
      final sitemaps = rawList
          .map((raw) => GscSitemap.fromJson(raw as Map<String, dynamic>))
          .toList();
      return Ok(sitemaps);
    } on DioException catch (e) {
      return Err(dioExceptionToApiException(e));
    } catch (e) {
      return Err(UnknownException.fromError(e));
    }
  }

  Future<Result<void>> submitSitemap(
    Credential credential,
    String siteUrl,
    String feedPath,
  ) async {
    final dio = _client(credential);
    final encodedSite = Uri.encodeComponent(siteUrl);
    final encodedFeed = Uri.encodeComponent(feedPath);
    try {
      final res = await dio.put<void>('/sites/$encodedSite/sitemaps/$encodedFeed');
      if (res.statusCode == 200 || res.statusCode == 204) {
        return const Ok(null);
      }
      return Err(apiExceptionFromHttpStatus(res.statusCode ?? 500, body: 'Failed to submit sitemap'));
    } on DioException catch (e) {
      return Err(dioExceptionToApiException(e));
    } catch (e) {
      return Err(UnknownException.fromError(e));
    }
  }

  Future<Result<void>> deleteSitemap(
    Credential credential,
    String siteUrl,
    String feedPath,
  ) async {
    final dio = _client(credential);
    final encodedSite = Uri.encodeComponent(siteUrl);
    final encodedFeed = Uri.encodeComponent(feedPath);
    try {
      final res = await dio.delete<void>('/sites/$encodedSite/sitemaps/$encodedFeed');
      if (res.statusCode == 200 || res.statusCode == 204) {
        return const Ok(null);
      }
      return Err(apiExceptionFromHttpStatus(res.statusCode ?? 500, body: 'Failed to delete sitemap'));
    } on DioException catch (e) {
      return Err(dioExceptionToApiException(e));
    } catch (e) {
      return Err(UnknownException.fromError(e));
    }
  }

  Future<Result<GscInspectionResult>> inspectUrl(
    Credential credential,
    String inspectionUrl,
    String siteUrl, {
    String languageCode = 'en-US',
  }) async {
    final dio = _client(credential, isInspect: true);
    try {
      final res = await dio.post<Map<String, dynamic>>(
        '/urlInspection/index:inspect',
        data: {
          'inspectionUrl': inspectionUrl,
          'siteUrl': siteUrl,
          'languageCode': languageCode,
        },
      );
      return Ok(GscInspectionResult.fromJson(res.data ?? {}, inspectionUrl));
    } on DioException catch (e) {
      return Err(dioExceptionToApiException(e));
    } catch (e) {
      return Err(UnknownException.fromError(e));
    }
  }

}
