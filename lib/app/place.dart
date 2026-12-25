import 'package:flutter/widgets.dart';

import '../domain/register.dart';
import 'fields.dart';

/// A place in the app and what the user has chosen there. Null means untouched.
class Place {
  Place(this.name, {this.id, this.cid, this.query = '', this.status = 'all', this.period = 'all', this.from, this.to, //
      this.low = false, this.archived = false, this.day, this.batch});

  final String name;
  String? id, cid, from, to, day;
  String query, status, period;
  bool low, archived;
  double y = 0;
  BatchPage? batch;

  Place copy() => Place(name, id: id, cid: cid, query: query, status: status, period: period, from: from, to: to, //
      low: low, archived: archived, day: day, batch: batch)
    ..y = y;
}

/// Where the administrator is in degree, intake and student management.
class BatchPage {
  BatchPage({required this.term, required this.counts, this.code, this.batch, this.items = const [], //
      this.rights = const {}, this.sec = '', this.panel = 'courses'});
  int term;
  Map<String, int> counts;
  String? code, batch;
  List<Json> items;
  Json rights;
  String sec, panel;

  BatchPage copy({String? code, String? batch, List<Json>? items, Json? rights}) => BatchPage(term: term, //
      counts: counts, code: code ?? this.code, batch: batch ?? this.batch, items: items ?? this.items,
      rights: rights ?? this.rights);
}

/// The panel that slides over a page. Only one is open at a time.
class Sheet {
  Sheet(this.title, this.body, [Submit? onSubmit]) : form = FormModel(onSubmit);
  final String title;
  final Widget Function(FormModel f) body;
  final FormModel form;
  final key = GlobalKey();
}

/// The signed-in account. With [admin] set, an administrator is viewing [owner]'s register.
class Me {
  Me(this.json, {bool? admin, this.owner, this.ownerName, int? revision})
    : admin = admin ?? json['admin'] == true,
      revision = revision ?? (json['revision'] as num?)?.toInt() ?? 0;
  final Json json;
  final bool admin;
  final String? owner, ownerName;
  int revision;

  String get user => json['user'];
  String get name => json['name'];
  String get role => json['role'];
  bool get temp => json['temp'] == true;
  bool get isTeacher => role == 'teacher';
  bool get isAdmin => role == 'admin';
  bool get isStudent => role == 'student';
}

extension type Account(Json json) {
  String get user => json['user'];
  String get name => json['name'];
  bool get active => json['active'] == true;
  bool get temp => json['temp'] == true;
  num? get lastLogin => json['lastLogin'];
  int get classes => (json['nclasses'] as num?)?.toInt() ?? 0;
  int get people => (json['npeople'] as num?)?.toInt() ?? 0;
  int get sessions => (json['nsessions'] as num?)?.toInt() ?? 0;
}

/// The locked student check-in that is running.
class Gate {
  Gate(this.id, this.label, {required this.turn});
  final String id, label;
  final bool turn;
}
