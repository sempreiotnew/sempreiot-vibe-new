import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/safr_downlink_provider.dart';
import '../../application/table_save.dart';
import '../../application/topology_provider.dart';
import 'send_sheet_frame.dart';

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
          _ =>
            save?.refusal ?? 'a Central não respondeu · verifique o cabo USB',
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
      if (r.isSilent) break;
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

    return SendSheetFrame(
      title: widget.title,
      headline: headline,
      statusKey: TableSendSheet.keyStatus,
      bad: bad,
      working: working,
      rowCount: rows.length,
      rowBuilder: (context, i) {
        final (item, save, state) = rows[i];
        return SendRow(
          key: TableSendSheet.itemKey(item.id),
          node: item.node,
          icon: item.icon ?? widget.icon,
          title: item.title,
          text: tableSendText(state, save, deleting: item.deleting),
          textKey: TableSendSheet.itemTextKey(item.id),
          mark: tableSendIcon(state),
          confirmed: state == TableSendState.confirmed,
          failed: state == TableSendState.failed,
        );
      },
      note: widget.note,
      retryKey: TableSendSheet.keyRetry,
      offerRetry: bad,
      onRetry: _running ? null : _run,
    );
  }
}
