import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/models/connection.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/hosting/cloudflare_pages_provider.dart';

void main() {
  test('Pages projects include every page', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final page = int.parse(request.uri.queryParameters['page']!);
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode({
        'success': true,
        'result': [{'name': 'project$page', 'domains': <String>[],
          'source': {'config': {'production_branch': 'main'}}}],
        'result_info': {'total_pages': 2, 'page': page},
      }));
      await request.response.close();
    });
    final provider = CloudflarePagesProvider(baseUrl: 'http://127.0.0.1:${server.port}');
    const connection = Connection(id: 'c', service: HostRef(ProviderId.cloudflarepages),
        displayName: 'Cloudflare', accountId: 'account');
    final result = await provider.listProjects(connection, 'test');
    expect(result.isOk, isTrue);
    expect(result.valueOrThrow.map((project) => project.name), ['project1', 'project2']);
    expect(result.valueOrThrow.first.productionBranch, 'main');
  });
}
