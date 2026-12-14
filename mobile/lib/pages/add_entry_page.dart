import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/ledger_store.dart';
import '../money.dart';
import '../theme/lg_colors.dart';

class AddChooser extends StatelessWidget {
  const AddChooser({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Lg.line,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Add',
              style: TextStyle(
                fontFamily: Lg.display,
                fontSize: 26,
                fontWeight: FontWeight.w600,
                color: Lg.charcoal,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'A purchase, or money coming into the wallet.',
              style: TextStyle(
                fontFamily: Lg.sans,
                fontSize: 13.5,
                color: Lg.muted,
              ),
            ),
            const SizedBox(height: 16),
            _AddOption(
              icon: Icons.shopping_bag_outlined,
              tint: Lg.goldDark,
              wash: Lg.goldSoft,
              title: 'Goods',
              body: 'Something you bought',
              onTap: () => Navigator.pop(context, 'good'),
            ),
            const SizedBox(height: 8),
            _AddOption(
              icon: Icons.south_west_rounded,
              tint: Lg.azure,
              wash: Lg.azureSoft,
              title: 'Wallet income',
              body: 'Salary or other money in',
              onTap: () => Navigator.pop(context, 'income'),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddOption extends StatelessWidget {
  const _AddOption({
    required this.icon,
    required this.tint,
    required this.wash,
    required this.title,
    required this.body,
    required this.onTap,
  });

  final IconData icon;
  final Color tint;
  final Color wash;
  final String title;
  final String body;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Lg.ivory,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Lg.line),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: wash,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: tint, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        fontFamily: Lg.sans,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: Lg.charcoal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      body,
                      style: const TextStyle(
                        fontFamily: Lg.sans,
                        fontSize: 12.5,
                        color: Lg.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: Lg.muted, size: 20),
            ],
          ),
        ),
      ),
    );
  }
}

class AddIncomePage extends StatefulWidget {
  const AddIncomePage({
    super.key,
    required this.store,
    required this.month,
    this.existing,
  });

  final LedgerStore store;
  final String month;
  final WalletIncome? existing;

  @override
  State<AddIncomePage> createState() => _AddIncomePageState();
}

class _AddIncomePageState extends State<AddIncomePage> {
  final _note = TextEditingController();
  final _amount = TextEditingController();
  late String _date;
  var _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing == null) {
      _date = dateInMonth(widget.month);
      return;
    }
    _note.text = existing.note;
    _amount.text = (existing.amountCents / 100).toStringAsFixed(2);
    _date = existing.occurredOn.length >= 10
        ? existing.occurredOn.substring(0, 10)
        : dateInMonth(widget.month);
  }

  @override
  void dispose() {
    _note.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final current = DateTime.tryParse(_date) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2018),
      lastDate: DateTime(2100),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Lg.charcoal,
              onPrimary: Lg.ivory,
              surface: Lg.panel,
              onSurface: Lg.charcoal,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked == null) return;
    setState(() {
      _date =
          '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    });
  }

  Future<void> _save() async {
    final cents = yuanToCents(_amount.text);
    if (cents == null || cents <= 0) {
      setState(() => _error = 'Enter an amount greater than zero.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final existing = widget.existing;
      if (existing == null) {
        widget.store.addWalletIncome(
          title: _note.text,
          amountCents: cents,
          occurredOn: _date,
        );
      } else {
        widget.store.updateWalletIncome(
          id: existing.id,
          title: _note.text,
          amountCents: cents,
          occurredOn: _date,
        );
      }
      if (!mounted) return;
      Navigator.pop(context, _date.substring(0, 7));
    } on FormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = error.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final salary = _note.text.trim() == 'Salary';
    final editing = widget.existing != null;
    return Scaffold(
      backgroundColor: Lg.ivory,
      body: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFF3F7FC), Lg.ivory, Lg.ivory],
            stops: [0, 0.38, 1],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 4, 20, 0),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.arrow_back, color: Lg.charcoal),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'WALLET',
                          style: TextStyle(
                            fontFamily: Lg.sans,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.6,
                            color: Lg.azure,
                          ),
                        ),
                        const SizedBox(height: 1),
                        Text(
                          editing ? 'Edit income' : 'Wallet income',
                          style: const TextStyle(
                            fontFamily: Lg.display,
                            fontSize: 26,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.4,
                            height: 1.05,
                            color: Lg.charcoal,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Lg.panel,
                        borderRadius: BorderRadius.circular(26),
                        border: Border.all(color: const Color(0x334F87D4)),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x144F87D4),
                            blurRadius: 28,
                            offset: Offset(0, 12),
                          ),
                        ],
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'AMOUNT',
                              style: TextStyle(
                                fontFamily: Lg.sans,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 1.4,
                                color: Lg.azure,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                const Text(
                                  '¥',
                                  style: TextStyle(
                                    fontFamily: Lg.display,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w600,
                                    color: Lg.azure,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _amount,
                                    autofocus: !editing,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    inputFormatters: [
                                      FilteringTextInputFormatter.allow(
                                        RegExp(r'[0-9.]'),
                                      ),
                                    ],
                                    style: const TextStyle(
                                      fontFamily: Lg.display,
                                      fontSize: 42,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: -1,
                                      height: 1,
                                      color: Lg.charcoal,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    cursorColor: Lg.azure,
                                    cursorHeight: 36,
                                    decoration: const InputDecoration(
                                      hintText: '0.00',
                                      hintStyle: TextStyle(
                                        fontFamily: Lg.display,
                                        fontSize: 42,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: -1,
                                        height: 1,
                                        color: Color(0xFFD5DEEA),
                                      ),
                                      border: InputBorder.none,
                                      isCollapsed: true,
                                      contentPadding: EdgeInsets.zero,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            const Text(
                              'Money coming into the wallet',
                              style: TextStyle(
                                fontFamily: Lg.sans,
                                fontSize: 13,
                                color: Lg.muted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: Lg.panel,
                        borderRadius: BorderRadius.circular(22),
                        border: Border.all(color: Lg.line),
                      ),
                      child: Column(
                        children: [
                          InkWell(
                            onTap: _pickDate,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(22),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                16,
                                14,
                                14,
                                14,
                              ),
                              child: Row(
                                children: [
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: Lg.azureSoft,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: const Icon(
                                      Icons.calendar_today_outlined,
                                      size: 16,
                                      color: Lg.azure,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  const Expanded(
                                    child: Text(
                                      'Date',
                                      style: TextStyle(
                                        fontFamily: Lg.sans,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: Lg.charcoal,
                                      ),
                                    ),
                                  ),
                                  Text(
                                    formatDotDate(_date),
                                    style: const TextStyle(
                                      fontFamily: Lg.sans,
                                      fontSize: 14.5,
                                      color: Lg.ink,
                                      fontFeatures: [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 2),
                                  const Icon(
                                    Icons.chevron_right,
                                    size: 18,
                                    color: Lg.muted,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const Divider(height: 1, color: Lg.line),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  width: 36,
                                  height: 36,
                                  margin: const EdgeInsets.only(top: 2),
                                  decoration: BoxDecoration(
                                    color: Lg.ivoryDeep,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.notes_rounded,
                                    size: 16,
                                    color: Lg.goldDark,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Text(
                                        'Note',
                                        style: TextStyle(
                                          fontFamily: Lg.sans,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: Lg.muted,
                                        ),
                                      ),
                                      TextField(
                                        controller: _note,
                                        textCapitalization:
                                            TextCapitalization.sentences,
                                        style: const TextStyle(
                                          fontFamily: Lg.sans,
                                          fontSize: 16,
                                          color: Lg.charcoal,
                                        ),
                                        cursorColor: Lg.goldDark,
                                        onChanged: (_) => setState(() {}),
                                        decoration: const InputDecoration(
                                          hintText: 'Salary, refund, gift…',
                                          hintStyle: TextStyle(
                                            fontFamily: Lg.sans,
                                            fontSize: 16,
                                            color: Color(0xFFC4BEB2),
                                          ),
                                          border: InputBorder.none,
                                          isCollapsed: true,
                                          contentPadding: EdgeInsets.symmetric(
                                            vertical: 6,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(64, 0, 16, 14),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: _Chip(
                                label: 'Salary',
                                selected: salary,
                                onTap: () {
                                  _note.text = salary ? '' : 'Salary';
                                  setState(() {});
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: Lg.coralSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          child: Text(
                            _error!,
                            style: const TextStyle(
                              fontFamily: Lg.sans,
                              fontSize: 13,
                              color: Lg.coral,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: _SaveButton(
                  busy: _busy,
                  label: editing ? 'Save changes' : 'Save income',
                  onTap: _save,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

String todayIso() {
  final now = DateTime.now();
  final month = now.month.toString().padLeft(2, '0');
  final day = now.day.toString().padLeft(2, '0');
  return '${now.year}-$month-$day';
}

String dateInMonth(String month) {
  final now = DateTime.now();
  final current = '${now.year}-${now.month.toString().padLeft(2, '0')}';
  if (month == current) {
    return '$current-${now.day.toString().padLeft(2, '0')}';
  }
  return '$month-01';
}

int? yuanToCents(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final value = double.tryParse(text);
  if (value == null || value < 0 || !value.isFinite) return null;
  return (value * 100).round();
}

class _Chip extends StatelessWidget {
  const _Chip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? Lg.emeraldSoft : Lg.panel,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? Lg.emerald : Lg.line),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: Lg.sans,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: selected ? Lg.emerald : Lg.charcoal,
            ),
          ),
        ),
      ),
    );
  }
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.busy,
    required this.label,
    required this.onTap,
  });

  final bool busy;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      width: double.infinity,
      child: FilledButton(
        onPressed: busy ? null : onTap,
        style: FilledButton.styleFrom(
          backgroundColor: Lg.charcoal,
          foregroundColor: Lg.ivory,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
        child: Text(
          busy ? 'Saving…' : label,
          style: const TextStyle(
            fontFamily: Lg.sans,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
