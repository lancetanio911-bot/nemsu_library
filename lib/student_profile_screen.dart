import 'package:flutter/material.dart';

import 'auth_screen.dart';
import 'supabase_config.dart';
import 'widgets/registration_details_section.dart';
import 'core/app_colors.dart';
import 'core/ui_helpers.dart';

class StudentProfileScreen extends StatefulWidget {
  const StudentProfileScreen({super.key});

  @override
  State<StudentProfileScreen> createState() => _StudentProfileScreenState();
}

class _StudentProfileScreenState extends State<StudentProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  final _registrationDetailsKey = GlobalKey<RegistrationDetailsSectionState>();

  final _studentNumberController = TextEditingController();
  final _sectionController = TextEditingController();
  final _middleNameController = TextEditingController();
  final _nicknameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _birthDateController = TextEditingController();
  final _addressController = TextEditingController();
  final _emergencyNameController = TextEditingController();
  final _emergencyNumberController = TextEditingController();
  final _altNumberController = TextEditingController();

  List<Map<String, dynamic>> _colleges = [];
  List<Map<String, dynamic>> _programs = [];

  int? _collegeId;
  int? _yearLevel = 1;
  String? _selectedProgram;
  String? _gender;
  String? _civilStatus;
  DateTime? _birthDate;

  bool _loadingColleges = true;
  bool _loadingPrograms = false;
  bool _saving = false;

  String? _collegeError;
  String? _programError;

  @override
  void initState() {
    super.initState();
    _loadColleges();
  }

  @override
  void dispose() {
    _studentNumberController.dispose();
    _sectionController.dispose();
    _middleNameController.dispose();
    _nicknameController.dispose();
    _usernameController.dispose();
    _birthDateController.dispose();
    _addressController.dispose();
    _emergencyNameController.dispose();
    _emergencyNumberController.dispose();
    _altNumberController.dispose();
    super.dispose();
  }

  Future<void> _loadColleges() async {
    setState(() {
      _loadingColleges = true;
      _collegeError = null;
    });

    try {
      final response = await SupabaseConfig.client
          .from('departments')
          .select('id, department_name')
          .order('department_name');

      if (!mounted) return;

      setState(() {
        _colleges = List<Map<String, dynamic>>.from(response);
        _loadingColleges = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _collegeError = error.toString();
        _loadingColleges = false;
      });
    }
  }

  Future<void> _loadPrograms(int collegeId) async {
    setState(() {
      _loadingPrograms = true;
      _programError = null;
      _programs = [];
      _selectedProgram = null;
    });

    try {
      final response = await SupabaseConfig.client
          .from('programs')
          .select('id, program_name')
          .eq('college_id', collegeId)
          .order('program_name');

      if (!mounted || _collegeId != collegeId) return;

      setState(() {
        _programs = List<Map<String, dynamic>>.from(response);
        _loadingPrograms = false;
      });
    } catch (error) {
      if (!mounted || _collegeId != collegeId) return;

      setState(() {
        _programError = error.toString();
        _loadingPrograms = false;
      });
    }
  }

  Future<void> _onCollegeChanged(int? collegeId) async {
    if (collegeId == null) return;

    setState(() {
      _collegeId = collegeId;
      _selectedProgram = null;
      _programs = [];
      _programError = null;
    });

    await _loadPrograms(collegeId);
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showAppMessage(context, message);
  }

  Future<void> _pickBirthDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _birthDate ?? DateTime(now.year - 16, now.month, now.day),
      firstDate: DateTime(1950),
      lastDate: now,
      helpText: 'Select your date of birth',
    );
    if (picked == null) return;
    setState(() {
      _birthDate = picked;
      _birthDateController.text =
          '${picked.month.toString().padLeft(2, '0')}/'
          '${picked.day.toString().padLeft(2, '0')}/${picked.year}';
    });
  }

  String? _optional(String value) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  Future<void> _submitProfile() async {
    if (!_formKey.currentState!.validate()) return;

    if (_collegeId == null || _selectedProgram == null) {
      _showMessage('Please select your college and academic program.');
      return;
    }

    setState(() {
      _saving = true;
    });

    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please sign in again.');
      }

      // Save contact number and upload the profile photo first.
      await _registrationDetailsKey.currentState!.saveForUser(user.id);

      // Submit the academic information.
      await supabase.rpc(
        'submit_student_profile',
        params: {
          'p_student_number': _studentNumberController.text.trim(),
          'p_program': _selectedProgram,
          'p_year_level': _yearLevel,
          'p_section': _sectionController.text.trim().isEmpty
              ? null
              : _sectionController.text.trim(),
          'p_department_id': _collegeId,
          'p_middle_name': _optional(_middleNameController.text),
          'p_gender': _gender,
          'p_date_of_birth': _birthDate?.toIso8601String().substring(0, 10),
          'p_civil_status': _civilStatus,
          'p_home_address': _optional(_addressController.text),
          'p_emergency_contact_name': _optional(_emergencyNameController.text),
          'p_emergency_contact_number': _optional(
            _emergencyNumberController.text,
          ),
          'p_nickname': _optional(_nicknameController.text),
          'p_alternate_contact_number': _optional(_altNumberController.text),
          'p_username': _optional(_usernameController.text),
        },
      );

      if (!mounted) return;

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const AccountStatusScreen(
            role: 'student',
            accountStatus: 'pending',
          ),
        ),
      );
    } catch (error) {
      _showMessage('Unable to save student profile: $error');
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Widget _buildCollegeDropdown() {
    if (_loadingColleges) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(16),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_collegeError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Unable to load colleges: $_collegeError',
            style: const TextStyle(color: Colors.red, fontSize: 13),
          ),
          TextButton(onPressed: _loadColleges, child: const Text('RETRY')),
        ],
      );
    }

    if (_colleges.isEmpty) {
      return const Text(
        'No colleges are available. Please contact the administrator.',
        style: TextStyle(color: Colors.orange),
      );
    }

    return DropdownButtonFormField<int>(
      initialValue: _collegeId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'College',
        prefixIcon: Icon(Icons.business_outlined),
        border: OutlineInputBorder(),
      ),
      items: _colleges.map((college) {
        return DropdownMenuItem<int>(
          value: (college['id'] as num).toInt(),
          child: Text(
            college['department_name'].toString(),
            overflow: TextOverflow.ellipsis,
          ),
        );
      }).toList(),
      onChanged: _saving ? null : _onCollegeChanged,
      validator: (value) {
        if (value == null) {
          return 'Select your college.';
        }
        return null;
      },
    );
  }

  Widget _buildProgramDropdown() {
    if (_collegeId == null) {
      return const Text(
        'Select a college first to view its academic programs.',
        style: TextStyle(color: Colors.grey, fontSize: 13),
      );
    }

    if (_loadingPrograms) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(12),
          child: CircularProgressIndicator(),
        ),
      );
    }

    if (_programError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Unable to load programs: $_programError',
            style: const TextStyle(color: Colors.red, fontSize: 13),
          ),
          TextButton(
            onPressed: () => _loadPrograms(_collegeId!),
            child: const Text('RETRY'),
          ),
        ],
      );
    }

    if (_programs.isEmpty) {
      return const Text(
        'No programs are registered under this college.',
        style: TextStyle(color: Colors.orange),
      );
    }

    return DropdownButtonFormField<String>(
      initialValue: _selectedProgram,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Course / Program',
        prefixIcon: Icon(Icons.menu_book_outlined),
        border: OutlineInputBorder(),
      ),
      items: _programs.map((program) {
        final name = program['program_name'].toString();

        return DropdownMenuItem<String>(
          value: name,
          child: Text(name, overflow: TextOverflow.ellipsis, maxLines: 2),
        );
      }).toList(),
      onChanged: _saving
          ? null
          : (value) {
              setState(() {
                _selectedProgram = value;
              });
            },
      validator: (value) {
        if (value == null || value.isEmpty) {
          return 'Select your academic program.';
        }
        return null;
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Student Information'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Card(
              color: Colors.white,
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.school_outlined,
                        size: 55,
                        color: AppColors.primary,
                      ),

                      const SizedBox(height: 12),

                      const Text(
                        'Complete Your Student Profile',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),

                      const SizedBox(height: 8),

                      const Text(
                        'Provide your personal and academic information for library account verification.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey),
                      ),

                      const SizedBox(height: 28),

                      // PATRON PERSONAL INFORMATION
                      const Text(
                        'Personal Information',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),

                      const SizedBox(height: 4),

                      const Text(
                        'Based on the Library Patron Information Form.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),

                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _middleNameController,
                        maxLength: 60,
                        decoration: const InputDecoration(
                          labelText: 'Middle Name',
                          hintText: 'Enter your middle name',
                          prefixIcon: Icon(Icons.person_outline),
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 8),

                      TextFormField(
                        controller: _nicknameController,
                        maxLength: 60,
                        decoration: const InputDecoration(
                          labelText: 'Nickname',
                          hintText: 'Enter your nickname',
                          prefixIcon: Icon(Icons.badge_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 8),

                      TextFormField(
                        controller: _usernameController,
                        maxLength: 30,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          hintText: 'Letters, numbers, dot, or underscore',
                          prefixIcon: Icon(Icons.alternate_email),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          final username = value?.trim() ?? '';
                          if (username.isEmpty) {
                            return 'Enter your username.';
                          }
                          if (username.length < 3) {
                            return 'Username must be at least 3 characters.';
                          }
                          if (!RegExp(r'^[A-Za-z0-9._]+$').hasMatch(username)) {
                            return 'Use only letters, numbers, dot, or underscore.';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 8),

                      DropdownButtonFormField<String>(
                        initialValue: _gender,
                        decoration: const InputDecoration(
                          labelText: 'Gender',
                          prefixIcon: Icon(Icons.wc_outlined),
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
                            : (value) {
                                setState(() => _gender = value);
                              },
                        validator: (value) {
                          if (value == null) {
                            return 'Select your gender.';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _birthDateController,
                        readOnly: true,
                        onTap: _saving ? null : _pickBirthDate,
                        decoration: const InputDecoration(
                          labelText: 'Date of Birth',
                          prefixIcon: Icon(Icons.cake_outlined),
                          suffixIcon: Icon(Icons.calendar_month),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Select your date of birth.';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 16),

                      DropdownButtonFormField<String>(
                        initialValue: _civilStatus,
                        decoration: const InputDecoration(
                          labelText: 'Civil Status',
                          prefixIcon: Icon(Icons.family_restroom),
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(
                            value: 'Single',
                            child: Text('Single'),
                          ),
                          DropdownMenuItem(
                            value: 'Married',
                            child: Text('Married'),
                          ),
                          DropdownMenuItem(
                            value: 'Widowed',
                            child: Text('Widowed'),
                          ),
                          DropdownMenuItem(
                            value: 'Separated',
                            child: Text('Separated'),
                          ),
                        ],
                        onChanged: _saving
                            ? null
                            : (value) {
                                setState(() => _civilStatus = value);
                              },
                      ),

                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _addressController,
                        maxLines: 2,
                        maxLength: 200,
                        decoration: const InputDecoration(
                          labelText: 'Home Address',
                          hintText: 'House no., street, barangay, municipality',
                          prefixIcon: Icon(Icons.home_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your home address.';
                          }
                          return null;
                        },
                      ),

                      const SizedBox(height: 8),

                      TextFormField(
                        controller: _altNumberController,
                        keyboardType: TextInputType.phone,
                        maxLength: 20,
                        decoration: const InputDecoration(
                          labelText: 'Cell No. 2 (optional)',
                          hintText: 'Example: 09XXXXXXXXX',
                          prefixIcon: Icon(Icons.phone_android_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 8),

                      TextFormField(
                        controller: _emergencyNameController,
                        maxLength: 100,
                        decoration: const InputDecoration(
                          labelText: 'Contact Person',
                          prefixIcon: Icon(Icons.contact_emergency_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 8),

                      TextFormField(
                        controller: _emergencyNumberController,
                        keyboardType: TextInputType.phone,
                        maxLength: 20,
                        decoration: const InputDecoration(
                          labelText: "Contact Person's Number",
                          hintText: 'Example: 09XXXXXXXXX',
                          prefixIcon: Icon(Icons.phone_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 20),

                      const Divider(),

                      const SizedBox(height: 16),

                      // CONTACT NUMBER AND PROFILE PHOTO
                      RegistrationDetailsSection(key: _registrationDetailsKey),

                      const SizedBox(height: 28),

                      const Divider(),

                      const SizedBox(height: 16),

                      const Text(
                        'Academic Information',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),

                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _studentNumberController,
                        maxLength: 30,
                        decoration: const InputDecoration(
                          labelText: 'Student Number',
                          prefixIcon: Icon(Icons.badge_outlined),
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) {
                          if (value == null || value.trim().isEmpty) {
                            return 'Enter your student number.';
                          }

                          if (value.trim().length > 30) {
                            return 'Student number is too long.';
                          }

                          return null;
                        },
                      ),

                      const SizedBox(height: 16),

                      _buildCollegeDropdown(),

                      const SizedBox(height: 16),

                      _buildProgramDropdown(),

                      const SizedBox(height: 16),

                      DropdownButtonFormField<int>(
                        initialValue: _yearLevel,
                        decoration: const InputDecoration(
                          labelText: 'Year Level',
                          prefixIcon: Icon(Icons.calendar_month),
                          border: OutlineInputBorder(),
                        ),
                        items: List.generate(
                          6,
                          (index) => DropdownMenuItem<int>(
                            value: index + 1,
                            child: Text('Year ${index + 1}'),
                          ),
                        ),
                        onChanged: _saving
                            ? null
                            : (value) {
                                if (value != null) {
                                  setState(() {
                                    _yearLevel = value;
                                  });
                                }
                              },
                      ),

                      const SizedBox(height: 16),

                      TextFormField(
                        controller: _sectionController,
                        maxLength: 30,
                        decoration: const InputDecoration(
                          labelText: 'Section',
                          hintText: 'Example: BSCS 3A',
                          prefixIcon: Icon(Icons.groups_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),

                      const SizedBox(height: 24),

                      ElevatedButton(
                        onPressed:
                            _saving ||
                                _loadingColleges ||
                                _collegeError != null ||
                                _colleges.isEmpty
                            ? null
                            : _submitProfile,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 16),
                        ),
                        child: _saving
                            ? const CircularProgressIndicator(
                                color: Colors.white,
                              )
                            : const Text('SUBMIT STUDENT PROFILE'),
                      ),

                      const SizedBox(height: 12),

                      const Text(
                        'Your information will be reviewed by the library administrator. Submission does not automatically activate your account.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// =========================================================
// ACCOUNT STATUS SCREEN
// =========================================================

class AccountStatusScreen extends StatelessWidget {
  final String role;
  final String accountStatus;

  const AccountStatusScreen({
    super.key,
    required this.role,
    required this.accountStatus,
  });

  Future<void> _signOut(BuildContext context) async {
    try {
      await SupabaseConfig.client.auth.signOut();

      if (!context.mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (route) => false,
      );
    } catch (error) {
      if (!context.mounted) return;

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Sign out failed: $error')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final isPending = accountStatus == 'pending';

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 450),
            child: Card(
              color: Colors.white,
              elevation: 3,
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isPending
                          ? Icons.hourglass_top
                          : Icons.verified_user_outlined,
                      size: 65,
                      color: isPending ? Colors.orange : Colors.green,
                    ),

                    const SizedBox(height: 20),

                    Text(
                      isPending ? 'Account Pending Approval' : 'Account Active',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),

                    const SizedBox(height: 12),

                    Text(
                      isPending
                          ? 'Your $role account information has been received. Please wait for the library administrator to review and approve your account.'
                          : 'Your account is active. The role-based dashboard will be available in the next development step.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, height: 1.5),
                    ),

                    const SizedBox(height: 12),

                    Text(
                      'Account type: $role',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),

                    const SizedBox(height: 24),

                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => _signOut(context),
                        icon: const Icon(Icons.logout),
                        label: const Text('SIGN OUT'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
