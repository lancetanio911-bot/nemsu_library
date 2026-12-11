import 'package:flutter/material.dart';

import 'supabase_config.dart';
import 'core/app_colors.dart';
import 'core/ui_helpers.dart';

class AdminPatronsScreen extends StatefulWidget {
  const AdminPatronsScreen({super.key});

  @override
  State<AdminPatronsScreen> createState() => _AdminPatronsScreenState();
}

class _AdminPatronsScreenState extends State<AdminPatronsScreen> {
  List<Map<String, dynamic>> _users = [];
  List<Map<String, dynamic>> _departments = [];

  bool _loading = true;
  String? _error;
  String? _processingUserId;

  String _roleFilter = 'all';
  String _statusFilter = 'all';
  String _searchQuery = '';
  final TextEditingController _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  String _text(dynamic value, [String fallback = 'Not provided']) {
    if (value == null || value.toString().trim().isEmpty) {
      return fallback;
    }
    return value.toString();
  }

  Map<String, dynamic>? _embeddedMap(dynamic value) {
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is List && value.isNotEmpty && value.first is Map) {
      return Map<String, dynamic>.from(value.first);
    }
    return null;
  }

  String _userName(Map<String, dynamic> user) {
    final first = _text(user['first_name'], '');
    final middle = _text(user['middle_name'], '');
    final last = _text(user['last_name'], '');
    final midInitial = middle.isEmpty ? '' : ' ${middle[0].toUpperCase()}.';
    final name = '$first$midInitial $last'.trim();
    return name.isEmpty ? _text(user['email'], 'Unnamed patron') : name;
  }

  String _departmentName(Map<String, dynamic> user) {
    final dept = _embeddedMap(user['departments']);
    return _text(dept?['department_name'], 'Unassigned');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    showAppMessage(context, message);
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final supabase = SupabaseConfig.client;
      final currentUser = supabase.auth.currentUser;

      if (currentUser == null) {
        throw Exception('Please sign in again.');
      }

      final admin = await supabase
          .from('user_profiles')
          .select('role, account_status')
          .eq('id', currentUser.id)
          .maybeSingle();

      if (admin == null ||
          admin['role'] != 'admin' ||
          admin['account_status'] != 'active') {
        throw Exception('Administrator access is not authorized.');
      }

      final departmentResponse = await supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name');

      final userResponse = await supabase
          .from('user_profiles')
          .select(
            'id, email, first_name, middle_name, last_name, role, '
            'account_status, contact_number, department_id, created_at, '
            'departments(department_name)',
          )
          .inFilter('role', ['student', 'faculty'])
          .order('last_name');

      if (!mounted) return;

      setState(() {
        _departments = List<Map<String, dynamic>>.from(departmentResponse);
        _users = List<Map<String, dynamic>>.from(userResponse);
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _filteredUsers {
    final query = _searchQuery.trim().toLowerCase();

    return _users.where((user) {
      final role = user['role']?.toString() ?? '';
      if (_roleFilter != 'all' && role != _roleFilter) return false;

      final status = user['account_status']?.toString() ?? '';
      if (_statusFilter != 'all' && status != _statusFilter) return false;

      if (query.isNotEmpty) {
        final name = _userName(user).toLowerCase();
        final email = _text(user['email'], '').toLowerCase();
        final dept = _departmentName(user).toLowerCase();
        if (!name.contains(query) &&
            !email.contains(query) &&
            !dept.contains(query)) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'active':
        return Colors.green;
      case 'pending':
        return Colors.orange;
      case 'suspended':
        return Colors.red;
      case 'rejected':
        return Colors.blueGrey;
      default:
        return Colors.grey;
    }
  }

  Future<void> _editUser(Map<String, dynamic> user) async {
    final userId = user['id'].toString();
    final contactController = TextEditingController(
      text: user['contact_number']?.toString() ?? '',
    );

    final currentDept = int.tryParse(user['department_id']?.toString() ?? '');
    final availableIds = _departments
        .map((d) => (d['id'] as num).toInt())
        .toSet();
    int? selectedDept = availableIds.contains(currentDept) ? currentDept : null;

    bool saving = false;

    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            return AlertDialog(
              title: const Text('Edit Patron'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _userName(user),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _text(user['email']),
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: contactController,
                      keyboardType: TextInputType.phone,
                      maxLength: 20,
                      decoration: const InputDecoration(
                        labelText: 'Contact Number',
                        hintText: '09XXXXXXXXX',
                        prefixIcon: Icon(Icons.phone),
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      initialValue: selectedDept,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'College / Department',
                        prefixIcon: Icon(Icons.business_outlined),
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<int>(
                          value: null,
                          child: Text('Unassigned'),
                        ),
                        ..._departments.map((d) {
                          return DropdownMenuItem<int>(
                            value: (d['id'] as num).toInt(),
                            child: Text(
                              d['department_name'].toString(),
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }),
                      ],
                      onChanged: saving
                          ? null
                          : (value) {
                              setDialogState(() => selectedDept = value);
                            },
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.pop(dialogContext),
                  child: const Text('CANCEL'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          setDialogState(() => saving = true);
                          if (mounted) {
                            setState(() => _processingUserId = userId);
                          }
                          try {
                            await SupabaseConfig.client
                                .from('user_profiles')
                                .update({
                                  'contact_number': contactController.text
                                      .trim(),
                                  'department_id': selectedDept,
                                  'updated_at': DateTime.now()
                                      .toUtc()
                                      .toIso8601String(),
                                })
                                .eq('id', userId);
                            if (!dialogContext.mounted) return;
                            Navigator.pop(dialogContext, true);
                          } catch (error) {
                            setDialogState(() => saving = false);
                            if (!mounted) return;
                            _showMessage('Unable to update patron: $error');
                          } finally {
                            if (mounted) {
                              setState(() => _processingUserId = null);
                            }
                          }
                        },
                  child: saving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('SAVE'),
                ),
              ],
            );
          },
        );
      },
    );

    contactController.dispose();

    if (result == true) {
      _showMessage('Patron updated successfully.');
      await _loadData();
    }
  }

  Future<void> _toggleStatus(Map<String, dynamic> user) async {
    final userId = user['id'].toString();
    final status = user['account_status']?.toString() ?? '';
    final isSuspending = status == 'active';
    final newStatus = isSuspending ? 'suspended' : 'active';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(isSuspending ? 'Suspend Patron' : 'Reactivate Patron'),
          content: Text(
            isSuspending
                ? 'Suspend ${_userName(user)}? They will not be able to sign in '
                      'or record attendance until reactivated.'
                : 'Reactivate ${_userName(user)}? They will regain access to the system.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isSuspending ? Colors.red : Colors.green,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(isSuspending ? 'SUSPEND' : 'REACTIVATE'),
            ),
          ],
        );
      },
    );

    if (confirmed != true) return;

    setState(() => _processingUserId = userId);

    try {
      await SupabaseConfig.client
          .from('user_profiles')
          .update({
            'account_status': newStatus,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', userId);

      _showMessage(
        isSuspending ? 'Patron suspended.' : 'Patron reactivated.',
      );
      await _loadData();
    } catch (error) {
      _showMessage('Unable to update status: $error');
    } finally {
      if (mounted) setState(() => _processingUserId = null);
    }
  }

  Widget _buildFilterChipRow() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          children: [
            TextField(
              controller: _searchController,
              decoration: InputDecoration(
                labelText: 'Search by name, email, or college',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      ),
                border: const OutlineInputBorder(),
              ),
              onChanged: (value) => setState(() => _searchQuery = value),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                DropdownButton<String>(
                  value: _roleFilter,
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Roles')),
                    DropdownMenuItem(value: 'student', child: Text('Students')),
                    DropdownMenuItem(value: 'faculty', child: Text('Faculty')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _roleFilter = value);
                  },
                ),
                DropdownButton<String>(
                  value: _statusFilter,
                  items: const [
                    DropdownMenuItem(value: 'all', child: Text('All Statuses')),
                    DropdownMenuItem(value: 'active', child: Text('Active')),
                    DropdownMenuItem(value: 'pending', child: Text('Pending')),
                    DropdownMenuItem(
                      value: 'suspended',
                      child: Text('Suspended'),
                    ),
                    DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _statusFilter = value);
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUserCard(Map<String, dynamic> user) {
    final userId = user['id'].toString();
    final role = user['role']?.toString() ?? '';
    final status = user['account_status']?.toString() ?? '';
    final color = _statusColor(status);
    final isProcessing = _processingUserId == userId;
    final canToggle = status == 'active' || status == 'suspended';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: AppColors.accent,
                  child: Icon(
                    role == 'faculty' ? Icons.school : Icons.person,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _userName(user),
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _text(user['email']),
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    status.toUpperCase(),
                    style: TextStyle(
                      color: color,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const Divider(height: 18),
            Text(
              '${role.toUpperCase()}  •  ${_departmentName(user)}',
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 4),
            Text('Contact: ${_text(user['contact_number'], 'Not provided')}'),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: isProcessing ? null : () => _editUser(user),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('EDIT'),
                  ),
                ),
                if (canToggle) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: isProcessing
                          ? null
                          : () => _toggleStatus(user),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: status == 'active'
                            ? Colors.red
                            : Colors.green,
                      ),
                      icon: isProcessing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Icon(
                              status == 'active'
                                  ? Icons.block
                                  : Icons.check_circle_outline,
                              size: 18,
                            ),
                      label: Text(
                        status == 'active' ? 'SUSPEND' : 'REACTIVATE',
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredUsers;

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Patron Management'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _loadData,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(20),
          children: [
            const Text(
              'Manage Library Patrons',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'View all students and faculty, update their contact and college, '
              'or suspend/reactivate their accounts.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 16),
            _buildFilterChipRow(),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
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
                      Text(_error!, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _loadData,
                        child: const Text('TRY AGAIN'),
                      ),
                    ],
                  ),
                ),
              )
            else if (filtered.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No patrons match the selected filters.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
              )
            else ...[
              Text(
                'Patrons (${filtered.length})',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              ...filtered.map(_buildUserCard),
            ],
          ],
        ),
      ),
    );
  }
}
