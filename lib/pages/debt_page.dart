/// 统计页的「还款」视图（对齐 PWA `src/components/Debt.tsx`）：
/// 负债总览、还款日历、还款进度、还款预测，以及「还款计划」「记录还款」两个弹层。
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/charts.dart';
import '../widgets/common_ui.dart';
import 'repayment_calendar.dart';

const List<int> _quickPayments = <int>[500, 1000, 2000, 3000, 5000];
const List<int> _quickDueDays = <int>[1, 5, 10, 15, 20, 25, 31];
const List<FontFeature> _tabular = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// 年利率的展示文本：整数不带小数点
String _aprText(double apr) {
  if (apr <= 0) return '';
  return apr % 1 == 0 ? apr.toInt().toString() : apr.toString();
}

/// 主卡里「较上月」这类淡色说明文字
TextStyle _faintStyle(
  AppColors colors, {
  double fontSize = 11,
  double height = 1.45,
  Color? color,
}) {
  return TextStyle(
    color: color ?? Colors.white.withValues(alpha: 0.55),
    fontSize: fontSize,
    height: height,
    fontFeatures: _tabular,
  );
}

class DebtPage extends StatefulWidget {
  const DebtPage({super.key, this.onOpenSettings});

  /// 没有任何负债账户时，「去添加账户」跳到设置页
  final VoidCallback? onOpenSettings;

  @override
  State<DebtPage> createState() => _DebtPageState();
}

class _DebtSnapshot {
  const _DebtSnapshot({
    required this.data,
    required this.summary,
    required this.projection,
  });

  final AppData data;
  final DebtSummary summary;
  final List<DebtProjectionPoint> projection;
}

class _DebtPageState extends State<DebtPage> {
  _DebtSnapshot? _snapshot;

  _DebtSnapshot _resolveSnapshot(AppData data) {
    final prev = _snapshot;
    if (prev != null && identical(prev.data, data)) {
      return prev;
    }
    final summary = debtSummary(data);
    final projection = debtProjection(summary.items, maxMonths: 600);
    final next = _DebtSnapshot(
      data: data,
      summary: summary,
      projection: projection,
    );
    _snapshot = next;
    return next;
  }

  /// 打开某个账户的还款计划（从日历点进来时只拿到账户，这里补齐当前欠款等数据）
  Future<void> _openPlan(Account account) async {
    final AppStore store = StoreScope.of(context);
    final DebtSummary summary = _resolveSnapshot(store.data).summary;
    final DebtItem? found = summary.items
        .where((DebtItem i) => i.account.id == account.id)
        .firstOrNull;
    final DebtItem item;
    if (found != null) {
      item = found;
    } else {
      if (account.archived ||
          accountNature(account) != AccountNature.liability) {
        return;
      }
      item = DebtItem(
        account: account,
        owed: 0,
        principal: 0,
        repaid: 0,
        progress: 0,
        monthlyPayment: 0,
        paymentSource: PaymentSource.none,
        avgReduction: 0,
        forecast: forecastPayoff(0, 0),
        repaidThisMonth: 0,
        settled: true,
        overPrincipal: false,
      );
    }
    await showAppSheet<void>(
      context: context,
      title: '还款计划',
      subtitle: '${item.account.name} · 当前欠款 ${yuan(item.owed)}',
      builder: (BuildContext sheetContext) => _DebtPlanForm(item: item),
    );
  }

  /// 打开「记录还款」
  Future<void> _openRepay(RepaymentItem item) async {
    await showAppSheet<void>(
      context: context,
      title: '记录还款',
      subtitle: '${item.account.name} · 待还 ${yuan(item.remainingAmount)}',
      builder: (BuildContext sheetContext) => _RepayForm(item: item),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AppData data = StoreScope.of(context).data;
    final _DebtSnapshot snap = _resolveSnapshot(data);
    final DebtSummary summary = snap.summary;
    final List<DebtProjectionPoint> projection = snap.projection;
    final List<Account> activeLiabilities = data.accounts
        .where(
          (Account a) =>
              !a.archived && accountNature(a) == AccountNature.liability,
        )
        .toList();
    final List<DebtItem> cards = summary.items;
    final int settledCount = cards.where((DebtItem i) => i.settled).length;

    if (cards.isEmpty && activeLiabilities.isEmpty) {
      return EmptyState(
        icon: 'credit-card',
        title: '还没有负债账户',
        hint: '添加信用卡、房贷或借款账户后，这里会显示还款日历、进度，并预测何时还清',
        action: widget.onOpenSettings != null ? '去添加账户' : null,
        onAction: widget.onOpenSettings,
      );
    }

    final int percent = (summary.progress * 100).round();
    final int? monthsLeft = summary.monthsLeft;
    final String? payoffDate = summary.payoffDate;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (cards.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: GradientHeroCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          summary.settled ? '负债已还清' : '总欠款',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.62),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            letterSpacing: 0.24,
                            height: 1.45,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '截至今天',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6),
                          fontSize: 11.5,
                          height: 1.45,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text.rich(
                      TextSpan(
                        children: <InlineSpan>[
                          const TextSpan(
                            text: '¥',
                            style: TextStyle(
                              fontSize: 19,
                              fontWeight: FontWeight.w600,
                              color: Colors.white,
                            ),
                          ),
                          TextSpan(
                            text: formatMoney(summary.totalOwed),
                            style: const TextStyle(
                              fontSize: 40,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -1.2,
                            ),
                          ),
                        ],
                      ),
                      maxLines: 1,
                      style: const TextStyle(
                        color: Colors.white,
                        height: 1.12,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _DebtTrack(percent: percent),
                  const SizedBox(height: 10),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Expanded(
                        child: _HeroMeta(
                          label: '已还',
                          value: '$percent%',
                          colors: colors,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HeroMeta(
                          label: '起始本金',
                          value: yuan(summary.totalPrincipal, decimals: 0),
                          colors: colors,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _HeroMeta(
                          label: '本月已还',
                          value: yuan(summary.repaidThisMonth, decimals: 0),
                          colors: colors,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.only(top: 10),
                    decoration: BoxDecoration(
                      border: Border(
                        top: BorderSide(
                          color: Colors.white.withValues(alpha: 0.1),
                        ),
                      ),
                    ),
                    child: _DebtForecastLine(
                      monthsLeft: monthsLeft,
                      payoffDate: payoffDate,
                      settled: summary.settled,
                    ),
                  ),
                ],
              ),
            ),
          ),

        RepaymentCalendar(
          onEditAccount: _openPlan,
          onRepay: _openRepay,
        ),

        if (cards.isNotEmpty) ...<Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 20, 4, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    '还款进度',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      height: 1.45,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    '${settledCount > 0 ? '$settledCount 项已还清 · ' : ''}共 ${cards.length} 项',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: colors.text3,
                      fontSize: 11.5,
                      height: 1.45,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
              ],
            ),
          ),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                for (var i = 0; i < cards.length; i++) ...<Widget>[
                  if (i > 0) Divider(height: 1, color: colors.line),
                  _DebtRow(
                    item: cards[i],
                    onTap: () => _openPlan(cards[i].account),
                  ),
                ],
              ],
            ),
          ),
        ],

        if (projection.length > 2)
          AppCard(
            margin: const EdgeInsets.only(top: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Expanded(child: AppCardTitle('还款预测')),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        monthsLeft == null ? '无法按当前计划还清' : '$monthsLeft 个月',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.right,
                        style: TextStyle(
                          color: colors.text3,
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          height: 1.45,
                          fontFeatures: _tabular,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                DebtForecastChart(data: projection),
                const SizedBox(height: 10),
                Text(
                  monthsLeft != null && payoffDate != null
                      ? '按当前还款计划，预计 ${monthLabel(payoffDate)} 还清${summary.totalInterest > 0 ? '，期间利息约 ${yuan(summary.totalInterest, decimals: 0)}' : ''}。'
                      : '有负债的月供低于利息或尚未设置月供，按当前计划无法还清。',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.text3,
                    fontSize: 11.5,
                    height: 1.6,
                  ),
                ),
              ],
            ),
          ),

        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 0),
          child: Text(
            '还款进度按「起始本金 − 当前欠款」计算；转入负债账户的转账、收入都算还款，消费和转出会增加欠款。',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.text3, fontSize: 11, height: 1.7),
          ),
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* 主卡零件                                                             */
/* ------------------------------------------------------------------ */

/// `.debt-hero__track`：绿色渐变的还款进度轨道。
class _DebtTrack extends StatelessWidget {
  const _DebtTrack({required this.percent});

  final int percent;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 7,
        color: Colors.white.withValues(alpha: 0.16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: FractionallySizedBox(
            widthFactor: clampDouble(percent / 100, 0, 1),
            heightFactor: 1,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: <Color>[Color(0xFF6EE7B7), Color(0xFF34D399)],
                ),
              ),
              child: SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.debt-hero__meta`：已还 / 起始本金 / 本月已还
class _HeroMeta extends StatelessWidget {
  const _HeroMeta({
    required this.label,
    required this.value,
    required this.colors,
  });

  final String label;
  final String value;
  final AppColors colors;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: _faintStyle(colors),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            height: 1.45,
            fontFeatures: _tabular,
          ),
        ),
      ],
    );
  }
}

/// `.debt-hero__forecast`：预计何时还清 / 已还清 / 还没有月供
class _DebtForecastLine extends StatelessWidget {
  const _DebtForecastLine({
    required this.monthsLeft,
    required this.payoffDate,
    required this.settled,
  });

  final int? monthsLeft;
  final String? payoffDate;
  final bool settled;

  @override
  Widget build(BuildContext context) {
    const Color iconColor = Color(0xFFA7F3D0);
    const TextStyle text = TextStyle(
      color: Colors.white,
      fontSize: 12,
      height: 1.45,
      fontFeatures: _tabular,
    );
    if (settled) {
      return const Row(
        children: <Widget>[
          AppIcon('check', size: 15, color: iconColor),
          SizedBox(width: 6),
          Expanded(
            child: Text('所有负债已还清', maxLines: 1, overflow: TextOverflow.ellipsis, style: text),
          ),
        ],
      );
    }
    if (monthsLeft != null && payoffDate != null) {
      return Row(
        children: <Widget>[
          const AppIcon('sparkle', size: 15, color: iconColor),
          const SizedBox(width: 6),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: text.copyWith(
                  color: Colors.white.withValues(alpha: 0.72),
                ),
                children: <InlineSpan>[
                  const TextSpan(text: '预计 '),
                  TextSpan(
                    text: monthLabel(payoffDate!),
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  TextSpan(text: ' 还清，还需 $monthsLeft 个月'),
                ],
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }
    return const Row(
      children: <Widget>[
        AppIcon('info', size: 15, color: iconColor),
        SizedBox(width: 6),
        Expanded(
          child: Text(
            '还没有可用的每月还款额，先给每项负债设置计划',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: text,
          ),
        ),
      ],
    );
  }
}

/* ------------------------------------------------------------------ */
/* 还款进度行                                                           */
/* ------------------------------------------------------------------ */

/// `.debt-row`：一项负债的进度、月供与预测。
class _DebtRow extends StatelessWidget {
  const _DebtRow({required this.item, required this.onTap});

  final DebtItem item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final DebtPlan? plan = item.plan;
    final int percent = (item.progress * 100).round();
    final String forecastLabel = item.settled
        ? '已还清'
        : item.forecast.months != null && item.forecast.date != null
        ? '${monthLabel(item.forecast.date!)}还清'
        : item.monthlyPayment > 0
        ? '按当前月供无法还清'
        : '未设置月供';

    final String sub =
        '${item.account.dueDay != null ? '每月 ${item.account.dueDay} 日还款 · ' : ''}'
        '${item.monthlyPayment > 0 ? '每月 ${yuan(item.monthlyPayment, decimals: 0)}${item.paymentSource == PaymentSource.history ? '（按近 6 个月估算）' : ''}' : '点开设置每月还款额'}'
        '${plan != null && plan.apr > 0 ? ' · 年利率 ${_aprText(plan.apr)}%' : ''}'
        '${plan?.targetDate != null ? ' · 目标 ${monthLabel(plan!.targetDate!)}' : ''}';

    final Widget row = InkWell(
      onTap: onTap,
      hoverColor: colors.text.withValues(alpha: 0.03),
      highlightColor: colors.surface2,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.expense.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: AppIcon(
                  accountIcon(item.account.kind),
                  size: 18,
                  color: colors.expense,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      // 名称 + 标签占 4/7，金额占 3/7：金额再大也只会整体缩小，
                      // 不会把标签挤出屏幕
                      Expanded(
                        flex: 4,
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: <Widget>[
                            Text(
                              item.account.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.text,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                height: 1.45,
                              ),
                            ),
                            if (item.account.archived)
                              const AppTag(text: '已归档'),
                            if (item.settled)
                              AppTag(text: '已还清', color: colors.income),
                            if (plan == null && !item.settled)
                              const AppTag(text: '未设计划'),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Text(
                            item.settled ? '¥0.00' : signedYuan(-item.owed),
                            maxLines: 1,
                            style: TextStyle(
                              color: item.settled ? colors.text2 : colors.expense,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              height: 1.45,
                              fontFeatures: _tabular,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  AppProgressBar(
                    value: percent.toDouble(),
                    danger: item.overPrincipal,
                    color: item.settled ? colors.income : null,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          '已还 $percent%${item.overPrincipal ? '（欠款高于起始本金）' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text3,
                            fontSize: 11,
                            height: 1.45,
                            fontFeatures: _tabular,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 110),
                        child: Text(
                          forecastLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: colors.text3,
                            fontSize: 11,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    sub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text3,
                      fontSize: 11,
                      height: 1.45,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AppIcon('chevron-right', size: 16, color: colors.text3),
          ],
        ),
      ),
    );

    return item.settled ? Opacity(opacity: 0.72, child: row) : row;
  }
}

/* ------------------------------------------------------------------ */
/* 还款计划表单                                                         */
/* ------------------------------------------------------------------ */

class _DebtPlanForm extends StatefulWidget {
  const _DebtPlanForm({required this.item});

  final DebtItem item;

  @override
  State<_DebtPlanForm> createState() => _DebtPlanFormState();
}

class _DebtPlanFormState extends State<_DebtPlanForm> {
  late final TextEditingController _dueDayCtrl;
  late final TextEditingController _principalCtrl;
  late final TextEditingController _paymentCtrl;
  late final TextEditingController _aprCtrl;
  late final String _initialPrincipalText;
  String _target = '';

  @override
  void initState() {
    super.initState();
    final DebtItem item = widget.item;
    final DebtPlan? plan = item.plan;
    _dueDayCtrl = TextEditingController(
      text: item.account.dueDay == null ? '' : '${item.account.dueDay}',
    );
    _principalCtrl = TextEditingController(
      text: item.principal > 0 ? centsToInput(item.principal) : '',
    );
    _paymentCtrl = TextEditingController(
      text: plan != null && plan.monthlyPayment > 0
          ? centsToInput(plan.monthlyPayment)
          : '',
    );
    _aprCtrl = TextEditingController(text: _aprText(plan?.apr ?? 0));
    _initialPrincipalText = _principalCtrl.text;
    _target = plan?.targetDate ?? '';
  }

  @override
  void dispose() {
    _dueDayCtrl.dispose();
    _principalCtrl.dispose();
    _paymentCtrl.dispose();
    _aprCtrl.dispose();
    super.dispose();
  }

  DebtItem _resolveLiveItem(AppStore store) {
    final String accountId = widget.item.account.id;
    final DebtSummary summary = debtSummary(store.data);
    for (final DebtItem candidate in summary.items) {
      if (candidate.account.id == accountId) {
        return candidate;
      }
    }
    for (final Account acc in store.data.accounts) {
      if (acc.id == accountId) {
        return DebtItem(
          account: acc,
          owed: 0,
          principal: 0,
          repaid: 0,
          progress: 0,
          monthlyPayment: 0,
          paymentSource: PaymentSource.none,
          avgReduction: 0,
          forecast: forecastPayoff(0, 0),
          repaidThisMonth: 0,
          settled: true,
          overPrincipal: false,
        );
      }
    }
    return widget.item;
  }

  Future<void> _pickTarget() async {
    final String? picked = await showAppSheet<String>(
      context: context,
      title: '目标还清月份',
      builder: (BuildContext sheetContext) =>
          _MonthPicker(initial: _target.isEmpty ? null : _target),
    );
    if (!mounted || picked == null) return;
    setState(() => _target = picked);
  }

  void _submit(AppStore store) {
    if (!guardWritableStore(context, store)) return;
    final String accountId = widget.item.account.id;
    if (!store.data.accounts.any((Account a) => a.id == accountId)) {
      showAppToast(context, '该账户已不存在', tone: ToastTone.warn);
      Navigator.of(context).pop();
      return;
    }
    final DebtItem item = _resolveLiveItem(store);
    final String rawDue = _dueDayCtrl.text.trim();
    int? parsedDueDay;
    if (rawDue.isNotEmpty) {
      final int? n = int.tryParse(rawDue);
      if (n == null || n < 1 || n > 31) {
        showAppToast(context, '每月还款日请填写 1 到 31 之间的整数', tone: ToastTone.warn);
        return;
      }
      parsedDueDay = n;
    }

    final int principalCents = parseAmountText(_principalCtrl.text);
    final int paymentVal = parseAmountText(_paymentCtrl.text);
    final double rawApr = double.tryParse(_aprCtrl.text) ?? 0;
    final double aprVal = rawApr.isFinite ? clampDouble(rawApr, 0, 100) : 0;
    final bool dueDayChanged = parsedDueDay != item.account.dueDay;
    final bool shouldSavePlan =
        item.plan != null ||
        _principalCtrl.text != _initialPrincipalText ||
        paymentVal > 0 ||
        aprVal > 0 ||
        _target.isNotEmpty;

    if (shouldSavePlan && principalCents <= 0) {
      showAppToast(context, '请填写起始本金', tone: ToastTone.warn);
      return;
    }
    if (!shouldSavePlan && !dueDayChanged) {
      if (item.plan == null) {
        showAppToast(
          context,
          parsedDueDay == null
              ? '请填写每月还款日或还款计划'
              : '请修改还款日，或填写起始本金来创建还款计划',
          tone: ToastTone.warn,
        );
        return;
      }
    }

    store.saveDebtAccountAndPlan(
      accountId,
      updateDueDay: dueDayChanged,
      dueDay: parsedDueDay,
      savePlan: shouldSavePlan,
      principal: principalCents,
      monthlyPayment: paymentVal,
      apr: aprVal,
      targetDate: _target.isNotEmpty ? _target : null,
    );
    HapticFeedback.lightImpact();
    showAppToast(context, shouldSavePlan ? '还款计划已保存' : '还款日已保存');
    Navigator.of(context).pop();
  }

  Future<void> _remove(AppStore store) async {
    if (!guardWritableStore(context, store)) return;
    final String accountId = widget.item.account.id;
    final DebtItem live = _resolveLiveItem(store);
    final bool ok = await showAppConfirm(
      context,
      title: '删除「${live.account.name}」的还款计划？',
      message: '只删除计划和预测，不影响账户和账单。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (!guardWritableStore(context, store)) return;
    if (!store.data.accounts.any((Account a) => a.id == accountId)) {
      showAppToast(context, '该账户已不存在', tone: ToastTone.warn);
      Navigator.of(context).pop();
      return;
    }
    store.deleteDebtPlan(accountId);
    showAppToast(context, '还款计划已删除');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AppStore store = StoreScope.of(context);
    final DebtItem item = _resolveLiveItem(store);
    final String dueDayText = _dueDayCtrl.text;
    final String paymentText = _paymentCtrl.text;

    // 实时预览：没填月供时按近 6 个月平均估算
    final double rawApr = double.tryParse(_aprCtrl.text) ?? 0;
    final double apr = rawApr.isFinite ? clampDouble(rawApr, 0, 100) : 0;
    final int parsedPay = parseAmountText(paymentText);
    final int paymentCents = parsedPay > 0 ? parsedPay : item.avgReduction;
    final PayoffForecast forecast = forecastPayoff(
      item.owed,
      paymentCents,
      aprPercent: apr,
    );
    final String? forecastDate = forecast.date;
    final String? targetLate =
        item.owed > 0 &&
            forecastDate != null &&
            _target.isNotEmpty &&
            _target.compareTo(forecastDate) < 0
        ? _target
        : null;
    final int needed = item.owed > 0 && _target.isNotEmpty
        ? suggestPayment(item.owed, _target, apr)
        : 0;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const _FieldLabel('每月还款日（1-31，用于还款日历）'),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.lineStrong),
              ),
              child: Row(
                children: <Widget>[
                  Text(
                    '每月',
                    style: TextStyle(color: colors.text2, fontSize: 13.5),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 56,
                    child: Semantics(
                      label: '每月还款日',
                      child: TextField(
                        controller: _dueDayCtrl,
                        keyboardType: TextInputType.number,
                        textAlign: TextAlign.center,
                        maxLength: 2,
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(2),
                          const DueDayTextFormatter(),
                        ],
                        onChanged: (String _) => setState(() {}),
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          height: 1.45,
                          fontFeatures: _tabular,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          isDense: true,
                          counterText: '',
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          hintText: '不设',
                          hintStyle: TextStyle(
                            color: colors.text3,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                  Text(
                    '日',
                    style: TextStyle(color: colors.text2, fontSize: 13.5),
                  ),
                  if (dueDayText.isNotEmpty) ...<Widget>[
                    const Spacer(),
                    _TextButton(
                      label: '清除',
                      onTap: () => setState(_dueDayCtrl.clear),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final int d in _quickDueDays)
                  AppChip(
                    label: d == 31 ? '月末' : '$d日',
                    small: true,
                    active: dueDayText == '$d',
                    onTap: () => setState(() => _dueDayCtrl.text = '$d'),
                  ),
              ],
            ),
            const SizedBox(height: 14),

            const _FieldLabel('起始本金（用来算还款进度）'),
            const SizedBox(height: 8),
            AmountField(
              controller: _principalCtrl,
              placeholder: '0.00',
              onChanged: (String _) => setState(() {}),
            ),
            const SizedBox(height: 14),

            const _FieldLabel('每月还款额'),
            const SizedBox(height: 8),
            AmountField(
              controller: _paymentCtrl,
              placeholder: '留空按近 6 个月平均',
              onChanged: (String _) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: <Widget>[
                for (final int v in _quickPayments)
                  AppChip(
                    label: '¥$v',
                    small: true,
                    active: paymentText == '$v',
                    onTap: () => setState(() => _paymentCtrl.text = '$v'),
                  ),
              ],
            ),
            if (item.paymentSource == PaymentSource.history && paymentText.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '近 6 个月平均每月还款约 ${yuan(item.avgReduction, decimals: 0)}',
                  style: TextStyle(
                    color: colors.text3,
                    fontSize: 11.5,
                    height: 1.55,
                    fontFeatures: _tabular,
                  ),
                ),
              ),
            const SizedBox(height: 14),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _FieldLabel('年利率 %'),
                    const SizedBox(height: 8),
                    Semantics(
                      label: '年利率',
                      child: TextField(
                        controller: _aprCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: <TextInputFormatter>[
                          FilteringTextInputFormatter.allow(RegExp(r'[\d.]')),
                          const _AprFormatter(),
                        ],
                        onChanged: (String _) => setState(() {}),
                        style: TextStyle(color: colors.text, fontSize: 15),
                        decoration: const InputDecoration(hintText: '0'),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    const _FieldLabel('目标还清月份'),
                    const SizedBox(height: 8),
                    _TapField(
                      icon: 'calendar',
                      semanticLabel: '目标还清月份',
                      text: _target.isEmpty ? '不设' : monthLabel(_target),
                      placeholder: _target.isEmpty,
                      onTap: _pickTarget,
                    ),
                  ],
                ),
              ),
              ],
            ),
            const SizedBox(height: 14),

            _DebtPreview(
              owed: item.owed,
              forecast: forecast,
              paymentCents: paymentCents,
            ),
            if (targetLate != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '按当前计划会比目标 ${monthLabel(targetLate)} 晚，需要把月供提高到 ${needed > 0 ? yuan(needed, decimals: 0) : '—'}。',
                  style: TextStyle(
                    color: colors.text3,
                    fontSize: 11.5,
                    height: 1.55,
                  ),
                ),
              ),
            const SizedBox(height: 14),

            AppButton(
              label: '保存计划',
              block: true,
              tall: true,
              onPressed: () => _submit(store),
            ),
            if (item.plan != null)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: _TextButton(
                    label: '删除计划',
                    icon: 'trash',
                    color: colors.danger,
                    onTap: () => _remove(store),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// `.field__label`
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.colors.text3,
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.45,
      ),
    );
  }
}

/// `.text-btn` / `.link-danger`：小文字按钮
class _TextButton extends StatelessWidget {
  const _TextButton({
    required this.label,
    required this.onTap,
    this.icon,
    this.color,
  });

  final String label;
  final VoidCallback onTap;
  final String? icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color tint = color ?? colors.primary;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: tint.withValues(alpha: 0.08),
          highlightColor: tint.withValues(alpha: 0.14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (icon != null) ...<Widget>[
                  AppIcon(icon!, size: 14, color: tint),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: tint,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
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

/// 和输入框同款的只读字段，点击后弹选择器（月份 / 日期）。
class _TapField extends StatelessWidget {
  const _TapField({
    required this.icon,
    required this.semanticLabel,
    required this.text,
    required this.placeholder,
    required this.onTap,
  });

  final String icon;
  final String semanticLabel;
  final String text;
  final bool placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final BorderRadius radius = BorderRadius.circular(12);
    return Semantics(
      button: true,
      label: semanticLabel,
      value: text,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: colors.line),
        ),
        child: Material(
          color: colors.surface2,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              child: Row(
                children: <Widget>[
                  AppIcon(icon, size: 16, color: colors.text3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      text,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: placeholder ? colors.text3 : colors.text,
                        fontSize: 15,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.debt-preview`：按当前填写的月供 / 利率实时预测还清时间。
class _DebtPreview extends StatelessWidget {
  const _DebtPreview({
    required this.owed,
    required this.forecast,
    required this.paymentCents,
  });

  final int owed;
  final PayoffForecast forecast;
  final int paymentCents;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final bool warn = !forecast.feasible;
    final Color tint = warn ? colors.warn : colors.primary;
    final String? date = forecast.date;

    final String icon;
    final List<InlineSpan> spans;
    if (owed <= 0) {
      icon = 'check';
      spans = const <InlineSpan>[TextSpan(text: '这项负债已经还清了')];
    } else if (forecast.feasible && date != null) {
      icon = 'sparkle';
      spans = <InlineSpan>[
        const TextSpan(text: '预计 '),
        TextSpan(
          text: monthLabel(date),
          style: TextStyle(fontWeight: FontWeight.w600, color: tint),
        ),
        TextSpan(text: ' 还清 · 共 ${forecast.months} 个月'),
        if (forecast.totalInterest > 0)
          TextSpan(text: ' · 利息约 ${yuan(forecast.totalInterest, decimals: 0)}'),
      ];
    } else if (paymentCents > 0) {
      icon = 'alert';
      spans = <InlineSpan>[
        TextSpan(
          text: '按这个月供无法还清，月供需要高于每月利息 ${yuan(forecast.monthlyInterest, decimals: 0)}',
        ),
      ];
    } else {
      icon = 'info';
      spans = const <InlineSpan>[TextSpan(text: '填入每月还款额后，这里会预测还清时间')];
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: warn ? colors.warn.withValues(alpha: 0.13) : colors.primarySoft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: AppIcon(icon, size: 16, color: tint),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Text.rich(
              TextSpan(
                style: TextStyle(
                  color: colors.text2,
                  fontSize: 12,
                  height: 1.55,
                ),
                children: spans,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 目标还清月份选择器：按年翻页，十二个月份胶囊任选，也可不设目标。
class _MonthPicker extends StatefulWidget {
  const _MonthPicker({required this.initial});

  /// YYYY-MM；为空表示尚未设置
  final String? initial;

  @override
  State<_MonthPicker> createState() => _MonthPickerState();
}

class _MonthPickerState extends State<_MonthPicker> {
  late int _year;

  @override
  void initState() {
    super.initState();
    final String? initial = widget.initial;
    _year = initial != null && initial.length >= 4
        ? int.parse(initial.substring(0, 4))
        : int.parse(currentMonth().substring(0, 4));
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String? initial = widget.initial;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              _ArrowButton(
                icon: 'left',
                tooltip: '上一年',
                onTap: () => setState(() => _year -= 1),
              ),
              Expanded(
                child: Text(
                  '$_year年',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                    fontFeatures: _tabular,
                  ),
                ),
              ),
              _ArrowButton(
                icon: 'right',
                tooltip: '下一年',
                onTap: () => setState(() => _year += 1),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              for (var m = 1; m <= 12; m++)
                AppChip(
                  label: '$m月',
                  active: initial == '$_year-${pad2(m)}',
                  onTap: () => Navigator.of(context).pop('$_year-${pad2(m)}'),
                ),
            ],
          ),
          const SizedBox(height: 14),
          AppButton(
            label: '不设目标',
            variant: AppButtonVariant.ghost,
            block: true,
            onPressed: () => Navigator.of(context).pop(''),
          ),
        ],
      ),
    );
  }
}

class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  final String icon;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: tooltip,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            customBorder: const CircleBorder(),
            hoverColor: colors.surface2.withValues(alpha: 0.8),
            highlightColor: colors.surface2,
            child: SizedBox(
              width: 32,
              height: 32,
              child: Center(
                child: AppIcon(icon, size: 17, color: colors.text3),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 记录还款表单                                                         */
/* ------------------------------------------------------------------ */

class _RepayForm extends StatefulWidget {
  const _RepayForm({required this.item});

  final RepaymentItem item;

  @override
  State<_RepayForm> createState() => _RepayFormState();
}

class _RepayFormState extends State<_RepayForm> {
  final TextEditingController _amountCtrl = TextEditingController();
  final TextEditingController _noteCtrl = TextEditingController(text: '还款');
  String _fromId = '';
  String _date = '';
  bool _initialized = false;

  List<Account> _computeSources(AppData data) {
    // 付款账户：除目标负债账户外的所有未归档账户，资产账户排前面（保持原有顺序）
    final List<Account> candidates = data.accounts
        .where((Account a) => !a.archived && a.id != widget.item.account.id)
        .toList();
    final List<Account> assets = candidates
        .where((Account a) => accountNature(a) == AccountNature.asset)
        .toList();
    final List<Account> others = candidates
        .where((Account a) => accountNature(a) != AccountNature.asset)
        .toList();
    return <Account>[...assets, ...others];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final RepaymentItem item = widget.item;
    final List<Account> sources = _computeSources(StoreScope.of(context).data);
    _fromId = sources.firstOrNull?.id ?? '';
    _amountCtrl.text = centsToInput(item.remainingAmount);
    // 当月的还款默认记在今天，其它月份记在到期日
    _date = item.date.substring(0, 7) == currentMonth()
        ? todayKey()
        : item.date;
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final List<String> parts = _date.split('-');
    final DateTime initial = DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
    final DateTime first = initial.year < 2000
        ? DateTime(initial.year)
        : DateTime(2000);
    final DateTime last = initial.year > 2100
        ? DateTime(initial.year, 12, 31)
        : DateTime(2100);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: last,
      locale: const Locale('zh', 'CN'),
    );
    if (picked != null && mounted) {
      setState(() => _date = todayKey(picked));
    }
  }

  void _submit(AppStore store, String effectiveFromId) {
    if (!guardWritableStore(context, store)) return;
    final RepaymentItem item = widget.item;
    final int cents = parseAmountText(_amountCtrl.text);
    if (cents <= 0) {
      showAppToast(context, '请填写还款金额', tone: ToastTone.warn);
      return;
    }
    if (effectiveFromId.isEmpty) {
      showAppToast(context, '请先添加一个付款账户', tone: ToastTone.warn);
      return;
    }
    if (_date.isEmpty) {
      showAppToast(context, '请选择还款日期', tone: ToastTone.warn);
      return;
    }
    final String note = _noteCtrl.text.trim();
    store.addTransaction(
      type: TxType.transfer,
      amount: cents,
      categoryId: '',
      accountId: effectiveFromId,
      toAccountId: item.account.id,
      note: note.isEmpty ? '还款' : note,
      date: _date,
    );
    HapticFeedback.lightImpact();
    showAppToast(context, '已记录还款 ${yuan(cents)}');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AppStore store = StoreScope.of(context);
    final List<Account> sources = _computeSources(store.data);
    final String fromId = sources.any((Account a) => a.id == _fromId)
        ? _fromId
        : (sources.firstOrNull?.id ?? '');

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const _FieldLabel('还款金额'),
            const SizedBox(height: 8),
            AmountField(controller: _amountCtrl, autofocus: true),
            const SizedBox(height: 14),

            const _FieldLabel('付款账户'),
            const SizedBox(height: 8),
            if (sources.isEmpty)
              Text(
                '需要先在「我的 → 账户」添加一个资产账户才能转账还款',
                style: TextStyle(
                  color: colors.text3,
                  fontSize: 11.5,
                  height: 1.55,
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (final Account acc in sources)
                    AppChip(
                      label: acc.name,
                      icon: accountIcon(acc.kind),
                      active: fromId == acc.id,
                      onTap: () => setState(() => _fromId = acc.id),
                    ),
                ],
              ),
            const SizedBox(height: 14),

            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const _FieldLabel('还款日期'),
                      const SizedBox(height: 8),
                      _TapField(
                        icon: 'calendar',
                        semanticLabel: '还款日期',
                        text: _date,
                        placeholder: _date.isEmpty,
                        onTap: _pickDate,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      const _FieldLabel('备注'),
                      const SizedBox(height: 8),
                      Semantics(
                        label: '还款备注',
                        child: TextField(
                          controller: _noteCtrl,
                          maxLength: 40,
                          textInputAction: TextInputAction.done,
                          style: TextStyle(color: colors.text, fontSize: 15),
                          decoration: const InputDecoration(
                            hintText: '还款',
                            counterText: '',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            AppButton(
              label: '确认还款',
              block: true,
              tall: true,
              onPressed: sources.isEmpty ? null : () => _submit(store, fromId),
            ),
          ],
        ),
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 输入过滤                                                             */
/* ------------------------------------------------------------------ */

/// 年利率：0~100 之间、至多两位小数，避免超大输入触发溢出。
class _AprFormatter extends TextInputFormatter {
  const _AprFormatter();

  static final RegExp _valid = RegExp(r'^\d{0,3}(?:\.\d{0,2})?$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final String text = newValue.text;
    if (text.isEmpty) return newValue;
    if (!_valid.hasMatch(text)) return oldValue;
    final double? parsed = double.tryParse(text);
    if (parsed != null && parsed > 100) return oldValue;
    return newValue;
  }
}
