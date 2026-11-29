import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/core/network/api_exception.dart';
import 'package:hivehub/models/credential.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/analytics/traffic_analytics_provider.dart';

void main() {
  test('analytics providers authenticate and parse documented API responses', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final requests = <(Uri, String, Object?)>[];
    server.listen((request) async {
      final text = await utf8.decoder.bind(request).join();
      requests.add((request.uri, request.method, text.isEmpty ? null : jsonDecode(text)));
      request.response.headers.contentType = ContentType.json;
      if (request.headers.value('authorization') != 'Bearer example') {
        request.response.statusCode = HttpStatus.unauthorized;
      } else {
        request.response.write(jsonEncode(switch (request.uri.path) {
          '/properties/123:runReport' => {
            'metricHeaders': [
              {'name': 'sessions'}, {'name': 'activeUsers'}, {'name': 'screenPageViews'},
            ],
            'rows': [{'metricValues': [{'value': '8'}, {'value': '7'}, {'value': '12'}]}],
          },
          '/project-live-insights' => [{
            'metricName': 'Traffic',
            'information': [{'totalSessionCount': '9554', 'totalBotSessionCount': '8369'}],
          }],
          '/query' => {'results': [{'metrics': [12, 7, 8], 'dimensions': []}]},
          _ => {'pageviews': 12, 'visitors': 7, 'visits': 8},
        }));
      }
      await request.response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    const good = BearerCredential(token: 'example');
    final ga4 = TrafficAnalyticsProvider(AnalyticsProviderId.ga4, baseUrl: base);
    final clarity = TrafficAnalyticsProvider(AnalyticsProviderId.clarity, baseUrl: base);
    final plausible = TrafficAnalyticsProvider(AnalyticsProviderId.plausible, baseUrl: base);
    final umami = TrafficAnalyticsProvider(AnalyticsProviderId.umami, baseUrl: base);
    const website = '12345678-abcd-4321-abcd-1234567890ab';

    expect((await ga4.getSummary(good, '123')).valueOrThrow.metrics['Views'], 12);
    expect((await clarity.getSummary(good, null)).valueOrThrow.metrics['Sessions'], 9554);
    expect((await plausible.getSummary(good, 'dummy.site')).valueOrThrow.metrics['Visitors'], 7);
    expect((await umami.getSummary(good, website)).valueOrThrow.metrics['Visits'], 8);
    expect((await plausible.validate(good, target: 'dummy.site')).valueOrThrow.accountId, 'dummy.site');
    expect((await ga4.validate(const BearerCredential(token: 'invalid'), target: '123'))
        .errorOrNull, isA<UnauthorizedException>());
    expect(requests[0].$2, 'POST');
    expect(requests[1].$1.queryParameters['numOfDays'], '1');
    expect((requests[2].$3 as Map)['site_id'], 'dummy.site');
    expect(requests[3].$1.path, '/websites/$website/stats');
    expect(int.parse(requests[3].$1.queryParameters['endAt']!),
        greaterThan(int.parse(requests[3].$1.queryParameters['startAt']!)));
  });
}
