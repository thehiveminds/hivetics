import 'dart:convert';

import '../../models/connection.dart';
import '../../models/deploy_status.dart';
import '../../models/deployment.dart';
import '../../models/project.dart';
import '../../providers/hosting/hosting_provider.dart';
import '../network/api_exception.dart';
import '../result.dart';
import 'db.dart' as storage;

class HostingCache {
  const HostingCache(this._db);

  final storage.AppDatabase _db;

  Future<Result<List<Project>>> projects(
    HostingProvider provider,
    Connection connection,
    String token,
  ) => _load(
    connection.id,
    'projects',
    () => provider.listProjects(connection, token),
    _projectToJson,
    (json) => _projectFromJson(json, provider.id, connection.id),
  );

  Future<Result<List<Deployment>>> deployments(
    HostingProvider provider,
    Connection connection,
    String token,
    String projectId, {
    required int limit,
  }) async {
    final result = await _load(
      connection.id,
      'deployments:$projectId',
      () => provider.listDeployments(connection, token, projectId, limit: 20),
      _deploymentToJson,
      (json) => _deploymentFromJson(json, projectId, connection.id),
    );
    return result.map((deployments) => deployments.take(limit).toList());
  }

  Future<Result<List<T>>> _load<T>(
    String connectionId,
    String key,
    Future<Result<List<T>>> Function() fetch,
    Map<String, dynamic> Function(T) encode,
    T Function(Map<String, dynamic>) decode,
  ) async {
    final startedAt = DateTime.now().toUtc();
    final result = await fetch();
    if (result case Ok(value: final data)) {
      await _db.saveHostingSnapshot(
        connectionId, key, jsonEncode(data.map(encode).toList()), startedAt,
      );
    } else if (result.errorOrNull is NetworkException) {
      final snapshot = await _db.hostingSnapshot(connectionId, key);
      if (snapshot != null) {
        try {
          final rows = (jsonDecode(snapshot) as List).cast<Map<String, dynamic>>();
          return Ok(rows.map(decode).toList());
        } on FormatException {
          return result;
        } on TypeError {
          return result;
        }
      }
    }
    return result;
  }
}

Map<String, dynamic> _projectToJson(Project project) => {
  'id': project.id,
  'name': project.name,
  'framework': project.framework,
  'productionBranch': project.productionBranch,
  'domains': project.domains,
  'latestDeployment': project.latestDeployment == null
      ? null
      : _deploymentToJson(project.latestDeployment!),
  'updatedAt': project.updatedAt?.toIso8601String(),
  'fetchedAt': project.fetchedAt?.toIso8601String(),
};

Project _projectFromJson(
  Map<String, dynamic> json,
  ProviderId providerId,
  String connectionId,
) {
  final id = json['id'] as String;
  final latest = json['latestDeployment'] as Map<String, dynamic>?;
  return Project(
    id: id,
    providerId: providerId,
    connectionId: connectionId,
    name: json['name'] as String,
    framework: json['framework'] as String?,
    productionBranch: json['productionBranch'] as String?,
    domains: (json['domains'] as List).cast<String>(),
    latestDeployment: latest == null ? null : _deploymentFromJson(latest, id, connectionId),
    updatedAt: _date(json['updatedAt']),
    fetchedAt: _date(json['fetchedAt']),
  );
}

Map<String, dynamic> _deploymentToJson(Deployment deploy) => {
  'id': deploy.id,
  'status': deploy.status.name,
  'createdAt': deploy.createdAt.toIso8601String(),
  'url': deploy.url,
  'branch': deploy.branch,
  'environment': deploy.environment,
  'durationInMs': deploy.duration?.inMilliseconds,
  'errorMessage': deploy.errorMessage,
  'commitMessage': deploy.commitMessage,
  'commitSha': deploy.commitSha,
  'commitAuthor': deploy.commitAuthor,
};

Deployment _deploymentFromJson(
  Map<String, dynamic> json,
  String projectId,
  String connectionId,
) => Deployment(
  id: json['id'] as String,
  status: DeployStatus.values.byName(json['status'] as String),
  createdAt: DateTime.parse(json['createdAt'] as String),
  projectId: projectId,
  connectionId: connectionId,
  url: json['url'] as String?,
  branch: json['branch'] as String?,
  environment: json['environment'] as String?,
  duration: switch (json['durationInMs']) {
    final int ms => Duration(milliseconds: ms),
    _ => null,
  },
  errorMessage: json['errorMessage'] as String?,
  commitMessage: json['commitMessage'] as String?,
  commitSha: json['commitSha'] as String?,
  commitAuthor: json['commitAuthor'] as String?,
);

DateTime? _date(Object? value) => value is String ? DateTime.parse(value) : null;
