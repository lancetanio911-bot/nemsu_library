
import 'package:flutter/material.dart';

import 'auth_screen.dart';
import 'supabase_config.dart';
import 'widgets/registration_details_section.dart';

class FacultyRequestScreen extends StatefulWidget {
  const FacultyRequestScreen({super.key});

  @override
  State<FacultyRequestScreen> createState() =>
      _FacultyRequestScreenState();
}

class _FacultyRequestScreenState
    extends State<FacultyRequestScreen> {
  final _formKey = GlobalKey<FormState>();

  final _registrationDetailsKey =
      GlobalKey<RegistrationDetailsSectionState>();

  final _employeeNumberController = TextEditingController();
  final _positionController = TextEditingController();

  List<Map<String, dynamic>> _colleges = [];

  Map<String, dynamic>? _existingRequest;

  int? _collegeId;

  bool _loading = true;
  bool _saving = false;

  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _employeeNumberController.dispose();
    _positionController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please sign in again.');
      }

      final request = await supabase
          .from('faculty_access_requests')
          .select('''
            id,
            employee_number,
            position,
            requested_department_id,
            request_status,
            admin_notes,
            submitted_at,
            reviewed_at
          ''')
          .eq('user_id', user.id)
          .maybeSingle();

      final collegeResponse = await supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name');

      if (!mounted) return;

      setState(() {
        _existingRequest = request == null
            ? null
            : Map<String, dynamic>.from(request);

        _colleges =
            List<Map<String, dynamic>>.from(collegeResponse);

        _loading = false;
      });

      if (_existingRequest != null) {
        _employeeNumberController.text =
            _existingRequest!['employee_number']?.toString() ?? '';

        _positionController.text =
            _existingRequest!['position']?.toString() ?? '';

        _collegeId =
            (_existingRequest!['requested_department_id'] as num?)
                ?.toInt();
      }
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  Future<void> _submitRequest() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _saving = true;
    });

    try {
      final supabase = SupabaseConfig.client;
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please sign in again.');
      }

      // Save contact number and upload profile photo first.
      await _registrationDetailsKey.currentState!
          .saveForUser(user.id);

      // Submit the faculty application.
      final result = await supabase.rpc(
        'submit_faculty_access_request',
        params: {
          'p_employee_number':
              _employeeNumberController.text.trim(),

          'p_position':
              _positionController.text.trim().isEmpty
                  ? null
                  : _positionController.text.trim(),

          'p_department_id': _collegeId,
        },
      );

      if (result.toString() != 'pending') {
        throw Exception(
          'Unexpected application result: $result',
        );
      }

      await _loadData();

      if (!mounted) return;

      _showMessage(
        'Faculty registration request submitted successfully.',
      );
    } catch (error) {
      _showMessage(
        'Unable to submit faculty request: $error',
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  Future<void> _signOut() async {
    try {
      await SupabaseConfig.client.auth.signOut();

      if (!mounted) return;

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
        (route) => false,
      );
    } catch (error) {
      if (!mounted) return;

      _showMessage('Sign out failed: $error');
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Widget _buildRequestStatus() {
    final status =
        _existingRequest?['request_status']?.toString() ?? 'pending';

    final isPending = status == 'pending';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            Icon(
              isPending
                  ? Icons.hourglass_top
                  : status == 'approved'
                      ? Icons.check_circle_outline
                      : Icons.cancel_outlined,
              size: 65,
              color: isPending
                  ? Colors.orange
                  : status == 'approved'
                      ? Colors.green
                      : Colors.red,
            ),

            const SizedBox(height: 16),

            Text(
              isPending
                  ? 'Faculty Request Submitted'
                  : status == 'approved'
                      ? 'Faculty Request Approved'
                      : 'Faculty Request Rejected',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: Color(0xFF174A73),
              ),
            ),

            const SizedBox(height: 12),

            Text(
              isPending
                  ? 'Your faculty registration request has been received. The library administrator will review your submitted information.'
                  : status == 'approved'
                      ? 'Your faculty registration has been approved.'
                      : 'Your faculty registration request was not approved. Please contact the library administrator.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.grey,
                height: 1.5,
              ),
            ),

            const SizedBox(height: 24),

            _detail(
              'Employee Number',
              _existingRequest!['employee_number'],
            ),

            _detail(
              'Position',
              _existingRequest!['position'],
            ),

            _detail(
              'Request Status',
              status.toUpperCase(),
            ),

            if (_existingRequest!['admin_notes'] != null)
              _detail(
                'Administrator Notes',
                _existingRequest!['admin_notes'],
              ),

            const SizedBox(height: 20),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _signOut,
                icon: const Icon(Icons.logout),
                label: const Text('SIGN OUT'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detail(String label, dynamic value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),

          const SizedBox(height: 4),

          Text(
            value?.toString().trim().isNotEmpty == true
                ? value.toString()
                : 'Not provided',
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCollegeDropdown() {
    if (_colleges.isEmpty) {
      return const Text(
        'No colleges have been added yet. You may submit without selecting a college. The administrator must assign one before approval.',
        style: TextStyle(
          color: Colors.orange,
          fontSize: 13,
          height: 1.5,
        ),
      );
    }

    final availableIds = _colleges
        .map((college) => (college['id'] as num).toInt())
        .toSet();

    return DropdownButtonFormField<int>(
      initialValue: availableIds.contains(_collegeId)
          ? _collegeId
          : null,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'College (Optional)',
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
      onChanged: _saving
          ? null
          : (value) {
              setState(() {
                _collegeId = value;
              });
            },
    );
  }

  Widget _buildRequestForm() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(
                Icons.school_outlined,
                size: 60,
                color: Color(0xFF174A73),
              ),

              const SizedBox(height: 16),

              const Text(
                'Faculty Registration',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF174A73),
                ),
              ),

              const SizedBox(height: 8),

              const Text(
                'Provide your personal and employment information for administrator verification.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey),
              ),

              const SizedBox(height: 28),

              // CONTACT NUMBER AND PROFILE PHOTO
              RegistrationDetailsSection(
                key: _registrationDetailsKey,
              ),

              const SizedBox(height: 28),

              const Divider(),

              const SizedBox(height: 16),

              const Text(
                'Employment Information',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF174A73),
                ),
              ),

              const SizedBox(height: 16),

              TextFormField(
                controller: _employeeNumberController,
                maxLength: 40,
                decoration: const InputDecoration(
                  labelText: 'Employee Number',
                  prefixIcon: Icon(Icons.badge_outlined),
                  border: OutlineInputBorder(),
                ),
                validator: (value) {
                  if (value == null ||
                      value.trim().isEmpty) {
                    return 'Enter your employee number.';
                  }

                  return null;
                },
              ),

              const SizedBox(height: 16),

              TextFormField(
                controller: _positionController,
                maxLength: 100,
                decoration: const InputDecoration(
                  labelText: 'Position',
                  hintText: 'Example: Instructor',
                  prefixIcon: Icon(Icons.work_outline),
                  border: OutlineInputBorder(),
                ),
              ),

              const SizedBox(height: 16),

              _buildCollegeDropdown(),

              const SizedBox(height: 24),

              ElevatedButton(
                onPressed: _saving ? null : _submitRequest,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF174A73),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    vertical: 16,
                  ),
                ),
                child: _saving
                    ? const CircularProgressIndicator(
                        color: Colors.white,
                      )
                    : const Text('SUBMIT FACULTY REQUEST'),
              ),

              const SizedBox(height: 14),

              const Text(
                'Submitting this form does not automatically grant faculty access. Your information must be verified and approved by the library administrator.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 12,
                  color: Colors.grey,
                  height: 1.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),
      appBar: AppBar(
        title: const Text('Faculty Registration'),
        backgroundColor: const Color(0xFF174A73),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Sign out',
            onPressed: _signOut,
            icon: const Icon(Icons.logout),
          ),
        ],
      ),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _loading
                ? const Padding(
                    padding: EdgeInsets.all(50),
                    child: Center(
                      child: CircularProgressIndicator(),
                    ),
                  )
                : _error != null
                    ? Card(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            children: [
                              const Icon(
                                Icons.error_outline,
                                color: Colors.red,
                                size: 50,
                              ),

                              const SizedBox(height: 12),

                              const Text(
                                'Unable to load faculty registration.',
                                textAlign: TextAlign.center,
                              ),

                              const SizedBox(height: 8),

                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                              ),

                              const SizedBox(height: 16),

                              ElevatedButton(
                                onPressed: _loadData,
                                child: const Text('TRY AGAIN'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _existingRequest != null
                        ? _buildRequestStatus()
                        : _buildRequestForm(),
          ),
        ),
      ),
    );
  }
}
