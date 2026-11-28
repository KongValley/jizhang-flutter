/// 还款日历（对齐 PWA `src/components/RepaymentCalendar.tsx`）：
/// 按月翻看的还款日历 + 当月还款安排，点某一天只看那天的安排。
library;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

const List<String> _weekHead = <String>['一', '二', '三', '四', '五', '六', '日'];
const List<FontFeature> _tabular = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// 状态标签文案
String _statusLabel(RepaymentItem item, bool isPastMonth) {
  return switch (item.status) {
    RepaymentStatus.overdue =>
      isPastMonth ? '未记录还款' : '已逾期 ${item.daysDiff.abs()} 天',
    RepaymentStatus.today => '今天到期',
    RepaymentStatus.partial => item.daysDiff == 1
        ? '明天到期 · 已还部分'
        : '已还部分 · ${item.daysDiff} 天后',
    RepaymentStatus.upcoming => item.daysDiff == 1 ? '明天到期' : '${item.daysDiff} 天后',
    RepaymentStatus.paid => '已还',
    RepaymentStatus.settled => '无欠款',
  };
}

/// 状态标签的配色（`tag--danger / warn / ok / auto`）；返回 null 时用默认灰。
Color? _statusTagColor(AppColors colors, RepaymentStatus status) {
  return switch (status) {
    RepaymentStatus.overdue || RepaymentStatus.today => colors.danger,
    RepaymentStatus.partial => colors.warn,
    RepaymentStatus.paid => colors.income,
    RepaymentStatus.upcoming => colors.primary,
    RepaymentStatus.settled => null,
  };
}

/// 日历格子的状态色点（`.repay-dot`）
Color _dotColor(AppColors colors, RepaymentStatus status) {
  return switch (status) {
    RepaymentStatus.overdue || RepaymentStatus.today => colors.expense,
    RepaymentStatus.partial => colors.warn,
    RepaymentStatus.upcoming => colors.primary,
    RepaymentStatus.paid => colors.income,
    RepaymentStatus.settled => colors.text3,
  };
}

class RepaymentCalendar extends StatefulWidget {
  const RepaymentCalendar({
    super.key,
    required this.onEditAccount,
    required this.onRepay,
  });

  /// 点某条还款安排：编辑对应账户（还款日、还款计划）
  final ValueChanged<Account> onEditAccount;

  /// 点「记还款」
  final ValueChanged<RepaymentItem> onRepay;

  @override
  State<RepaymentCalendar> createState() => _RepaymentCalendarState();
}

class _RepaymentCalendarState extends State<RepaymentCalendar> {
  String _month = currentMonth();
  String? _selectedDate;

  void _changeMonth(String next) {
    setState(() {
      _month = next;
      _selectedDate = null;
    });
  }

  void _toggleDate(String date) {
    setState(() {
      _selectedDate = _selectedDate == date ? null : date;
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final AppData data = StoreScope.of(context).data;
    final String nowMonth = currentMonth();
    final String today = todayKey();
    final RepaymentCalendarData cal = repaymentCalendar(
      data,
      _month,
      today: today,
    );
    final List<Account> activeLiabilities = data.accounts
        .where(
          (Account a) =>
              !a.archived && accountNature(a) == AccountNature.liability,
        )
        .toList();
    final List<Account> unconfigured = activeLiabilities
        .where((Account a) => a.dueDay == null)
        .toList();

    final bool isCurrentMonth = _month == nowMonth;
    final bool isPastMonth = _month.compareTo(nowMonth) < 0;
    final String? selectedDate = _selectedDate;
    final RepaymentCalendarDay? selectedDay = selectedDate == null
        ? null
        : cal.days.where((RepaymentCalendarDay d) => d.date == selectedDate).firstOrNull;
    final List<RepaymentItem> visibleItems = selectedDay?.items ?? cal.items;

    final RepaymentItem? nextDue = cal.nextDue;
    final String nextHint = cal.overdueCount > 0
        ? (isPastMonth ? '${cal.overdueCount} 笔未还' : '${cal.overdueCount} 笔已逾期')
        : cal.todayCount > 0
        ? '${cal.todayCount} 笔今日到期'
        : nextDue != null
        ? (nextDue.daysDiff == 1 ? '明天有还款' : '${nextDue.daysDiff} 天后还款')
        : '均已结清';

    return AppCard(
      margin: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Expanded(child: _CardTitle('还款日历')),
              const SizedBox(width: 8),
              MonthSwitcher(
                month: _month,
                onChange: _changeMonth,
                allowFuture: true,
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (cal.items.isEmpty)
            _RepayEmpty(
              unconfigured: unconfigured,
              onEdit: widget.onEditAccount,
            )
          else ...<Widget>[
            // 三项摘要
            Container(
              margin: const EdgeInsets.only(top: 4, bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: _Metric(
                      label: isCurrentMonth ? '本月待还' : '当月待还',
                      value: yuan(cal.totalRemaining, decimals: 0),
                      valueColor:
                          cal.overdueCount > 0 || cal.todayCount > 0
                              ? colors.expense
                              : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Metric(
                      label: isCurrentMonth ? '本月已还' : '当月已还',
                      value: yuan(cal.totalRepaid, decimals: 0),
                      valueColor: cal.totalRepaid > 0 ? colors.income : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _Metric(
                      label: '还款日',
                      value: '${cal.dueDaysCount} 天',
                      hint: nextHint,
                    ),
                  ),
                ],
              ),
            ),

            // 月历
            Row(
              children: <Widget>[
                for (final String w in _weekHead)
                  Expanded(
                    child: Text(
                      w,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: colors.text3, fontSize: 10.5),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var wi = 0; wi < cal.weeks.length; wi++) ...<Widget>[
              if (wi > 0) const SizedBox(height: 5),
              _WeekRow(
                week: cal.weeks[wi],
                today: today,
                selectedDate: selectedDate,
                onTap: _toggleDate,
              ),
            ],
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                const _LegendItem(status: RepaymentStatus.upcoming, label: '待还'),
                const SizedBox(width: 12),
                const _LegendItem(status: RepaymentStatus.overdue, label: '今日/逾期'),
                const SizedBox(width: 12),
                const _LegendItem(status: RepaymentStatus.paid, label: '已还'),
              ],
            ),

            // 还款安排
            Container(
              margin: const EdgeInsets.only(top: 14),
              padding: const EdgeInsets.only(top: 12),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: colors.line)),
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      selectedDay != null
                          ? formatCalendarDate(selectedDay.date)
                          : '${isCurrentMonth ? '本月' : '${int.parse(_month.substring(5, 7))}月'}还款安排',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        height: 1.45,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (selectedDay != null)
                    _TextButton(
                      label: '查看全月',
                      onTap: () => setState(() => _selectedDate = null),
                    )
                  else
                    Text(
                      '${cal.items.length} 笔',
                      maxLines: 1,
                      style: TextStyle(
                        color: colors.text3,
                        fontSize: 11.5,
                        height: 1.45,
                        fontFeatures: _tabular,
                      ),
                    ),
                ],
              ),
            ),
            if (visibleItems.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 12, bottom: 4),
                child: Text(
                  '这一天没有安排还款',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colors.text3, fontSize: 12.5),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    for (var i = 0; i < visibleItems.length; i++) ...<Widget>[
                      if (i > 0) Divider(height: 1, color: colors.line),
                      _RepayRow(
                        item: visibleItems[i],
                        isPastMonth: isPastMonth,
                        onEdit: () => widget.onEditAccount(visibleItems[i].account),
                        onRepay: () => widget.onRepay(visibleItems[i]),
                      ),
                    ],
                  ],
                ),
              ),

            if (unconfigured.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: colors.line)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 5),
                      child: Text(
                        '未设还款日：',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.text3, fontSize: 11.5),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: <Widget>[
                          for (final Account acc in unconfigured)
                            AppChip(
                              label: acc.name,
                              icon: 'plus',
                              small: true,
                              onTap: () => widget.onEditAccount(acc),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 零件                                                                 */
/* ------------------------------------------------------------------ */

/// 与 [AppTag] 同款的小状态标签，但文字超宽时省略而不是折行（放在可换行的标题行里用）。
class _StatusTag extends StatelessWidget {
  const _StatusTag({required this.text, this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color?.withValues(alpha: 0.14) ?? colors.surface2,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: color ?? colors.text3,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          height: 1.45,
        ),
      ),
    );
  }
}

/// `.card__title`
class _CardTitle extends StatelessWidget {
  const _CardTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: context.colors.text,
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        height: 1.35,
      ),
    );
  }
}

/// `.text-btn`
class _TextButton extends StatelessWidget {
  const _TextButton({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          hoverColor: colors.primary.withValues(alpha: 0.08),
          highlightColor: colors.primary.withValues(alpha: 0.14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.primary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.repay-cal__metric`
class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, this.valueColor, this.hint});

  final String label;
  final String value;
  final Color? valueColor;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.text3, fontSize: 11, height: 1.45),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: valueColor ?? colors.text,
            fontSize: 14,
            fontWeight: FontWeight.w600,
            height: 1.45,
            fontFeatures: _tabular,
          ),
        ),
        if (hint != null)
          Text(
            hint!,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
          ),
      ],
    );
  }
}

/// `.repay-cal__legend` 里的一项
class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.status, required this.label});

  final RepaymentStatus status;
  final String label;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          width: 5,
          height: 5,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: _dotColor(colors, status),
          ),
        ),
        const SizedBox(width: 4),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.text3, fontSize: 10.5),
        ),
      ],
    );
  }
}

/// `.repay-cal__empty`：还没设还款日，给出快捷设置的入口。
class _RepayEmpty extends StatelessWidget {
  const _RepayEmpty({required this.unconfigured, required this.onEdit});

  final List<Account> unconfigured;
  final ValueChanged<Account> onEdit;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 16, 6, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: colors.primarySoft,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Center(child: AppIcon('calendar', size: 26, color: colors.primary)),
          ),
          const SizedBox(height: 8),
          Text(
            '还没有设置还款日',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.text,
              fontSize: 14,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '给信用卡、房贷或借款设好每月还款日，日历会标出哪几天要还款',
            textAlign: TextAlign.center,
            style: TextStyle(color: colors.text3, fontSize: 12, height: 1.6),
          ),
          if (unconfigured.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 6,
                runSpacing: 6,
                children: <Widget>[
                  for (final Account acc in unconfigured)
                    AppChip(
                      label: acc.name,
                      icon: 'plus',
                      small: true,
                      dashed: true,
                      onTap: () => onEdit(acc),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// 日历的一行（周一到周日），格子等高。
class _WeekRow extends StatelessWidget {
  const _WeekRow({
    required this.week,
    required this.today,
    required this.selectedDate,
    required this.onTap,
  });

  final List<RepaymentCalendarDay?> week;
  final String today;
  final String? selectedDate;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (var di = 0; di < week.length; di++) ...<Widget>[
            if (di > 0) const SizedBox(width: 5),
            Expanded(
              child: week[di] == null
                  ? const SizedBox.shrink()
                  : _DayCell(
                      day: week[di]!,
                      isToday: week[di]!.date == today,
                      isSelected: selectedDate == week[di]!.date,
                      onTap: () => onTap(week[di]!.date),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

/// `.repay-day`：单个日期格，有还款的格子按状态铺色并带色点。
class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final RepaymentCalendarDay day;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final RepaymentStatus? status = day.status;
    final bool hasItems = day.items.isNotEmpty;

    final Color background;
    final Color numberColor;
    final FontWeight numberWeight;
    if (isSelected) {
      background = colors.primarySoft;
      numberColor = colors.primary;
      numberWeight = FontWeight.w700;
    } else {
      background = switch (status) {
        RepaymentStatus.overdue ||
        RepaymentStatus.today => Color.lerp(colors.surface2, colors.expense, 0.14)!,
        RepaymentStatus.partial => Color.lerp(colors.surface2, colors.warn, 0.15)!,
        RepaymentStatus.upcoming => Color.lerp(colors.surface2, colors.primary, 0.13)!,
        RepaymentStatus.paid => Color.lerp(colors.surface2, colors.income, 0.14)!,
        RepaymentStatus.settled || null => colors.surface2,
      };
      numberColor = hasItems ? colors.text : colors.text2;
      numberWeight = hasItems ? FontWeight.w600 : FontWeight.w500;
    }

    final List<String> labelParts = <String>[
      '${int.parse(day.date.substring(5, 7))}月${day.day}日',
    ];
    if (hasItems) {
      labelParts.add('${day.items.length} 笔还款');
      if (day.totalRemaining > 0) {
        labelParts.add('待还 ${yuan(day.totalRemaining, decimals: 0)}');
      } else if (status == RepaymentStatus.paid) {
        labelParts.add('已还');
      }
    }

    final BorderRadius radius = BorderRadius.circular(10);
    final List<RepaymentItem> dots = day.items.take(3).toList();

    return Semantics(
      button: true,
      toggled: isSelected,
      label: labelParts.join('，'),
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Material(
          color: background,
          borderRadius: radius,
          child: InkWell(
            onTap: onTap,
            borderRadius: radius,
            hoverColor: colors.text.withValues(alpha: 0.04),
            highlightColor: colors.text.withValues(alpha: 0.08),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
              decoration: BoxDecoration(
                borderRadius: radius,
                border: Border.all(
                  color: isSelected ? colors.primary : Colors.transparent,
                  width: 1.5,
                ),
              ),
              foregroundDecoration: isToday
                  ? BoxDecoration(
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(color: colors.primary, width: 2),
                    )
                  : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    '${day.day}',
                    maxLines: 1,
                    style: TextStyle(
                      color: numberColor,
                      fontWeight: numberWeight,
                      fontSize: 12,
                      height: 1,
                      fontFeatures: _tabular,
                    ),
                  ),
                  if (hasItems) ...<Widget>[
                    const SizedBox(height: 3),
                    SizedBox(
                      height: 5,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          for (var i = 0; i < dots.length; i++) ...<Widget>[
                            if (i > 0) const SizedBox(width: 2.5),
                            Container(
                              width: 5,
                              height: 5,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: _dotColor(colors, dots[i].status),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.repay-row`：一条还款安排。
class _RepayRow extends StatelessWidget {
  const _RepayRow({
    required this.item,
    required this.isPastMonth,
    required this.onEdit,
    required this.onRepay,
  });

  final RepaymentItem item;
  final bool isPastMonth;
  final VoidCallback onEdit;
  final VoidCallback onRepay;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final int actualDay = int.parse(item.date.substring(8, 10));
    final String clampedHint = item.dueDay != actualDay ? ' · 原定 ${item.dueDay} 日' : '';
    final String subText;
    switch (item.status) {
      case RepaymentStatus.paid:
        subText =
            '已还 ${smartYuan(item.repaidInMonth)}${item.owed > 0 ? ' · 当前欠款 ${smartYuan(item.owed)}' : ''}';
      case RepaymentStatus.settled:
        subText = '每月 ${item.dueDay} 日 · 当前无欠款';
      default:
        if (item.repaidInMonth > 0) {
          subText = '已还 ${smartYuan(item.repaidInMonth)} / ${smartYuan(item.expectedAmount)}';
        } else {
          subText =
              '${item.plan != null && item.plan!.monthlyPayment > 0 ? '计划月供' : '当前欠款'} ${smartYuan(item.expectedAmount)}$clampedHint';
        }
    }

    final bool urgent =
        item.status == RepaymentStatus.overdue ||
        item.status == RepaymentStatus.today;

    // 日期块的配色跟着状态走
    final (Color, Color) dateColors = switch (item.status) {
      RepaymentStatus.overdue ||
      RepaymentStatus.today => (
        colors.expense.withValues(alpha: 0.13),
        colors.expense,
      ),
      RepaymentStatus.partial => (
        colors.warn.withValues(alpha: 0.14),
        colors.warn,
      ),
      RepaymentStatus.upcoming => (colors.primarySoft, colors.primary),
      RepaymentStatus.paid => (
        colors.income.withValues(alpha: 0.14),
        colors.income,
      ),
      RepaymentStatus.settled => (colors.surface2, colors.text2),
    };

    final Widget right;
    if (item.remainingAmount > 0) {
      right = Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 104),
            child: Text(
              smartYuan(item.remainingAmount),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: TextStyle(
                color: urgent ? colors.danger : colors.text,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                height: 1.45,
                fontFeatures: _tabular,
              ),
            ),
          ),
          const SizedBox(height: 4),
          AppButton(label: '记还款', small: true, onPressed: onRepay),
        ],
      );
    } else if (item.status == RepaymentStatus.paid) {
      right = Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AppIcon('check', size: 14, color: colors.income),
          const SizedBox(width: 3),
          Text(
            '已还',
            maxLines: 1,
            style: TextStyle(
              color: colors.income,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
        ],
      );
    } else {
      right = Text(
        '¥0',
        maxLines: 1,
        style: TextStyle(
          color: colors.text3,
          fontSize: 12.5,
          height: 1.45,
          fontFeatures: _tabular,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Semantics(
              button: true,
              label: '编辑${item.account.name}',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: onEdit,
                  borderRadius: BorderRadius.circular(12),
                  hoverColor: colors.text.withValues(alpha: 0.03),
                  highlightColor: colors.text.withValues(alpha: 0.06),
                  child: Row(
                    children: <Widget>[
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: dateColors.$1,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: <Widget>[
                            Text(
                              '$actualDay',
                              maxLines: 1,
                              style: TextStyle(
                                color: dateColors.$2,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                height: 1.05,
                                fontFeatures: _tabular,
                              ),
                            ),
                            Text(
                              '日',
                              maxLines: 1,
                              style: TextStyle(
                                color: dateColors.$2.withValues(alpha: 0.78),
                                fontSize: 9.5,
                                height: 1.05,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            // 账户名 + 状态标签：放不下时标签折到下一行（CSS flex-wrap: wrap），
                            // 名称和标签各自最多占满整行，绝不溢出
                            LayoutBuilder(
                              builder: (
                                BuildContext context,
                                BoxConstraints constraints,
                              ) {
                                final BoxConstraints limit = BoxConstraints(
                                  maxWidth: constraints.maxWidth,
                                );
                                return Wrap(
                                  spacing: 5,
                                  runSpacing: 3,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: <Widget>[
                                    ConstrainedBox(
                                      constraints: limit,
                                      child: Text(
                                        item.account.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: colors.text,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          height: 1.45,
                                        ),
                                      ),
                                    ),
                                    ConstrainedBox(
                                      constraints: limit,
                                      child: _StatusTag(
                                        text: _statusLabel(item, isPastMonth),
                                        color: _statusTagColor(colors, item.status),
                                      ),
                                    ),
                                  ],
                                );
                              },
                            ),
                            const SizedBox(height: 3),
                            Text(
                              subText,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.text3,
                                fontSize: 11.5,
                                height: 1.45,
                                fontFeatures: _tabular,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          right,
        ],
      ),
    );
  }
}
