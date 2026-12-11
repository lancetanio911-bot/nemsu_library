import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/app_colors.dart';
import '../core/ui_helpers.dart';
import '../supabase_config.dart';

/// Modal dialog matching the NEMSU Library Patron Information Form (FM-LIBS-001)
/// so registrar/admin staff can encode or edit students and faculty without
/// creating per-patron login passwords.
class PatronFormDialog extends StatefulWidget {
  final List<Map<String, dynamic>> departments;
  final List<Map<String, dynamic>> programs;
  final Map<String, dynamic>? existingUser;
  final String initialRole;

  const PatronFormDialog({
    super.key,
    required this.departments,
    required this.programs,
    this.existingUser,
    this.initialRole = 'student',
  });

  static Future<bool> show(
    BuildContext context, {
    required List<Map<String, dynamic>> departments,
    required List<Map<String, dynamic>> programs,
    Map<String, dynamic>? existingUser,
    String initialRole = 'student',
  }) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PatronFormDialog(
        departments: departments,
        programs: programs,
        existingUser: existingUser,
        initialRole: initialRole,
      ),
    );
    return result == true;
  }

  @override
  State<PatronFormDialog> createState() => _PatronFormDialogState();
}

class _PatronFormDialogState extends State<PatronFormDialog> {
  final _formKey = GlobalKey<FormState>();
  final _picker = ImagePicker();

  late String _role;
  bool get _isEditing => widget.existingUser != null;
  bool get _isStudent => _role == 'student';

  // Common fields
  final _idNumberController = TextEditingController();
  final _lastNameController = TextEditingController();
  final _firstNameController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _cellNoController = TextEditingController();
  final _emailController = TextEditingController();
  final _usernameController = TextEditingController();

  // Student FM-LIBS-001 fields
  final _nicknameController = TextEditingController();
  final _courseController = TextEditingController();
  final _addressController = TextEditingController();
  final _birthDateController = TextEditingController();
  final _contactPersonController = TextEditingController();
  final _contactPersonCellController = TextEditingController();

  // Faculty fields
  final _positionController = TextEditingController();

  int? _departmentId;
  String? _gender;
  int _yearLevel = 1;
  DateTime? _birthDate;

  XFile? _selectedPhoto;
  Uint8List? _photoBytes;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final user = widget.existingUser;
    _role = user?['role']?.toString() ?? widget.initialRole;
    if (_role != 'student' && _role != 'faculty') {
      _role = 'student';
    }

    if (user != null) {
      _lastNameController.text = user['last_name']?.toString() ?? '';
      _firstNameController.text = user['first_name']?.toString() ?? '';
      _middleNameController.text = user['middle_name']?.toString() ?? '';
      _cellNoController.text = user['contact_number']?.toString() ?? '';
      _emailController.text = user['email']?.toString() ?? '';
      _usernameController.text = user['username']?.toString() ?? '';
      _departmentId = int.tryParse(user['department_id']?.toString() ?? '');

      if (_isStudent) {
        final sp = _embeddedMap(user['student_profiles']);
        _idNumberController.text = sp?['student_number']?.toString() ?? '';
        _nicknameController.text = sp?['nickname']?.toString() ?? '';
        _gender = sp?['gender']?.toString();
        _courseController.text = sp?['program']?.toString() ?? '';
        _addressController.text = sp?['home_address']?.toString() ?? '';
        _yearLevel = int.tryParse(sp?['year_level']?.toString() ?? '') ?? 1;
        if (_yearLevel < 1 || _yearLevel > 4) _yearLevel = 1;
        _contactPersonController.text =
            sp?['emergency_contact_name']?.toString() ?? '';
        _contactPersonCellController.text =
            sp?['emergency_contact_number']?.toString() ?? '';
        final dobRaw = sp?['date_of_birth']?.toString();
        if (dobRaw != null && dobRaw.isNotEmpty) {
          final parsed = DateTime.tryParse(dobRaw);
          if (parsed != null) {
            _birthDate = parsed;
            _birthDateController.text = _formatBirthDate(parsed);
          }
        }
      } else {
        final fp = _embeddedMap(user['faculty_profiles']);
        _idNumberController.text = fp?['employee_number']?.toString() ?? '';
        _positionController.text = fp?['position']?.toString() ?? '';
      }
    }
  }

  Map<String, dynamic>? _embeddedMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first);
    }
    return null;
  }

  @override
  void dispose() {
    _idNumberController.dispose();
    _lastNameController.dispose();
    _firstNameController.dispose();
    _middleNameController.dispose();
    _cellNoController.dispose();
    _emailController.dispose();
    _usernameController.dispose();
    _nicknameController.dispose();
    _courseController.dispose();
    _addressController.dispose();
    _birthDateController.dispose();
    _contactPersonController.dispose();
    _contactPersonCellController.dispose();
    _positionController.dispose();
    super.dispose();
  }

  String _formatBirthDate(DateTime d) {
    return '${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}-${d.year}';
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 19, now.month, now.day),
      firstDate: DateTime(1950),
      lastDate: now,
      helpText: 'Select Birth Date',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _birthDate = picked;
      _birthDateController.text = _formatBirthDate(picked);
    });
  }

  Future<void> _pickPhoto() async {
    try {
      final photo = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
        maxWidth: 800,
        maxHeight: 800,
      );
      if (photo == null) return;
      final bytes = await photo.readAsBytes();
      if (!mounted) return;
      setState(() {
        _selectedPhoto = photo;
        _photoBytes = bytes;
      });
    } catch (e) {
      if (mounted) showAppMessage(context, 'Unable to select photo: $e');
    }
  }

  String? _opt(TextEditingController c) {
    final v = c.text.trim();
    return v.isEmpty ? null : v;
  }

  Future<String?> _uploadPhotoIfNeeded(String userId) async {
    if (_selectedPhoto == null || _photoBytes == null) return null;
    final ext = _selectedPhoto!.name.split('.').last.toLowerCase();
    if (!['jpg', 'jpeg', 'png', 'webp'].contains(ext)) {
      throw Exception('Please select a JPG, JPEG, PNG, or WEBP image.');
    }
    final contentType = switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
    final path =
        '$userId/profile_${DateTime.now().millisecondsSinceEpoch}.$ext';
    await SupabaseConfig.client.storage
        .from('library-id-photos')
        .uploadBinary(
          path,
          _photoBytes!,
          fileOptions: FileOptions(contentType: contentType, upsert: true),
        );
    return path;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _saving = true);

    try {
      final supabase = SupabaseConfig.client;

      if (_isStudent) {
        if (_isEditing) {
          final uid = widget.existingUser!['id'].toString();
          await supabase.rpc(
            'admin_update_student_patron',
            params: {
              'p_user_id': uid,
              'p_student_number': _idNumberController.text.trim(),
              'p_last_name': _lastNameController.text.trim(),
              'p_first_name': _firstNameController.text.trim(),
              'p_program': _courseController.text.trim(),
              'p_year_level': _yearLevel,
              'p_department_id': _departmentId,
              'p_middle_name': _opt(_middleNameController),
              'p_nickname': _opt(_nicknameController),
              'p_gender': _gender,
              'p_home_address': _opt(_addressController),
              'p_contact_number': _opt(_cellNoController),
              'p_date_of_birth': _birthDate?.toIso8601String().substring(0, 10),
              'p_emergency_contact_name': _opt(_contactPersonController),
              'p_emergency_contact_number': _opt(_contactPersonCellController),
              'p_email': _opt(_emailController),
              'p_username': _opt(_usernameController),
            },
          );
          final photoPath = await _uploadPhotoIfNeeded(uid);
          if (photoPath != null) {
            await supabase
                .from('user_profiles')
                .update({'profile_photo_url': photoPath})
                .eq('id', uid);
          }
        } else {
          final createdId = await supabase.rpc(
            'admin_create_student_patron',
            params: {
              'p_student_number': _idNumberController.text.trim(),
              'p_last_name': _lastNameController.text.trim(),
              'p_first_name': _firstNameController.text.trim(),
              'p_program': _courseController.text.trim(),
              'p_year_level': _yearLevel,
              'p_department_id': _departmentId,
              'p_middle_name': _opt(_middleNameController),
              'p_nickname': _opt(_nicknameController),
              'p_gender': _gender,
              'p_home_address': _opt(_addressController),
              'p_contact_number': _opt(_cellNoController),
              'p_date_of_birth': _birthDate?.toIso8601String().substring(0, 10),
              'p_emergency_contact_name': _opt(_contactPersonController),
              'p_emergency_contact_number': _opt(_contactPersonCellController),
              'p_email': _opt(_emailController),
              'p_username': _opt(_usernameController),
            },
          );
          final uid = createdId?.toString();
          if (uid != null && uid.isNotEmpty) {
            final photoPath = await _uploadPhotoIfNeeded(uid);
            if (photoPath != null) {
              await supabase
                  .from('user_profiles')
                  .update({'profile_photo_url': photoPath})
                  .eq('id', uid);
            }
          }
        }
      } else {
        if (_isEditing) {
          final uid = widget.existingUser!['id'].toString();
          await supabase.rpc(
            'admin_update_faculty_patron',
            params: {
              'p_user_id': uid,
              'p_employee_number': _idNumberController.text.trim(),
              'p_last_name': _lastNameController.text.trim(),
              'p_first_name': _firstNameController.text.trim(),
              'p_middle_name': _opt(_middleNameController),
              'p_position': _opt(_positionController),
              'p_department_id': _departmentId,
              'p_contact_number': _opt(_cellNoController),
              'p_email': _opt(_emailController),
              'p_username': _opt(_usernameController),
            },
          );
          final photoPath = await _uploadPhotoIfNeeded(uid);
          if (photoPath != null) {
            await supabase
                .from('user_profiles')
                .update({'profile_photo_url': photoPath})
                .eq('id', uid);
          }
        } else {
          final createdId = await supabase.rpc(
            'admin_create_faculty_patron',
            params: {
              'p_employee_number': _idNumberController.text.trim(),
              'p_last_name': _lastNameController.text.trim(),
              'p_first_name': _firstNameController.text.trim(),
              'p_middle_name': _opt(_middleNameController),
              'p_position': _opt(_positionController),
              'p_department_id': _departmentId,
              'p_contact_number': _opt(_cellNoController),
              'p_email': _opt(_emailController),
              'p_username': _opt(_usernameController),
            },
          );
          final uid = createdId?.toString();
          if (uid != null && uid.isNotEmpty) {
            final photoPath = await _uploadPhotoIfNeeded(uid);
            if (photoPath != null) {
              await supabase
                  .from('user_profiles')
                  .update({'profile_photo_url': photoPath})
                  .eq('id', uid);
            }
          }
        }
      }

      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      showAppMessage(context, 'Unable to save patron: $error');
    }
  }

  List<Map<String, dynamic>> get _filteredPrograms {
    if (_departmentId == null) return widget.programs;
    return widget.programs
        .where((p) => (p['college_id'] as num?)?.toInt() == _departmentId)
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final availableDeptIds = widget.departments
        .map((d) => (d['id'] as num).toInt())
        .toSet();
    final safeDeptId = availableDeptIds.contains(_departmentId)
        ? _departmentId
        : null;
    final courseSuggestions = _filteredPrograms
        .map((p) => p['program_name'].toString())
        .toList();

    return AlertDialog(
      title: Text(
        _isEditing
            ? 'Edit ${_isStudent ? 'Student' : 'Faculty'} Patron'
            : 'Add Patron (Library Form FM-LIBS-001)',
      ),
      content: SizedBox(
        width: 560,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isEditing) ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'student',
                        label: Text('Student'),
                        icon: Icon(Icons.school_outlined),
                      ),
                      ButtonSegment(
                        value: 'faculty',
                        label: Text('Faculty'),
                        icon: Icon(Icons.badge_outlined),
                      ),
                    ],
                    selected: {_role},
                    onSelectionChanged: _saving
                        ? null
                        : (sel) => setState(() => _role = sel.first),
                  ),
                  const SizedBox(height: 14),
                ],

                // 1x1 Photo picker (optional)
                Row(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        border: Border.all(color: Colors.grey.shade400),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: _photoBytes != null
                          ? Image.memory(_photoBytes!, fit: BoxFit.cover)
                          : const Icon(Icons.person, size: 36, color: Colors.grey),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _saving ? null : _pickPhoto,
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(
                          _selectedPhoto == null
                              ? 'Upload 1x1 Photo (Optional)'
                              : _selectedPhoto!.name,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Student ID / Employee ID
                TextFormField(
                  controller: _idNumberController,
                  maxLength: 30,
                  decoration: InputDecoration(
                    labelText: _isStudent ? 'Student ID *' : 'Employee ID *',
                    hintText: _isStudent ? 'e.g. 1002911' : 'e.g. EMP-001',
                    prefixIcon: const Icon(Icons.qr_code_2),
                    border: const OutlineInputBorder(),
                    counterText: '',
                  ),
                  validator: (v) => (v == null || v.trim().isEmpty)
                      ? (_isStudent
                            ? 'Student ID is required.'
                            : 'Employee ID is required.')
                      : null,
                ),
                const SizedBox(height: 12),

                // Last Name, First Name
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _lastNameController,
                        decoration: const InputDecoration(
                          labelText: 'Last Name *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Required'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _firstNameController,
                        decoration: const InputDecoration(
                          labelText: 'First Name *',
                          border: OutlineInputBorder(),
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Required'
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Middle Name, Nickname (student) or Position (faculty)
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _middleNameController,
                        decoration: const InputDecoration(
                          labelText: 'Middle Name',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _isStudent
                          ? TextFormField(
                              controller: _nicknameController,
                              decoration: const InputDecoration(
                                labelText: 'Nick Name',
                                border: OutlineInputBorder(),
                              ),
                            )
                          : TextFormField(
                              controller: _positionController,
                              decoration: const InputDecoration(
                                labelText: 'Position',
                                border: OutlineInputBorder(),
                              ),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                if (_isStudent) ...[
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _gender,
                          decoration: const InputDecoration(
                            labelText: 'Gender',
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(value: 'Male', child: Text('Male')),
                            DropdownMenuItem(
                              value: 'Female',
                              child: Text('Female'),
                            ),
                            DropdownMenuItem(
                              value: 'Other',
                              child: Text('Other'),
                            ),
                          ],
                          onChanged: _saving
                              ? null
                              : (v) => setState(() => _gender = v),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          initialValue: _yearLevel,
                          decoration: const InputDecoration(
                            labelText: 'Year Level',
                            border: OutlineInputBorder(),
                          ),
                          items: List.generate(
                            4,
                            (i) => DropdownMenuItem(
                              value: i + 1,
                              child: Text('${i + 1}${_yearSuffix(i + 1)} Year'),
                            ),
                          ),
                          onChanged: _saving
                              ? null
                              : (v) {
                                  if (v != null) setState(() => _yearLevel = v);
                                },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],

                // College / Department
                DropdownButtonFormField<int>(
                  initialValue: safeDeptId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'College / Department',
                    border: OutlineInputBorder(),
                  ),
                  items: [
                    const DropdownMenuItem<int>(
                      value: null,
                      child: Text('Unassigned'),
                    ),
                    ...widget.departments.map(
                      (d) => DropdownMenuItem<int>(
                        value: (d['id'] as num).toInt(),
                        child: Text(
                          d['department_name'].toString(),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _departmentId = v),
                ),
                const SizedBox(height: 12),

                if (_isStudent) ...[
                  // Course (supports typing like "BSCS" or choosing from registered programs)
                  TextFormField(
                    controller: _courseController,
                    decoration: InputDecoration(
                      labelText: 'Course *',
                      hintText: 'e.g. BSCS',
                      border: const OutlineInputBorder(),
                      suffixIcon: courseSuggestions.isEmpty
                          ? null
                          : PopupMenuButton<String>(
                              tooltip: 'Select from saved courses',
                              icon: const Icon(Icons.arrow_drop_down),
                              onSelected: (val) =>
                                  setState(() => _courseController.text = val),
                              itemBuilder: (_) => courseSuggestions
                                  .map(
                                    (c) => PopupMenuItem(
                                      value: c,
                                      child: Text(c),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                    validator: (v) => (v == null || v.trim().isEmpty)
                        ? 'Course is required.'
                        : null,
                  ),
                  const SizedBox(height: 12),

                  // Address
                  TextFormField(
                    controller: _addressController,
                    decoration: const InputDecoration(
                      labelText: 'Address',
                      hintText: 'Barangay, Municipality, Province',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // Cell No. + Birth Date (student)
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cellNoController,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(
                          labelText: 'Cell No.',
                          hintText: '09XXXXXXXXX',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    if (_isStudent) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _birthDateController,
                          readOnly: true,
                          onTap: _saving ? null : _pickBirthDate,
                          decoration: const InputDecoration(
                            labelText: 'Birth Date',
                            hintText: 'MM-DD-YYYY',
                            suffixIcon: Icon(Icons.calendar_month, size: 18),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 12),

                if (_isStudent) ...[
                  // Contact Person + Contact Person Cell No.
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _contactPersonController,
                          decoration: const InputDecoration(
                            labelText: 'Contact Person',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextFormField(
                          controller: _contactPersonCellController,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Contact Person Cell No.',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                ],

                // Email Add + Username
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _emailController,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Add',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextFormField(
                        controller: _usernameController,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context, false),
          child: const Text('CANCEL'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(_isEditing ? 'SAVE CHANGES' : 'ADD PATRON'),
        ),
      ],
    );
  }

  String _yearSuffix(int y) => switch (y) {
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  };
}
