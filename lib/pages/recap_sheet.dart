/// 月度小结弹层（对齐 PWA `src/components/Recap.tsx` 与 `.sheet--recap` 样式）。
///
/// 这个月没有任何记录时直接返回、不打开弹层；弹层自带关闭按钮，
/// 所以交给 [showAppSheet] 时用 `hideClose` 并显式给可访问名称。
library;

import 'package:flutter/material.dart';

import '../core/insights.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

const List<FontFeature> _tabular = <FontFeature>[
  FontFeature.tabularFigures(),
];

/// 打开某个月的「月度小结」底部弹层；这个月没有记录时不打开。
Future<void> showRecapSheet(BuildContext context, {required String month}) {
  final MonthlyRecap? recap = buildRecap(StoreScope.of(context).data, month);
  if (recap == null) {
    return Future<void>.value();
  }
  return showAppSheet<void>(
    context: context,
    hideClose: true,
    isTall: true,
    semanticsLabel: '${monthLabel(month)} 月度小结',
    builder: (BuildContext sheetContext) => _RecapContent(recap: recap),
  );
}

class _RecapContent extends StatelessWidget {
  const _RecapContent({required this.recap});

  final MonthlyRecap recap;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 0, 18, 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const SizedBox(height: 8),
          _RecapHero(recap: recap),
          const SizedBox(height: 14),
          _RecapGrid(recap: recap),
          if (recap.top != null)
            _RecapSection(
              title: '钱花在哪',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  _RecapTop(top: recap.top!, frequent: recap.frequent),
                ],
              ),
            ),
          if (recap.biggest != null)
            _RecapSection(
              title: '最大的一笔',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _RecapBiggest(biggest: recap.biggest!),
                ],
              ),
            ),
          if (recap.budget != null)
            _RecapSection(
              title: '预算',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[_RecapBudget(budget: recap.budget!)],
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
              decoration: BoxDecoration(
                color: context.colors.primarySoft,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Text(
                recap.note,
                style: TextStyle(
                  color: context.colors.primary,
                  fontSize: 13,
                  height: 1.65,
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 18),
            child: AppButton(
              label: '收下这份小结',
              block: true,
              tall: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }
}

/// `.recap-close`：浮在小结头部右上角的关闭按钮。
class _RecapClose extends StatelessWidget {
  const _RecapClose();

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final BorderRadius radius = BorderRadius.circular(12);
    return Tooltip(
      message: '关闭',
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        label: '关闭',
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: const Color(0xFF4C6FFF).withValues(alpha: 0.55),
                offset: const Offset(0, 4),
                blurRadius: cssBlur(12),
                spreadRadius: -6,
              ),
            ],
          ),
          child: Material(
            color: colors.primarySoft,
            borderRadius: radius,
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).pop(),
              hoverColor: colors.primary.withValues(alpha: 0.1),
              highlightColor: colors.primary.withValues(alpha: 0.16),
              child: SizedBox(
                width: 36,
                height: 36,
                child: Center(
                  child: AppIcon('close', size: 20, color: colors.primary),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// `.recap-hero`：深色渐变头部，标题、结余与记录概况。
class _RecapHero extends StatelessWidget {
  const _RecapHero({required this.recap});

  final MonthlyRecap recap;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        GradientHeroCard(
          radius: 22,
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              // 右上角有关闭按钮，给标题行留出空间避免重叠
              Padding(
                padding: const EdgeInsets.only(right: 44),
                child: Text(
                  '${monthLabel(recap.month)} · 月度小结',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.65),
                    fontSize: 11,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(right: 44),
                child: Text(
                  recap.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.44,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: <Widget>[
                  Text(
                    '这个月结余',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.55),
                      fontSize: 11,
                      height: 1.45,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                  child: Text(
                    signedYuan(recap.net),
                    maxLines: 1,
                    style: TextStyle(
                      color: recap.net < 0
                          ? const Color(0xFFFDA4AF)
                          : Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      height: 1.3,
                      fontFeatures: _tabular,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${recap.activeDays} 天有记录 · 共 ${recap.count} 笔',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.5),
              fontSize: 11,
              height: 1.45,
              fontFeatures: _tabular,
            ),
          ),
            ],
          ),
        ),
        const Positioned(top: 8, right: 8, child: _RecapClose()),
      ],
    );
  }
}

/// `.recap-grid`：支出 / 收入 / 日均支出 / 最大一笔，2×2 排列。
class _RecapGrid extends StatelessWidget {
  const _RecapGrid({required this.recap});

  final MonthlyRecap recap;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String diffText = recap.diffRate == null
        ? '上月无记录'
        : '比上月${recap.diffRate! >= 0 ? '多' : '少'} ${recap.diffRate!.abs().round()}%';
    return Column(
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _RecapTile(
                label: '支出',
                value: yuan(recap.expense, decimals: 0),
                hint: diffText,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _RecapTile(
                label: '收入',
                value: yuan(recap.income, decimals: 0),
                valueColor: colors.income,
                hint: '${recap.count} 笔',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: _RecapTile(
                label: '日均支出',
                value: yuan(
                  roundDiv(recap.expense, recap.activeDays),
                  decimals: 0,
                ),
                hint: '按记账天数算',
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _RecapTile(
                label: '最大一笔',
                value: recap.biggest != null
                    ? yuan(recap.biggest!.amount, decimals: 0)
                    : '—',
                hint: recap.biggest?.category?.name ?? '暂无',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _RecapTile extends StatelessWidget {
  const _RecapTile({
    required this.label,
    required this.value,
    required this.hint,
    this.valueColor,
  });

  final String label;
  final String value;
  final String hint;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.text3,
              fontSize: 10.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: TextStyle(
                color: valueColor ?? colors.text,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                height: 1.45,
                fontFeatures: _tabular,
              ),
            ),
          ),
          Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: colors.text3, fontSize: 10, height: 1.45),
          ),
        ],
      ),
    );
  }
}

/// `.recap-section`：小节标题 + 内容。
class _RecapSection extends StatelessWidget {
  const _RecapSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: colors.text3,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

/// `.recap-top`：花钱最多的分类 + 占比进度条 + 去得最勤的备注。
class _RecapTop extends StatelessWidget {
  const _RecapTop({required this.top, required this.frequent});

  final RecapCategory top;
  final RecapCategory? frequent;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final Color tint = parseHexColor(top.color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: tint.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(child: AppIcon(top.icon, size: 20, color: tint)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    top.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 14,
                      height: 1.45,
                    ),
                  ),
                  Text(
                    '${top.count} 笔 · 占 ${(top.share * 100).round()}%',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text3,
                      fontSize: 10.5,
                      height: 1.45,
                      fontFeatures: _tabular,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                yuan(top.amount, decimals: 0),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: colors.text,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  height: 1.45,
                  fontFeatures: _tabular,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        AppProgressBar(value: top.share * 100, color: tint),
        if (frequent != null && frequent!.name != top.name)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '去得最勤的是「${frequent!.name}」，这个月 ${frequent!.count} 次。',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: colors.text3,
                fontSize: 11,
                height: 1.55,
              ),
            ),
          ),
      ],
    );
  }
}

/// `.recap-big`：这个月最大的一笔支出。
class _RecapBiggest extends StatelessWidget {
  const _RecapBiggest({required this.biggest});

  final RecapBiggest biggest;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final String detail =
        '${biggest.category?.name ?? '未分类'}${biggest.note.isNotEmpty ? ' · ${biggest.note}' : ''}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: <Widget>[
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  yuan(biggest.amount, decimals: 0),
                  maxLines: 1,
                  style: TextStyle(
                    color: colors.text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    height: 1.45,
                    fontFeatures: _tabular,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                detail,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.text2,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          formatDayLabel(biggest.date),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: colors.text3, fontSize: 10.5, height: 1.45),
        ),
      ],
    );
  }
}

/// `.recap-budget`：预算守住没有 + 进度条。
class _RecapBudget extends StatelessWidget {
  const _RecapBudget({required this.budget});

  final RecapBudget budget;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Text(
              budget.kept ? '守住了预算' : '超支了',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: budget.kept ? colors.income : colors.danger,
                fontSize: 12,
                fontWeight: FontWeight.w600,
                height: 1.45,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${yuan(budget.spent, decimals: 0)} / ${yuan(budget.amount, decimals: 0)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: colors.text,
                  fontSize: 12,
                  height: 1.45,
                  fontFeatures: _tabular,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 7),
        AppProgressBar(value: budget.ratio * 100, danger: !budget.kept),
      ],
    );
  }
}
