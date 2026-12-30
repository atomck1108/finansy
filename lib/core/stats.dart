import 'dart:math';

import 'model.dart';
import 'money.dart';

class CategoryShare {
  const CategoryShare(this.categoryId, this.amount, this.share);
  final String categoryId;
  final double amount;

  /// Доля от всех расходов (или доходов) периода, 0…1.
  final double share;
}

List<CategoryShare> sharesOf(Iterable<Op> ops, Cur view) {
  final sums = <String, double>{};
  for (final o in ops) {
    sums.update(o.categoryId, (v) => v + o.inCur(view),
        ifAbsent: () => o.inCur(view));
  }
  final total = sums.values.fold(0.0, (a, b) => a + b);
  return [
    for (final e in sums.entries) CategoryShare(e.key, e.value, e.value / total),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
}

double sumOf(Iterable<Op> ops, Cur view) =>
    ops.fold(0.0, (a, o) => a + o.inCur(view));

class MonthStats {
  MonthStats(Iterable<Op> all, int year, int month, Cur view) {
    final ops =
        all.where((o) => o.day.year == year && o.day.month == month).toList();
    final inc = ops.where((o) => o.income), exp = ops.where((o) => !o.income);
    income = sumOf(inc, view);
    expense = sumOf(exp, view);
    expenseShares = sharesOf(exp, view);
    incomeShares = sharesOf(inc, view);
  }

  late final double income;
  late final double expense;
  late final List<CategoryShare> expenseShares;
  late final List<CategoryShare> incomeShares;

  double get saved => income - expense;

  /// Какая часть дохода осталась; null, если дохода не было.
  double? get savedShare => income > 0 ? saved / income : null;
}

const daysInMonth = 365.25 / 12;

/// Средние доход и расход в месяц за последние [window] дней.
class Averages {
  Averages(Iterable<Op> all, DateTime now, Cur view, {int window = 90}) {
    final today = dayOnly(now);
    final past = all.where((o) => !o.day.isAfter(today)).toList();
    if (past.isEmpty) return;
    final first = past.map((o) => o.day).reduce((a, b) => a.isBefore(b) ? a : b);
    days = min(window, today.difference(first).inDays + 1);
    final from = today.subtract(Duration(days: days - 1));
    final ops = past.where((o) => !o.day.isBefore(from)).toList();

    // Доход приходит раз-два в месяц: пока истории меньше месяца, считаем,
    // что записанное и есть месячный доход, а не умножаем зарплату на дни.
    income = sumOf(ops.where((o) => o.income), view) /
        max(days.toDouble(), daysInMonth) *
        daysInMonth;
    final exp = ops.where((o) => !o.income);
    if (days >= 30) {
      expense = sumOf(exp, view) / days * daysInMonth;
      return;
    }
    // Меньше месяца записей: категории с тратами хотя бы в два разных дня
    // растягиваем на месяц, а остальные (аренда, связь) берём один раз.
    // Неделя — минимум, чтобы два первых дня не дали огромный «месяц».
    final byCat = <String, List<Op>>{};
    for (final o in exp) {
      (byCat[o.categoryId] ??= []).add(o);
    }
    for (final l in byCat.values) {
      final repeats = l.map((o) => o.day).toSet().length > 1;
      expense += sumOf(l, view) * (repeats ? daysInMonth / max(days, 7) : 1);
    }
  }

  int days = 0;
  double income = 0;
  double expense = 0;

  bool get empty => days == 0;

  /// Меньше месяца записей: оценка грубая.
  bool get rough => days < 30;

  double get saved => income - expense;
}

/// Сколько накопится за [months] месяцев.
double forecast(double income, double expense, int months) =>
    (income - expense) * months;
