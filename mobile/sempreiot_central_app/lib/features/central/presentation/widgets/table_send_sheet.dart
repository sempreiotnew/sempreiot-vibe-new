import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/theme_ext.dart';
import '../../application/safr_downlink_provider.dart';
import '../../application/table_save.dart';
import '../../application/topology_provider.dart';
import 'device_avatar.dart';

/// One entry of a send — a rule, an action, a zone, a device's name —: what the sheet calls it and how it goes.
class TableSendItem {
  const TableSendItem({
    required this.id,
    required this.title,
    required this.send,
    this.deleting = false,
    this.node,
    this.icon,
  });

  /// Its key among the saves of the sheet (RULE_ID, ACTION_ID, a SetupKey).
  final Object id;

  /// "Regra 3 · Incêndio · Zona A", the action's name.
  final String title;

  /// The save itself (or the delete, with [deleting]).
  final Future<LifecycleResult> Function() send;
  final bool deleting;

  /// The device it is about: drawn in its row as on Rede.
  final TopologyNode? node;

  /// Its picture when it is not the sheet's.
  final IconData? icon;
}

/// Where one entry of a send stands — from what came back only.
enum TableSendState {
  /// Not sent yet: an entry before it is still on its way.
  waiting,

  /// Sent, no answer yet.
  sending,

  /// The Central took it (its ACK); its table has not said so yet.
  accepted,

  /// The Central's table holds exactly this (or, for a delete, no longer
  /// holds it).
  confirmed,

  /// Refused, no answer, or no table to check it against.
  failed,
}

/// The state of an entry from its save of this session. [started]: the
/// sheet has sent it — a save from before this sheet says nothing of this
/// send.
TableSendState tableSendStateOf(TableSave<Object?>? save,
    {required bool started}) {
  if (!started) return TableSendState.waiting;
  if (save == null) return TableSendState.sending;
  if (save.ack == TableAck.refused ||
      save.ack == TableAck.noAnswer ||
      save.ack == TableAck.noTable) {
    return TableSendState.failed;
  }
  if (save.centralAt != null) return TableSendState.confirmed;
  return save.ack == TableAck.ok
      ? TableSendState.accepted
      : TableSendState.sending;
}

/// What an entry's row says.
String tableSendText(TableSendState state, TableSave<Object?>? save,
        {bool deleting = false}) =>
    switch (state) {
      TableSendState.waiting => 'aguardando',
      TableSendState.sending => 'enviando à Central…',
      TableSendState.accepted => 'a Central aceitou · conferindo a tabela',
      TableSendState.confirmed =>
        deleting ? 'a Central apagou' : 'a Central confirmou',
      TableSendState.failed => switch (save?.ack) {
          TableAck.refused => save?.refusal == null
              ? 'a Central recusou'
              : 'a Central recusou: ${save!.refusal}',
          TableAck.noTable =>
            'a Central aceitou, mas não devolveu a tabela para conferir',
          _ => 'a Central não respondeu · verifique o cabo USB',
        },
    };

/// The mark of an entry: nothing yet, one check, two checks, or the error —
/// the marks of the limits' sheet.
IconData tableSendIcon(TableSendState s) => switch (s) {
      TableSendState.waiting ||
      TableSendState.sending =>
        Icons.schedule_rounded,
      TableSendState.accepted => Icons.done_rounded,
      TableSendState.confirmed => Icons.done_all_rounded,
      TableSendState.failed => Icons.error_rounded,
    };

/// The sheet that follows every change sent to the Central — the one of the
/// sensor limits ([showLimitSendSheet]), for what the Central keeps (rules,
/// actions, zones, endereçamentos, the devices' names and places):
/// one row per entry, one check when the Central took it (its ACK), two
/// when its own table came back holding it. Every mark is something that
/// came back, never a guess. [note] says what reaches the devices, if
/// anything does.
///
/// The sheet sends the entries itself, one after the other, and stops when
/// the Central does not answer; "Tentar de novo" sends again what it did
/// not take (and what was after it).
///
/// Returns true when it closed by itself because everything was confirmed.
Future<bool> showTableSendSheet(
  BuildContext context, {
  required String title,
  required String note,
  required ProviderListenable<Map<Object, TableSave<Object?>>> saves,
  required List<TableSendItem> items,
  IconData icon = Icons.rule_rounded,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => TableSendSheet(
        title: title, note: note, saves: saves, items: items, icon: icon),
  );
  return done ?? false;
}

/// What a change of a device's zone or endereçamento reaches.
const placeSendNote = 'A zona e o endereçamento ficam na Central. Se a nova '
    'zona tem outros limites de sensor, a Central os envia ao dispositivo em '
    'seguida.';

class TableSendSheet extends ConsumerStatefulWidget {
  const TableSendSheet({
    super.key,
    required this.title,
    required this.note,
    required this.saves,
    required this.items,
    this.icon = Icons.rule_rounded,
  });

  /// "Enviando a regra", "Apagando a ação".
  final String title;

  /// Where this is kept, under the list.
  final String note;
  final ProviderListenable<Map<Object, TableSave<Object?>>> saves;
  final List<TableSendItem> items;
  final IconData icon;

  static const keyStatus = ValueKey('table-send-status');
  static const keyRetry = ValueKey('table-send-retry');
  static Key itemKey(Object id) => ValueKey(('table-send-item', id));
  static Key itemTextKey(Object id) => ValueKey(('table-send-item-text', id));

  @override
  ConsumerState<TableSendSheet> createState() => _TableSendSheetState();
}

class _TableSendSheetState extends ConsumerState<TableSendSheet> {
  /// Entries this sheet has sent.
  final _started = <Object>{};
  bool _running = false;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    // A send changes a provider: never while the tree is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  TableSendState _stateOf(TableSendItem item) =>
      tableSendStateOf(ref.read(widget.saves)[item.id],
          started: _started.contains(item.id));

  /// Sends, in order, every entry not yet on its way or confirmed, and
  /// stops when the Central does not answer.
  Future<void> _run() async {
    if (_running || !mounted) return;
    setState(() => _running = true);
    for (final item in widget.items) {
      final state = _stateOf(item);
      if (state != TableSendState.waiting && state != TableSendState.failed) {
        continue;
      }
      setState(() => _started.add(item.id));
      final r = await item.send();
      if (!mounted) return;
      // No answer: nobody is there for the others either. A refusal is of
      // this entry alone.
      if (!r.ok && r.detail == null) break;
    }
    if (mounted) setState(() => _running = false);
  }

  void _closeDone() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final saves = ref.watch(widget.saves);
    final rows = [
      for (final item in widget.items)
        (
          item,
          saves[item.id],
          tableSendStateOf(saves[item.id], started: _started.contains(item.id)),
        ),
    ];
    final confirmed =
        rows.where((r) => r.$3 == TableSendState.confirmed).length;
    final failed = rows.where((r) => r.$3 == TableSendState.failed).toList();
    final sending = rows.any((r) =>
        r.$3 == TableSendState.sending || r.$3 == TableSendState.waiting);

    // Everything confirmed: the sheet's work is over.
    if (confirmed == rows.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeDone());
    }

    final many = rows.length > 1;
    final count = many ? ' · $confirmed de ${rows.length}' : '';
    final String headline;
    final bad = failed.isNotEmpty;
    if (bad) {
      final f = failed.first;
      final text = tableSendText(f.$3, f.$2, deleting: f.$1.deleting);
      headline = '${text[0].toUpperCase()}${text.substring(1)}.'
          '${many ? ' Toque em Tentar de novo.' : ''}';
    } else if (confirmed == rows.length) {
      headline = 'Confirmado pela Central.';
    } else if (sending) {
      headline = 'Enviando à Central…$count';
    } else {
      headline = 'A Central aceitou · conferindo a tabela…$count';
    }
    final working = !bad && confirmed < rows.length;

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
                      widget.title,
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
                        key: TableSendSheet.keyStatus,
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
                itemCount: rows.length,
                itemBuilder: (context, i) => _ItemSendRow(
                  key: TableSendSheet.itemKey(rows[i].$1.id),
                  item: rows[i].$1,
                  icon: rows[i].$1.icon ?? widget.icon,
                  state: rows[i].$3,
                  text: tableSendText(rows[i].$3, rows[i].$2,
                      deleting: rows[i].$1.deleting),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
              child: Text(
                widget.note,
                style: TextStyle(color: context.textSecondary, fontSize: 12),
              ),
            ),
            if (bad)
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton.icon(
                    key: TableSendSheet.keyRetry,
                    onPressed: _running ? null : _run,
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

class _ItemSendRow extends StatelessWidget {
  const _ItemSendRow({
    super.key,
    required this.item,
    required this.icon,
    required this.state,
    required this.text,
  });

  final TableSendItem item;
  final IconData icon;
  final TableSendState state;
  final String text;

  @override
  Widget build(BuildContext context) {
    // Cyan is the one "confirmed" colour, as on the device's LED.
    final color = switch (state) {
      TableSendState.confirmed => AppColors.ledCyan,
      TableSendState.failed => AppColors.error,
      _ => context.textSecondary,
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Row(
          children: [
            SizedBox(
              width: 44,
              child: item.node == null
                  ? Icon(icon, size: 24, color: context.textSecondary)
                  : DeviceModelAvatar(node: item.node!, size: 40),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    item.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: context.textPrimary, fontSize: 14),
                  ),
                  Text(
                    text,
                    key: TableSendSheet.itemTextKey(item.id),
                    // Why the Central refused can take some lines.
                    maxLines: state == TableSendState.failed ? 6 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: state == TableSendState.failed
                          ? AppColors.error
                          : context.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(tableSendIcon(state),
                size: 22, color: color, semanticLabel: text),
          ],
        ),
      ),
    );
  }
}
