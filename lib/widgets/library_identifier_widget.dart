import 'package:barcode_widget/barcode_widget.dart';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

enum LibraryIdentifierDisplayType { studentBarcode, facultyQr }

class LibraryIdentifierWidget extends StatelessWidget {
  final String identifier;
  final LibraryIdentifierDisplayType type;
  final double width;
  final double height;
  final bool showLabel;

  const LibraryIdentifierWidget({
    super.key,
    required this.identifier,
    required this.type,
    this.width = 280,
    this.height = 120,
    this.showLabel = true,
  });

  bool get _isStudentBarcode =>
      type == LibraryIdentifierDisplayType.studentBarcode;

  @override
  Widget build(BuildContext context) {
    if (identifier.isEmpty) {
      return const Center(child: Text('Identifier is unavailable.'));
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showLabel)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              _isStudentBarcode ? 'STUDENT BARCODE' : 'FACULTY QR CODE',
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
          ),
        Container(
          width: width,
          height: height,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.black12),
          ),
          child: Center(
            child: _isStudentBarcode
                ? BarcodeWidget(
                    barcode: Barcode.code128(),
                    data: identifier,
                    width: width - 30,
                    height: height - 30,
                    drawText: false,
                  )
                : QrImageView(
                    data: identifier,
                    version: QrVersions.auto,
                    size: height - 30,
                    backgroundColor: Colors.white,
                  ),
          ),
        ),
        const SizedBox(height: 6),
        SelectableText(
          'ID: $identifier',
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.8,
          ),
        ),
        if (showLabel) ...[
          const SizedBox(height: 4),
          Text(
            _isStudentBarcode
                ? 'Scan this barcode for library attendance.'
                : 'Present this QR code for library attendance.',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: Colors.grey),
          ),
        ],
      ],
    );
  }
}
