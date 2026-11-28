/// 「余额校准」与「快捷记账模板」两个底部弹层（移植自 PWA `src/components/Templates.tsx`）。
library;

import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';

const List<FontFeature> _tabular = <FontFeature>[FontFeature.tabularFigures()];

TextStyle _ts(
  AppColors colors, {
  double size = 12.5,
  FontWeight? weight,
  Color? color,
  double? height,
  bool tabular = false,
}) {
  return TextStyle(
    color: color ?? colors.text,
    fontSize: size,
    fontWeight: weight,
    letterSpacing: 0,
    height: height,
    fontFeatures: tabular ? _tabular : null,
  );
}

/* ------------------------------------------------------------------ */
/* 余额校准                                                             */
/* ------------------------------------------------------------------ */

/// 余额校准：把某个账户的余额对齐到真实金额，生成一笔余额调整记录。
Future<void> showReconcileSheet(
  BuildContext context, {
  required String initialAccountId,
}) {
  return showAppSheet<void>(
    context: context,
    title: '余额校准',
    subtitle: '账单和真实余额对不上时，用这里自动补一笔调整记录',
    builder: (BuildContext _) =>
        _ReconcileSheet(initialAccountId: initialAccountId),
  );
}

/// 模板管理：删除模板，并展示模板内容。
Future<void> showTemplatesSheet(BuildContext context) {
  return showAppSheet<void>(
    context: context,
    isTall: true,
    title: '快捷记账模板',
    subtitle: '在首页点一下就能记一笔，也可以在「记一笔」里套用',
    builder: (BuildContext _) => const _TemplatesSheet(),
  );
}

/// 弹层内容外层的键盘避让：键盘弹起时整体上移
Widget _sheetBody({required BuildContext context, required Widget child}) {
  return AnimatedPadding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    duration: const Duration(milliseconds: 200),
    curve: Curves.easeOut,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 2, 18, 22),
            child: child,
          ),
        ),
      ],
    ),
  );
}

/// `.field`：标签 + 控件 + 可选提示（[strongHint] 对应 `.field__hint.is-strong`）
class _Field extends StatelessWidget {
  const _Field({
    required this.label,
    required this.child,
    this.hint,
    this.strongHint = false,
  });

  final String label;
  final Widget child;
  final String? hint;
  final bool strongHint;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            label,
            style: _ts(
              colors,
              size: 12,
              weight: FontWeight.w600,
              color: colors.text3,
            ),
          ),
          const SizedBox(height: 8),
          child,
          if (hint != null) ...<Widget>[
            const SizedBox(height: 8),
            Text(
              hint!,
              style: _ts(
                colors,
                size: 11.5,
                color: strongHint ? colors.text2 : colors.text3,
                height: 1.55,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 数字文本：放不下时整体等比缩小而不是截断
class _NumText extends StatelessWidget {
  const _NumText({
    required this.text,
    required this.style,
    this.maxWidth = 140,
    this.alignment = Alignment.centerRight,
  });

  final String text;
  final TextStyle style;
  final double maxWidth;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: alignment,
        child: Text(text, maxLines: 1, style: style),
      ),
    );
  }
}

/// 分类色底的圆角图标块
class _IconBox extends StatelessWidget {
  const _IconBox({required this.icon, required this.color});

  final String icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Center(child: AppIcon(icon, size: 18, color: color)),
    );
  }
}

class _ReconcileSheet extends StatefulWidget {
  const _ReconcileSheet({required this.initialAccountId});

  final String initialAccountId;

  @override
  State<_ReconcileSheet> createState() => _ReconcileSheetState();
}

class _ReconcileSheetState extends State<_ReconcileSheet> {
  final TextEditingController _amountCtrl = TextEditingController();
  late String _selectedId;
  bool _negative = false;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    // 只在打开时初始化，仅从活跃账户中选取，找不到则回退到首个活跃账户
    final data = StoreScope.of(context).data;
    final active = data.accounts.where((a) => !a.archived).toList();
    Account? chosen;
    for (final a in active) {
      if (a.id == widget.initialAccountId) {
        chosen = a;
        break;
      }
    }
    chosen ??= active.firstOrNull;
    _selectedId = chosen?.id ?? '';
    if (chosen != null) {
      final bal = accountBalance(data.transactions, chosen);
      final isLiability = accountNature(chosen) == AccountNature.liability;
      // 保留当前符号：负余额资产（透支）或欠款/零余额负债默认负号，正余额或溢缴默认正号
      _negative = bal < 0 || (bal == 0 && isLiability);
      _amountCtrl.text = centsToInput(bal.abs());
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  void _select(Account account, List<LedgerTransaction> txs) {
    final bal = accountBalance(txs, account);
    final isLiability = accountNature(account) == AccountNature.liability;
    final text = centsToInput(bal.abs());
    setState(() {
      _selectedId = account.id;
      _negative = bal < 0 || (bal == 0 && isLiability);
      _amountCtrl.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
  }

  void _submit(Account? account, int signedTarget) {
    final store = StoreScope.of(context);
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    if (account == null) {
      showAppToast(context, '请选择要校准的账户');
      return;
    }
    final changed = store.reconcileAccount(account.id, signedTarget);
    showAppToast(context, changed ? '已按真实余额校准' : '余额一致，无需调整');
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final data = StoreScope.of(context).data;
    final txs = data.transactions;
    final accounts = data.accounts.where((a) => !a.archived).toList();
    Account? account;
    for (final a in accounts) {
      if (a.id == _selectedId) {
        account = a;
        break;
      }
    }
    final current = account != null ? accountBalance(txs, account) : 0;
    final target = parseAmountText(_amountCtrl.text);
    final isLiability =
        account != null && accountNature(account) == AccountNature.liability;
    // 保留透支/溢缴方向：非零时按当前正负开关确定实际有符号目标余额
    final signedTarget = target == 0 ? 0 : (_negative ? -target : target);
    final diff = account != null ? signedTarget - current : 0;
    final labelStyle = _ts(colors, size: 11, color: colors.text3);
    final valueStyle = _ts(
      colors,
      size: 15,
      weight: FontWeight.w600,
      tabular: true,
    );

    return _sheetBody(
      context: context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          _Field(
            label: '账户',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (final a in accounts)
                  AppChip(
                    label: a.name,
                    icon: accountIcon(a.kind),
                    active: a.id == _selectedId,
                    onTap: () => _select(a, txs),
                  ),
              ],
            ),
          ),
          if (account != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: colors.surface2,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('账面余额', style: labelStyle),
                          const SizedBox(height: 2),
                          _NumText(
                            text: signedYuan(current),
                            maxWidth: 120,
                            alignment: Alignment.centerLeft,
                            style: current < 0
                                ? valueStyle.copyWith(color: colors.danger)
                                : valueStyle,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    AppIcon('transfer', size: 18, color: colors.primary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text('实际余额', style: labelStyle),
                          const SizedBox(height: 2),
                          _NumText(
                            text: signedYuan(signedTarget),
                            maxWidth: 120,
                            style: signedTarget < 0
                                ? valueStyle.copyWith(color: colors.danger)
                                : valueStyle,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          _Field(
            label: isLiability
                ? (_negative ? '实际欠款' : '实际溢缴')
                : (_negative ? '实际透支' : '实际余额'),
            hint: account == null
                ? null
                : (diff == 0
                      ? '余额一致，保存后不会产生记录'
                      : '将生成一笔 ${diff > 0 ? '调增' : '调减'} ${smartYuan(diff.abs())} 的调整记录（不计入收支）'),
            strongHint: diff != 0,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (account != null) ...<Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: isLiability
                        ? <Widget>[
                            AppChip(
                              label: '欠款',
                              small: true,
                              active: _negative,
                              onTap: () => setState(() => _negative = true),
                            ),
                            AppChip(
                              label: '溢缴',
                              small: true,
                              active: !_negative,
                              onTap: () => setState(() => _negative = false),
                            ),
                          ]
                        : <Widget>[
                            AppChip(
                              label: '余额',
                              small: true,
                              active: !_negative,
                              onTap: () => setState(() => _negative = false),
                            ),
                            AppChip(
                              label: '透支',
                              small: true,
                              active: _negative,
                              onTap: () => setState(() => _negative = true),
                            ),
                          ],
                  ),
                  const SizedBox(height: 8),
                ],
                AmountField(
                  controller: _amountCtrl,
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          AppButton(
            label: '保存校准',
            block: true,
            tall: true,
            onPressed: () => _submit(account, signedTarget),
          ),
        ],
      ),
    );
  }
}

/* ------------------------------------------------------------------ */
/* 快捷记账模板                                                          */
/* ------------------------------------------------------------------ */

class _TemplatesSheet extends StatelessWidget {
  const _TemplatesSheet();

  Future<void> _remove(BuildContext context, QuickTemplate template) async {
    final store = StoreScope.of(context);
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    final ok = await showAppConfirm(
      context,
      title: '删除模板「${template.label}」？',
      message: '删除后首页不会再显示这个快捷入口。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    if (store.corrupted) {
      showAppToast(context, '数据文件损坏，当前为只读保护模式', tone: ToastTone.warn);
      return;
    }
    store.deleteTemplate(template.id);
    showAppToast(context, '模板已删除');
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final data = StoreScope.of(context).data;
    final templates = data.templates;
    final catMap = <String, LedgerCategory>{
      for (final c in data.categories) c.id: c,
    };
    final accMap = <String, Account>{for (final a in data.accounts) a.id: a};

    return _sheetBody(
      context: context,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (templates.isEmpty)
            const EmptyState(
              icon: 'zap',
              title: '还没有模板',
              hint: '记账时点「为推荐项设为模板」，或在首页点击推荐项即可自动生成',
            )
          else
            for (var i = 0; i < templates.length; i++) ...<Widget>[
              if (i > 0) Divider(height: 1, color: colors.line),
              _TemplateRow(
                template: templates[i],
                category: catMap[templates[i].categoryId],
                account: accMap[templates[i].accountId],
                onDelete: () => _remove(context, templates[i]),
              ),
            ],
        ],
      ),
    );
  }
}

/// `.template-row`
class _TemplateRow extends StatelessWidget {
  const _TemplateRow({
    required this.template,
    required this.category,
    required this.account,
    required this.onDelete,
  });

  final QuickTemplate template;
  final LedgerCategory? category;
  final Account? account;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cat = category;
    final catColor = parseHexColor(cat?.color ?? '#94a3b8');
    final isIncome = template.type == MoneyType.income;
    final sub = StringBuffer(
      '${cat?.name ?? '未分类'} · ${account?.name ?? '未知账户'}',
    );
    if (template.note.isNotEmpty) sub.write(' · ${template.note}');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: <Widget>[
          _IconBox(icon: cat?.icon ?? 'box', color: catColor),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        template.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ts(colors, size: 13.5, weight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 8),
                    _NumText(
                      text: '${isIncome ? '+' : '−'}${yuan(template.amount)}',
                      maxWidth: 120,
                      style: _ts(
                        colors,
                        size: 13.5,
                        weight: FontWeight.w600,
                        color: colors.text2,
                        tabular: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  sub.toString(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ts(colors, size: 11.5, color: colors.text3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Tooltip(
            message: '删除模板',
            child: Semantics(
              button: true,
              label: '删除模板',
              excludeSemantics: true,
              child: InkWell(
                onTap: onDelete,
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Center(
                    child: AppIcon('trash', size: 16, color: colors.text2),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
