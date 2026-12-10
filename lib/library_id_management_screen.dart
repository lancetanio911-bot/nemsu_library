
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_config.dart';
import 'services/library_id_admin_service.dart';
import 'widgets/library_identifier_widget.dart';

class LibraryIdManagementScreen extends StatefulWidget {
  const LibraryIdManagementScreen({super.key});

  @override
  State<LibraryIdManagementScreen> createState() =>
      _LibraryIdManagementScreenState();
}

class _LibraryIdManagementScreenState
    extends State<LibraryIdManagementScreen> {
  final LibraryIdAdminService _identifierService =
      LibraryIdAdminService();

  final ImagePicker _imagePicker = ImagePicker();
  final Map<String, Future<String?>> _photoUrlFutures = {};

  List<Map<String, dynamic>> _users = [];

  bool _loading = true;
  String? _error;
  String? _generatingUserId;

  @override
  void initState() {
    super.initState();
    _loadActiveUsers();
  }

  Future<void> _loadActiveUsers() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final currentUser = SupabaseConfig.client.auth.currentUser;

      if (currentUser == null) {
        throw Exception('Please sign in again.');
      }

      final admin = await SupabaseConfig.client
          .from('user_profiles')
          .select('role, account_status')
          .eq('id', currentUser.id)
          .maybeSingle();

      if (admin == null ||
          admin['role'] != 'admin' ||
          admin['account_status'] != 'active') {
        throw Exception('Administrator access is not authorized.');
      }

      final response = await SupabaseConfig.client
          .from('user_profiles')
          .select(
            'id, email, first_name, middle_name, last_name, role, '
            'contact_number, profile_photo_url',
          )
          .eq('account_status', 'active')
          .inFilter('role', ['student', 'faculty'])
          .order('last_name');

      if (!mounted) return;

      setState(() {
        _users = List<Map<String, dynamic>>.from(response);
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.toString();
      });
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
        });
      }
    }
  }

  String _userName(Map<String, dynamic> user) {
    final first = user['first_name']?.toString() ?? '';
    final middle = user['middle_name']?.toString() ?? '';
    final last = user['last_name']?.toString() ?? '';

    final name = [first, middle, last]
        .where((part) => part.trim().isNotEmpty)
        .join(' ');

    return name.isEmpty ? 'Unnamed User' : name;
  }

  Future<Map<String, dynamic>> _loadUserDetails(
    Map<String, dynamic> user,
  ) async {
    final userId = user['id'].toString();
    final isStudent = user['role'] == 'student';

    final profile = isStudent
        ? await SupabaseConfig.client
            .from('student_profiles')
            .select('student_number, program, year_level, section')
            .eq('user_id', userId)
            .maybeSingle()
        : await SupabaseConfig.client
            .from('faculty_profiles')
            .select('employee_number, position')
            .eq('user_id', userId)
            .maybeSingle();

    return profile ?? <String, dynamic>{};
  }

  Future<String?> _getPhotoUrl(String? photoPath) {
    if (photoPath == null || photoPath.trim().isEmpty) {
      return Future.value(null);
    }

    return _photoUrlFutures.putIfAbsent(photoPath, () async {
      try {
        return await SupabaseConfig.client.storage
            .from('library-id-photos')
            .createSignedUrl(photoPath, 3600);
      } catch (_) {
        return null;
      }
    });
  }

  Future<void> _editUserDetails(
    Map<String, dynamic> user,
  ) async {
    final userId = user['id'].toString();
    final contactController = TextEditingController(
      text: user['contact_number']?.toString() ?? '',
    );

    XFile? selectedPhoto;
    Uint8List? selectedPhotoBytes;
    bool saving = false;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Edit Library ID Details'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _userName(user),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FutureBuilder<String?>(
                      future: _getPhotoUrl(
                        user['profile_photo_url']?.toString(),
                      ),
                      builder: (context, snapshot) {
                        Widget photo;

                        if (selectedPhotoBytes != null) {
                          photo = Image.memory(
                            selectedPhotoBytes!,
                            fit: BoxFit.cover,
                          );
                        } else if (snapshot.hasData &&
                            snapshot.data != null) {
                          photo = Image.network(
                            snapshot.data!,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) =>
                                const Icon(Icons.person, size: 45),
                          );
                        } else {
                          photo = const Icon(
                            Icons.person,
                            size: 45,
                            color: Colors.grey,
                          );
                        }

                        return Column(
                          children: [
                            Container(
                              width: 100,
                              height: 100,
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: Colors.grey.shade200,
                                border: Border.all(
                                  color: Colors.grey.shade400,
                                ),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: photo,
                            ),
                            const SizedBox(height: 8),
                            OutlinedButton.icon(
                              onPressed: saving
                                  ? null
                                  : () async {
                                      final photo =
                                          await _imagePicker.pickImage(
                                        source: ImageSource.gallery,
                                        imageQuality: 85,
                                        maxWidth: 800,
                                        maxHeight: 800,
                                      );

                                      if (photo == null) return;
                                      final bytes = await photo.readAsBytes();

                                      if (dialogContext.mounted) {
                                        setDialogState(() {
                                          selectedPhoto = photo;
                                          selectedPhotoBytes = bytes;
                                        });
                                      }
                                    },
                              icon: const Icon(Icons.photo_library),
                              label: const Text('Choose 1 × 1 Photo'),
                            ),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: contactController,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(
                        labelText: 'Contact Number',
                        prefixIcon: Icon(Icons.phone),
                        border: OutlineInputBorder(),
                        hintText: '09XXXXXXXXX',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving
                      ? null
                      : () => Navigator.pop(dialogContext),
                  child: const Text('CANCEL'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          setDialogState(() {
                            saving = true;
                          });

                          try {
                            String? photoPath =
                                user['profile_photo_url']?.toString();

                            if (selectedPhoto != null &&
                                selectedPhotoBytes != null) {
                              final extension = selectedPhoto!.name
                                  .split('.')
                                  .last
                                  .toLowerCase();

                              if (!['jpg', 'jpeg', 'png', 'webp']
                                  .contains(extension)) {
                                throw Exception(
                                  'Please select a JPG, JPEG, PNG, or WEBP image.',
                                );
                              }

                              final contentType = switch (extension) {
                                'png' => 'image/png',
                                'webp' => 'image/webp',
                                _ => 'image/jpeg',
                              };

                              final newPath =
                                  '$userId/profile_${DateTime.now().millisecondsSinceEpoch}.$extension';

                              await SupabaseConfig.client.storage
                                  .from('library-id-photos')
                                  .uploadBinary(
                                    newPath,
                                    selectedPhotoBytes!,
                                    fileOptions: FileOptions(
                                      contentType: contentType,
                                      upsert: true,
                                    ),
                                  );

                              photoPath = newPath;
                              _photoUrlFutures.remove(newPath);
                            }

                            await SupabaseConfig.client
                                .from('user_profiles')
                                .update({
                                  'contact_number':
                                      contactController.text.trim(),
                                  'profile_photo_url': photoPath,
                                })
                                .eq('id', userId);

                            if (!mounted) return;

                            setState(() {
                              user['contact_number'] =
                                  contactController.text.trim();
                              user['profile_photo_url'] = photoPath;
                            });

                            if (!dialogContext.mounted) return;

                            Navigator.pop(dialogContext);

                            if (!mounted) return;

                            ScaffoldMessenger.of(context)
                                .showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Library ID details saved successfully.',
                                ),
                              ),
                            );
                          } catch (error) {
                            if (!dialogContext.mounted) return;

                            setDialogState(() {
                              saving = false;
                            });

                            if (!mounted) return;

                            ScaffoldMessenger.of(context)
                                .showSnackBar(
                              SnackBar(
                                content: Text(
                                  'Unable to save details: $error',
                                ),
                              ),
                            );
                          }
                        },
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Text('SAVE DETAILS'),
                ),
              ],
            );
          },
        );
      },
    );

    contactController.dispose();
  }

  Future<void> _generateIdentifier(
    Map<String, dynamic> user,
  ) async {
    final userId = user['id'].toString();
    final role = user['role'].toString();

    setState(() {
      _generatingUserId = userId;
    });

    try {
      final identifier = role == 'student'
          ? await _identifierService.generateStudentBarcode(userId)
          : await _identifierService.generateFacultyQrCode(userId);

      if (!mounted) return;

      await _showGeneratedId(
        user: user,
        identifier: identifier,
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to generate ID: $error'),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _generatingUserId = null;
        });
      }
    }
  }

  Future<void> _showGeneratedId({
    required Map<String, dynamic> user,
    required String identifier,
  }) async {
    final isStudent = user['role'] == 'student';

    Map<String, dynamic> details = {};

    try {
      details = await _loadUserDetails(user);
    } catch (_) {
      // The ID can still be displayed if profile details are unavailable.
    }

    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Library ID Generated'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _userName(user),
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 5),
                Text(
                  isStudent ? 'STUDENT' : 'FACULTY',
                  style: const TextStyle(
                    color: Color(0xFF174A73),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your ID card will include the saved photo, '
                  'contact number, account information, and code.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 15),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: Colors.grey.shade300),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: LibraryIdentifierWidget(
                    identifier: identifier,
                    type: isStudent
                        ? LibraryIdentifierDisplayType.studentBarcode
                        : LibraryIdentifierDisplayType.facultyQr,
                    width: 260,
                    height: 130,
                    showLabel: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('CLOSE'),
            ),
            FilledButton.icon(
              onPressed: () async {
                Navigator.pop(dialogContext);

                await _printIdCard(
                  user: user,
                  details: details,
                  identifier: identifier,
                );
              },
              icon: const Icon(Icons.print),
              label: const Text('PRINT ID'),
            ),
          ],
        );
      },
    );
  }

  Future<Uint8List?> _loadPhotoBytes(String? photoPath) async {
    if (photoPath == null || photoPath.trim().isEmpty) {
      return null;
    }

    try {
      return await SupabaseConfig.client.storage
          .from('library-id-photos')
          .download(photoPath);
    } catch (_) {
      return null;
    }
  }

  Future<void> _printIdCard({
    required Map<String, dynamic> user,
    required Map<String, dynamic> details,
    required String identifier,
  }) async {
    final isStudent = user['role'] == 'student';

    try {
      final photoBytes = await _loadPhotoBytes(
        user['profile_photo_url']?.toString(),
      );

      final document = pw.Document();

      final photo = photoBytes != null
          ? pw.MemoryImage(photoBytes)
          : null;

      document.addPage(
        pw.Page(
          pageFormat: PdfPageFormat(
            85.6 * PdfPageFormat.mm,
            54 * PdfPageFormat.mm,
          ),
          margin: const pw.EdgeInsets.all(3 * PdfPageFormat.mm),
          build: (context) {
            return pw.Container(
              decoration: pw.BoxDecoration(
                border: pw.Border.all(
                  color: PdfColors.blueGrey,
                  width: 1,
                ),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              padding: const pw.EdgeInsets.all(4),
              child: pw.Column(
                children: [
                  pw.Text(
                    'NORTH EASTERN MINDANAO STATE UNIVERSITY',
                    textAlign: pw.TextAlign.center,
                    style: pw.TextStyle(
                      fontSize: 7,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(
                    'LIBRARY IDENTIFICATION CARD',
                    style: const pw.TextStyle(fontSize: 6),
                  ),
                  pw.SizedBox(height: 5),
                  pw.Expanded(
                    child: pw.Row(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Container(
                          width: 25.4 * PdfPageFormat.mm,
                          height: 25.4 * PdfPageFormat.mm,
                          decoration: pw.BoxDecoration(
                            border: pw.Border.all(
                              color: PdfColors.grey,
                            ),
                          ),
                          child: photo != null
                              ? pw.Image(
                                  photo,
                                  fit: pw.BoxFit.cover,
                                )
                              : pw.Center(
                                  child: pw.Text(
                                    '1 × 1 PHOTO',
                                    textAlign: pw.TextAlign.center,
                                    style: const pw.TextStyle(
                                      fontSize: 6,
                                    ),
                                  ),
                                ),
                        ),
                        pw.SizedBox(width: 7),
                        pw.Expanded(
                          child: pw.Column(
                            crossAxisAlignment:
                                pw.CrossAxisAlignment.start,
                            children: [
                              pw.Text(
                                _userName(user).toUpperCase(),
                                maxLines: 2,
                                style: pw.TextStyle(
                                  fontSize: 8,
                                  fontWeight: pw.FontWeight.bold,
                                ),
                              ),
                              pw.SizedBox(height: 2),
                              pw.Text(
                                isStudent ? 'STUDENT' : 'FACULTY',
                                style: pw.TextStyle(
                                  fontSize: 6,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.blue800,
                                ),
                              ),
                              pw.SizedBox(height: 3),
                              if (isStudent) ...[
                                _pdfDetail(
                                  'Student No.',
                                  details['student_number'],
                                ),
                                _pdfDetail(
                                  'Program',
                                  details['program'],
                                ),
                                _pdfDetail(
                                  'Year / Section',
                                  [
                                    details['year_level'] == null
                                        ? null
                                        : 'Year ${details['year_level']}',
                                    details['section'],
                                  ]
                                      .where(
                                        (v) =>
                                            v != null &&
                                            v.toString().isNotEmpty,
                                      )
                                      .join(' / '),
                                ),
                              ] else ...[
                                _pdfDetail(
                                  'Employee No.',
                                  details['employee_number'],
                                ),
                                _pdfDetail(
                                  'Position',
                                  details['position'],
                                ),
                              ],
                              _pdfDetail(
                                'Contact',
                                user['contact_number'],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  pw.SizedBox(height: 2),
                  if (isStudent)
                    pw.BarcodeWidget(
                      barcode: pw.Barcode.code128(),
                      data: identifier,
                      width: 60 * PdfPageFormat.mm,
                      height: 10 * PdfPageFormat.mm,
                      drawText: false,
                    )
                  else
                    pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: identifier,
                      width: 15 * PdfPageFormat.mm,
                      height: 15 * PdfPageFormat.mm,
                    ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    'NEMSU LIBRARY • AUTHORIZED USER',
                    style: const pw.TextStyle(fontSize: 5),
                  ),
                ],
              ),
            );
          },
        ),
      );

      await Printing.layoutPdf(
        onLayout: (_) async => document.save(),
        name: 'Library_ID_${user['id']}',
      );
    } catch (error) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unable to print ID card: $error'),
        ),
      );
    }
  }

  pw.Widget _pdfDetail(String label, dynamic value) {
    final text = value?.toString().trim() ?? '';

    if (text.isEmpty) {
      return pw.SizedBox();
    }

    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Text(
        '$label: $text',
        maxLines: 1,
        style: const pw.TextStyle(fontSize: 5.5),
      ),
    );
  }

  Widget _buildUserCard(Map<String, dynamic> user) {
    final isStudent = user['role'] == 'student';
    final userId = user['id'].toString();
    final isGenerating = _generatingUserId == userId;
    final photoPath = user['profile_photo_url']?.toString();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.all(12),
        leading: FutureBuilder<String?>(
          future: _getPhotoUrl(photoPath),
          builder: (context, snapshot) {
            return CircleAvatar(
              radius: 25,
              backgroundColor: const Color(0xFFE8F1FC),
              backgroundImage: snapshot.data != null
                  ? NetworkImage(snapshot.data!)
                  : null,
              child: snapshot.data == null
                  ? Icon(
                      isStudent ? Icons.person : Icons.school,
                      color: const Color(0xFF174A73),
                    )
                  : null,
            );
          },
        ),
        title: Text(
          _userName(user),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 5),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(user['email']?.toString() ?? 'No email'),
              const SizedBox(height: 4),
              Text(
                user['contact_number']?.toString().isNotEmpty == true
                    ? user['contact_number'].toString()
                    : 'No contact number',
              ),
              const SizedBox(height: 4),
              Text(
                isStudent
                    ? 'Student • Barcode'
                    : 'Faculty • QR Code',
                style: const TextStyle(
                  color: Color(0xFF174A73),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        trailing: Wrap(
          spacing: 0,
          children: [
            IconButton(
              tooltip: 'Edit photo and contact number',
              onPressed: _generatingUserId != null
                  ? null
                  : () => _editUserDetails(user),
              icon: const Icon(
                Icons.edit_outlined,
                color: Color(0xFF174A73),
              ),
            ),
            isGenerating
                ? const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : IconButton(
                    tooltip: 'Generate library ID',
                    onPressed: _generatingUserId != null
                        ? null
                        : () => _generateIdentifier(user),
                    icon: const Icon(
                      Icons.badge_outlined,
                      color: Color(0xFF174A73),
                    ),
                  ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),
      appBar: AppBar(
        title: const Text('Library ID Management'),
        backgroundColor: const Color(0xFF174A73),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadActiveUsers,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadActiveUsers,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Generate Library IDs',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Color(0xFF174A73),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Edit the contact number and profile photo before '
              'generating and printing a library ID.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Student accounts',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text('Code 128 barcode with student information.'),
                    SizedBox(height: 10),
                    Text(
                      'Faculty accounts',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    Text('QR code with faculty information.'),
                    SizedBox(height: 10),
                    Text('Photo size: 1 × 1 inch on the printed ID.'),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 20),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      const Icon(
                        Icons.error_outline,
                        color: Colors.red,
                        size: 40,
                      ),
                      const SizedBox(height: 10),
                      const Text('Unable to load active accounts.'),
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _loadActiveUsers,
                        child: const Text('TRY AGAIN'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_users.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(25),
                  child: Center(
                    child: Text(
                      'No active student or faculty accounts found.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            else ...[
              Text(
                'Active Accounts (${_users.length})',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              ..._users.map(_buildUserCard),
            ],
          ],
        ),
      ),
    );
  }
}
