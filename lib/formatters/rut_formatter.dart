import 'package:flutter/services.dart';

class RutFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue,
      TextEditingValue newValue,
      ) {
    String clean = newValue.text.replaceAll(RegExp(r'[^0-9kK]'), '').toUpperCase();

    if (clean.isEmpty) {
      return const TextEditingValue(
        text: '',
        selection: TextSelection.collapsed(offset: 0),
      );
    }

    if (clean.length > 9) clean = clean.substring(0, 9);

    final formatted = _formatRutString(clean);

    int cursorOffset = formatted.length;
    if (newValue.selection.baseOffset < newValue.text.length) {
      cursorOffset = newValue.selection.baseOffset + (formatted.length - newValue.text.length);
      if (cursorOffset < 0) cursorOffset = 0;
      if (cursorOffset > formatted.length) cursorOffset = formatted.length;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: cursorOffset),
    );
  }

  String _formatRutString(String clean) {
    if (clean.length <= 1) return clean;

    final body = clean.substring(0, clean.length - 1);
    final dv = clean.substring(clean.length - 1);

    final reversedBody = body.split('').reversed.join();
    final chunks = <String>[];

    for (var i = 0; i < reversedBody.length; i += 3) {
      final end = (i + 3 < reversedBody.length) ? i + 3 : reversedBody.length;
      chunks.add(reversedBody.substring(i, end));
    }

    final formattedBody = chunks.join('.').split('').reversed.join();
    return '$formattedBody-$dv';
  }
}
