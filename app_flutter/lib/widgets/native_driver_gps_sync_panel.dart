import 'dart:convert';

import 'package:flutter/material.dart';

import '../l10n/generated/app_localizations.dart';
import '../services/native_driver_gps_tracking_service.dart';
import '../theme/app_appearance.dart';

class NativeDriverGpsSyncPanel extends StatelessWidget {
  const NativeDriverGpsSyncPanel({required this.result, super.key});

  final NativeDriverGpsSyncResult? result;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isConfirmed =
        result?.accepted == true && result?.locationStatePersisted == true;
    final isReceivedWithoutPersistence =
        result?.accepted == true && result?.locationStatePersisted == false;
    final status = result == null
        ? l10n.nativeDriverGpsSyncWaiting
        : isConfirmed
        ? l10n.nativeDriverGpsSyncConfirmed
        : isReceivedWithoutPersistence
        ? l10n.nativeDriverGpsSyncReceivedNotPersisted
        : l10n.nativeDriverGpsSyncNotConfirmed;
    final statusColor = result == null
        ? AppAppearance.nativeDriverGpsSyncWaitingColor
        : isConfirmed
        ? AppAppearance.nativeDriverGpsSyncConfirmedColor
        : isReceivedWithoutPersistence
        ? AppAppearance.nativeDriverGpsSyncWaitingColor
        : AppAppearance.nativeDriverGpsSyncFailureColor;
    final sentPayload = result?.sentPayload == null
        ? l10n.nativeDriverGpsSyncNoPayload
        : jsonEncode(result!.sentPayload);
    final backendResponse = result?.backendResponse == null
        ? l10n.nativeDriverGpsSyncNoResponse
        : jsonEncode(result!.backendResponse);

    return Semantics(
      key: const ValueKey('native-driver-gps-sync-panel'),
      label: '${l10n.nativeDriverGpsSyncTitle}: $status',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: AppAppearance.nativeDriverGpsSyncPanelBackground,
          border: Border.all(color: AppAppearance.primary, width: 1),
          borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
          boxShadow: const [AppAppearance.nativeDriverGpsSyncPanelShadow],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.nativeDriverGpsSyncTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppAppearance.nativeDriverGpsSyncPanelText,
                        fontSize: AppAppearance.fontSizeCaption,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    isConfirmed
                        ? Icons.check_circle
                        : result == null
                        ? Icons.hourglass_top_rounded
                        : Icons.error_outline_rounded,
                    color: statusColor,
                    size: 14,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      result?.httpStatusCode == null
                          ? status
                          : '$status · HTTP ${result!.httpStatusCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: statusColor,
                        fontSize: AppAppearance.fontSizeMicro,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              _JsonLine(
                label: l10n.nativeDriverGpsSyncSent,
                value: sentPayload,
              ),
              const SizedBox(height: 4),
              _JsonLine(
                label: l10n.nativeDriverGpsSyncBackendResponse,
                value: backendResponse,
              ),
              if (result?.error case final error?) ...[
                const SizedBox(height: 4),
                Text(
                  error,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppAppearance.nativeDriverGpsSyncFailureColor,
                    fontSize: AppAppearance.fontSizeMicro,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _JsonLine extends StatelessWidget {
  const _JsonLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppAppearance.primary,
          fontSize: AppAppearance.fontSizeMicroSmall,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Text(
          value,
          softWrap: false,
          style: const TextStyle(
            color: AppAppearance.nativeDriverGpsSyncPanelText,
            fontFamily: AppAppearance.fontFamilyMonospace,
            fontSize: AppAppearance.fontSizeMicroSmall,
          ),
        ),
      ),
    ],
  );
}
