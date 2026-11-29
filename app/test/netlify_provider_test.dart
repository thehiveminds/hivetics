import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/models/connection.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/hosting/netlify_provider.dart';

void main() {
  test('includes the Netlify hostname when a site has no custom domain', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode([
        {'id': 'id', 'name': 'site', 'ssl_url': 'https://site.netlify.app'}
      ]));
      await request.response.close();
    });
    final provider = NetlifyProvider(baseUrl: 'http://127.0.0.1:${server.port}');
    const connection = Connection(id: 'c', displayName: 'Netlify', service: HostRef(ProviderId.netlify));
    final result = await provider.listProjects(connection, 'test');
    expect(result.valueOrThrow.single.primaryDomain, 'site.netlify.app');
  });
}
