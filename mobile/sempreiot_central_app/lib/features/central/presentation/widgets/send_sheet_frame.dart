import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/topology_provider.dart';
import 'device_avatar.dart';

/// The one look of every "sending" sheet — what the Central keeps
/// (`TableSendSheet`) and the sensor limits, which go on to the devices
/// (`LimitSendSheet`): the title, one sentence that says where it stands,
/// one [SendRow] per thing sent or device reached, an optional note, and
/// "Tentar de novo" only when there is something to try again.
class SendSheetFrame extends StatelessWidget {
  const SendSheetFrame({
    super.key,
    required this.title,
    required this.headline,
    required this.statusKey,
    required this.rowCount,
    required this.rowBuilder,
    required this.retryKey,
    this.bad = false,
    this.working = false,
    this.note,
    this.offerRetry = false,
    this.onRetry,
  });

  final String title;
  final String headline;
  final Key statusKey;

  /// Something failed: the headline in red.
  final bool bad;

  /// An answer is awaited: a spinner beside the headline.
  final bool working;
  final int rowCount;
  final IndexedWidgetBuilder rowBuilder;

  /// Where this is kept, under the list.
  final String? note;
  final Key retryKey;
  final bool offerRetry;

  /// Null while a try is under way.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    // A sheet in landscape has little height: capped, and it scrolls.
    final maxHeight = MediaQuery.sizeOf(context).height * 0.88;
    return SafeArea(
      top: false,
      child: Container(
        constraints: BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: context.surfaceColor,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
          border: Border.all(color: context.borderColor.withValues(alpha: 0.6)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: context.borderColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: Icon(Icons.close_rounded,
                        size: 20, color: context.textSecondary),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Row(
                children: [
                  if (working) ...[
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        headline,
                        key: statusKey,
                        style: TextStyle(
                          color: bad ? AppColors.error : context.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
                itemCount: rowCount,
                itemBuilder: rowBuilder,
              ),
            ),
            if (note case final note?)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                child: Text(
                  note,
                  style: TextStyle(color: context.textSecondary, fontSize: 12),
                ),
              ),
            if (offerRetry)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: retryKey,
                    onPressed: onRetry,
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('Tentar de novo'),
                  ),
                ),
              )
            else
              const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }
}

/// One row of a sending sheet: the device as its 3D model (or [icon]), its
/// name, where it stands in words, and the mark — a clock, one check, two
/// checks, or the error.
class SendRow extends StatelessWidget {
  const SendRow({
    super.key,
    required this.title,
    required this.text,
    required this.textKey,
    required this.mark,
    this.node,
    this.icon = Icons.rule_rounded,
    this.confirmed = false,
    this.failed = false,
  });

  final TopologyNode? node;
  final IconData icon;
  final String title;
  final String text;
  final Key textKey;
  final IconData mark;
  final bool confirmed;
  final bool failed;

  @override
  Widget build(BuildContext context) {
    // Cyan is the one "confirmed" colour, as on the device's LED.
    final color = confirmed
        ? AppColors.ledCyan
        : failed
            ? AppColors.error
            : context.textSecondary;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: Center(
                child: node == null
                    ? Icon(icon, size: 24, color: context.textSecondary)
                    : DeviceModelAvatar(node: node!, size: 40),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.textPrimary, fontSize: 14),
                  ),
                  Text(
                    text,
                    key: textKey,
                    // Why the Central refused can take some lines.
                    maxLines: failed ? 6 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: failed ? AppColors.error : context.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(mark, size: 22, color: color, semanticLabel: text),
          ],
        ),
      ),
    );
  }
}
