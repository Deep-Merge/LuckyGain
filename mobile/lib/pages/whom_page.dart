import 'package:flutter/material.dart';

import '../db/ledger_store.dart';
import '../theme/lg_colors.dart';
import '../widgets/lg_motion.dart';
import '../widgets/lg_widgets.dart';

Color whomColor(WhomOption option) {
  final hex = option.color.replaceFirst('#', '');
  final value = int.tryParse(hex, radix: 16);
  if (hex.length != 6 || value == null) return Lg.gold;
  return Color(0xFF000000 | value);
}

/// Ledger tab card: who goods can be for, plus a way into the editor.
class WhomCard extends StatelessWidget {
  const WhomCard({super.key, required this.store});

  final LedgerStore store;

  @override
  Widget build(BuildContext context) {
    final active = [
      for (final o in store.whomOptions)
        if (o.active) o,
    ];
    return LgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LgEyebrow('For whom'),
          const SizedBox(height: 8),
          const Text(
            'The people goods are bought for. Changes here and on the computer meet at the next sync.',
            style: TextStyle(
              fontFamily: Lg.sans,
              fontSize: 13.5,
              height: 1.45,
              color: Lg.muted,
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [for (final o in active) _WhomChip(option: o)],
          ),
          const SizedBox(height: 14),
          LgButton(
            label: 'Manage people',
            onPressed: () => Navigator.of(context).push(
              LgPageRoute<void>(builder: (_) => WhomPage(store: store)),
            ),
          ),
        ],
      ),
    );
  }
}

class _WhomChip extends StatelessWidget {
  const _WhomChip({required this.option});

  final WhomOption option;

  @override
  Widget build(BuildContext context) {
    final color = whomColor(option);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 5, 11, 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Text(
            option.label,
            style: const TextStyle(
              fontFamily: Lg.sans,
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: Lg.charcoal,
            ),
          ),
        ],
      ),
    );
  }
}

class WhomPage extends StatefulWidget {
  const WhomPage({super.key, required this.store});

  final LedgerStore store;

  @override
  State<WhomPage> createState() => _WhomPageState();
}

class _WhomPageState extends State<WhomPage> {
  final _name = TextEditingController();
  String? _error;
  Map<String, int> _usage = const {};

  LedgerStore get store => widget.store;

  @override
  void initState() {
    super.initState();
    store.addListener(_onStore);
    _loadUsage();
  }

  @override
  void dispose() {
    store.removeListener(_onStore);
    _name.dispose();
    super.dispose();
  }

  void _onStore() {
    if (!mounted) return;
    _loadUsage();
    setState(() {});
  }

  void _loadUsage() {
    try {
      _usage = store.whomUsageCounts();
    } catch (_) {
      _usage = const {};
    }
  }

  bool _run(void Function() change) {
    try {
      change();
      setState(() => _error = null);
      return true;
    } on FormatException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(() => _error = 'Could not save that change.');
    }
    return false;
  }

  void _add() {
    final text = _name.text;
    if (_run(() => store.addWhomOption(text))) _name.clear();
  }

  Future<void> _rename(WhomOption option) async {
    final controller = TextEditingController(text: option.label);
    final next = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Lg.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Rename',
          style: TextStyle(
            fontFamily: Lg.display,
            fontSize: 22,
            fontWeight: FontWeight.w600,
            color: Lg.charcoal,
          ),
        ),
        content: _NameField(
          controller: controller,
          autofocus: true,
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Lg.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text(
              'Save',
              style: TextStyle(
                color: Lg.goldDark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
    controller.dispose();
    if (next == null || next.trim() == option.label) return;
    _run(() => store.renameWhomOption(option.id, next));
  }

  Future<void> _remove(WhomOption option) async {
    final used = _usage[option.id] ?? 0;
    final ok = await lgConfirm(
      context,
      title: 'Remove ${option.label}?',
      body: used > 0
          ? '${option.label} leaves the picker. The $used goods already for ${option.label} keep their name.'
          : '${option.label} leaves the picker. You can bring them back any time.',
      confirm: 'Remove',
    );
    if (!ok || !mounted) return;
    _run(() => store.removeWhomOption(option.id));
  }

  @override
  Widget build(BuildContext context) {
    final active = [
      for (final o in store.whomOptions)
        if (o.active) o,
    ];
    final removed = [
      for (final o in store.whomOptions)
        if (!o.active) o,
    ];
    return Scaffold(
      backgroundColor: Lg.ivory,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFBF6EC), Lg.ivory],
          ),
        ),
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.arrow_back, color: Lg.charcoal),
                ),
              ),
              const LgEyebrow('Settings'),
              const SizedBox(height: 6),
              const LgTitle('For whom'),
              const SizedBox(height: 8),
              const Text(
                'Add, rename or reorder the people you buy for. Removing someone only hides them from the picker; their goods stay as they are.',
                style: TextStyle(
                  fontFamily: Lg.sans,
                  fontSize: 13.5,
                  height: 1.45,
                  color: Lg.muted,
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: _NameField(
                      controller: _name,
                      hint: 'New person',
                      onSubmitted: (_) => _add(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    height: 48,
                    child: LgButton(label: 'Add', onPressed: _add),
                  ),
                ],
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(
                    fontFamily: Lg.sans,
                    fontSize: 13,
                    color: Lg.coral,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              LgCard(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (var i = 0; i < active.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 1, color: Lg.line, indent: 18),
                      _WhomRow(
                        option: active[i],
                        used: _usage[active[i].id] ?? 0,
                        canUp: i > 0,
                        canDown: i < active.length - 1,
                        onUp: () =>
                            _run(() => store.moveWhomOption(active[i].id, -1)),
                        onDown: () =>
                            _run(() => store.moveWhomOption(active[i].id, 1)),
                        onRename: () => _rename(active[i]),
                        onRemove: active[i].id == 'me'
                            ? null
                            : () => _remove(active[i]),
                      ),
                    ],
                  ],
                ),
              ),
              if (removed.isNotEmpty) ...[
                const SizedBox(height: 22),
                const LgEyebrow('Removed', color: Lg.muted),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final o in removed)
                      ActionChip(
                        backgroundColor: Lg.panel,
                        side: const BorderSide(color: Lg.line),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                        avatar: const Icon(
                          Icons.undo_rounded,
                          size: 16,
                          color: Lg.goldDark,
                        ),
                        label: Text(
                          o.label,
                          style: const TextStyle(
                            fontFamily: Lg.sans,
                            fontSize: 12.5,
                            color: Lg.charcoal,
                          ),
                        ),
                        onPressed: () => _run(() => store.addWhomOption(o.label)),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                const Text(
                  'Tap a name to bring it back.',
                  style: TextStyle(
                    fontFamily: Lg.sans,
                    fontSize: 12,
                    color: Lg.muted,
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

class _NameField extends StatelessWidget {
  const _NameField({
    required this.controller,
    this.hint,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String? hint;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: color),
        );
    return TextField(
      controller: controller,
      autofocus: autofocus,
      maxLength: 40,
      textCapitalization: TextCapitalization.words,
      textInputAction: TextInputAction.done,
      onSubmitted: onSubmitted,
      style: const TextStyle(
        fontFamily: Lg.sans,
        fontSize: 14.5,
        color: Lg.charcoal,
      ),
      decoration: InputDecoration(
        hintText: hint,
        counterText: '',
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        enabledBorder: border(Lg.line),
        focusedBorder: border(Lg.gold),
      ),
    );
  }
}

class _WhomRow extends StatelessWidget {
  const _WhomRow({
    required this.option,
    required this.used,
    required this.canUp,
    required this.canDown,
    required this.onUp,
    required this.onDown,
    required this.onRename,
    required this.onRemove,
  });

  final WhomOption option;
  final int used;
  final bool canUp;
  final bool canDown;
  final VoidCallback onUp;
  final VoidCallback onDown;
  final VoidCallback onRename;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final color = whomColor(option);
    const iconSize = 20.0;
    return InkWell(
      onTap: onRename,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 6, 8),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                shape: BoxShape.circle,
                border: Border.all(color: color.withValues(alpha: 0.45)),
              ),
              child: Text(
                option.label.characters.first.toUpperCase(),
                style: TextStyle(
                  fontFamily: Lg.display,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Color.lerp(color, Lg.charcoal, 0.45),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    option.label,
                    style: const TextStyle(
                      fontFamily: Lg.sans,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: Lg.charcoal,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    used == 0
                        ? 'No goods yet · tap to rename'
                        : '$used good${used == 1 ? '' : 's'} · tap to rename',
                    style: const TextStyle(
                      fontFamily: Lg.sans,
                      fontSize: 12,
                      color: Lg.muted,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: canUp ? onUp : null,
              icon: const Icon(Icons.keyboard_arrow_up_rounded, size: iconSize),
              color: Lg.goldDark,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: canDown ? onDown : null,
              icon:
                  const Icon(Icons.keyboard_arrow_down_rounded, size: iconSize),
              color: Lg.goldDark,
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded, size: iconSize),
              color: Lg.coral,
              tooltip: onRemove == null ? 'Me always stays' : 'Remove',
            ),
          ],
        ),
      ),
    );
  }
}
