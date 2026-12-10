import 'package:flutter/material.dart';

/// Shows a transient snackbar message.
void showAppMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
