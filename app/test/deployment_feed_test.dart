import 'package:flutter_test/flutter_test.dart';
import 'package:hivehub/core/network/api_exception.dart';
import 'package:hivehub/core/result.dart';
import 'package:hivehub/models/connection.dart';
import 'package:hivehub/models/credential.dart';
import 'package:hivehub/models/deploy_status.dart';
import 'package:hivehub/models/deployment.dart';
import 'package:hivehub/models/project.dart';
import 'package:hivehub/models/service_ref.dart';
import 'package:hivehub/providers/hosting/hosting_provider.dart';
import 'package:hivehub/state/deployments_notifier.dart';

class _Host implements HostingProvider {
  @override
  ProviderId get id => ProviderId.vercel;
  @override
  String get displayName => 'Test';
  @override
  Future<Result<List<Project>>> listProjects(Connection c, String token) async {
    if (c.id == 'bad') return const Err(UnauthorizedException());
    return Ok(List.generate(12, (i) => Project(
      id: '$i', connectionId: c.id, providerId: id, name: '$i')));
  }
  @override
  Future<Result<List<Deployment>>> listDeployments(Connection c, String token,
      String projectId, {int limit = 20, String? cursor}) async => Ok([
        Deployment(id: projectId, projectId: projectId, connectionId: c.id,
          status: DeployStatus.ready, createdAt: DateTime.utc(2026, 1, int.parse(projectId) + 1)),
      ]);
  @override
  Future<Result<ValidatedAccount>> validate(String token, {String? selectedAccountId}) => throw UnimplementedError();
  @override
  Future<Result<List<String>>> listProjectDomains(Connection c, String token, String projectId) => throw UnimplementedError();
}

void main() {
  const good = Connection(id: 'good', service: HostRef(ProviderId.vercel), displayName: 'Good');
  const bad = Connection(id: 'bad', service: HostRef(ProviderId.vercel), displayName: 'Bad');
  final host = _Host();
  Future<Credential?> credential(String id) async => const BearerCredential(token: 'test');

  test('a failed connection does not hide deployments from other connections', () async {
    final deployments = await fetchDeploymentFeed([bad, good], loadCredential: credential, getProvider: (_) => host);
    expect(deployments, hasLength(12));
    expect(deployments.first.id, '11');
  });

  test('reports an error when every hosting connection fails', () async {
    expect(fetchDeploymentFeed([bad], loadCredential: credential, getProvider: (_) => host),
      throwsA(isA<UnauthorizedException>()));
  });
}
