import 'package:flutter/widgets.dart';

import 'components.dart';

class PrefilledFields {
  final _filled = <TextEditingController, ({String text, double value})>{};

  void fill(TextEditingController field, double? value, String Function(double value) shown) {
    field.text = value == null ? '' : shown(value);
    if (value == null) {
      _filled.remove(field);
    } else {
      _filled[field] = (text: field.text, value: value);
    }
  }

  double? untouched(TextEditingController field) {
    final filled = _filled[field];
    return filled != null && filled.text == field.text ? filled.value : null;
  }

  double? metric(TextEditingController field, double Function(double value) convert) {
    final kept = untouched(field);
    if (kept != null) return kept;
    final entered = parseNumber(field.text);
    return entered == null ? null : convert(entered);
  }
}
