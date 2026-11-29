import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/core/network/api_exception.dart';
import 'package:hivehub/core/result.dart';
import 'package:hivehub/core/storage/db.dart' hide Project, Deployment;
import 'package:hivehub/core/storage/hosting_cache.dart';
import 'package:hivehub/models/connection.dart';
import 'package:hivehub/models/deploy_status.dart';
import 'package:hivehub/models/deployment.dart';
import 'package:hivehub/models/project.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/hosting/hosting_provider.dart';
import 'package:mocktail/mocktail.dart';

class _Host extends Mock implements HostingProvider {}

void main() {
  test('projects and deploys survive reopening SQLite offline and purge on removal', () async {
    final directory = await Directory.systemTemp.createTemp('hivetics-cache');
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/cache.sqlite');
    var db = AppDatabase.forTesting(NativeDatabase(file));
    addTearDown(() => db.close());
    const connection = Connection(
      id: 'first',
      service: HostRef(ProviderId.vercel),
      displayName: 'Vercel',
    );
    const other = Connection(
      id: 'second',
      service: HostRef(ProviderId.vercel),
      displayName: 'Other Vercel team',
    );
    for (final item in [connection, other]) {
      await db.upsertConnection(ConnectionsMetaCompanion.insert(
        id: item.id,
        providerId: 'vercel',
        displayName: item.displayName,
      ));
    }
    final deploy = Deployment(
      id: 'dep',
      projectId: 'project',
      connectionId: connection.id,
      status: DeployStatus.ready,
      createdAt: DateTime.utc(2026, 1, 1),
      branch: 'main',
      commitSha: 'abc',
      duration: const Duration(milliseconds: 750),
    );
    final project = Project(
      id: 'project',
      connectionId: connection.id,
      providerId: ProviderId.vercel,
      name: 'site',
      domains: const ['example.com', 'example.vercel.app'],
      latestDeployment: deploy,
    );
    final host = _Host();
    when(() => host.id).thenReturn(ProviderId.vercel);
    when(() => host.listProjects(connection, 'token'))
        .thenAnswer((_) async => Ok([project]));
    when(() => host.listDeployments(connection, 'token', project.id, limit: 20))
        .thenAnswer((_) async => Ok([deploy]));
    final online = HostingCache(db);
    expect((await online.projects(host, connection, 'token')).valueOrThrow, [project]);
    expect((await online.deployments(host, connection, 'token', project.id, limit: 10))
        .valueOrThrow, [deploy]);
    await db.close();

    db = AppDatabase.forTesting(NativeDatabase(file));
    final offline = HostingCache(db);
    when(() => host.listProjects(connection, 'token'))
        .thenAnswer((_) async => const Err(NetworkException()));
    when(() => host.listProjects(other, 'token'))
        .thenAnswer((_) async => const Err(NetworkException()));
    when(() => host.listDeployments(connection, 'token', project.id, limit: 20))
        .thenAnswer((_) async => const Err(NetworkException()));
    final restored = (await offline.projects(host, connection, 'token')).valueOrThrow.single;
    expect(restored.domains, project.domains);
    expect(restored.latestDeployment?.commitSha, 'abc');
    final restoredDeploys = await offline.deployments(host, connection, 'token', project.id, limit: 20);
    expect(restoredDeploys.valueOrThrow.single.duration, deploy.duration);
    expect((await offline.projects(host, other, 'token')).errorOrNull, isA<NetworkException>());

    await db.purgeConnection(connection.id);
    expect((await offline.projects(host, connection, 'token')).errorOrNull, isA<NetworkException>());
    expect((await offline.deployments(host, connection, 'token', project.id, limit: 20))
        .errorOrNull, isA<NetworkException>());
  });
}
