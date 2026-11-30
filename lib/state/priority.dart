import '../model/models.dart';

/// Score de priorité d'une tâche, calculé par des règles simples.
///
/// Plus le score est élevé, plus la tâche doit être faite tôt. Il combine
/// l'importance et l'urgence (échéance dépassée ou proche). Ce calcul servira
/// de base et de repli quand l'IA locale n'est pas disponible.
double priorityScore(Item item, DateTime today) {
  if (!item.isTask || item.done) return double.negativeInfinity;
  var score = item.importance.value * 10.0;
  final due = item.dueDate == null ? null : DateTime.tryParse(item.dueDate!);
  if (due != null) {
    final days = DateTime(
      due.year,
      due.month,
      due.day,
    ).difference(DateTime(today.year, today.month, today.day)).inDays;
    if (days < 0) {
      score += 40; // en retard
    } else if (days == 0) {
      score += 30; // aujourd'hui
    } else if (days <= 2) {
      score += 20;
    } else if (days <= 7) {
      score += 10;
    } else {
      score += 2;
    }
  }
  return score;
}

/// Trie les tâches par priorité décroissante, puis par échéance, puis par
/// date de création (les plus anciennes d'abord).
int comparePriority(Item a, Item b, DateTime today) {
  final s = priorityScore(b, today).compareTo(priorityScore(a, today));
  if (s != 0) return s;
  final da = a.dueDate ?? '9999-99-99';
  final db = b.dueDate ?? '9999-99-99';
  final d = da.compareTo(db);
  if (d != 0) return d;
  return a.createdAt.compareTo(b.createdAt);
}
