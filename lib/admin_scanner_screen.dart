import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'auth_screen.dart';
import 'services/library_identifier_service.dart';
import 'supabase_config.dart';
import 'core/app_colors.dart';

enum ScannerMode { student, faculty }

enum ScanActionMode { timeIn, timeOut }

class AdminScannerScreen extends StatefulWidget {
  const AdminScannerScreen({super.key});

  @override
  State<AdminScannerScreen> createState() => _AdminScannerScreenState();
}

class _AdminScannerScreenState extends State<AdminScannerScreen> {
  late final MobileScannerController _controller;
  late final LibraryIdentifierService _identifierService;

  ScannerMode _scannerMode = ScannerMode.student;
  ScanActionMode _actionMode = ScanActionMode.timeIn;

  bool _isHandlingDetection = false;

  String get _requestedAction =>
      _actionMode == ScanActionMode.timeIn ? 'time_in' : 'time_out';

  @override
  void initState() {
    super.initState();

    _identifierService = LibraryIdentifierService();

    _controller = MobileScannerController(
      detectionSpeed: DetectionSpeed.noDuplicates,
      formats: const [
        BarcodeFormat.qrCode,
        BarcodeFormat.code128,
        BarcodeFormat.code39,
        BarcodeFormat.code93,
        BarcodeFormat.codabar,
        BarcodeFormat.ean13,
        BarcodeFormat.ean8,
        BarcodeFormat.upcA,
        BarcodeFormat.upcE,
        BarcodeFormat.itf14,
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  String get _scannerTitle {
    return _scannerMode == ScannerMode.student
        ? 'Student School ID'
        : 'Faculty QR Code';
  }

  String get _scannerDescription {
    return _scannerMode == ScannerMode.student
        ? 'Position the student school ID barcode inside the scanning area.'
        : 'Position the faculty QR code inside the scanning area.';
  }

  Future<void> _handleDetection(BarcodeCapture capture) async {
    if (_isHandlingDetection || !mounted) return;

    Barcode? detectedBarcode;

    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;

      if (value == null || value.trim().isEmpty) {
        continue;
      }

      if (_scannerMode == ScannerMode.faculty) {
        if (barcode.format == BarcodeFormat.qrCode) {
          detectedBarcode = barcode;
          break;
        }
      } else {
        if (barcode.format != BarcodeFormat.qrCode &&
            barcode.format != BarcodeFormat.unknown) {
          detectedBarcode = barcode;
          break;
        }
      }
    }

    if (detectedBarcode == null) return;

    _isHandlingDetection = true;

    try {
      await _controller.stop();

      if (!mounted) return;

      await _processDetectedCode(
        detectedBarcode.rawValue!.trim(),
        detectedBarcode.format,
      );
    } catch (error) {
      debugPrint('Scanner processing error: $error');

      if (mounted) {
        await _showErrorDialog('Unable to process the detected code.');
      }
    } finally {
      if (mounted) {
        _isHandlingDetection = false;

        try {
          await _controller.start();
        } catch (error) {
          debugPrint('Unable to restart scanner: $error');
        }
      }
    }
  }

  Future<void> _processDetectedCode(
    String rawValue,
    BarcodeFormat format,
  ) async {
    try {
      // Send the identifier to the Supabase Edge Function.
      // The backend handles HMAC hashing and attendance processing.
      final result = await _identifierService.processScan(
        rawValue,
        requestedAction: _requestedAction,
      );

      if (!mounted) return;

      await _showAttendanceResult(result, format.name);
    } catch (error) {
      debugPrint('Attendance processing failed: $error');

      if (!mounted) return;

      await _showErrorDialog(
        'The attendance request could not be completed. '
        'Please try again.\n\n$error',
      );
    }
  }

  Future<void> _showAttendanceResult(
    AttendanceScanResult result,
    String formatLabel,
  ) async {
    final bool isSuccess = result.success;
    final bool isPendingConfirm = isSuccess && result.status == 'pending';

    final String actionTitle = switch (result.action) {
      'time_in' => isPendingConfirm ? 'TIME-IN SENT TO PC' : 'TIME-IN RECORDED',
      'time_out' =>
        isPendingConfirm ? 'TIME-OUT SENT TO PC' : 'TIME-OUT RECORDED',
      'rejected' => 'SCAN REJECTED',
      _ => isSuccess ? 'SCAN SUCCESSFUL' : 'SCAN FAILED',
    };

    final String fullName = [
      result.firstName,
      result.lastName,
    ].where((name) => name != null && name.trim().isNotEmpty).join(' ');

    final IconData resultIcon = isPendingConfirm
        ? Icons.send_to_mobile_outlined
        : isSuccess
        ? Icons.check_circle_outline
        : Icons.error_outline;

    final Color resultColor = isPendingConfirm
        ? AppColors.primary
        : isSuccess
        ? Colors.green
        : Colors.red;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          icon: Icon(resultIcon, color: resultColor, size: 52),
          title: Text(actionTitle, textAlign: TextAlign.center),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (fullName.isNotEmpty) ...[
                Text(
                  fullName,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 5),
              ],
              if (result.identifierNumber != null &&
                  result.identifierNumber!.isNotEmpty) ...[
                Text(
                  'ID: ${result.identifierNumber}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
              ],
              if (result.role != null && result.role!.isNotEmpty) ...[
                Text(
                  result.role!.toUpperCase(),
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
                const SizedBox(height: 12),
              ],
              Text(result.message, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              Text(
                'Source: $formatLabel',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
              ),
              if (result.queueId != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Queue #${result.queueId}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
              if (result.attendanceId != null) ...[
                const SizedBox(height: 4),
                Text(
                  'Attendance ID: ${result.attendanceId}',
                  style: const TextStyle(fontSize: 12, color: Colors.grey),
                ),
              ],
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('CONTINUE SCANNING'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _enterIdManually() async {
    final controller = TextEditingController();
    final code = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Enter Student / Employee ID'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Student ID or Employee ID',
            hintText: 'e.g. 1002911',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (v) {
            if (v.trim().isNotEmpty) Navigator.pop(dialogContext, v.trim());
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () {
              final v = controller.text.trim();
              if (v.isNotEmpty) Navigator.pop(dialogContext, v);
            },
            child: const Text('SEND SCAN'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (code == null || !mounted) return;

    _isHandlingDetection = true;
    try {
      await _controller.stop();
      if (!mounted) return;
      final result = await _identifierService.processScan(
        code,
        requestedAction: _requestedAction,
      );
      if (!mounted) return;
      await _showAttendanceResult(result, 'Manual Entry');
    } catch (error) {
      if (mounted) {
        await _showErrorDialog(
          'The attendance request could not be completed.\n\n$error',
        );
      }
    } finally {
      if (mounted) {
        _isHandlingDetection = false;
        try {
          await _controller.start();
        } catch (_) {}
      }
    }
  }

  Future<void> _showErrorDialog(String message) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.error_outline, color: Colors.red, size: 48),
          title: const Text('Processing Error'),
          content: Text(message, textAlign: TextAlign.center),
          actions: [
            FilledButton(
              onPressed: () {
                Navigator.of(dialogContext).pop();
              },
              child: const Text('OK'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _changeScannerMode(ScannerMode mode) async {
    if (_scannerMode == mode || !mounted) return;

    setState(() {
      _scannerMode = mode;
    });

    try {
      await _controller.start();
    } catch (error) {
      debugPrint('Unable to change scanner mode: $error');
    }
  }

  Widget _buildActionSelector() {
    final isTimeIn = _actionMode == ScanActionMode.timeIn;
    return SegmentedButton<ScanActionMode>(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return isTimeIn ? Colors.green.shade700 : Colors.orange.shade800;
          }
          return null;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return Colors.white;
          }
          return null;
        }),
      ),
      segments: const [
        ButtonSegment<ScanActionMode>(
          value: ScanActionMode.timeIn,
          label: Text('TIME-IN'),
          icon: Icon(Icons.login),
        ),
        ButtonSegment<ScanActionMode>(
          value: ScanActionMode.timeOut,
          label: Text('TIME-OUT'),
          icon: Icon(Icons.logout),
        ),
      ],
      selected: {_actionMode},
      onSelectionChanged: (selection) {
        setState(() => _actionMode = selection.first);
      },
    );
  }

  Widget _buildModeSelector() {
    return SegmentedButton<ScannerMode>(
      segments: const [
        ButtonSegment<ScannerMode>(
          value: ScannerMode.student,
          label: Text('Student'),
          icon: Icon(Icons.badge_outlined),
        ),
        ButtonSegment<ScannerMode>(
          value: ScannerMode.faculty,
          label: Text('Faculty'),
          icon: Icon(Icons.qr_code_2),
        ),
      ],
      selected: {_scannerMode},
      onSelectionChanged: (selection) {
        _changeScannerMode(selection.first);
      },
    );
  }

  Widget _buildScannerFrame() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: Stack(
        alignment: Alignment.center,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _handleDetection,
            onDetectError: (error, stackTrace) {
              debugPrint('Scanner detection error: $error');
            },
          ),
          IgnorePointer(
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.8),
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              margin: const EdgeInsets.all(35),
            ),
          ),
          Positioned(
            bottom: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(30),
              ),
              child: const Text(
                'Align code within the frame',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleFlashlight() async {
    try {
      await _controller.toggleTorch();
    } catch (error) {
      debugPrint('Flashlight error: $error');
    }
  }

  Future<void> _signOut() async {
    try {
      await _controller.stop();
      await SupabaseConfig.client.auth.signOut();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (route) => false,
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Sign out failed: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Attendance Scanner'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Library Attendance',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Select Time-In / Time-Out and account type before scanning.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),

            _buildActionSelector(),

            const SizedBox(height: 12),

            _buildModeSelector(),

            const SizedBox(height: 22),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Icon(
                      _scannerMode == ScannerMode.student
                          ? Icons.badge_outlined
                          : Icons.qr_code_2,
                      color: AppColors.primary,
                      size: 38,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _scannerTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _scannerDescription,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 18),

            SizedBox(height: 330, child: _buildScannerFrame()),

            const SizedBox(height: 18),

            OutlinedButton.icon(
              onPressed: _toggleFlashlight,
              icon: const Icon(Icons.flashlight_on),
              label: const Text('Toggle Flashlight'),
            ),

            const SizedBox(height: 10),

            FilledButton.icon(
              onPressed: _enterIdManually,
              icon: const Icon(Icons.keyboard_alt_outlined),
              label: const Text('Enter Student / Employee ID Manually'),
            ),

            const SizedBox(height: 12),

            const Text(
              'Student accounts use school ID barcodes. '
              'Faculty accounts use registered QR codes. '
              'Valid scans are processed by the attendance system.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
      ),
    );
  }
}
