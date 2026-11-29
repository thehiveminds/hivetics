import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/models/connection.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/hosting/status_normalizer.dart';
import 'package:hivehub/providers/hosting/vercel_provider.dart';

void main() {
    test('Vercel parses documented totals and timeline without guessing cache', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final requests = <Uri>[];
      server.listen((request) async {
        requests.add(request.uri);
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({
          'version': 1,
          'data': request.uri.path.endsWith('/count')
              ? {'pageviews': 1250, 'visitors': 980}
              : [
                  {'timestamp': '2024-10-02T00:00:00Z', 'pageviews': 245, 'visitors': 201},
                  {'timestamp': '2024-10-01T00:00:00Z', 'pageviews': 220, 'visitors': 180},
                ],
        }));
        await request.response.close();
      });
      final result = await VercelProvider(baseUrl: 'http://127.0.0.1:${server.port}').getProjectAnalytics(
        const Connection(id: 'c', displayName: 'Vercel', service: HostRef(ProviderId.vercel), accountId: 'team_1'),
        'token', 'project',
      );
      final report = result.valueOrThrow;
      expect(report.totalPageViews, 1250);
      expect(report.totalVisitors, 980);
      expect(report.pageViewsTimeseries.map((point) => point.value), [220, 245]);
      expect(report.cache, isNull);
      expect(report.totalRequests, isNull);
      expect(requests.map((uri) => uri.queryParameters['teamId']), ['team_1', 'team_1']);
      expect(requests.every((uri) => uri.queryParameters['since'] != null), isTrue);
      expect(requests.singleWhere((uri) => uri.path.endsWith('/aggregate'))
          .queryParameters['by'], 'day');
    });


  test('Vercel follows project pagination and retains team scope', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final queries = <Map<String, String>>[];
    server.listen((request) async {
      queries.add(request.uri.queryParameters);
      final second = request.uri.queryParameters['until'] == '123';
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'projects': [{'id': second ? 'p2' : 'p1', 'name': 'project'}],
        'pagination': {'next': second ? null : 123},
      }));
      await request.response.close();
    });
    final provider = VercelProvider(baseUrl: 'http://127.0.0.1:${server.port}');
    const connection = Connection(id: 'c', service: HostRef(ProviderId.vercel),
      displayName: 'Team', accountId: 'team_1');
    final result = await provider.listProjects(connection, 'test');
    expect(result.valueOrThrow.map((project) => project.id), ['p1', 'p2']);
    expect(queries.every((query) => query['teamId'] == 'team_1'), isTrue);
  });
  group('VercelProvider Domain Extraction & Mapping', () {
    test('Timestamp parser handles ms epoch and null', () {
      final dt = parseVercelTimestamp(1771863211279);
      expect(dt, isNotNull);
      expect(dt!.millisecondsSinceEpoch, equals(1771863211279));

      expect(parseVercelTimestamp(null), isNull);
      expect(parseVercelTimestamp('invalid'), isNull);
    });

    test('normalizeUrl prepends https:// if scheme is missing', () {
      expect(normalizeUrl('app.vercel.app'), equals('https://app.vercel.app'));
      expect(
        normalizeUrl('https://app.vercel.app'),
        equals('https://app.vercel.app'),
      );
      expect(
        normalizeUrl('http://app.vercel.app'),
        equals('http://app.vercel.app'),
      );
      expect(normalizeUrl(null), isNull);
      expect(normalizeUrl(''), isNull);
    });

    test('Provider ID and name', () {
      final provider = VercelProvider();
      expect(provider.id, equals(ProviderId.vercel));
      expect(provider.displayName, equals('Vercel'));
    });

    test('Connection model with teamId vs personal account', () {
      const teamConn = Connection(
        id: 'conn-1',
        service: HostRef(ProviderId.vercel),
        displayName: 'My Team',
        accountId: 'team_12345',
      );
      expect(teamConn.accountId?.startsWith('team_'), isTrue);

      const personalConn = Connection(
        id: 'conn-2',
        service: HostRef(ProviderId.vercel),
        displayName: 'Personal',
        accountId: 'personal',
      );
      expect(personalConn.accountId?.startsWith('team_'), isFalse);
    });
  });
}
