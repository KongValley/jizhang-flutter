import 'dart:math';

import 'package:flutter/widgets.dart';

import 'models.dart';
import 'persistence.dart';
import 'stats.dart';
import 'storage.dart';
import 'utils.dart';

const Object _patchUnset = Object();

/// 全局状态管理：数据增删改、防抖持久化、损坏只读保护、周期账单到期入账
class AppStore extends ChangeNotifier {
  AppStore({
    required this._adapter,
    String Function()? todayProvider,
    Duration debounceDuration = saveDebounceDuration,
  }) : _todayProvider = todayProvider ?? todayKey {
    try {
      _data = loadData(_adapter);
      _corrupted = false;
    } on DataCorruptedException {
      _data = seedData();
      _corrupted = true;
    }

    _saver = DebouncedSaver(
      write: (d) => saveData(_adapter, d),
      delay: debounceDuration,
      onResult: (ok) {
        final nextFailed = !ok;
        if (_saveFailed != nextFailed) {
          _saveFailed = nextFailed;
          if (!_disposed) {
            notifyListeners();
          }
        }
      },
    );

    if (!_corrupted) {
      _processDueRecurring();
    }
  }

  final StorageAdapter _adapter;
  final String Function() _todayProvider;
  late final DebouncedSaver _saver;

  late AppData _data;
  late bool _corrupted;
  bool _saveFailed = false;
  bool _disposed = false;
  int _localRevision = 0;

  AppData get data => _data;

  /// 本地数据损坏，已进入只读保护模式（禁止自动回写，防止覆盖用户原始备份）
  bool get corrupted => _corrupted;

  /// 最近一次落盘失败
  bool get saveFailed => _saveFailed;

  /// 仅由本地用户改动 / 本地定时入账 / 备份恢复递增；云端拉取应用时不变，用于防回环同步
  int get localRevision => _localRevision;

  List<LedgerCategory> activeCategories(MoneyType type) =>
      _data.categories.where((c) => c.type == type && !c.archived).toList();

  List<Account> get activeAccounts =>
      _data.accounts.where((a) => !a.archived).toList();

  /// 周期账单待确认数量（含尚未生成待办的到期规则）
  int dueCount([String? today]) {
    final t = today ?? _todayProvider();
    final pendingDues = _data.recurringDues
        .where((d) => d.date.compareTo(t) <= 0)
        .length;
    final pendingRules = _data.recurring
        .where(
          (r) =>
              r.enabled &&
              !r.auto &&
              r.nextDate.compareTo(t) <= 0 &&
              (r.endDate == null ||
                  r.endDate!.isEmpty ||
                  r.nextDate.compareTo(r.endDate!) <= 0),
        )
        .length;
    return pendingDues + pendingRules;
  }

  /// 本地有未物化到期规则，或在恢复前台跨日后补算一次周期账单
  void processDueRecurringIfNeeded() {
    if (_corrupted || _disposed) return;
    _processDueRecurring();
  }

  void _commit(
    AppData next, {
    bool scheduleSave = true,
    bool countAsLocalMutation = true,
  }) {
    if (_disposed) return;
    _data = next;
    if (countAsLocalMutation) {
      _localRevision += 1;
    }
    if (scheduleSave && !_corrupted) {
      _saver.schedule(_data);
    }
    notifyListeners();
  }

  Map<String, int> _withTombstones(
    Map<String, int> current, {
    Map<String, int> add = const {},
    Iterable<String> remove = const [],
  }) {
    if (add.isEmpty && remove.isEmpty) return current;
    final next = Map<String, int>.from(current);
    for (final k in remove) {
      next.remove(k);
    }
    next.addAll(add);
    if (next.length > 1000) {
      final sorted = next.entries.toList()
        ..sort((a, b) => b.value.compareTo(a.value));
      next
        ..clear()
        ..addEntries(sorted.take(1000));
    }
    return next;
  }

  ({
    List<RecurringRule> recurring,
    List<RecurringDue> recurringDues,
    Map<String, int> addedTombstones,
  }) _pruneRecurringAndDues(
    AppData d,
    bool Function(RecurringRule r) removeWhere,
    int now,
  ) {
    final removedIds = <String>{};
    final remaining = <RecurringRule>[];
    final added = <String, int>{};
    for (final r in d.recurring) {
      if (removeWhere(r)) {
        removedIds.add(r.id);
        added['rec:${r.id}'] = now;
      } else {
        remaining.add(r);
      }
    }
    final remainingDues = <RecurringDue>[];
    for (final x in d.recurringDues) {
      if (removedIds.contains(x.ruleId)) {
        added['due:${x.ruleId}|${x.date}'] = now;
      } else {
        remainingDues.add(x);
      }
    }
    return (
      recurring: remaining,
      recurringDues: remainingDues,
      addedTombstones: added,
    );
  }

  void _patch(AppData Function(AppData d) fn) {
    // 只读保护模式下拒绝所有常规修改，仅允许 replaceData / resetAll 解除只读
    if (_corrupted) return;
    final updated = fn(_data).copyWith(
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    _commit(updated);
  }

  /// 应用切后台/退出前强制把尚未落盘的改动写入磁盘
  bool flushSave() {
    if (_corrupted) return false;
    return _saver.flush();
  }

  @override
  void dispose() {
    _disposed = true;
    if (!_corrupted) {
      _saver.dispose();
    } else {
      _saver.cancel();
    }
    super.dispose();
  }

  /// 启动时处理到期周期账单（幂等键：sourceRuleId|date 与 ruleId|date）
  void _processDueRecurring() {
    final today = _todayProvider();
    final dueKeys = {for (final d in _data.recurringDues) '${d.ruleId}|${d.date}'};
    final postedKeys = {
      for (final t in _data.transactions)
        if (t.sourceRuleId != null && t.sourceRuleId!.isNotEmpty)
          '${t.sourceRuleId}|${t.date}',
    };
    final now = DateTime.now().millisecondsSinceEpoch;
    final newTx = <LedgerTransaction>[];
    final newDues = List<RecurringDue>.from(_data.recurringDues);
    var changed = false;
    var ruleChanged = false;

    final recurring = _data.recurring.map((rule) {
      if (!rule.enabled) return rule;
      final res = dueInstances(rule, today: today);
      final fresh = res.dates
          .where((date) => !dueKeys.contains('${rule.id}|$date'))
          .toList();
      final hasEnd = rule.endDate != null && rule.endDate!.isNotEmpty;
      final ended = hasEnd && res.nextDate.compareTo(rule.endDate!) > 0;
      final progressed = rule.nextDate != res.nextDate || ended;
      if (fresh.isEmpty) {
        if (progressed) {
          ruleChanged = true;
          return rule.copyWith(
            nextDate: res.nextDate,
            enabled: ended ? false : rule.enabled,
          );
        }
        return rule;
      }
      changed = true;
      ruleChanged = true;
      for (final date in fresh) {
        final signKey = '${rule.id}|$date';
        if (rule.auto) {
          if (postedKeys.contains(signKey)) continue;
          postedKeys.add(signKey);
          newTx.add(
            LedgerTransaction(
              id: 't-auto-${rule.id}-$date',
              type: rule.type.toTxType,
              amount: rule.amount,
              categoryId: rule.categoryId,
              accountId: rule.accountId,
              note: rule.note.isNotEmpty ? rule.note : rule.name,
              date: date,
              sourceRuleId: rule.id,
              createdAt: now,
              updatedAt: now,
            ),
          );
        } else {
          dueKeys.add(signKey);
          newDues.add(
            RecurringDue(
              id: uid('d-'),
              ruleId: rule.id,
              date: date,
              createdAt: now,
            ),
          );
        }
      }
      return rule.copyWith(
        nextDate: res.nextDate,
        enabled: ended ? false : rule.enabled,
      );
    }).toList();

    if (!changed && !ruleChanged) return;
    _commit(
      _data.copyWith(
        transactions: newTx.isNotEmpty
            ? [...newTx, ..._data.transactions]
            : _data.transactions,
        recurring: recurring,
        recurringDues: newDues,
        updatedAt: now,
      ),
    );
  }

  /* ---------------- 流水操作 ---------------- */

  void addTransaction({
    required TxType type,
    required int amount,
    required String categoryId,
    required String accountId,
    String? toAccountId,
    required String note,
    required String date,
    String? sourceRuleId,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final tx = LedgerTransaction(
      id: uid('t-'),
      type: type,
      amount: amount,
      categoryId: categoryId,
      accountId: accountId,
      toAccountId: toAccountId,
      note: note,
      date: date,
      sourceRuleId: sourceRuleId,
      createdAt: now,
      updatedAt: now,
    );
    _patch((d) => d.copyWith(transactions: [tx, ...d.transactions]));
  }

  void updateTransaction(
    String id, {
    TxType? type,
    int? amount,
    String? categoryId,
    String? accountId,
    Object? toAccountId = _patchUnset,
    String? note,
    String? date,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        transactions: d.transactions
            .map((t) {
              if (t.id != id) return t;
              final nextType = type ?? t.type;
              final nextTo = nextType == TxType.transfer
                  ? (identical(toAccountId, _patchUnset)
                        ? t.toAccountId
                        : toAccountId as String?)
                  : null;
              return t.copyWith(
                type: nextType,
                amount: amount,
                categoryId: categoryId,
                accountId: accountId,
                toAccountId: nextTo,
                note: note,
                date: date,
                updatedAt: now,
              );
            })
            .toList(),
      ),
    );
  }

  void deleteTransaction(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        transactions: d.transactions.where((t) => t.id != id).toList(),
        tombstones: _withTombstones(d.tombstones, add: {'tx:$id': now}),
      ),
    );
  }

  /// 余额校准：把账户余额对齐到目标值（分），返回是否产生了调整记录
  bool reconcileAccount(String accountId, int targetBalance) {
    if (_corrupted) return false;
    Account? account;
    for (final a in _data.accounts) {
      if (a.id == accountId) {
        account = a;
        break;
      }
    }
    if (account == null) return false;
    final payload = adjustTransaction(
      account,
      _data.transactions,
      targetBalance,
      date: _todayProvider(),
    );
    if (payload == null) return false;
    addTransaction(
      type: TxType.adjust,
      amount: payload.amount,
      categoryId: '',
      accountId: payload.accountId,
      note: payload.note,
      date: payload.date,
    );
    return true;
  }

  /* ---------------- 分类操作 ---------------- */

  void addCategory({
    required String name,
    required String icon,
    required String color,
    required MoneyType type,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        categories: [
          ...d.categories,
          LedgerCategory(
            id: uid('c-'),
            name: name,
            icon: icon,
            color: color,
            type: type,
            updatedAt: now,
          ),
        ],
      ),
    );
  }

  void updateCategory(
    String id, {
    String? name,
    String? icon,
    String? color,
    MoneyType? type,
    bool? archived,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        categories: d.categories
            .map(
              (c) => c.id == id
                  ? c.copyWith(
                      name: name,
                      icon: icon,
                      color: color,
                      type: type,
                      archived: archived,
                      updatedAt: now,
                    )
                  : c,
            )
            .toList(),
      ),
    );
  }

  void deleteCategory(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      final pruned = _pruneRecurringAndDues(d, (r) => r.categoryId == id, now);
      final removedTombstones = <String, int>{
        'cat:$id': now,
        ...pruned.addedTombstones,
        for (final b in d.budgets)
          if (b.categoryId == id) 'bud:${b.month}|${b.categoryId}': now,
        for (final t in d.templates)
          if (t.categoryId == id) 'tpl:${t.id}': now,
      };
      return d.copyWith(
        categories: d.categories.where((c) => c.id != id).toList(),
        budgets: d.budgets.where((b) => b.categoryId != id).toList(),
        recurring: pruned.recurring,
        recurringDues: pruned.recurringDues,
        templates: d.templates.where((t) => t.categoryId != id).toList(),
        tombstones: _withTombstones(d.tombstones, add: removedTombstones),
      );
    });
  }

  /* ---------------- 账户操作 ---------------- */

  void addAccount({
    required String name,
    required AccountKind kind,
    required AccountNature nature,
    required int initialBalance,
    int? dueDay,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        accounts: [
          ...d.accounts,
          Account(
            id: uid('a-'),
            name: name,
            kind: kind,
            nature: nature,
            initialBalance: initialBalance,
            dueDay: dueDay,
            updatedAt: now,
          ),
        ],
      ),
    );
  }

  void updateAccount(
    String id, {
    String? name,
    AccountKind? kind,
    AccountNature? nature,
    int? initialBalance,
    Object? dueDay = _patchUnset,
    bool? archived,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        accounts: d.accounts
            .map(
              (a) => a.id == id
                  ? a.copyWith(
                      name: name,
                      kind: kind,
                      nature: nature,
                      initialBalance: initialBalance,
                      dueDay: identical(dueDay, _patchUnset)
                          ? a.dueDay
                          : dueDay as int?,
                      archived: archived,
                      updatedAt: now,
                    )
                  : a,
            )
            .toList(),
      ),
    );
  }

  void deleteAccount(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      final pruned = _pruneRecurringAndDues(d, (r) => r.accountId == id, now);
      final removedTombstones = <String, int>{
        'acc:$id': now,
        ...pruned.addedTombstones,
        for (final p in d.debts)
          if (p.accountId == id) 'debt:$id': now,
        for (final t in d.templates)
          if (t.accountId == id) 'tpl:${t.id}': now,
      };
      return d.copyWith(
        accounts: d.accounts.where((a) => a.id != id).toList(),
        debts: d.debts.where((p) => p.accountId != id).toList(),
        recurring: pruned.recurring,
        recurringDues: pruned.recurringDues,
        templates: d.templates.where((t) => t.accountId != id).toList(),
        tombstones: _withTombstones(d.tombstones, add: removedTombstones),
      );
    });
  }

  /* ---------------- 预算操作 ---------------- */

  void setBudget(String month, String categoryId, int amount) {
    setBudgets(month, {categoryId: amount});
  }

  /// 批量写入单月预算（单次提交与落盘），<=0 表示删除
  void setBudgets(String month, Map<String, int> categoryAmounts) {
    if (categoryAmounts.isEmpty) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      final existingByCat = <String, Budget>{};
      final kept = <Budget>[];
      for (final b in d.budgets) {
        if (b.month == month && categoryAmounts.containsKey(b.categoryId)) {
          existingByCat[b.categoryId] = b;
        } else {
          kept.add(b);
        }
      }
      final addedBudgets = <Budget>[];
      final addedTombs = <String, int>{};
      final clearedTombs = <String>[];
      for (final entry in categoryAmounts.entries) {
        final catId = entry.key;
        final amount = entry.value;
        final key = 'bud:$month|$catId';
        if (amount <= 0) {
          addedTombs[key] = now;
        } else {
          clearedTombs.add(key);
          addedBudgets.add(
            Budget(
              id: existingByCat[catId]?.id ?? uid('b-'),
              month: month,
              categoryId: catId,
              amount: amount,
              updatedAt: now,
            ),
          );
        }
      }
      return d.copyWith(
        budgets: [...kept, ...addedBudgets],
        tombstones: _withTombstones(
          d.tombstones,
          add: addedTombs,
          remove: clearedTombs,
        ),
      );
    });
  }

  void removeBudget(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      final addedTombs = <String, int>{
        for (final b in d.budgets)
          if (b.id == id) 'bud:${b.month}|${b.categoryId}': now,
      };
      return d.copyWith(
        budgets: d.budgets.where((b) => b.id != id).toList(),
        tombstones: _withTombstones(d.tombstones, add: addedTombs),
      );
    });
  }

  /* ---------------- 周期账单操作 ---------------- */

  void addRecurring({
    required String name,
    required MoneyType type,
    required int amount,
    required String categoryId,
    required String accountId,
    required String note,
    required RecurrenceRule rule,
    required int interval,
    required String nextDate,
    int? anchorDay,
    String? endDate,
    required bool auto,
    bool enabled = true,
  }) {
    final normalizedEnd =
        (endDate != null && endDate.isNotEmpty) ? endDate : null;
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        recurring: [
          ...d.recurring,
          RecurringRule(
            id: uid('r-'),
            name: name,
            type: type,
            amount: amount,
            categoryId: categoryId,
            accountId: accountId,
            note: note,
            rule: rule,
            interval: interval,
            nextDate: nextDate,
            anchorDay: anchorDay,
            endDate: normalizedEnd,
            auto: auto,
            enabled: enabled,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
    );
    processDueRecurringIfNeeded();
  }

  void updateRecurring(
    String id, {
    String? name,
    MoneyType? type,
    int? amount,
    String? categoryId,
    String? accountId,
    String? note,
    RecurrenceRule? rule,
    int? interval,
    String? nextDate,
    Object? anchorDay = _patchUnset,
    Object? endDate = _patchUnset,
    bool? auto,
    bool? enabled,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        recurring: d.recurring
            .map((r) {
              if (r.id != id) return r;
              final String? nextEnd;
              if (identical(endDate, _patchUnset)) {
                nextEnd = r.endDate;
              } else {
                final rawEnd = endDate as String?;
                nextEnd = (rawEnd != null && rawEnd.isNotEmpty) ? rawEnd : null;
              }
              return r.copyWith(
                name: name,
                type: type,
                amount: amount,
                categoryId: categoryId,
                accountId: accountId,
                note: note,
                rule: rule,
                interval: interval,
                nextDate: nextDate,
                anchorDay: identical(anchorDay, _patchUnset)
                    ? r.anchorDay
                    : anchorDay as int?,
                endDate: nextEnd,
                auto: auto,
                enabled: enabled,
                updatedAt: now,
              );
            })
            .toList(),
      ),
    );
    processDueRecurringIfNeeded();
  }

  void deleteRecurring(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      final pruned = _pruneRecurringAndDues(d, (r) => r.id == id, now);
      return d.copyWith(
        recurring: pruned.recurring,
        recurringDues: pruned.recurringDues,
        tombstones: _withTombstones(d.tombstones, add: pruned.addedTombstones),
      );
    });
  }

  /// 处理待确认周期账单：post = 入账，skip = 跳过
  void resolveRecurringDue(String dueId, {required bool post}) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      RecurringDue? due;
      for (final x in d.recurringDues) {
        if (x.id == dueId) {
          due = x;
          break;
        }
      }
      if (due == null) return d;
      RecurringRule? rule;
      for (final r in d.recurring) {
        if (r.id == due.ruleId) {
          rule = r;
          break;
        }
      }
      var transactions = d.transactions;
      if (post && rule != null) {
        transactions = [
          LedgerTransaction(
            id: uid('t-'),
            type: rule.type.toTxType,
            amount: rule.amount,
            categoryId: rule.categoryId,
            accountId: rule.accountId,
            note: rule.note.isNotEmpty ? rule.note : rule.name,
            date: due.date,
            sourceRuleId: rule.id,
            createdAt: now,
            updatedAt: now,
          ),
          ...transactions,
        ];
      }
      return d.copyWith(
        transactions: transactions,
        recurringDues: d.recurringDues.where((x) => x.id != dueId).toList(),
        tombstones: _withTombstones(
          d.tombstones,
          add: {'due:${due.ruleId}|${due.date}': now},
        ),
      );
    });
  }

  /* ---------------- 快捷模板操作 ---------------- */

  void addTemplate({
    required String label,
    required MoneyType type,
    required int amount,
    required String categoryId,
    required String accountId,
    required String note,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        templates: [
          ...d.templates,
          QuickTemplate(
            id: uid('q-'),
            label: label,
            type: type,
            amount: amount,
            categoryId: categoryId,
            accountId: accountId,
            note: note,
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
    );
  }

  void deleteTemplate(String id) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        templates: d.templates.where((t) => t.id != id).toList(),
        tombstones: _withTombstones(d.tombstones, add: {'tpl:$id': now}),
      ),
    );
  }

  /* ---------------- 还款计划操作 ---------------- */

  void saveDebtPlan(
    String accountId, {
    required int principal,
    required int monthlyPayment,
    required double apr,
    String? targetDate,
  }) {
    saveDebtAccountAndPlan(
      accountId,
      savePlan: true,
      principal: principal,
      monthlyPayment: monthlyPayment,
      apr: apr,
      targetDate: targetDate,
    );
  }

  /// 原子更新账户还款日与还款计划，合并为单次状态提交
  void saveDebtAccountAndPlan(
    String accountId, {
    bool updateDueDay = false,
    int? dueDay,
    bool savePlan = false,
    int principal = 0,
    int monthlyPayment = 0,
    double apr = 0,
    String? targetDate,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch((d) {
      var accounts = d.accounts;
      if (updateDueDay) {
        accounts = accounts
            .map(
              (a) => a.id == accountId
                  ? a.copyWith(dueDay: dueDay, updatedAt: now)
                  : a,
            )
            .toList();
      }
      var debts = d.debts;
      var tombstones = d.tombstones;
      if (savePlan) {
        DebtPlan? existing;
        for (final p in debts) {
          if (p.accountId == accountId) {
            existing = p;
            break;
          }
        }
        final next = DebtPlan(
          id: existing?.id ?? uid('dp-'),
          accountId: accountId,
          principal: max(0, principal),
          monthlyPayment: max(0, monthlyPayment),
          apr: clampDouble(apr, 0, 100),
          targetDate: targetDate,
          createdAt: existing?.createdAt ?? now,
          updatedAt: now,
        );
        debts = [...debts.where((p) => p.accountId != accountId), next];
        tombstones = _withTombstones(tombstones, remove: ['debt:$accountId']);
      }
      return d.copyWith(accounts: accounts, debts: debts, tombstones: tombstones);
    });
  }

  void deleteDebtPlan(String accountId) {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        debts: d.debts.where((p) => p.accountId != accountId).toList(),
        tombstones: _withTombstones(d.tombstones, add: {'debt:$accountId': now}),
      ),
    );
  }

  /* ---------------- 设置与备份恢复 ---------------- */

  void updateSettings({
    ThemeModeSetting? theme,
    bool? budgetReminder,
    bool? overspendAlert,
    List<String>? seenBadges,
  }) {
    _patch(
      (d) => d.copyWith(
        settings: d.settings.copyWith(
          theme: theme,
          budgetReminder: budgetReminder,
          overspendAlert: overspendAlert,
          seenBadges: seenBadges,
        ),
      ),
    );
  }

  void markBadgesSeen(List<String> ids) {
    if (ids.isEmpty) return;
    _patch((d) {
      final merged = {...d.settings.seenBadges, ...ids}.toList();
      return d.copyWith(settings: d.settings.copyWith(seenBadges: merged));
    });
  }

  void setTheme(ThemeModeSetting theme) {
    updateSettings(theme: theme);
  }

  /// 恢复备份：解除只读保护并立即调度落盘
  void replaceData(AppData next) {
    if (_disposed) return;
    _corrupted = false;
    _saveFailed = false;
    _commit(
      next.copyWith(updatedAt: DateTime.now().millisecondsSinceEpoch),
    );
    _processDueRecurring();
  }

  /// 应用云端同步拉取的数据：不递增 [localRevision]，避免触发自动回传
  void applySyncedData(AppData next) {
    if (_corrupted || _disposed) return;
    _saveFailed = false;
    _commit(next, countAsLocalMutation: false);
  }

  void clearTransactions() {
    final now = DateTime.now().millisecondsSinceEpoch;
    _patch(
      (d) => d.copyWith(
        transactions: const [],
        budgets: const [],
        recurringDues: const [],
        tombstones: _withTombstones(
          d.tombstones,
          add: {
            for (final t in d.transactions) 'tx:${t.id}': now,
            for (final b in d.budgets) 'bud:${b.month}|${b.categoryId}': now,
            for (final x in d.recurringDues) 'due:${x.ruleId}|${x.date}': now,
          },
        ),
      ),
    );
  }

  /// 恢复默认数据：解除只读保护
  void resetAll() {
    _corrupted = false;
    _saveFailed = false;
    _commit(seedData());
  }
}

class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({
    super.key,
    required AppStore store,
    required super.child,
  }) : super(notifier: store);

  static AppStore of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<StoreScope>();
    assert(scope != null, 'StoreScope.of() 必须在 StoreScope 内使用');
    return scope!.notifier!;
  }
}
