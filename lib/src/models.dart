/// Salinan persis dari src/types/index.ts
library;

class ChecklistItem {
  final String id;
  final String title;
  final String category;
  final bool completed;

  const ChecklistItem({
    required this.id,
    required this.title,
    required this.category,
    this.completed = false,
  });

  ChecklistItem copyWith({bool? completed}) => ChecklistItem(
        id: id,
        title: title,
        category: category,
        completed: completed ?? this.completed,
      );

  factory ChecklistItem.fromJson(Map<String, dynamic> json) => ChecklistItem(
        id: json['id'] as String,
        title: json['title'] as String,
        category: json['category'] as String,
        completed: json['completed'] == true,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'title': title, 'category': category, 'completed': completed};
}

class GpxPoint {
  final double latitude;
  final double longitude;
  final double? elevation;
  final String? time;

  GpxPoint({
    required this.latitude,
    required this.longitude,
    this.elevation,
    this.time,
  });

  factory GpxPoint.fromJson(Map<String, dynamic> json) => GpxPoint(
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
        elevation: json['altitude'] != null
            ? (json['altitude'] as num).toDouble()
            : (json['elevation'] != null
                ? (json['elevation'] as num).toDouble()
                : null),
        time: json['time'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        if (elevation != null) 'altitude': elevation,
        if (time != null) 'time': time,
      };
}

class Waypoint {
  final String? id;
  final String? name;
  final double latitude;
  final double longitude;

  Waypoint({
    this.id,
    this.name,
    required this.latitude,
    required this.longitude,
  });

  factory Waypoint.fromJson(Map<String, dynamic> json) => Waypoint(
        id: json['id'] as String?,
        name: json['name'] as String?,
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        if (name != null) 'name': name,
        'latitude': latitude,
        'longitude': longitude,
      };
}

class GpxData {
  final String name;
  final List<List<GpxPoint>> tracks;
  final List<Waypoint> waypoints;

  GpxData({
    required this.name,
    required this.tracks,
    required this.waypoints,
  });
}

class GroupMember {
  final String id;
  final String name;

  GroupMember({required this.id, required this.name});

  factory GroupMember.fromJson(Map<String, dynamic> json) => GroupMember(
        id: json['id'] as String,
        name: json['name'] as String,
      );

  Map<String, dynamic> toJson() => {'id': id, 'name': name};
}

class Expense {
  final String id;
  final String description;
  final num amount;
  final String paidBy;

  Expense({
    required this.id,
    required this.description,
    required this.amount,
    required this.paidBy,
  });

  factory Expense.fromJson(Map<String, dynamic> json) => Expense(
        id: json['id'] as String,
        description: json['description'] as String,
        amount: json['amount'] as num,
        paidBy: json['paidBy'] as String,
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'description': description, 'amount': amount, 'paidBy': paidBy};
}

class ExpenseGroup {
  final String id;
  final String name;
  final List<GroupMember> members;
  final List<Expense> expenses;
  final int createdAt;

  ExpenseGroup({
    required this.id,
    required this.name,
    required this.members,
    required this.expenses,
    required this.createdAt,
  });

  ExpenseGroup copyWith({
    List<GroupMember>? members,
    List<Expense>? expenses,
    String? name,
  }) =>
      ExpenseGroup(
        id: id,
        name: name ?? this.name,
        members: members ?? this.members,
        expenses: expenses ?? this.expenses,
        createdAt: createdAt,
      );

  factory ExpenseGroup.fromJson(Map<String, dynamic> json) => ExpenseGroup(
        id: json['id'] as String,
        name: json['name'] as String,
        members: (json['members'] as List? ?? [])
            .map((e) => GroupMember.fromJson(e as Map<String, dynamic>))
            .toList(),
        expenses: (json['expenses'] as List? ?? [])
            .map((e) => Expense.fromJson(e as Map<String, dynamic>))
            .toList(),
        createdAt: (json['createdAt'] as num).toInt(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'members': members.map((m) => m.toJson()).toList(),
        'expenses': expenses.map((e) => e.toJson()).toList(),
        'createdAt': createdAt,
      };
}

class Settlement {
  final String from;
  final String to;
  final num amount;

  Settlement({required this.from, required this.to, required this.amount});
}

/// Saldo per anggota: [paid] = total yang sudah dibayar, [balance] =
/// paid − bagian adil. Balance > 0 = berhak menerima, < 0 = masih kurang.
typedef MemberBalance = ({String memberId, String name, num paid, num balance});

/// Normalisasi nama anggota: trim + rapikan spasi + abaikan besar/kecil.
String normalizeMemberName(String name) =>
    name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

/// Gabungkan anggota duplikat (nama sama setelah normalisasi): expenses
/// dipindah ke anggota yang dipertahankan, anggota dobel dibuang.
ExpenseGroup dedupeMembers(ExpenseGroup g) {
  final byKey = <String, GroupMember>{};
  final members = <GroupMember>[];
  for (final m in g.members) {
    final key = normalizeMemberName(m.name);
    if (key.isEmpty) continue;
    if (!byKey.containsKey(key)) {
      byKey[key] = m;
      members.add(m);
    }
  }
  final expenses = g.expenses.map((e) {
    final payer = g.members.where((x) => x.id == e.paidBy).firstOrNull;
    final key = payer != null ? normalizeMemberName(payer.name) : '';
    final keep = byKey[key];
    if (keep != null && keep.id != e.paidBy) {
      return Expense(
          id: e.id, description: e.description, amount: e.amount, paidBy: keep.id);
    }
    return e;
  }).toList();
  return g.copyWith(members: members, expenses: expenses);
}

/// Hitung saldo & settlement minimal. Fungsi MURNI (bisa di-unit-test).
({List<MemberBalance> balances, List<Settlement> settlements})
    calculateSettlements(ExpenseGroup g) {
  if (g.members.isEmpty || g.expenses.isEmpty) {
    return (balances: [], settlements: []);
  }
  final totalExpense = g.expenses.fold<num>(0, (s, e) => s + e.amount);
  final fairShare = (totalExpense / g.members.length).round();

  final balances = g.members.map((m) {
    final paid = g.expenses
        .where((e) => e.paidBy == m.id)
        .fold<num>(0, (s, e) => s + e.amount);
    return (
      memberId: m.id,
      name: m.name,
      paid: paid,
      balance: (paid - fairShare).round(),
    );
  }).toList();

  final creditors = balances.where((b) => b.balance > 0).toList()
    ..sort((a, b) => b.balance.compareTo(a.balance));
  final debtors = balances.where((b) => b.balance < 0).toList()
    ..sort((a, b) => a.balance.compareTo(b.balance));

  final settlements = <Settlement>[];
  var ci = 0, di = 0;
  while (ci < creditors.length && di < debtors.length) {
    final creditor = creditors[ci];
    final debtor = debtors[di];
    final remainingCredit = creditor.balance;
    final remainingDebt = debtor.balance.abs();

    if (remainingCredit > remainingDebt) {
      settlements.add(Settlement(
          from: debtor.name, to: creditor.name, amount: remainingDebt.round()));
      creditors[ci] = (
        memberId: creditor.memberId,
        name: creditor.name,
        paid: creditor.paid,
        balance: remainingCredit - remainingDebt
      );
      di++;
    } else if (remainingCredit < remainingDebt) {
      settlements.add(Settlement(
          from: debtor.name, to: creditor.name, amount: remainingCredit.round()));
      debtors[di] = (
        memberId: debtor.memberId,
        name: debtor.name,
        paid: debtor.paid,
        balance: -(remainingDebt - remainingCredit)
      );
      ci++;
    } else {
      settlements.add(Settlement(
          from: debtor.name, to: creditor.name, amount: remainingCredit.round()));
      ci++;
      di++;
    }
  }
  return (balances: balances, settlements: settlements);
}

class ChatMessage {
  final String id;
  final String role; // 'user' | 'assistant'
  final String content;
  final int timestamp;

  ChatMessage({
    required this.id,
    required this.role,
    required this.content,
    required this.timestamp,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        id: json['id'] as String,
        role: json['role'] as String,
        content: json['content'] as String,
        timestamp: (json['timestamp'] as num).toInt(),
      );

  Map<String, dynamic> toJson() =>
      {'id': id, 'role': role, 'content': content, 'timestamp': timestamp};
}

/// Trip yang disimpan ke 'saved_trips' (dari rekaman viewer peta gunung /
/// HistoryScreen / TripDetail).
class Trip {
  final num id;
  final String date;
  final num distance;
  final String durationStr;
  final String paceStr;
  final List<GpxPoint> path;
  final List<Waypoint> waypoints;
  final num? maxElev;
  final String? mountainName;

  Trip({
    required this.id,
    required this.date,
    required this.distance,
    required this.durationStr,
    required this.paceStr,
    required this.path,
    required this.waypoints,
    this.maxElev,
    this.mountainName,
  });

  factory Trip.fromJson(Map<String, dynamic> json) => Trip(
        id: json['id'] as num,
        date: json['date'] as String,
        distance: json['distance'] as num,
        durationStr: json['durationStr'] as String,
        paceStr: json['paceStr'] as String,
        path: (json['path'] as List? ?? [])
            .map((e) => GpxPoint.fromJson(e as Map<String, dynamic>))
            .toList(),
        waypoints: (json['waypoints'] as List? ?? [])
            .map((e) => Waypoint.fromJson(e as Map<String, dynamic>))
            .toList(),
        maxElev: json['maxElev'] as num?,
        mountainName: json['mountainName'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'distance': distance,
        'durationStr': durationStr,
        'paceStr': paceStr,
        'path': path.map((p) => p.toJson()).toList(),
        'waypoints': waypoints.map((w) => w.toJson()).toList(),
        if (maxElev != null) 'maxElev': maxElev,
        if (mountainName != null) 'mountainName': mountainName,
      };
}
