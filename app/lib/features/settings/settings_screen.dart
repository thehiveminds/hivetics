

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/connection.dart';
import '../../models/deploy_status.dart';
import '../../models/service_ref.dart';
import '../../core/network/api_exception.dart';
import '../../core/storage/secure_store.dart';
import '../../providers/analytics/traffic_analytics_provider.dart';
import '../../providers/provider_registry.dart';
import '../../shared/theme.dart';
import '../../state/connections_notifier.dart';
import '../../state/domains_notifier.dart';
import '../../state/theme_notifier.dart';
import '../../widgets/app_nav_bar.dart';
import '../../widgets/app_grouped_section.dart';
import '../../widgets/app_list_row.dart';
import '../../widgets/app_status_pill.dart';
import '../../widgets/provider_badge.dart';
import '../connect/add_connection_sheet.dart';
import '../analytics/gsc_performance_screen.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hh = context.hh;
    final connectionsAsync = ref.watch(connectionsProvider);
    final themeMode = ref.watch(themeProvider);

    return CustomScrollView(
      slivers: [
        const AppNavBar(title: 'Settings', showBackButton: false),

        SliverPadding(
          padding: const EdgeInsets.symmetric(vertical: HHSpacing.lg),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              connectionsAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
                data: (connections) {
                  final hosts = connections
                      .where((c) => c.service is HostRef)
                      .toList();
                  final registrars = connections
                      .where((c) => c.service is RegistrarRef)
                      .toList();
                  final analyticsList = connections
                      .where((c) => c.service is AnalyticsRef)
                      .toList();

                  return Column(
                    children: [
                      AppGroupedSection(
                        header: 'Hosting',
                        children: [
                          ...hosts.map(
                            (c) => _ConnectionRow(
                              connection: c,
                              hh: hh,
                              ref: ref,
                            ),
                          ),
                          AppListRow(
                            title: 'Add connection',
                            leadingIcon: LucideIcons.plus,
                            leadingIconColor: hh.accent,
                            onTap: () => showModalBottomSheet<void>(
                              context: context,
                              isScrollControlled: true,
                              builder: (_) => const AddConnectionSheet(),
                            ),
                          ),
                        ],
                      ),
                      if (registrars.isNotEmpty) ...[
                        const SizedBox(height: HHSpacing.xl),
                        AppGroupedSection(
                          header: 'Registrars',
                          children: registrars
                              .map(
                                (c) => _ConnectionRow(
                                  connection: c,
                                  hh: hh,
                                  ref: ref,
                                ),
                              )
                              .toList(),
                        ),
                      ],
                      if (analyticsList.isNotEmpty) ...[
                        const SizedBox(height: HHSpacing.xl),
                        AppGroupedSection(
                          header: 'Analytics & Search',
                          children: analyticsList
                              .map(
                                (c) => _ConnectionRow(
                                  connection: c,
                                  hh: hh,
                                  ref: ref,
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ],
                  );
                },
              ),

              const SizedBox(height: HHSpacing.xl),

              AppGroupedSection(
                header: 'Subscription',
                children: [
                  AppListRow(
                    title: 'Hivetics Pro',
                    subtitle: 'Coming in a future update',
                    leadingIcon: LucideIcons.zap,
                    leadingIconColor: hh.accent,
                  ),
                ],
              ),

              const SizedBox(height: HHSpacing.xl),

              AppGroupedSection(
                header: 'Appearance',
                children: [
                  AppListRow(
                    title: 'Theme',
                    trailingWidget: _ThemePicker(
                      current: themeMode,
                      onChanged: (m) =>
                          ref.read(themeProvider.notifier).setMode(m),
                      hh: hh,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: HHSpacing.xl),

              AppGroupedSection(
                header: 'About',
                children: [
                  const AppListRow(title: 'Version', trailingValue: '0.1.0'),
                  AppListRow(
                    title: 'GitHub',
                    leadingIcon: LucideIcons.code,
                    showChevron: true,
                    onTap: () => launchUrl(
                      Uri.parse('https://github.com/thehiveminds/hivetics'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  AppListRow(
                    title: 'thehiveminds.in',
                    leadingIcon: LucideIcons.globe,
                    showChevron: true,
                    onTap: () => launchUrl(
                      Uri.parse('https://thehiveminds.in'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  AppListRow(
                    title: 'Privacy Policy',
                    leadingIcon: LucideIcons.shield,
                    showChevron: true,
                    onTap: () => Navigator.of(context).push(
                      CupertinoPageRoute<void>(builder: (_) => const _PrivacyPolicy()),
                    ),
                  ),
                  AppListRow(
                    title: 'Open Source Licences',
                    leadingIcon: LucideIcons.fileText,
                    showChevron: true,
                    onTap: () => showLicensePage(context: context),
                  ),
                ],
              ),

              const SizedBox(height: 120),
            ]),
          ),
        ),
      ],
    );
  }
}

class _ConnectionRow extends StatelessWidget {
  const _ConnectionRow({
    required this.connection,
    required this.hh,
    required this.ref,
  });
  final Connection connection;
  final HHTokens hh;
  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final domainsState = ref.watch(domainsProvider).valueOrNull;
    String subtitle = connection.service.displayName;

    if (connection.service is RegistrarRef) {
      final match = domainsState?.results
          .where((r) => r.connection.id == connection.id)
          .firstOrNull;
      if (match != null) {
        final count = match.domains.length;
        subtitle = '$count ${count == 1 ? "domain" : "domains"}';
      }
    }

    return AppListRow(
      title: connection.displayName,
      subtitle: subtitle,
      leadingWidget: switch (connection.service) {
        HostRef(:final provider) => ProviderBadge(providerId: provider),
        RegistrarRef(:final registrar) =>
          RegistrarBadge(registrarId: registrar),
        AnalyticsRef(:final analytics) =>
          AnalyticsBadge(providerId: analytics),
      },
      trailingWidget: connection.hasError
          ? AppStatusPill(
              status: connection.isUnauthorized
                  ? DeployStatus.queued
                  : DeployStatus.unknown,
              label: connection.isUnauthorized ? 'Reconnect' : 'Error',
            )
          : null,
      showChevron: true,
      onTap: () => _showConnectionOptions(context),
    );
  }

  void _showConnectionOptions(BuildContext context) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (_) => CupertinoActionSheet(
        title: Text(connection.displayName),
        message: Text(connection.service.displayName),
        actions: [
          if (connection.service is AnalyticsRef)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(context);
                _openAnalytics(context);
              },
              child: const Text('View report'),
            ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () {
              Navigator.pop(context);
              ref
                  .read(connectionsProvider.notifier)
                  .deleteConnection(connection.id);
            },
            child: const Text('Remove connection'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ),
    );
  }

  void _openAnalytics(BuildContext context) {
    final service = connection.service as AnalyticsRef;
    if (service.analytics == AnalyticsProviderId.gsc) {
      Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (_) => GscPerformanceScreen(connectionId: connection.id),
      ));
      return;
    }
    final provider = analyticsProviderFor(service.analytics) as TrafficAnalyticsProvider;
    Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => _TrafficReport(connection: connection, provider: provider),
    ));
  }
}

class _PrivacyPolicy extends StatelessWidget {
  const _PrivacyPolicy();

  @override
  Widget build(BuildContext context) => Scaffold(
    body: CustomScrollView(
      slivers: [
        const AppNavBar(title: 'Privacy Policy'),
        SliverPadding(
          padding: const EdgeInsets.all(HHSpacing.screenPadding),
          sliver: SliverToBoxAdapter(
            child: FutureBuilder<String>(
              future: rootBundle.loadString('assets/privacy-policy.txt'),
              builder: (context, snapshot) => snapshot.hasData
                  ? SelectableText(snapshot.data!)
                  : snapshot.hasError
                      ? const Text('Could not load the privacy policy')
                      : const Center(child: CupertinoActivityIndicator()),
            ),
          ),
        ),
      ],
    ),
  );
}

class _TrafficReport extends StatefulWidget {
  const _TrafficReport({required this.connection, required this.provider});

  final Connection connection;
  final TrafficAnalyticsProvider provider;

  @override
  State<_TrafficReport> createState() => _TrafficReportState();
}

class _TrafficReportState extends State<_TrafficReport> {
  late Future<TrafficSummary> _report = _fetch();

  Future<TrafficSummary> _fetch() async {
    final credential = await SecureStore.instance.loadCredential(widget.connection.id);
    if (credential == null) {
      throw const UnauthorizedException('Reconnect this provider');
    }
    final result = await widget.provider.getSummary(credential, widget.connection.accountId);
    return result.valueOrThrow;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: CustomScrollView(
      slivers: [
        AppNavBar(title: widget.connection.displayName),
        SliverToBoxAdapter(
          child: FutureBuilder<TrafficSummary>(
            future: _report,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CupertinoActivityIndicator());
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                return Column(
                  children: [
                    Text(error is ApiException ? error.message : 'Could not load report'),
                    CupertinoButton(
                      onPressed: () => setState(() => _report = _fetch()),
                      child: const Text('Retry'),
                    ),
                  ],
                );
              }
              final report = snapshot.data!;
              return AppGroupedSection(
                header: report.period,
                children: [
                  if (report.metrics.isEmpty) const AppListRow(title: 'No traffic data'),
                  for (final entry in report.metrics.entries)
                    AppListRow(title: entry.key, subtitle: entry.value.toString()),
                ],
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _ThemePicker extends StatelessWidget {
  const _ThemePicker({
    required this.current,
    required this.onChanged,
    required this.hh,
  });
  final ThemeMode current;
  final ValueChanged<ThemeMode> onChanged;
  final HHTokens hh;

  @override
  Widget build(BuildContext context) {
    final style = hh.footnote().copyWith(fontWeight: FontWeight.w600);
    return CupertinoSlidingSegmentedControl<ThemeMode>(
      groupValue: current,
      children: {
        ThemeMode.system: Text('System', style: style),
        ThemeMode.light: Text('Light', style: style),
        ThemeMode.dark: Text('Dark', style: style),
      },
      onValueChanged: (m) {
        if (m != null) onChanged(m);
      },
      backgroundColor: hh.fill,
      thumbColor: hh.isDark ? hh.bgElevated : const Color(0xFFFFFFFF),
    );
  }
}
