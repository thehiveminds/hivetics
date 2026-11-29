import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/models/credential.dart';
import 'package:hivehub/models/gsc_models.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/analytics/gsc_provider.dart';
import 'package:hivehub/providers/provider_registry.dart';

void main() {
  test('matches only verified Search Console properties for the actual host', () {
    const prefix = GscSite(siteUrl: 'https://www.example.com/', permissionLevel: 'siteOwner');
    const domain = GscSite(siteUrl: 'sc-domain:example.com', permissionLevel: 'siteFullUser');
    const unrelated = GscSite(siteUrl: 'https://example.org/', permissionLevel: 'siteOwner');
    const unverified = GscSite(siteUrl: 'sc-domain:www.example.com', permissionLevel: 'siteUnverifiedUser');
    const subpath = GscSite(siteUrl: 'https://www.example.com/blog/', permissionLevel: 'siteOwner');
    expect(matchGscProperty([unrelated, unverified, prefix], ['www.example.com']), prefix);
    expect(matchGscProperty([domain, prefix, unverified], ['www.example.com']), domain);
    expect(matchGscProperty([domain], ['anotherexample.com']), isNull);
    expect(matchGscProperty([subpath], ['www.example.com']), isNull);
  });

  group('Google Search Console Models', () {
    test('GscSite deserializes correctly', () {
      final json = {
        'siteUrl': 'sc-domain:thehiveminds.in',
        'permissionLevel': 'siteOwner',
      };
      final site = GscSite.fromJson(json);
      expect(site.siteUrl, equals('sc-domain:thehiveminds.in'));
      expect(site.permissionLevel, equals('siteOwner'));
      expect(site.isOwner, isTrue);
    });

    test('GscPerformanceRow deserializes keys and metrics', () {
      final json = {
        'keys': ['the hive minds', 'https://thehiveminds.in/blog'],
        'clicks': 42,
        'impressions': 1200,
        'ctr': 0.035,
        'position': 8.4,
      };
      final row = GscPerformanceRow.fromJson(json);
      expect(row.clicks, equals(42));
      expect(row.impressions, equals(1200));
      expect(row.ctr, closeTo(0.035, 0.0001));
      expect(row.position, equals(8.4));
      expect(row.query, equals('the hive minds'));
      expect(row.page, equals('https://thehiveminds.in/blog'));
    });

    test('GscPerformanceReport computes totals, averages and breakdowns', () {
      final rows = [
        const GscPerformanceRow(
          clicks: 100,
          impressions: 2000,
          ctr: 0.05,
          position: 5.0,
          query: 'hive hub',
          page: 'https://thehiveminds.in/',
          country: 'usa',
          device: 'mobile',
        ),
        const GscPerformanceRow(
          clicks: 50,
          impressions: 1000,
          ctr: 0.05,
          position: 15.0,
          query: 'hivetics flutter',
          page: 'https://thehiveminds.in/docs',
          country: 'ind',
          device: 'desktop',
        ),
      ];

      final report = GscPerformanceReport(
        siteUrl: 'sc-domain:thehiveminds.in',
        startDate: DateTime(2026, 1, 1),
        endDate: DateTime(2026, 1, 28),
        searchType: GscSearchType.web,
        aggregationType: GscAggregationType.auto,
        rows: rows,
      );

      expect(report.totalClicks, equals(150));
      expect(report.totalImpressions, equals(3000));
      expect(report.averageCtr, closeTo(0.05, 0.001));
      expect(report.averagePosition, equals(10.0));
      expect(report.topQueries.length, equals(2));
      expect(report.topQueries.first.query, equals('hive hub'));
      expect(report.topPages.length, equals(2));
      expect(report.topCountries.length, equals(2));
      expect(report.topDevices.length, equals(2));
    });

    test('GscSitemap parses index status and error state', () {
      final json = {
        'path': 'https://thehiveminds.in/sitemap.xml',
        'type': 'sitemap',
        'lastSubmitted': '2026-08-15T12:00:00Z',
        'lastDownloaded': '2026-08-16T14:30:00Z',
        'isPending': false,
        'isSitemapsIndex': false,
        'errors': 0,
        'warnings': 0,
      };

      final sitemap = GscSitemap.fromJson(json);
      expect(sitemap.path, equals('https://thehiveminds.in/sitemap.xml'));
      expect(sitemap.type, equals('sitemap'));
      expect(sitemap.lastDownloaded, isNotNull);
      expect(sitemap.lastDownloaded?.day, equals(16));
      expect(sitemap.hasErrors, isFalse);
      expect(sitemap.isPending, isFalse);
    });

    test('GscInspectionResult parses indexing verdict and coverage', () {
      final json = {
        'inspectionResult': {
          'inspectionResultLink': 'https://search.google.com/search-console/inspect?resource_id=123',
          'indexStatusResult': {
            'verdict': 'PASS',
            'coverageState': 'Submitted and indexed',
            'crawledAs': 'MOBILE',
            'pageFetchState': 'SUCCESSFUL',
            'robotsTxtState': 'ALLOWED',
            'lastCrawlTime': '2026-09-01T10:00:00Z',
            'googleCanonical': 'https://thehiveminds.in/about',
            'userCanonical': 'https://thehiveminds.in/about',
            'referringUrls': ['https://thehiveminds.in/'],
            'sitemap': ['https://thehiveminds.in/sitemap.xml'],
          },
          'mobileUsabilityResult': {
            'verdict': 'PASS',
          },
          'richResultsResult': {
            'verdict': 'PASS',
            'detectedItems': [
              {
                'richResultType': 'Breadcrumbs',
                'items': [],
              },
              {
                'richResultType': 'Article',
                'items': [],
              },
            ],
          },
        },
      };

      final result = GscInspectionResult.fromJson(
        'https://thehiveminds.in/about',
        json,
      );
      expect(result.inspectionUrl, equals('https://thehiveminds.in/about'));
      expect(result.verdict, equals('PASS'));
      expect(result.coverageState, equals('Submitted and indexed'));
      expect(result.crawledAs, equals('MOBILE'));
      expect(result.mobileUsabilityVerdict, equals('PASS'));
      expect(result.googleCanonical, equals('https://thehiveminds.in/about'));
      expect(result.userCanonical, equals('https://thehiveminds.in/about'));
      expect(result.sitemaps.length, equals(1));
      expect(result.sitemaps.first, equals('https://thehiveminds.in/sitemap.xml'));
      expect(result.richResultsTypes, contains('Breadcrumbs'));
      expect(result.richResultsTypes, contains('Article'));
      expect(result.inspectionResultLink, contains('inspect?resource_id=123'));
    });

    test('GscSearchType and GscAggregationType match full RFC specification', () {
      expect(GscSearchType.googleNews.id, equals('googleNews'));
      expect(GscAggregationType.byNewsShowcasePanel.id, equals('byNewsShowcasePanel'));
    });
  });

  group('Analytics Provider Registry & GscProvider', () {
    test('API failures never return fabricated Search Console results', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        request.response.statusCode = HttpStatus.unauthorized;
        await request.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      final provider = GscProvider(baseUrl: base, inspectBaseUrl: base);
      const credential = BearerCredential(token: 'demo-invalid');
      expect((await provider.validate(credential)).isOk, isFalse);
      expect((await provider.queryPerformance(credential, 'sc-domain:example.com')).isOk, isFalse);
      expect((await provider.listSitemaps(credential, 'sc-domain:example.com')).isOk, isFalse);
      expect((await provider.inspectUrl(credential, 'https://example.com/', 'sc-domain:example.com')).isOk, isFalse);
    });
    test('Registry resolves GscProvider for gsc provider id', () {
      final provider = analyticsProviderFor(AnalyticsProviderId.gsc);
      expect(provider, isA<GscProvider>());
      expect(provider.id, equals(AnalyticsProviderId.gsc));
      expect(allAnalyticsProviders.length, equals(5));
    });

    test('AnalyticsRef identity and kind', () {
      const ref = AnalyticsRef(AnalyticsProviderId.gsc);
      expect(ref.id, equals('gsc'));
      expect(ref.displayName, equals('Google Search Console'));
      expect(ref.analytics, equals(AnalyticsProviderId.gsc));
    });
  });
}
