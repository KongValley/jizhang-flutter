/// 统计页外壳（对齐 PWA `src/components/Stats.tsx`）：标题栏、视图切换和月度小结弹层。
///
/// 三个视图各自的计算全部下沉到了子组件里（FlowView / BalanceView / DebtPage），
/// 这样打开「资产负债」或「还款」时不会预先跑一遍收支统计的全表扫描。
/// 注意这里仍然用条件渲染而非隐藏，切回「收支」会重新计算 —— 这是刻意的取舍：
/// 记账数据随时在变，缓存收益很小，而隐藏渲染会常驻三份计算。
library;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';
import 'balance_view.dart';
import 'debt_page.dart';
import 'flow_view.dart';
import 'recap_sheet.dart';

/// 统计页的三个视图：收支 / 资产负债 / 还款。
enum StatsView { flow, balance, debt }

class StatsPage extends StatefulWidget {
  const StatsPage({
    super.key,
    required this.month,
    required this.onMonthChange,
    this.onEdit,
    this.onOpenSettings,
    this.view,
    this.onViewChange,
  });

  final String month;
  final ValueChanged<String> onMonthChange;

  /// 预留：后续从统计页点开某笔记账时使用
  final ValueChanged<LedgerTransaction>? onEdit;
  final VoidCallback? onOpenSettings;

  /// 受控视图；不传时由页面自己记住当前视图。
  final StatsView? view;
  final ValueChanged<StatsView>? onViewChange;

  @override
  State<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends State<StatsPage> {
  StatsView _innerView = StatsView.flow;

  void _setView(StatsView next) {
    setState(() => _innerView = next);
    widget.onViewChange?.call(next);
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final StatsView view = widget.view ?? _innerView;
    final bool isDebt = view == StatsView.debt;

    final Widget content = switch (view) {
      StatsView.debt => DebtPage(onOpenSettings: widget.onOpenSettings),
      StatsView.balance => BalanceView(
        month: widget.month,
        onOpenDebt: () => _setView(StatsView.debt),
      ),
      StatsView.flow => FlowView(
        month: widget.month,
        onOpenRecap: () => showRecapSheet(context, month: widget.month),
      ),
    };

    return ListView(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        108 + MediaQuery.paddingOf(context).bottom,
      ),
      children: <Widget>[
        // `.topbar`
        SizedBox(
          height: 50,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      '统计',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: colors.text,
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.72,
                        height: 1.25,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                if (isDebt)
                  const _AsOfTodayBadge()
                else
                  MonthSwitcher(
                    month: widget.month,
                    onChange: widget.onMonthChange,
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 4),
        // `.view-switch`：白色圆角卡里的分段控件
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(14),
            boxShadow: colors.shadowSm,
          ),
          child: Center(
            child: SegmentedControl<StatsView>(
              value: view,
              onChange: _setView,
              options: const <SegmentOption<StatsView>>[
                SegmentOption(value: StatsView.flow, label: '收支'),
                SegmentOption(value: StatsView.balance, label: '资产负债'),
                SegmentOption(value: StatsView.debt, label: '还款'),
              ],
            ),
          ),
        ),
        const SizedBox(height: 2),
        content,
      ],
    );
  }
}

/// `.badge`：还款视图顶部的「截至今天」。
class _AsOfTodayBadge extends StatelessWidget {
  const _AsOfTodayBadge();

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border.all(color: colors.line),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AppIcon('calendar', size: 12, color: colors.text2),
          const SizedBox(width: 4),
          Text(
            '截至今天',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.text2,
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}
