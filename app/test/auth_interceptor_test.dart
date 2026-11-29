// Porkbun auth (Phase 2 §2.2/§8): keys must land as plain headers, never in
// a URL or POST body.

import 'dart:async';
import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/core/network/auth_interceptor.dart';
import 'package:hivehub/models/credential.dart';

void main() {
  test('debug logs redact query keys and provider secret headers', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = 401;
      await request.response.close();
    });
    final lines = <String>[];
    await runZoned(() async {
      final dio = Dio()..interceptors.add(RedactingLogInterceptor());
      try {
        await dio.get('http://127.0.0.1:${server.port}/',
          queryParameters: {'key': 'query-secret', 'page': '1'},
          options: Options(headers: {'X-API-Secret': 'header-secret'}));
      } on DioException catch (_) {}
    }, zoneSpecification: ZoneSpecification(print: (_, __, ___, message) => lines.add(message)));
    expect(lines, isNotEmpty);
    expect(lines.join(), isNot(contains('query-secret')));
    expect(lines.join(), isNot(contains('header-secret')));
  });
  test('BearerCredential produces an Authorization header only', () {
    final headers = credentialHeaders(const BearerCredential(token: 'tok_1'));
    expect(headers, {'Authorization': 'Bearer tok_1'});
  });

  test('KeyPairCredential lands both secrets as headers, never a query param', () {
    final headers = credentialHeaders(
      const KeyPairCredential(apiKey: 'key_1', secretKey: 'secret_1'),
    );
    expect(headers, {
      'X-API-Key': 'key_1',
      'X-Secret-API-Key': 'secret_1',
    });
    // Nothing here is shaped like a query string or body field.
    expect(headers.values.every((v) => !v.contains('=') && !v.contains('&')), isTrue);
  });
}
