import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/network/api_exception.dart';
import '../core/storage/secure_store.dart';
import '../models/connection.dart';
import '../models/gsc_models.dart';
import '../models/service_ref.dart';
import '../providers/analytics/gsc_provider.dart';
import '../providers/provider_registry.dart';
import 'connections_notifier.dart';

final gscConnectionsProvider = FutureProvider<List<Connection>>((ref) async {
  final connections = await ref.watch(connectionsProvider.future);
  return connections.where((c) {
    return c.service is AnalyticsRef &&
        (c.service as AnalyticsRef).analytics == AnalyticsProviderId.gsc;
  }).toList();
});

final gscSitesProvider =
    FutureProvider.family<List<GscSite>, String>((ref, connectionId) async {
  final connections = await ref.watch(connectionsProvider.future);
  final connection = connections.where((c) => c.id == connectionId).firstOrNull;
  if (connection == null) return [];

  final cred = await SecureStore.instance.loadCredential(connectionId);
  if (cred == null) return [];

  final provider = analyticsProviderFor(AnalyticsProviderId.gsc) as GscProvider;
  final res = await provider.listSites(cred);
  return res.when(ok: (sites) => sites, err: (error) => throw error);
});

typedef GscPerformanceArgs = ({
  String connectionId,
  String siteUrl,
  int days,
  GscSearchType? searchType,
});

final gscPerformanceProvider =
    FutureProvider.family<GscPerformanceReport, GscPerformanceArgs>(
        (ref, args) async {
  final provider = analyticsProviderFor(AnalyticsProviderId.gsc) as GscProvider;
  final end = DateTime.now().subtract(const Duration(days: 2));
  final start = end.subtract(Duration(days: args.days - 1));
  final searchType = args.searchType ?? GscSearchType.web;

  final cred = await SecureStore.instance.loadCredential(args.connectionId);
  if (cred == null) {
    throw const UnauthorizedException('No token found — reconnect');
  }

  final res = await provider.queryPerformance(
    cred,
    args.siteUrl,
    startDate: start,
    endDate: end,
    searchType: searchType,
  );
  return res.when(
    ok: (data) => data,
    err: (error) => throw error,
  );
});

typedef GscSitemapsArgs = ({
  String connectionId,
  String siteUrl,
});

final gscSitemapsProvider =
    FutureProvider.family<List<GscSitemap>, GscSitemapsArgs>((ref, args) async {
  final provider = analyticsProviderFor(AnalyticsProviderId.gsc) as GscProvider;
  final cred = await SecureStore.instance.loadCredential(args.connectionId);
  if (cred == null) {
    throw const UnauthorizedException('No token found — reconnect');
  }

  final res = await provider.listSitemaps(cred, args.siteUrl);
  return res.when(
    ok: (data) => data,
    err: (error) => throw error,
  );
});

typedef GscInspectArgs = ({
  String connectionId,
  String siteUrl,
  String url,
});

final gscInspectProvider =
    FutureProvider.family<GscInspectionResult, GscInspectArgs>(
        (ref, args) async {
  final provider = analyticsProviderFor(AnalyticsProviderId.gsc) as GscProvider;
  final cred = await SecureStore.instance.loadCredential(args.connectionId);
  if (cred == null) {
    throw const UnauthorizedException('No token found — reconnect');
  }

  final res = await provider.inspectUrl(cred, args.url, args.siteUrl);
  return res.when(
    ok: (data) => data,
    err: (error) => throw error,
  );
});
