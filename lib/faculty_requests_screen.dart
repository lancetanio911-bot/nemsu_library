
import 'package:flutter/material.dart';

import 'supabase_config.dart';

class FacultyRequestsScreen extends StatefulWidget {
  const FacultyRequestsScreen({super.key});

  @override
  State<FacultyRequestsScreen> createState() =>
      _FacultyRequestsScreenState();
}

class _FacultyRequestsScreenState
    extends State<FacultyRequestsScreen> {
  List<Map<String, dynamic>> _requests = [];
  List<Map<String, dynamic>> _departments = [];

  bool _loading = true;
  String? _error;
  int? _processingRequestId;

  @override
  void initState() {
    super.initState();
    _loadRequests();
  }

  // =========================================================
  // HELPERS
  // =========================================================

  String _text(
    dynamic value, [
    String fallback = 'Not provided',
  ]) {
    if (value == null || value.toString().trim().isEmpty) {
      return fallback;
    }

    return value.toString();
  }

  String _formatDate(dynamic value) {
    if (value == null) return 'Unknown';

    final date = DateTime.tryParse(value.toString());

    if (date == null) return 'Unknown';

    final local = date.toLocal();

    return '${local.month}/${local.day}/${local.year}';
  }

  String _applicantName(Map<String, dynamic> applicant) {
    final firstName = _text(applicant['first_name'], '');
    final lastName = _text(applicant['last_name'], '');

    final name = '$firstName $lastName'.trim();

    return name.isEmpty ? 'Unnamed applicant' : name;
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  // =========================================================
  // LOAD FACULTY REQUESTS
  // =========================================================

  Future<void> _loadRequests() async {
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

      // Verify active administrator.
      final admin = await supabase
          .from('user_profiles')
          .select('role, account_status')
          .eq('id', user.id)
          .maybeSingle();

      if (admin == null ||
          admin['role'] != 'admin' ||
          admin['account_status'] != 'active') {
        throw Exception(
          'Only active administrators may view faculty requests.',
        );
      }

      // Load departments for administrative assignment.
      final departmentResponse = await supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name');

      // Load pending faculty requests.
      final requestResponse = await supabase
          .from('faculty_access_requests')
          .select('''
            id,
            user_id,
            employee_number,
            position,
            requested_department_id,
            request_status,
            submitted_at
          ''')
          .eq('request_status', 'pending')
          .order('submitted_at', ascending: false);

      final loadedRequests = <Map<String, dynamic>>[];

      // Load applicant information for each request.
      for (final item in requestResponse) {
        final request = Map<String, dynamic>.from(item);

        final applicant = await supabase
            .from('user_profiles')
            .select('''
              id,
              email,
              first_name,
              last_name,
              role,
              account_status
            ''')
            .eq('id', request['user_id'])
            .maybeSingle();

        if (applicant != null) {
          request['applicant'] =
              Map<String, dynamic>.from(applicant);

          loadedRequests.add(request);
        }
      }

      if (!mounted) return;

      setState(() {
        _departments =
            List<Map<String, dynamic>>.from(departmentResponse);

        _requests = loadedRequests;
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

  // =========================================================
  // REVIEW DIALOG
  // =========================================================

  Future<void> _openReviewDialog(
    Map<String, dynamic> request,
  ) async {
    final applicant =
        request['applicant'] as Map<String, dynamic>? ?? {};

    final notesController = TextEditingController();

    int? selectedDepartmentId =
        (request['requested_department_id'] as num?)?.toInt();

    final availableDepartmentIds = _departments
        .map((item) => (item['id'] as num).toInt())
        .toSet();

    if (!availableDepartmentIds.contains(selectedDepartmentId)) {
      selectedDepartmentId = null;
    }

    final decision = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('Review Faculty Application'),

              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Applicant Information',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const Divider(),

                    _detail('Name', _applicantName(applicant)),

                    _detail(
                      'Email',
                      _text(applicant['email']),
                    ),

                    _detail(
                      'Employee Number',
                      _text(request['employee_number']),
                    ),

                    _detail(
                      'Position',
                      _text(request['position']),
                    ),

                    _detail(
                      'Submitted',
                      _formatDate(request['submitted_at']),
                    ),

                    _detail(
                      'Account Role Before Approval',
                      _text(applicant['role']),
                    ),

                    _detail(
                      'Account Status',
                      _text(applicant['account_status']),
                    ),

                    const SizedBox(height: 16),

                    const Text(
                      'Assign College',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    if (_departments.isEmpty)
                      const Text(
                        'No departments are available. Add the official department records before approving this faculty application.',
                        style: TextStyle(
                          color: Colors.orange,
                          fontSize: 13,
                        ),
                      )
                    else
                      DropdownButton<int>(
                        value: selectedDepartmentId,
                        isExpanded: true,
                        hint: const Text('Select department'),
                        items: _departments.map((department) {
                          return DropdownMenuItem<int>(
                            value:
                                (department['id'] as num).toInt(),
                            child: Text(
                              department['department_name']
                                  .toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (value) {
                          setDialogState(() {
                            selectedDepartmentId = value;
                          });
                        },
                      ),

                    const SizedBox(height: 18),

                    const Text(
                      'Administrator Notes',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 8),

                    TextField(
                      controller: notesController,
                      maxLength: 1000,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        hintText: 'Enter review notes (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                ),
              ),

              actions: [
                TextButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                  },
                  child: const Text('CANCEL'),
                ),

                OutlinedButton(
                  onPressed: () {
                    Navigator.pop(
                      dialogContext,
                      {
                        'decision': 'reject',
                        'department_id': selectedDepartmentId,
                        'notes': notesController.text.trim(),
                      },
                    );
                  },
                  child: const Text('REJECT'),
                ),

                FilledButton(
                  onPressed: selectedDepartmentId == null
                      ? null
                      : () {
                          Navigator.pop(
                            dialogContext,
                            {
                              'decision': 'approve',
                              'department_id': selectedDepartmentId,
                              'notes': notesController.text.trim(),
                            },
                          );
                        },
                  child: const Text('APPROVE'),
                ),
              ],
            );
          },
        );
      },
    );

    notesController.dispose();

    if (decision == null) return;

    await _reviewRequest(
      requestId: (request['id'] as num).toInt(),
      decision: decision['decision'] as String,
      departmentId: decision['department_id'] as int?,
      notes: decision['notes'] as String,
    );
  }

  Widget _detail(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Colors.grey,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: const TextStyle(
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  // =========================================================
  // APPROVE OR REJECT FACULTY REQUEST
  // =========================================================

  Future<void> _reviewRequest({
    required int requestId,
    required String decision,
    required int? departmentId,
    required String notes,
  }) async {
    setState(() {
      _processingRequestId = requestId;
    });

    try {
      final result = await SupabaseConfig.client.rpc(
        'review_faculty_access_request',
        params: {
          'p_request_id': requestId,
          'p_decision': decision,
          'p_department_id': departmentId,
          'p_admin_notes': notes.isEmpty ? null : notes,
        },
      );

      final expectedStatus =
          decision == 'approve' ? 'approved' : 'rejected';

      if (result.toString() != expectedStatus) {
        throw Exception(
          'Unexpected review result: $result',
        );
      }

      if (!mounted) return;

      _showMessage(
        decision == 'approve'
            ? 'Faculty account approved successfully.'
            : 'Faculty request rejected successfully.',
      );

      await _loadRequests();
    } catch (error) {
      _showMessage(
        'Unable to process faculty request: $error',
      );
    } finally {
      if (mounted) {
        setState(() {
          _processingRequestId = null;
        });
      }
    }
  }

  // =========================================================
  // REQUEST CARD
  // =========================================================

  Widget _buildRequestCard(
    Map<String, dynamic> request,
  ) {
    final applicant =
        request['applicant'] as Map<String, dynamic>? ?? {};

    final requestId = (request['id'] as num).toInt();

    final isProcessing =
        _processingRequestId == requestId;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,

              leading: const CircleAvatar(
                backgroundColor: Color(0xFF174A73),
                child: Icon(
                  Icons.school,
                  color: Colors.white,
                ),
              ),

              title: Text(
                _applicantName(applicant),
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                ),
              ),

              subtitle: Text(
                _text(applicant['email']),
              ),

              trailing: const Chip(
                label: Text('PENDING'),
              ),
            ),

            const Divider(),

            _detail(
              'Employee Number',
              _text(request['employee_number']),
            ),

            _detail(
              'Position',
              _text(request['position']),
            ),

            _detail(
              'Submitted',
              _formatDate(request['submitted_at']),
            ),

            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: isProcessing
                    ? null
                    : () => _openReviewDialog(request),
                icon: isProcessing
                    ? const SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.visibility_outlined),
                label: Text(
                  isProcessing
                      ? 'PROCESSING...'
                      : 'REVIEW FACULTY REQUEST',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================
  // MAIN SCREEN
  // =========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF3F6FA),

      appBar: AppBar(
        title: const Text('Faculty Access Requests'),
        backgroundColor: const Color(0xFF174A73),
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadRequests,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      body: RefreshIndicator(
        onRefresh: _loadRequests,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Faculty Applications',
              style: TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
                color: Color(0xFF174A73),
              ),
            ),

            const SizedBox(height: 6),

            const Text(
              'Review faculty registration requests and verify employment information.',
              style: TextStyle(
                color: Colors.grey,
              ),
            ),

            const SizedBox(height: 20),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    const Icon(
                      Icons.pending_actions,
                      color: Color(0xFF174A73),
                      size: 36,
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Text(
                        'Pending Faculty Applications',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    Text(
                      '${_requests.length}',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF174A73),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 22),

            if (_loading)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(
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
                        size: 42,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'Unable to load faculty requests.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _loadRequests,
                        child: const Text('TRY AGAIN'),
                      ),
                    ],
                  ),
                ),
              )
            else if (_requests.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(30),
                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: Colors.green,
                        size: 50,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'No pending faculty applications.',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              ..._requests.map(_buildRequestCard),
          ],
        ),
      ),
    );
  }
}
