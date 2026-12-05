import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/models.dart';
import '../core/stats.dart';
import '../core/storage.dart';
import '../core/store.dart';
import '../core/utils.dart';
import '../theme/app_theme.dart';
import '../widgets/app_icons.dart';
import '../widgets/common_ui.dart';
import '../widgets/tab_bar.dart';

const String _suggestPrefix = 'suggest-';

bool _isSuggest(QuickTemplate t) => t.id.startsWith(_suggestPrefix);

bool _sameTemplate(QuickTemplate a, QuickTemplate b) =>
    a.type == b.type &&
    a.amount == b.amount &&
    a.categoryId == b.categoryId &&
    a.note.trim() == b.note.trim();

/// 打开「记一笔 / 编辑记录」底部弹层
Future<void> showQuickAddSheet(
  BuildContext context, {
  LedgerTransaction? draft,
  QuickMode mode = QuickMode.expense,
}) {
  return showAppSheet<void>(
    context: context,
    hideClose: true,
    semanticsLabel: draft != null ? '编辑记录' : '记一笔',
    builder: (sheetCtx) => _QuickAddContent(draft: draft, initialMode: mode),
  );
}

class _QuickAddContent extends StatefulWidget {
  const _QuickAddContent({required this.draft, required this.initialMode});

  final LedgerTransaction? draft;
  final QuickMode initialMode;

  @override
  State<_QuickAddContent> createState() => _QuickAddContentState();
}

class _QuickAddContentState extends State<_QuickAddContent> {
  late TxType _type;
  late String _amount;
  late String _categoryId;
  late String _accountId;
  late String _fromId;
  late String _toId;
  late String _date;
  bool _adjustNegative = false;
  final TextEditingController _noteCtrl = TextEditingController();
  final FocusNode _noteFocus = FocusNode();
  final FocusNode _sheetKeyFocus = FocusNode();
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final store = StoreScope.of(context);
    final data = store.data;
    final accounts = store.activeAccounts;
    final draft = widget.draft;

    if (draft != null) {
      final txType = draft.type;
      final moneyType = txType == TxType.income
          ? MoneyType.income
          : MoneyType.expense;
      final catOk = data.categories.any(
        (c) => c.id == draft.categoryId && c.type == moneyType,
      );
      final firstCat = data.categories
          .where((c) => c.type == moneyType && !c.archived)
          .firstOrNull;
      final accOk = data.accounts.any((a) => a.id == draft.accountId);
      final from = accOk ? draft.accountId : (accounts.firstOrNull?.id ?? '');
      final toOk =
          draft.toAccountId != null &&
          data.accounts.any((a) => a.id == draft.toAccountId && a.id != from);

      _type = txType;
      _adjustNegative = txType == TxType.adjust && draft.amount < 0;
      _amount = centsToInput(draft.amount.abs());
      _categoryId = catOk ? draft.categoryId : (firstCat?.id ?? '');
      _accountId = from;
      _fromId = from;
      _toId = toOk
          ? draft.toAccountId!
          : (accounts.where((a) => a.id != from).firstOrNull?.id ?? '');
      _date = draft.date;
      _noteCtrl.text = draft.note;
    } else {
      final initialType = switch (widget.initialMode) {
        QuickMode.income => TxType.income,
        QuickMode.transfer => TxType.transfer,
        QuickMode.expense => TxType.expense,
      };
      final recent = data.transactions.isEmpty
          ? null
          : (List<LedgerTransaction>.from(
              data.transactions,
            )..sort((a, b) => b.createdAt.compareTo(a.createdAt))).first;
      final fallbackAcc =
          accounts.where((a) => a.id == recent?.accountId).firstOrNull?.id ??
          accounts.firstOrNull?.id ??
          '';
      final moneyType = initialType == TxType.income
          ? MoneyType.income
          : MoneyType.expense;
      final firstCat = data.categories
          .where((c) => c.type == moneyType && !c.archived)
          .firstOrNull;

      _type = initialType;
      _amount = '';
      _categoryId = firstCat?.id ?? '';
      _accountId = fallbackAcc;
      _fromId = fallbackAcc;
      _toId = accounts.where((a) => a.id != fallbackAcc).firstOrNull?.id ?? '';
      _date = todayKey();
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    _noteFocus.dispose();
    _sheetKeyFocus.dispose();
    super.dispose();
  }

  bool get _isTransfer => _type == TxType.transfer;
  bool get _isAdjust => _type == TxType.adjust;
  int get _cents => parseAmountText(_amount);

  bool get _canSave =>
      _cents > 0 &&
      (_isTransfer
          ? _fromId.isNotEmpty && _toId.isNotEmpty && _fromId != _toId
          : _isAdjust
          ? _accountId.isNotEmpty
          : _accountId.isNotEmpty && _categoryId.isNotEmpty);

  List<Account> _accountChoices(AppStore store) {
    final choices = <Account>[...store.activeAccounts];
    final draft = widget.draft;
    if (draft != null) {
      final usedIds = {draft.accountId, ?draft.toAccountId};
      for (final a in store.data.accounts) {
        if (a.archived &&
            usedIds.contains(a.id) &&
            !choices.any((x) => x.id == a.id)) {
          choices.add(a);
        }
      }
    }
    return choices;
  }

  void _switchType(TxType next, AppStore store) {
    if (next == _type) return;
    final choices = _accountChoices(store);
    setState(() {
      _type = next;
      _noteCtrl.clear();
      _amount = '';
      if (next == TxType.transfer) {
        final from = choices.any((a) => a.id == _fromId)
            ? _fromId
            : (choices.any((a) => a.id == _accountId)
                  ? _accountId
                  : (choices.firstOrNull?.id ?? ''));
        final to = choices.any((a) => a.id == _toId && a.id != from)
            ? _toId
            : (choices.where((a) => a.id != from).firstOrNull?.id ?? '');
        _fromId = from;
        _toId = to;
      } else if (next == TxType.adjust) {
        _accountId = choices.any((a) => a.id == _accountId)
            ? _accountId
            : (choices.firstOrNull?.id ?? '');
      } else {
        final mt = next == TxType.income
            ? MoneyType.income
            : MoneyType.expense;
        _categoryId = store.activeCategories(mt).firstOrNull?.id ?? '';
      }
    });
  }

  void _pressKey(String key) {
    setState(() {
      if (key == 'back') {
        if (_amount.isNotEmpty) {
          _amount = _amount.substring(0, _amount.length - 1);
        }
        return;
      }
      if (key == '.') {
        if (_amount.contains('.')) return;
        _amount = _amount.isNotEmpty ? '$_amount.' : '0.';
        return;
      }
      final parts = _amount.split('.');
      if (parts.length > 1 && parts[1].length >= 2) return;
      if (parts[0].replaceFirst(RegExp(r'^0+'), '').length >= 8) return;
      if (_amount == '0') {
        _amount = key;
        return;
      }
      _amount = '$_amount$key';
    });
  }

  void _runParse(AppStore store) {
    if (_isTransfer || _isAdjust) return;
    final mt = _type == TxType.income ? MoneyType.income : MoneyType.expense;
    final parsed = parseQuickAdd(
      _noteCtrl.text,
      store.data.categories,
      type: mt,
    );
    if (parsed == null) {
      showAppToast(context, '没找到金额，试试“早餐 12”');
      return;
    }
    final matchedCat = parsed.categoryId != null
        ? store.data.categories
              .where(
                (c) => c.id == parsed.categoryId && c.type == mt && !c.archived,
              )
              .firstOrNull
        : null;
    setState(() {
      _amount = centsToInput(parsed.amount);
      if (matchedCat != null) _categoryId = matchedCat.id;
      _noteCtrl.text = parsed.note;
    });
    showAppToast(
      context,
      matchedCat != null ? '已识别：${matchedCat.name}' : '已识别金额，请选择分类',
    );
  }

  void _applyTemplate(QuickTemplate t, AppStore store) {
    final targetType = t.type.toTxType;
    final accounts = store.activeAccounts;
    final activeCats = store.activeCategories(t.type);
    final catOk = activeCats.any((c) => c.id == t.categoryId);
    final resolvedCatId = catOk
        ? t.categoryId
        : (activeCats.firstOrNull?.id ?? '');
    final accOk =
        t.accountId.isNotEmpty && accounts.any((a) => a.id == t.accountId);
    final resolvedAccountId = accOk
        ? t.accountId
        : (accounts.firstOrNull?.id ?? '');
    final bool catMissing = !catOk && t.categoryId.isNotEmpty;
    final bool accMissing = !accOk && t.accountId.isNotEmpty;
    setState(() {
      _type = targetType;
      _amount = centsToInput(t.amount);
      _categoryId = resolvedCatId;
      if ((accOk || accMissing) && resolvedAccountId.isNotEmpty) {
        _accountId = resolvedAccountId;
        _fromId = resolvedAccountId;
      }
      _noteCtrl.text = t.note;
    });
    if (catMissing && accMissing) {
      showAppToast(
        context,
        '已套用模板（原分类与账户已归档）',
        tone: ToastTone.warn,
      );
      return;
    }
    if (catMissing) {
      showAppToast(
        context,
        resolvedCatId.isNotEmpty
            ? '已套用模板（原分类已归档，已改选默认分类）'
            : '原分类不可用，请先选择分类',
        tone: ToastTone.warn,
      );
      return;
    }
    if (accMissing) {
      showAppToast(
        context,
        resolvedAccountId.isNotEmpty
            ? '已套用模板（原账户已归档，已改选默认账户）'
            : '原账户不可用，请先选择账户',
        tone: ToastTone.warn,
      );
      return;
    }
    showAppToast(
      context,
      _isSuggest(t) ? '已套用推荐，点“设为模板”可收藏' : '已套用模板',
    );
  }

  void _saveTemplate(QuickTemplate t, AppStore store) {
    if (store.corrupted) {
      showAppToast(
        context,
        '当前处于只读保护模式，请先恢复备份或重置数据',
        tone: ToastTone.warn,
      );
      return;
    }
    final activeCats = store.activeCategories(t.type);
    final catId = activeCats.any((c) => c.id == t.categoryId)
        ? t.categoryId
        : (activeCats.firstOrNull?.id ?? '');
    final activeAccounts = store.activeAccounts;
    final accId = activeAccounts.any((a) => a.id == t.accountId)
        ? t.accountId
        : (activeAccounts.firstOrNull?.id ?? '');
    if (catId.isEmpty || accId.isEmpty) {
      showAppToast(context, '缺少可用分类或账户，无法设为模板', tone: ToastTone.warn);
      return;
    }
    store.addTemplate(
      label: t.label,
      type: t.type,
      amount: t.amount,
      categoryId: catId,
      accountId: accId,
      note: t.note,
    );
    showAppToast(context, '已设为模板');
  }

  Future<void> _pickDate() async {
    final parts = _date.split('-');
    final initial = DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
    final first = initial.year < 2000 ? DateTime(initial.year) : DateTime(2000);
    final last = initial.year > 2100
        ? DateTime(initial.year, 12, 31)
        : DateTime(2100);
    final picked = await showDatePicker(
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

  void _submit(AppStore store) {
    if (store.corrupted) {
      showAppToast(
        context,
        '当前处于只读保护模式，请先恢复备份或重置数据',
        tone: ToastTone.warn,
      );
      return;
    }
    final draft = widget.draft;
    if (_isAdjust) {
      if (_cents <= 0) {
        showAppToast(context, '请先填写调整金额');
        return;
      }
      if (_accountId.isEmpty) {
        showAppToast(context, '请选择账户');
        return;
      }
      final signedAmount = _adjustNegative ? -_cents : _cents;
      if (draft != null) {
        store.updateTransaction(
          draft.id,
          type: TxType.adjust,
          amount: signedAmount,
          categoryId: '',
          accountId: _accountId,
          toAccountId: null,
          note: _noteCtrl.text.trim(),
          date: _date,
        );
        showAppToast(context, '已保存修改');
      }
      Navigator.of(context).pop();
      return;
    }
    if (_isTransfer) {
      if (_cents <= 0) {
        showAppToast(context, '请先填写转账金额');
        return;
      }
      if (_fromId.isEmpty || _toId.isEmpty) {
        showAppToast(context, '请选择转出和转入账户');
        return;
      }
      if (_fromId == _toId) {
        showAppToast(context, '转出和转入不能是同一个账户');
        return;
      }
      if (draft != null) {
        store.updateTransaction(
          draft.id,
          type: TxType.transfer,
          amount: _cents,
          categoryId: '',
          accountId: _fromId,
          toAccountId: _toId,
          note: _noteCtrl.text.trim(),
          date: _date,
        );
        showAppToast(context, '已保存修改');
      } else {
        store.addTransaction(
          type: TxType.transfer,
          amount: _cents,
          categoryId: '',
          accountId: _fromId,
          toAccountId: _toId,
          note: _noteCtrl.text.trim(),
          date: _date,
        );
        showAppToast(context, '已转账');
      }
      Navigator.of(context).pop();
      return;
    }

    if (!_canSave) {
      showAppToast(context, '请先填写金额和分类');
      return;
    }

    String? warning;
    if (_type == TxType.expense) {
      final targetMonth = _date.substring(0, 7);
      final others = store.data.transactions
          .where((t) => t.id != draft?.id)
          .toList();
      final totalBudget = findBudget(store.data.budgets, targetMonth, 'all');
      final catBudget = findBudget(
        store.data.budgets,
        targetMonth,
        _categoryId,
      );
      if (totalBudget != null) {
        final before = spentFor(others, targetMonth, 'all');
        final after = before + _cents;
        if (before <= totalBudget.amount && after > totalBudget.amount) {
          final prefix = targetMonth == currentMonth() ? '本月' : '当月';
          warning =
              '这笔之后，$prefix总预算已超支 ${yuan(after - totalBudget.amount)}';
        }
      }
      if (warning == null && catBudget != null) {
        final before = spentFor(others, targetMonth, _categoryId);
        final after = before + _cents;
        if (before <= catBudget.amount && after > catBudget.amount) {
          final catName =
              store.data.categories
                  .where((c) => c.id == _categoryId)
                  .firstOrNull
                  ?.name ??
              '分类';
          warning = '$catName预算已超支 ${yuan(after - catBudget.amount)}';
        }
      }
    }

    if (draft != null) {
      store.updateTransaction(
        draft.id,
        type: _type,
        amount: _cents,
        categoryId: _categoryId,
        accountId: _accountId,
        toAccountId: null,
        note: _noteCtrl.text.trim(),
        date: _date,
      );
      HapticFeedback.lightImpact();
      showAppToast(
        context,
        warning ?? '已保存修改',
        tone: warning != null ? ToastTone.warn : ToastTone.ok,
      );
    } else {
      store.addTransaction(
        type: _type,
        amount: _cents,
        categoryId: _categoryId,
        accountId: _accountId,
        note: _noteCtrl.text.trim(),
        date: _date,
      );
      HapticFeedback.lightImpact();
      showAppToast(
        context,
        warning ?? '已记一笔',
        tone: warning != null ? ToastTone.warn : ToastTone.ok,
      );
    }
    Navigator.of(context).pop();
  }

  Future<void> _remove(AppStore store) async {
    if (store.corrupted) {
      showAppToast(
        context,
        '当前处于只读保护模式，请先恢复备份或重置数据',
        tone: ToastTone.warn,
      );
      return;
    }
    final draft = widget.draft;
    if (draft == null) return;
    final ok = await showAppConfirm(
      context,
      title: '删除这笔记录？',
      message: '删除后无法恢复。',
      confirmText: '删除',
      danger: true,
    );
    if (!ok || !mounted) return;
    store.deleteTransaction(draft.id);
    showAppToast(context, '已删除');
    Navigator.of(context).pop();
  }

  KeyEventResult _handleDesktopKey(KeyEvent event, AppStore store) {
    if (_noteFocus.hasFocus) return KeyEventResult.ignored;
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final ch = event.character;
    if (ch != null && RegExp(r'^[0-9.]$').hasMatch(ch)) {
      _pressKey(ch);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _pressKey('back');
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter) {
      final primaryFocus = FocusManager.instance.primaryFocus;
      if (primaryFocus != null && primaryFocus != _sheetKeyFocus) {
        return KeyEventResult.ignored;
      }
      if (_canSave) _submit(store);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final store = StoreScope.of(context);
    final data = store.data;
    final accounts = store.activeAccounts;
    final draft = widget.draft;

    // 编辑历史账单时，已归档的分类/账户必须保留在选项中，绝不静默改写
    final moneyType = _type == TxType.income
        ? MoneyType.income
        : MoneyType.expense;
    final categories = (_isTransfer || _isAdjust)
        ? const <LedgerCategory>[]
        : data.categories
              .where((c) => c.type == moneyType && !c.archived)
              .toList();
    final archivedCategory = (draft != null && !_isTransfer && !_isAdjust)
        ? data.categories
              .where(
                (c) =>
                    c.id == draft.categoryId &&
                    c.type == moneyType &&
                    c.archived,
              )
              .firstOrNull
        : null;

    final accountChoices = _accountChoices(store);

    final templates = (_isTransfer || _isAdjust)
        ? const <QuickTemplate>[]
        : <QuickTemplate>[
            ...data.templates.where((t) => t.type == moneyType),
            if (_type == TxType.expense)
              ...suggestTemplates(data.transactions).where(
                (s) => !data.templates.any((t) => _sameTemplate(t, s)),
              ),
          ];

    final today = todayKey();
    final yesterday = dayOffset(today, -1);
    final before = dayOffset(today, -2);
    String accountName(String id) =>
        accountChoices.where((a) => a.id == id).firstOrNull?.name ?? '选择账户';

    final saveLabel = _isTransfer
        ? '确认转账'
        : _isAdjust
        ? '保存调账'
        : draft != null
        ? '保存修改'
        : _type == TxType.expense
        ? '记一笔支出'
        : '记一笔收入';

    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final showCustomKeypad = keyboardInset == 0;
    // 外层 showModalBottomSheet(useSafeArea: true) 与 _SheetPanel 的 SafeArea 会清零
    // MediaQuery.paddingOf，因此需用 viewPaddingOf 扣除挖孔/手势条后再判断是否紧凑模式。
    final usableHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewPaddingOf(context).vertical;
    final compact = usableHeight < 880;
    final double textScale = MediaQuery.textScalerOf(
      context,
    ).scale(1.0).clamp(1.0, 2.0);
    final double categoryTileExtent =
        (compact ? 68.0 : 76.0) + (textScale - 1.0) * 20.0;

    return Focus(
      focusNode: _sheetKeyFocus,
      autofocus: true,
      onKeyEvent: (_, event) => _handleDesktopKey(event, store),
      child: AnimatedPadding(
        padding: EdgeInsets.only(bottom: keyboardInset),
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
          // 顶部三态切换 + 关闭
          Padding(
            padding: EdgeInsets.fromLTRB(16, 2, 12, compact ? 2 : 6),
            child: Row(
              children: [
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      color: colors.surface2,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      children: [
                        _TypePill(
                          label: '支出',
                          active: _type == TxType.expense,
                          activeColor: colors.expense,
                          onTap: () => _switchType(TxType.expense, store),
                        ),
                        _TypePill(
                          label: '收入',
                          active: _type == TxType.income,
                          activeColor: colors.income,
                          onTap: () => _switchType(TxType.income, store),
                        ),
                        _TypePill(
                          label: '转账',
                          icon: 'transfer',
                          active: _type == TxType.transfer,
                          activeColor: colors.primary,
                          onTap: () => _switchType(TxType.transfer, store),
                        ),
                        if (draft?.type == TxType.adjust)
                          _TypePill(
                            label: '调账',
                            active: _isAdjust,
                            activeColor: colors.primary,
                            onTap: () => _switchType(TxType.adjust, store),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: '关闭',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: AppIcon('close', size: 20, color: colors.text2),
                ),
              ],
            ),
          ),

          // 金额展示（点击空白区域或数字区可收回备注焦点并恢复小键盘）
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _sheetKeyFocus.requestFocus(),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 18,
                vertical: compact ? 2 : 4,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '${_isAdjust ? (_adjustNegative ? '−' : '+') : ''}¥',
                    style: TextStyle(
                      color: _isAdjust
                          ? (_adjustNegative ? colors.expense : colors.income)
                          : colors.text3,
                      fontSize: compact ? 20 : 22,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _amount.isNotEmpty ? formatAmountInput(_amount) : '0.00',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: _amount.isNotEmpty ? colors.text : colors.text3,
                        fontSize: compact ? 30 : 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        fontFeatures: tabularFigures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // 备注与快速解析
          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              compact ? 2 : 4,
              16,
              compact ? 6 : 8,
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: colors.surface2,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  AppIcon('edit', size: 14, color: colors.text3),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Semantics(
                      label: '备注',
                      child: TextField(
                        controller: _noteCtrl,
                        focusNode: _noteFocus,
                        maxLength: 60,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) => (_isTransfer || _isAdjust)
                            ? _noteFocus.unfocus()
                            : _runParse(store),
                        style: TextStyle(color: colors.text, fontSize: 13.5),
                        decoration: InputDecoration(
                          counterText: '',
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 7,
                          ),
                          hintText: _isTransfer
                              ? '添加备注（可选）'
                              : _isAdjust
                              ? '添加调账说明（可选）'
                              : switch (Theme.of(context).platform) {
                                  TargetPlatform.windows ||
                                  TargetPlatform.macOS ||
                                  TargetPlatform.linux =>
                                    '备注，也可输入“早餐 12”后回车',
                                  _ => '备注，如“早餐 12”点 ⚡ 解析',
                                },
                          hintStyle: TextStyle(
                            color: colors.text3,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!_isTransfer && !_isAdjust)
                    Tooltip(
                      message: '快速解析',
                      child: InkWell(
                        onTap: () => _runParse(store),
                        borderRadius: BorderRadius.circular(999),
                        child: Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: colors.primary.withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Center(
                            child: AppIcon(
                              'zap',
                              size: 15,
                              color: colors.primary,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          // 中间可滚动区域
          Flexible(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 2, 16, compact ? 6 : 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_isTransfer) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppIcon(
                                  accountIcon(
                                    accountChoices
                                            .where((a) => a.id == _fromId)
                                            .firstOrNull
                                            ?.kind ??
                                        AccountKind.other,
                                  ),
                                  size: 15,
                                  color: colors.text2,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    accountName(_fromId),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: AppIcon(
                              'transfer',
                              size: 16,
                              color: colors.primary,
                            ),
                          ),
                          Expanded(
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                AppIcon(
                                  accountIcon(
                                    accountChoices
                                            .where((a) => a.id == _toId)
                                            .firstOrNull
                                            ?.kind ??
                                        AccountKind.other,
                                  ),
                                  size: 15,
                                  color: colors.text2,
                                ),
                                const SizedBox(width: 5),
                                Flexible(
                                  child: Text(
                                    accountName(_toId),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: colors.text,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (accountChoices.length < 2)
                      Text(
                        '至少需要两个账户才能转账，请到「我的」添加账户。',
                        style: TextStyle(color: colors.text3, fontSize: 12.5),
                      )
                    else ...[
                      _MetaRow(
                        label: '从',
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final a in accountChoices) ...[
                                AppChip(
                                  label:
                                      '${a.name}${a.archived ? '（已归档）' : ''}',
                                  icon: accountIcon(a.kind),
                                  active: _fromId == a.id,
                                  muted: _toId == a.id,
                                  small: true,
                                  onTap: () {
                                    setState(() {
                                      _fromId = a.id;
                                      if (_toId == a.id) {
                                        _toId =
                                            accountChoices
                                                .where((x) => x.id != a.id)
                                                .firstOrNull
                                                ?.id ??
                                            '';
                                      }
                                    });
                                  },
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      _MetaRow(
                        label: '到',
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final a in accountChoices) ...[
                                AppChip(
                                  label:
                                      '${a.name}${a.archived ? '（已归档）' : ''}',
                                  icon: accountIcon(a.kind),
                                  active: _toId == a.id,
                                  muted: _fromId == a.id,
                                  small: true,
                                  onTap: () {
                                    setState(() {
                                      _toId = a.id;
                                      if (_fromId == a.id) {
                                        _fromId =
                                            accountChoices
                                                .where((x) => x.id != a.id)
                                                .firstOrNull
                                                ?.id ??
                                            '';
                                      }
                                    });
                                  },
                                ),
                                const SizedBox(width: 6),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                  ] else if (_isAdjust) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '核对余额生成的调账记录，可调整金额方向或账户。',
                            style: TextStyle(
                              color: colors.text2,
                              fontSize: 12.5,
                            ),
                          ),
                          const SizedBox(height: 10),
                          _MetaRow(
                            label: '方向',
                            child: Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                AppChip(
                                  label: '增加余额',
                                  small: true,
                                  active: !_adjustNegative,
                                  onTap: () =>
                                      setState(() => _adjustNegative = false),
                                ),
                                AppChip(
                                  label: '减少余额',
                                  small: true,
                                  active: _adjustNegative,
                                  onTap: () =>
                                      setState(() => _adjustNegative = true),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // 推荐/已保存模板条
                    if (_type == TxType.expense && templates.isNotEmpty) ...[
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final t in templates) ...[
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  AppChip(
                                    label: t.label.isNotEmpty
                                        ? t.label
                                        : '常用记账',
                                    icon: _isSuggest(t) ? 'zap' : null,
                                    small: true,
                                    dashed: _isSuggest(t),
                                    trailing: Text(yuan(t.amount)),
                                    onTap: () => _applyTemplate(t, store),
                                  ),
                                  if (_isSuggest(t)) ...[
                                    const SizedBox(width: 2),
                                    Tooltip(
                                      message: '设为模板',
                                      child: InkWell(
                                        onTap: () => _saveTemplate(t, store),
                                        borderRadius: BorderRadius.circular(999),
                                        child: Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            color: colors.surface2,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Center(
                                            child: AppIcon(
                                              'plus-circle',
                                              size: 14,
                                              color: colors.text3,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(width: 8),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],

                    // 分类网格（固定行高 76px / 紧凑模式 68px，确保窄屏与字体放大不溢出）
                    if (categories.isEmpty && archivedCategory == null)
                      Text(
                        '还没有可用的分类，请到「我的 → 分类管理」中添加。',
                        style: TextStyle(color: colors.text3, fontSize: 12.5),
                      )
                    else
                      GridView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate:
                            SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 4,
                              mainAxisSpacing: compact ? 6 : 8,
                              crossAxisSpacing: 8,
                              mainAxisExtent: categoryTileExtent,
                            ),
                        children: [
                          if (archivedCategory != null)
                            _CategoryPickTile(
                              category: archivedCategory,
                              label: '${archivedCategory.name}（已归档）',
                              selected: _categoryId == archivedCategory.id,
                              compact: compact,
                              onTap: () => setState(
                                () => _categoryId = archivedCategory.id,
                              ),
                            ),
                          for (final c in categories)
                            _CategoryPickTile(
                              category: c,
                              label: c.name,
                              selected: _categoryId == c.id,
                              compact: compact,
                              onTap: () => setState(() => _categoryId = c.id),
                            ),
                        ],
                      ),
                  ],

                  SizedBox(height: compact ? 8 : 12),

                  if (!_isTransfer) ...[
                    _MetaRow(
                      label: '账户',
                      child: accounts.isEmpty && accountChoices.isEmpty
                          ? Text(
                              '还没有账户，请到「我的」添加',
                              style: TextStyle(
                                color: colors.text3,
                                fontSize: 12,
                              ),
                            )
                          : SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: [
                                  for (final a in accountChoices) ...[
                                    AppChip(
                                      label:
                                          '${a.name}${a.archived ? '（已归档）' : ''}',
                                      icon: accountIcon(a.kind),
                                      active: _accountId == a.id,
                                      small: true,
                                      onTap: () =>
                                          setState(() => _accountId = a.id),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                ],
                              ),
                            ),
                    ),
                    SizedBox(height: compact ? 6 : 8),
                  ],

                  _MetaRow(
                    label: '日期',
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final d in [
                            (key: today, label: '今天'),
                            (key: yesterday, label: '昨天'),
                            (key: before, label: '前天'),
                          ]) ...[
                            AppChip(
                              label: d.label,
                              small: true,
                              active: _date == d.key,
                              onTap: () => setState(() => _date = d.key),
                            ),
                            const SizedBox(width: 6),
                          ],
                          AppChip(
                            label: _date,
                            icon: 'calendar',
                            small: true,
                            active:
                                _date != today &&
                                _date != yesterday &&
                                _date != before,
                            onTap: _pickDate,
                          ),
                        ],
                      ),
                    ),
                  ),

                  if (draft != null) ...[
                    const SizedBox(height: 10),
                    Center(
                      child: TextButton.icon(
                        onPressed: () => _remove(store),
                        icon: AppIcon('trash', size: 15, color: colors.danger),
                        label: Text(
                          '删除这笔记录',
                          style: TextStyle(
                            color: colors.danger,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),

          // 底部数字键盘 + 提交按钮（软键盘弹起时收起自绘键盘，避免遮挡备注输入）
          Container(
            padding: EdgeInsets.fromLTRB(
              16,
              compact ? 8 : 10,
              16,
              compact ? 8 : 12,
            ),
            decoration: BoxDecoration(
              color: colors.surface,
              border: Border(top: BorderSide(color: colors.line)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showCustomKeypad) ...[
                  GridView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate:
                        SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          mainAxisSpacing: compact ? 5 : 6,
                          crossAxisSpacing: 6,
                          mainAxisExtent: compact ? 40 : 44,
                        ),
                    children: [
                      for (final k in const [
                        '1',
                        '2',
                        '3',
                        '4',
                        '5',
                        '6',
                        '7',
                        '8',
                        '9',
                        '.',
                        '0',
                      ])
                        _KeypadButton(label: k, onTap: () => _pressKey(k)),
                      _KeypadButton(
                        icon: 'backspace',
                        semanticLabel: '退格',
                        onTap: () => _pressKey('back'),
                      ),
                    ],
                  ),
                  SizedBox(height: compact ? 8 : 10),
                ],
                AppButton(
                  label: saveLabel,
                  block: true,
                  tall: true,
                  onPressed: _canSave ? () => _submit(store) : null,
                ),
              ],
            ),
          ),
        ],
        ),
      ),
    );
  }
}

class _TypePill extends StatelessWidget {
  const _TypePill({
    required this.label,
    required this.active,
    required this.activeColor,
    required this.onTap,
    this.icon,
  });

  final String label;
  final String? icon;
  final bool active;
  final Color activeColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Semantics(
        button: true,
        selected: active,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(vertical: 7),
            decoration: BoxDecoration(
              color: active ? colors.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
              boxShadow: active ? colors.shadowSm : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  AppIcon(
                    icon!,
                    size: 13.5,
                    color: active ? activeColor : colors.text3,
                  ),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? activeColor : colors.text3,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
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

class _CategoryPickTile extends StatelessWidget {
  const _CategoryPickTile({
    required this.category,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final LedgerCategory category;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final catColor = parseHexColor(category.color);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: EdgeInsets.symmetric(
            horizontal: 4,
            vertical: compact ? 3 : 6,
          ),
          decoration: BoxDecoration(
            color: selected ? colors.primarySoft : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? colors.primary : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: compact ? 32 : 36,
                height: compact ? 32 : 36,
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: AppIcon(
                    category.icon,
                    size: compact ? 18 : 19,
                    color: catColor,
                  ),
                ),
              ),
              SizedBox(height: compact ? 2 : 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? colors.primary : colors.text2,
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  height: 1.3,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetaRow extends StatelessWidget {
  const _MetaRow({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      children: [
        SizedBox(
          width: 36,
          child: Text(
            label,
            style: TextStyle(
              color: colors.text3,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }
}

class _KeypadButton extends StatelessWidget {
  const _KeypadButton({
    this.label,
    this.icon,
    this.semanticLabel,
    required this.onTap,
  });

  final String? label;
  final String? icon;
  final String? semanticLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      child: Material(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Center(
            child: icon != null
                ? AppIcon(icon!, size: 20, color: colors.text2)
                : Text(
                    label!,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
