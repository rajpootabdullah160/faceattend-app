import '../core/app_error.dart';
import '../core/format.dart';

final _formula = RegExp(r'^[\s\u0000-\u001f]*[=+@-]');

/// Quotes every field and guards spreadsheet formula prefixes, even after spaces.
String csv(List<List<Object?>> rows) =>
    '\uFEFF${rows.map((row) => row.map((value) {
      var v = value?.toString() ?? '';
      if (_formula.hasMatch(v)) v = "'$v";
      return '"${v.replaceAll('"', '""')}"';
    }).join(',')).join('\r\n')}';

class RosterRow {
  const RosterRow(this.roll, this.name);
  final String roll, name;
}

const _rollHeads = [
  'id', 'roll', 'rollno', 'rollnumber', 'studentid', 'registrationnumber', 'registrationno', 'regno', 'regnumber', //
];
const _nameHeads = ['name', 'fullname', 'studentname'];

/// Reads "Student ID, Name" from CSV or tab-separated text. A header allows any order.
List<RosterRow> readRoster(String input) {
  final str = input.replaceFirst('\uFEFF', '').trim();
  if (str.isEmpty || str.length > 500000) throw const AppError('Choose a non-empty roster up to 500 KB.');
  final delim = str.split(RegExp(r'\r?\n'))[0].contains('\t') ? '\t' : ',';
  final lines = <List<String>>[];
  var row = <String>[], part = StringBuffer(), quoted = false;
  for (var i = 0; i <= str.length; i++) {
    final ch = i == str.length ? '\n' : str[i];
    if (ch == '"') {
      if (quoted && i + 1 < str.length && str[i + 1] == '"') {
        part.write('"');
        i++;
      } else {
        quoted = !quoted;
      }
    } else if (!quoted && (ch == delim || ch == '\n')) {
      row.add(part.toString().trim());
      part = StringBuffer();
      if (ch == '\n') {
        if (row.any((x) => x.isNotEmpty)) lines.add(row);
        row = [];
      }
    } else {
      part.write(ch);
    }
  }
  if (quoted || lines.isEmpty) throw const AppError('Check the quotation marks and columns.');
  final header = lines[0].map((x) => x.toLowerCase().replaceAll(RegExp('[^a-z]'), '')).toList();
  var ri = header.indexWhere(_rollHeads.contains), ni = header.indexWhere(_nameHeads.contains);
  if (ri >= 0 && ni >= 0) {
    lines.removeAt(0);
  } else {
    ri = 0;
    ni = 1;
  }
  if (lines.isEmpty || lines.length > 1500) throw const AppError('Import between 1 and 1,500 students at a time.');
  final seen = <String>{};
  return [
    for (final (i, r) in lines.indexed)
      () {
        final roll = ri < r.length ? r[ri] : '', name = ni < r.length ? r[ni] : '';
        if (roll.isEmpty || name.isEmpty || roll.length > 64 || name.length > 100 || r.length < 2 ||
            RegExp(r'[\r\n]').hasMatch(name + roll)) {
          throw AppError('Student row ${i + 1} needs an ID and name.');
        }
        if (!seen.add(campusId(roll))) throw AppError('Duplicate ID in file: $roll');
        return RosterRow(roll, name);
      }(),
  ];
}
