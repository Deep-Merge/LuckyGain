import 'package:flutter/material.dart';

import '../db/ledger_store.dart';
import '../money.dart';
import '../theme/lg_colors.dart';

class LgCard extends StatelessWidget {
  const LgCard({
    super.key,
    required this.child,
    this.padding,
    this.color,
    this.borderColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? color;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color ?? Lg.panel,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: borderColor ?? Lg.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A2A2F2B),
            blurRadius: 16,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(18, 16, 18, 16),
        child: child,
      ),
    );
  }
}

class LgEyebrow extends StatelessWidget {
  const LgEyebrow(this.text, {super.key, this.color = Lg.goldDark});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Text(
      text.toUpperCase(),
      style: TextStyle(
        fontFamily: Lg.sans,
        fontSize: 10,
        fontWeight: FontWeight.w600,
        letterSpacing: 1.4,
        color: color,
      ),
    );
  }
}

class LgTitle extends StatelessWidget {
  const LgTitle(this.text, {super.key, this.size = 28});

  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: Lg.display,
        fontSize: size,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.4,
        height: 1.15,
        color: Lg.charcoal,
      ),
    );
  }
}

class LgWalletCard extends StatelessWidget {
  const LgWalletCard({
    super.key,
    required this.cents,
    this.caption = 'Current on this phone',
    this.monthInCents,
    this.monthLabel,
  });

  final int cents;
  final String caption;
  final int? monthInCents;
  final String? monthLabel;

  @override
  Widget build(BuildContext context) {
    final tone = cents >= 0 ? Lg.emerald : Lg.coral;
    return LgCard(
      color: const Color(0xFFFFFBF4),
      borderColor: const Color(0x66C19A55),
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: Lg.goldSoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.account_balance_wallet_outlined,
              size: 20,
              color: Lg.goldDark,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const LgEyebrow('Wallet'),
                const SizedBox(height: 4),
                Text(
                  formatYuan(cents),
                  style: TextStyle(
                    fontFamily: Lg.display,
                    fontSize: 26,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                    letterSpacing: -0.4,
                    color: tone,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  monthInCents == null
                      ? caption
                      : '${monthLabel ?? 'This month'} in · ${formatYuanSigned(monthInCents!)}',
                  style: const TextStyle(
                    fontFamily: Lg.sans,
                    fontSize: 12,
                    color: Lg.muted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LgWalletStep extends StatelessWidget {
  const LgWalletStep({
    super.key,
    required this.beforeCents,
    required this.afterCents,
  });

  final int beforeCents;
  final int afterCents;

  @override
  Widget build(BuildContext context) {
    const base = TextStyle(
      fontFamily: Lg.sans,
      fontSize: 12,
      fontWeight: FontWeight.w600,
      color: Lg.muted,
      fontFeatures: [FontFeature.tabularFigures()],
    );
    return Text.rich(
      TextSpan(
        style: base,
        children: [
          TextSpan(text: formatYuan(beforeCents)),
          const TextSpan(text: '→'),
          TextSpan(
            text: formatYuan(afterCents),
            style: base.copyWith(
              color: afterCents >= 0 ? Lg.emerald : Lg.coral,
            ),
          ),
        ],
      ),
      maxLines: 1,
    );
  }
}

class LgRefundCard extends StatelessWidget {
  const LgRefundCard({
    super.key,
    required this.refund,
    this.compact = false,
    this.walletBeforeCents,
    this.walletAfterCents,
  });

  final ReturnRefund refund;
  final bool compact;
  final int? walletBeforeCents;
  final int? walletAfterCents;

  @override
  Widget build(BuildContext context) {
    final date = refund.occurredOn;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFFF4F8FC),
        borderRadius: BorderRadius.circular(compact ? 14 : 18),
        border: Border.all(color: const Color(0x334F87D4)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          compact ? 12 : 14,
          compact ? 10 : 12,
          compact ? 12 : 14,
          compact ? 10 : 12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: Lg.emeraldSoft,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Lg.emerald.withValues(alpha: 0.28),
                    ),
                  ),
                  child: const Text(
                    'Returned',
                    style: TextStyle(
                      fontFamily: Lg.sans,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.3,
                      color: Lg.emerald,
                    ),
                  ),
                ),
                if (date != null) ...[
                  const SizedBox(width: 8),
                  Text(
                    formatDotDate(date),
                    style: const TextStyle(
                      fontFamily: Lg.sans,
                      fontSize: 11.5,
                      color: Lg.muted,
                    ),
                  ),
                ],
              ],
            ),
            SizedBox(height: compact ? 8 : 10),
            _RefundLine(
              label: 'Refund',
              hint: 'Back to wallet',
              amount: refund.refundCents,
              color: Lg.azure,
            ),
            if (refund.feeCents > 0) ...[
              const SizedBox(height: 8),
              _RefundLine(
                label: 'Retrieve fee',
                hint: 'Kept from the refund',
                amount: -refund.feeCents,
                color: Lg.coral,
              ),
            ],
            if (walletBeforeCents != null && walletAfterCents != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: LgWalletStep(
                  beforeCents: walletBeforeCents!,
                  afterCents: walletAfterCents!,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RefundLine extends StatelessWidget {
  const _RefundLine({
    required this.label,
    required this.hint,
    required this.amount,
    required this.color,
  });

  final String label;
  final String hint;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontFamily: Lg.sans,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: color,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                hint,
                style: const TextStyle(
                  fontFamily: Lg.sans,
                  fontSize: 11,
                  color: Lg.muted,
                ),
              ),
            ],
          ),
        ),
        Text(
          formatYuanSigned(amount),
          style: TextStyle(
            fontFamily: Lg.sans,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: color,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class LgButton extends StatelessWidget {
  const LgButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.filled = true,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Lg.goldDark,
            ),
          )
        : Text(label);
    final style = ButtonStyle(
      elevation: const WidgetStatePropertyAll(0),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      textStyle: const WidgetStatePropertyAll(
        TextStyle(
          fontFamily: Lg.sans,
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    if (!filled) {
      return OutlinedButton(
        onPressed: busy ? null : onPressed,
        style: style.copyWith(
          foregroundColor: const WidgetStatePropertyAll(Lg.goldDark),
          side: const WidgetStatePropertyAll(
            BorderSide(color: Color(0x66C19A55)),
          ),
          backgroundColor: const WidgetStatePropertyAll(Color(0xCCFFFFFF)),
        ),
        child: child,
      );
    }
    return FilledButton(
      onPressed: busy ? null : onPressed,
      style: style.copyWith(
        foregroundColor: const WidgetStatePropertyAll(Color(0xFF7A5B1F)),
        backgroundColor: const WidgetStatePropertyAll(Lg.goldSoft),
      ),
      child: child,
    );
  }
}

Future<bool> lgConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String confirm,
}) {
  return showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Dismiss',
    barrierColor: const Color(0x662A2F2B),
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (context, animation, secondary) {
      return Dialog(
        backgroundColor: Lg.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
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
              const SizedBox(height: 8),
              Text(
                body,
                style: const TextStyle(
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
                    child: LgButton(
                      label: 'Cancel',
                      filled: false,
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: LgButton(
                      label: confirm,
                      onPressed: () => Navigator.pop(context, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondary, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1).animate(curved),
          child: child,
        ),
      );
    },
  ).then((value) => value ?? false);
}
