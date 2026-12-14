import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../db/ledger_store.dart';
import '../lock/app_lock.dart';
import '../money.dart';
import '../theme/lg_colors.dart';
import '../widgets/lg_motion.dart';
import '../widgets/lg_widgets.dart';
import 'add_entry_page.dart';
import 'good_detail_page.dart';

const _monthShort = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

class MonthHeaderAction {
  const MonthHeaderAction({
    required this.month,
    required this.year,
    required this.onPressed,
    required this.onAdd,
  });

  final String month;
  final String year;
  final VoidCallback onPressed;
  final VoidCallback onAdd;
}

class GoodsPage extends StatefulWidget {
  const GoodsPage({
    super.key,
    required this.store,
    required this.lock,
    required this.header,
  });

  final LedgerStore store;
  final AppLock lock;
  final ValueNotifier<MonthHeaderAction?> header;

  @override
  State<GoodsPage> createState() => _GoodsPageState();
}

class _GoodsPageState extends State<GoodsPage> {
  Map<String, int> _counts = const {};
  List<GoodRow> _goods = const [];
  Map<String, ReturnRefund> _returns = const {};
  List<WalletIncome> _income = const [];
  MonthLineWallets _lines = const MonthLineWallets();
  late String _month;
  final _checked = <String>{};
  var _selecting = false;

  @override
  void initState() {
    super.initState();
    _month = _todayMonth();
    widget.store.addListener(_onStore);
    _apply(preferLatest: true);
  }

  void _onStore() {
    if (!mounted) return;
    setState(() => _apply());
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStore);
    super.dispose();
  }

  String _todayMonth() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}';
  }

  void _apply({bool preferLatest = false}) {
    if (widget.store.dropGhosts()) {
      widget.store.refresh();
      return;
    }
    final counts = Map<String, int>.from(widget.store.goodsMonthCounts());
    for (final entry in widget.store.walletIncomeMonthCounts().entries) {
      counts[entry.key] = (counts[entry.key] ?? 0) + entry.value;
    }
    var month = _month;
    if (preferLatest && !counts.containsKey(month) && counts.isNotEmpty) {
      final latest = counts.keys.toList()..sort();
      month = latest.last;
    }
    _counts = counts;
    _month = month;
    _goods = widget.store.goodsInMonth(month);
    _returns = widget.store.returnRefundsFor(_goods);
    _income = widget.store.walletIncomeInMonth(month);
    _lines = widget.store.walletLinesForMonth(month);
    _checked.removeWhere((id) => _goods.every((good) => good.id != id));
    if (_checked.isEmpty) _selecting = false;
    _syncHeader();
  }

  void _syncHeader() {
    final year = int.parse(_month.substring(0, 4));
    final monthNum = int.parse(_month.substring(5, 7));
    final years = _counts.keys.map((key) => int.parse(key.substring(0, 4)));
    final nowYear = DateTime.now().year;
    final minYear = years.fold<int>(nowYear, (min, y) => y < min ? y : min);
    final maxYear = years.fold<int>(nowYear, (max, y) => y > max ? y : max);
    final action = MonthHeaderAction(
      month: _monthShort[monthNum - 1],
      year: '$year',
      onPressed: () => _openMonths(
        year: year,
        month: monthNum,
        minYear: minYear,
        maxYear: maxYear,
      ),
      onAdd: _chooseAdd,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.header.value = action;
    });
  }

  List<_MonthRow> _timeline() {
    final rows = <_MonthRow>[
      for (final good in _goods) _MonthRow.good(good, _month),
      for (final row in _income) _MonthRow.income(row),
    ];
    rows.sort((a, b) {
      final byDate = b.date.compareTo(a.date);
      if (byDate != 0) return byDate;
      return b.sortKey.compareTo(a.sortKey);
    });
    return rows;
  }

  void _reload() => setState(_apply);

  void _pick(int year, int month) {
    final key = '$year-${month.toString().padLeft(2, '0')}';
    if (key == _month) return;
    setState(() {
      _month = key;
      _checked.clear();
      _selecting = false;
    });
    _reload();
  }

  Future<void> _openMonths({
    required int year,
    required int month,
    required int minYear,
    required int maxYear,
  }) async {
    final picked = await showGeneralDialog<String>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close months',
      barrierColor: const Color(0x592A2F2B),
      transitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (context, _, _) => _MonthDrawer(
        year: year,
        month: month,
        minYear: minYear,
        maxYear: maxYear,
        counts: _counts,
      ),
      transitionBuilder: (context, animation, _, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        );
      },
    );
    if (picked == null || !mounted) return;
    final parts = picked.split('-');
    if (parts.length != 2) return;
    final nextYear = int.tryParse(parts[0]);
    final nextMonth = int.tryParse(parts[1]);
    if (nextYear == null || nextMonth == null) return;
    _pick(nextYear, nextMonth);
  }

  Future<void> _chooseAdd() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Lg.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => const AddChooser(),
    );
    if (!mounted || choice == null) return;
    final page = choice == 'income'
        ? AddIncomePage(store: widget.store, month: _month)
        : GoodDetailPage(
            store: widget.store,
            lock: widget.lock,
            creating: true,
            good: GoodRow(
              title: '',
              priceCents: 0,
              purchasedOn: todayIso(),
              whom: 'me',
              category: 'clothes',
            ),
          );
    final monthKey = await Navigator.of(
      context,
    ).push<String>(LgPageRoute<String>(builder: (_) => page));
    if (!mounted || monthKey == null || monthKey.length != 7) return;
    final parts = monthKey.split('-');
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null) return;
    _pick(year, month);
  }

  Future<void> _editIncome(WalletIncome row) async {
    final monthKey = await Navigator.of(context).push<String>(
      LgPageRoute<String>(
        builder: (_) =>
            AddIncomePage(store: widget.store, month: _month, existing: row),
      ),
    );
    if (!mounted || monthKey == null || monthKey.length != 7) return;
    final parts = monthKey.split('-');
    final year = int.tryParse(parts[0]);
    final month = int.tryParse(parts[1]);
    if (year == null || month == null) return;
    _pick(year, month);
  }

  Future<void> _open(GoodRow good) async {
    final saved = await Navigator.of(context).push<bool>(
      LgPageRoute<bool>(
        builder: (_) =>
            GoodDetailPage(store: widget.store, lock: widget.lock, good: good),
      ),
    );
    if (saved == true) _reload();
  }

  void _toggleAll() {
    final ids = _goods.map((good) => good.id).toList();
    setState(() {
      if (ids.isNotEmpty && ids.every(_checked.contains)) {
        _checked.clear();
        _selecting = false;
      } else {
        _selecting = true;
        _checked
          ..clear()
          ..addAll(ids);
      }
    });
  }

  void _beginSelect(String id) {
    HapticFeedback.selectionClick();
    setState(() {
      _selecting = true;
      _checked.add(id);
    });
  }

  void _toggleOne(String id) {
    setState(() {
      if (!_checked.add(id)) _checked.remove(id);
      if (_checked.isEmpty) _selecting = false;
    });
  }

  void _leaveSelect() {
    if (!_selecting && _checked.isEmpty) return;
    setState(() {
      _selecting = false;
      _checked.clear();
    });
  }

  Future<void> _confirmArrived(GoodRow good) async {
    final markArrived = !good.arrived;
    final yes = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Lg.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => _ArriveSheet(
        title: good.title,
        markArrived: markArrived,
      ),
    );
    if (yes != true || !mounted) return;
    widget.store.setGoodArrived(good.id, markArrived);
  }

  Future<void> _deleteSelected() async {
    final ids = _checked.toList();
    if (ids.isEmpty) return;
    final yes = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Lg.panel,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (context) => _DeleteSheet(count: ids.length),
    );
    if (yes != true || !mounted) return;
    widget.store.deleteGoods(ids);
    _leaveSelect();
  }

  @override
  Widget build(BuildContext context) {
    final allChecked =
        _goods.isNotEmpty && _goods.every((g) => _checked.contains(g.id));
    final picked = _goods.where((good) => _checked.contains(good.id)).toList();
    final counted = _selecting ? picked : _goods;
    final total = counted.fold<int>(0, (sum, good) => sum + good.priceCents);
    final off = counted.where((good) => !good.enabled).length;
    final stat = off == 0
        ? '${counted.length} · ${formatYuan(total)}'
        : '${counted.length} · ${formatYuan(total)} · $off off';

    return PopScope(
      canPop: !_selecting,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || !_selecting) return;
        _leaveSelect();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_selecting && _goods.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
                children: [
                  _Check(on: allChecked, onTap: _toggleAll),
                  const SizedBox(width: 10),
                  const Text(
                    'Select all',
                    style: TextStyle(
                      fontFamily: Lg.sans,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: Lg.charcoal,
                    ),
                  ),
                  const Spacer(),
                  if (picked.isNotEmpty) ...[
                    _DeleteKey(onTap: _deleteSelected),
                    const SizedBox(width: 10),
                  ],
                  Text(
                    stat,
                    style: TextStyle(
                      fontFamily: Lg.sans,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Lg.charcoal,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(20, _goods.isEmpty ? 8 : 0, 20, 28),
              children: [
                if (_goods.isEmpty && _income.isEmpty)
                  const _Empty(
                    title: 'Nothing this month',
                    body:
                        'Choose another month, or restore a desktop backup from Ledger.',
                  )
                else ...[
                  for (final row in _timeline()) ...[
                    if (row.income != null)
                      _IncomeTile(
                        row: row.income!,
                        wallet: _lines.income[row.income!.id],
                        onOpen: row.income!.editable
                            ? () => _editIncome(row.income!)
                            : null,
                      )
                    else
                      _GoodTile(
                        good: row.good!,
                        refund: _returns[row.good!.id],
                        wallet: _lines.goods[row.good!.id],
                        inPurchaseMonth: row.good!.purchasedOn.startsWith(
                          _month,
                        ),
                        selecting: _selecting,
                        checked: _checked.contains(row.good!.id),
                        onCheck: () => _toggleOne(row.good!.id),
                        onHold: () => _beginSelect(row.good!.id),
                        onOpen: () => _open(row.good!),
                        onToggleArrived: () => _confirmArrived(row.good!),
                      ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthRow {
  _MonthRow.good(GoodRow good, String month)
    : good = good,
      income = null,
      date = good.purchasedOn.startsWith(month)
          ? good.purchasedOn
          : (good.returnedOn ?? good.purchasedOn),
      sortKey = good.purchasedOn;

  _MonthRow.income(WalletIncome income)
    : good = null,
      income = income,
      date = income.occurredOn,
      sortKey = income.createdAt;

  final GoodRow? good;
  final WalletIncome? income;
  final String date;
  final String sortKey;
}

class _GoodTile extends StatelessWidget {
  const _GoodTile({
    required this.good,
    this.refund,
    this.wallet,
    this.inPurchaseMonth = true,
    required this.selecting,
    required this.checked,
    required this.onCheck,
    required this.onHold,
    required this.onOpen,
    required this.onToggleArrived,
  });

  final GoodRow good;
  final ReturnRefund? refund;
  final LineWallet? wallet;
  final bool inPurchaseMonth;
  final bool selecting;
  final bool checked;
  final VoidCallback onCheck;
  final VoidCallback onHold;
  final VoidCallback onOpen;
  final VoidCallback onToggleArrived;

  @override
  Widget build(BuildContext context) {
    final self = good.outsideWallet;
    final off = !good.enabled;
    final whom = whomLabel(good.whom == 'self' ? 'me' : good.whom);
    final returned = good.returnedOn != null;
    final before = inPurchaseMonth
        ? wallet?.beforeCents
        : (wallet?.beforeReturnCents ?? wallet?.beforeCents);
    final after = inPurchaseMonth
        ? wallet?.afterCents
        : (wallet?.afterReturnCents ?? wallet?.afterCents);
    return LgCard(
      padding: const EdgeInsets.fromLTRB(10, 10, 14, 10),
      color: off
          ? const Color(0xFFFFE4DC)
          : self
          ? const Color(0xFFF6EBD2)
          : returned
          ? const Color(0xFFF7FBFF)
          : null,
      borderColor: off
          ? Lg.coral
          : self
          ? Lg.gold
          : returned
          ? const Color(0x334F87D4)
          : null,
      child: Column(
        children: [
          Row(
            children: [
              if (selecting) ...[
                _Check(on: checked, onTap: onCheck),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: InkWell(
                  onTap: selecting ? onCheck : onOpen,
                  onLongPress: selecting ? null : onHold,
                  borderRadius: BorderRadius.circular(16),
                  child: Row(
                    children: [
                      GoodPhoto(dataUrl: good.imageDataUrl),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              good.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: Lg.sans,
                                fontWeight: FontWeight.w600,
                                fontSize: 14.5,
                                color: off
                                    ? const Color(0xFF8A6258)
                                    : Lg.charcoal,
                                decoration: off
                                    ? TextDecoration.lineThrough
                                    : null,
                                decorationColor: Lg.coral,
                              ),
                            ),
                            const SizedBox(height: 6),
                            GestureDetector(
                              onTap: onToggleArrived,
                              child: _Mark(
                                label: good.arrived ? 'ARRIVED' : 'WAITING',
                                color: good.arrived ? Lg.emerald : Lg.coral,
                                fill: good.arrived
                                    ? Lg.emeraldSoft
                                    : const Color(0xFFFFE4DC),
                                border: good.arrived ? Lg.emerald : Lg.coral,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Row(
                              children: [
                                Container(
                                  width: 18,
                                  height: 18,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: Lg.emeraldSoft,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Icon(
                                    goodCategoryOf(good.category).icon,
                                    size: 12,
                                    color: Lg.emerald,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    '${formatDotDate(good.purchasedOn)} · $whom',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontFamily: Lg.sans,
                                      fontSize: 12,
                                      color: Lg.muted,
                                    ),
                                  ),
                                ),
                                if (self) ...[
                                  const SizedBox(width: 6),
                                  const _Mark(
                                    label: 'SELF',
                                    color: Lg.goldDark,
                                    fill: Lg.goldSoft,
                                    border: Lg.gold,
                                  ),
                                ],
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _CountPill(on: good.enabled),
                          const SizedBox(height: 8),
                          _Yuan(
                            cents: -good.priceCents,
                            color: off ? const Color(0xFFB56A5C) : Lg.coral,
                            struck: off,
                          ),
                          if (good.enabled &&
                              before != null &&
                              after != null &&
                              before != after) ...[
                            const SizedBox(height: 4),
                            LgWalletStep(
                              beforeCents: before,
                              afterCents: after,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          if (refund != null) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(left: 30),
              child: LgRefundCard(
                refund: refund!,
                compact: true,
                walletBeforeCents: wallet?.beforeReturnCents,
                walletAfterCents: wallet?.afterReturnCents,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IncomeTile extends StatelessWidget {
  const _IncomeTile({required this.row, this.wallet, this.onOpen});

  final WalletIncome row;
  final WalletStep? wallet;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return LgCard(
      color: const Color(0xFFF4F8FC),
      borderColor: const Color(0x334F87D4),
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(22),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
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
                  Icons.south_west_rounded,
                  size: 18,
                  color: Lg.azure,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: Lg.sans,
                        fontWeight: FontWeight.w600,
                        fontSize: 14.5,
                        color: Lg.charcoal,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${formatDotDate(row.occurredOn)} · Wallet in',
                      style: const TextStyle(
                        fontFamily: Lg.sans,
                        fontSize: 12,
                        color: Lg.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _Yuan(cents: row.amountCents, color: Lg.azure, signed: true),
                  if (wallet != null) ...[
                    const SizedBox(height: 4),
                    LgWalletStep(
                      beforeCents: wallet!.beforeCents,
                      afterCents: wallet!.afterCents,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Mark extends StatelessWidget {
  const _Mark({
    required this.label,
    required this.color,
    required this.fill,
    required this.border,
  });

  final String label;
  final Color color;
  final Color fill;
  final Color border;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: Lg.sans,
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: color,
        ),
      ),
    );
  }
}

class _Yuan extends StatelessWidget {
  const _Yuan({
    required this.cents,
    required this.color,
    this.signed = false,
    this.struck = false,
  });

  final int? cents;
  final Color color;
  final bool signed;
  final bool struck;

  @override
  Widget build(BuildContext context) {
    return Text(
      cents == null
          ? '—'
          : signed
          ? formatYuanSigned(cents!)
          : formatYuan(cents!),
      style: TextStyle(
        fontFamily: Lg.sans,
        fontWeight: FontWeight.w600,
        fontSize: 13.5,
        color: color,
        decoration: struck ? TextDecoration.lineThrough : null,
        decorationColor: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    if (!on) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: Lg.coral,
          borderRadius: BorderRadius.circular(999),
        ),
        child: const Text(
          'OFF',
          style: TextStyle(
            fontFamily: Lg.sans,
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.6,
            color: Colors.white,
          ),
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: Lg.emeraldSoft,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Lg.emerald.withValues(alpha: 0.35)),
      ),
      child: const Text(
        'On',
        style: TextStyle(
          fontFamily: Lg.sans,
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: Lg.emerald,
        ),
      ),
    );
  }
}

class _Check extends StatelessWidget {
  const _Check({required this.on, required this.onTap});

  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        width: 22,
        height: 22,
        decoration: BoxDecoration(
          color: on ? Lg.goldDark : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: on ? Lg.goldDark : Lg.line, width: 1.4),
        ),
        child: on
            ? const Icon(Icons.check, size: 14, color: Colors.white)
            : null,
      ),
    );
  }
}

class _ArriveSheet extends StatelessWidget {
  const _ArriveSheet({required this.title, required this.markArrived});

  final String title;
  final bool markArrived;

  @override
  Widget build(BuildContext context) {
    final tone = markArrived ? Lg.emerald : Lg.charcoal;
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
            Text(
              markArrived ? 'Mark as arrived?' : 'Mark as waiting?',
              style: const TextStyle(
                fontFamily: Lg.display,
                fontSize: 26,
                fontWeight: FontWeight.w600,
                height: 1.1,
                color: Lg.charcoal,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: Lg.sans,
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: Lg.charcoal,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              markArrived
                  ? 'The badge changes to Arrived. The price stays as it is.'
                  : 'The badge changes to Waiting. The price stays as it is.',
              style: const TextStyle(
                fontFamily: Lg.sans,
                fontSize: 13.5,
                height: 1.35,
                color: Lg.muted,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context, false),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Lg.charcoal,
                        side: const BorderSide(color: Lg.line),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'No',
                        style: TextStyle(
                          fontFamily: Lg.sans,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 50,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, true),
                      style: FilledButton.styleFrom(
                        backgroundColor: tone,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'Yes',
                        style: TextStyle(
                          fontFamily: Lg.sans,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DeleteKey extends StatelessWidget {
  const _DeleteKey({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFFFE4DC),
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: const SizedBox(
          width: 34,
          height: 34,
          child: Icon(Icons.delete_outline, size: 18, color: Lg.coral),
        ),
      ),
    );
  }
}

class _DeleteSheet extends StatelessWidget {
  const _DeleteSheet({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final label = count == 1 ? 'this good' : '$count goods';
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
            Text(
              'Delete $label?',
              style: const TextStyle(
                fontFamily: Lg.display,
                fontSize: 26,
                fontWeight: FontWeight.w600,
                color: Lg.charcoal,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'They leave this month and the wallet. The next sync removes them on the computer too.',
              style: TextStyle(
                fontFamily: Lg.sans,
                fontSize: 13.5,
                height: 1.35,
                color: Lg.muted,
              ),
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, true),
                style: FilledButton.styleFrom(
                  backgroundColor: Lg.coral,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: const Text(
                  'Delete',
                  style: TextStyle(
                    fontFamily: Lg.sans,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              height: 46,
              child: TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    fontFamily: Lg.sans,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: Lg.muted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthDrawer extends StatefulWidget {
  const _MonthDrawer({
    required this.year,
    required this.month,
    required this.minYear,
    required this.maxYear,
    required this.counts,
  });

  final int year;
  final int month;
  final int minYear;
  final int maxYear;
  final Map<String, int> counts;

  @override
  State<_MonthDrawer> createState() => _MonthDrawerState();
}

class _MonthDrawerState extends State<_MonthDrawer> {
  late int _year;

  @override
  void initState() {
    super.initState();
    _year = widget.year;
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width * 0.78;
    return Align(
      alignment: Alignment.centerLeft,
      child: Material(
        color: Lg.panel,
        borderRadius: const BorderRadius.horizontal(right: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: width.clamp(240.0, 320.0),
          height: MediaQuery.sizeOf(context).height,
          child: SafeArea(
            child: Column(
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: _year <= widget.minYear
                          ? null
                          : () => setState(() => _year--),
                      icon: const Icon(Icons.chevron_left, color: Lg.charcoal),
                    ),
                    Expanded(
                      child: Text(
                        '$_year',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontFamily: Lg.display,
                          fontSize: 24,
                          fontWeight: FontWeight.w600,
                          color: Lg.charcoal,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _year >= widget.maxYear
                          ? null
                          : () => setState(() => _year++),
                      icon: const Icon(Icons.chevron_right, color: Lg.charcoal),
                    ),
                  ],
                ),
                const Divider(height: 1, color: Lg.line),
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    itemCount: 12,
                    itemBuilder: (context, index) {
                      final month = index + 1;
                      final key = '$_year-${month.toString().padLeft(2, '0')}';
                      final count = widget.counts[key] ?? 0;
                      final selected =
                          _year == widget.year && month == widget.month;
                      return Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 3,
                        ),
                        child: Material(
                          color: selected ? Lg.goldSoft : Colors.transparent,
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: () => Navigator.pop(context, key),
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 13,
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      _monthNames[index],
                                      style: TextStyle(
                                        fontFamily: Lg.sans,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                        color: selected
                                            ? Lg.goldDark
                                            : count == 0
                                            ? Lg.muted
                                            : Lg.charcoal,
                                      ),
                                    ),
                                  ),
                                  if (count > 0)
                                    Text(
                                      '$count',
                                      style: TextStyle(
                                        fontFamily: Lg.sans,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                        color: selected
                                            ? Lg.goldDark
                                            : Lg.muted,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.title, required this.body});

  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return LgCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontFamily: Lg.display,
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: Lg.charcoal,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: const TextStyle(
              fontFamily: Lg.sans,
              fontSize: 13.5,
              height: 1.45,
              color: Lg.muted,
            ),
          ),
        ],
      ),
    );
  }
}
