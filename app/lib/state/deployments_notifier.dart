import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/network/api_exception.dart';
import '../core/storage/hosting_cache.dart';
import '../core/storage/secure_store.dart';
import '../models/credential.dart';
import '../models/deployment.dart';
import '../models/connection.dart';
import '../models/service_ref.dart';
import '../providers/hosting/hosting_provider.dart';
import '../providers/provider_registry.dart';
import 'connections_notifier.dart';

class DeploymentsNotifier extends AsyncNotifier<List<Deployment>> {
  @override
  Future<List<Deployment>> build() async {
    final connections = await ref.watch(connectionsProvider.future);
    return _fetchAll(connections);
  }

  Future<void> refresh() async {
    final connections = await ref.read(connectionsProvider.future);
    state = const AsyncLoading();
    state = await AsyncValue.guard(() => _fetchAll(connections));
  }

  Future<List<Deployment>> _fetchAll(List<Connection> connections) async {
    return fetchDeploymentFeed(
      connections,
      loadCredential: SecureStore.instance.loadCredential,
      getProvider: providerFor,
      cache: HostingCache(ref.read(dbProvider)),
    );
  }
}

Future<List<Deployment>> fetchDeploymentFeed(
  List<Connection> connections, {
  required Future<Credential?> Function(String) loadCredential,
  required HostingProvider Function(ProviderId) getProvider,
  HostingCache? cache,
}) async {
    final all = <Deployment>[];
    final errors = <Object>[];
    var successfulConnections = 0;

    await Future.wait(connections.map((c) async {
      final host = c.service;
      if (host is! HostRef) return;

      try {
      final credential = await loadCredential(c.id);
      if (credential is! BearerCredential) {
        errors.add(const UnauthorizedException('No token found — reconnect'));
        return;
      }

      final provider = getProvider(host.provider);

      // List all projects first to get project IDs.
      final projectsResult = await (cache?.projects(provider, c, credential.token) ??
          provider.listProjects(c, credential.token));
      final projects = projectsResult.valueOrThrow;
      if (projects.isEmpty) successfulConnections++;

      await Future.wait(projects.map((project) async {
        final deployResult = await (cache?.deployments(
          provider, c, credential.token, project.id, limit: 10,
        ) ?? provider.listDeployments(
          c,
          credential.token,
          project.id,
          limit: 10,
        ));
        deployResult.when(
          ok: (deploys) {
            successfulConnections++;
            all.addAll(deploys);
          },
          err: (error) => errors.add(error),
        );
      }));
      } catch (error) {
        errors.add(error);
      }
    }).toList());

    if (successfulConnections == 0 && errors.isNotEmpty) throw errors.first;
    // Sort newest first across all providers.
    all.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return all;
}

final deploymentsProvider =
    AsyncNotifierProvider<DeploymentsNotifier, List<Deployment>>(
  DeploymentsNotifier.new,
);

// ── Per-project deployments (for detail screen) ────────────────────────────

final projectDeploymentsProvider = FutureProvider.family<List<Deployment>, ({String connectionId, String projectId})>(
  (ref, args) async {
    final connections = await ref.watch(connectionsProvider.future);
    final connection = connections.firstWhere((c) => c.id == args.connectionId);
    final host = connection.service;
    if (host is! HostRef) return [];
    final credential = await SecureStore.instance.loadCredential(connection.id);
    if (credential is! BearerCredential) return [];
    final provider = providerFor(host.provider);
    final result = await HostingCache(ref.read(dbProvider)).deployments(
      provider,
      connection,
      credential.token,
      args.projectId,
      limit: 20,
    );
    return result.valueOrThrow;
  },
);
