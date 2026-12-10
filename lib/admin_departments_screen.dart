import 'package:flutter/material.dart';

import 'supabase_config.dart';
import 'core/app_colors.dart';
import 'core/ui_helpers.dart';

class AdminDepartmentsScreen extends StatefulWidget {
  const AdminDepartmentsScreen({super.key});

  @override
  State<AdminDepartmentsScreen> createState() => _AdminDepartmentsScreenState();
}

class _AdminDepartmentsScreenState extends State<AdminDepartmentsScreen> {
  List<Map<String, dynamic>> _departments = [];
  List<Map<String, dynamic>> _programs = [];

  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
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
      final user = supabase.auth.currentUser;

      if (user == null) {
        throw Exception('Please sign in again.');
      }

      final admin = await supabase
          .from('user_profiles')
          .select('role, account_status')
          .eq('id', user.id)
          .maybeSingle();

      if (admin == null ||
          admin['role'] != 'admin' ||
          admin['account_status'] != 'active') {
        throw Exception('Administrator access is not authorized.');
      }

      final departmentsResponse = await supabase
          .from('departments')
          .select('id, department_name')
          .order('department_name');

      final programsResponse = await supabase
          .from('programs')
          .select('id, college_id, program_name')
          .order('program_name');

      if (!mounted) return;

      setState(() {
        _departments = List<Map<String, dynamic>>.from(departmentsResponse);
        _programs = List<Map<String, dynamic>>.from(programsResponse);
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

  Future<String?> _showNameDialog({
    required String title,
    required String label,
    String initialValue = '',
    required String confirmLabel,
  }) async {
    final controller = TextEditingController(text: initialValue);
    final formKey = GlobalKey<FormState>();

    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Form(
            key: formKey,
            child: TextFormField(
              controller: controller,
              autofocus: true,
              maxLength: 150,
              decoration: InputDecoration(
                labelText: label,
                border: const OutlineInputBorder(),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Please enter a valid name.';
                }
                return null;
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              onPressed: () {
                if (!formKey.currentState!.validate()) return;
                Navigator.pop(dialogContext, controller.text.trim());
              },
              child: Text(confirmLabel),
            ),
          ],
        );
      },
    );

    controller.dispose();
    return result;
  }

  Future<bool> _confirmDelete(String title, String message) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(title),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('CANCEL'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('DELETE'),
            ),
          ],
        );
      },
    );

    return confirmed == true;
  }

  Future<void> _addDepartment() async {
    final name = await _showNameDialog(
      title: 'Add College / Department',
      label: 'College Name',
      confirmLabel: 'ADD',
    );
    if (name == null) return;

    try {
      await SupabaseConfig.client.from('departments').insert({
        'department_name': name,
      });
      _showMessage('College added.');
      await _loadData();
    } catch (error) {
      _showMessage('Unable to add college: $error');
    }
  }

  Future<void> _editDepartment(Map<String, dynamic> department) async {
    final id = (department['id'] as num).toInt();
    final currentName = department['department_name']?.toString() ?? '';

    final name = await _showNameDialog(
      title: 'Edit College / Department',
      label: 'College Name',
      initialValue: currentName,
      confirmLabel: 'SAVE',
    );
    if (name == null || name == currentName) return;

    try {
      await SupabaseConfig.client
          .from('departments')
          .update({'department_name': name})
          .eq('id', id);
      _showMessage('College updated.');
      await _loadData();
    } catch (error) {
      _showMessage('Unable to update college: $error');
    }
  }

  Future<void> _deleteDepartment(Map<String, dynamic> department) async {
    final id = (department['id'] as num).toInt();
    final name = department['department_name']?.toString() ?? 'this college';

    final ok = await _confirmDelete(
      'Delete College',
      'Delete "$name"? This will fail if programs or user accounts still reference it.',
    );
    if (!ok) return;

    try {
      await SupabaseConfig.client.from('departments').delete().eq('id', id);
      _showMessage('College deleted.');
      await _loadData();
    } catch (error) {
      _showMessage('Unable to delete college: $error');
    }
  }

  Future<void> _addProgram(int collegeId, String collegeName) async {
    final name = await _showNameDialog(
      title: 'Add Program ($collegeName)',
      label: 'Academic Program Name',
      confirmLabel: 'ADD',
    );
    if (name == null) return;

    try {
      await SupabaseConfig.client.from('programs').insert({
        'college_id': collegeId,
        'program_name': name,
      });
      _showMessage('Program added.');
      await _loadData();
    } catch (error) {
      _showMessage('Unable to add program: $error');
    }
  }

  Future<void> _editProgram(Map<String, dynamic> program) async {
    final id = (program['id'] as num).toInt();
    final currentName = program['program_name']?.toString() ?? '';

    final name = await _showNameDialog(
      title: 'Edit Academic Program',
      label: 'Academic Program Name',
      initialValue: currentName,
      confirmLabel: 'SAVE',
    );
    if (name == null || name == currentName) return;

    try {
      await SupabaseConfig.client
          .from('programs')
          .update({'program_name': name})
          .eq('id', id);
      _showMessage('Program updated.');
      await _loadData();
    } catch (error) {
      _showMessage('Unable to update program: $error');
    }
  }

  Future<void> _deleteProgram(Map<String, dynamic> program) async {
    final id = (program['id'] as num).toInt();
    final name = program['program_name']?.toString() ?? 'this program';

    final ok = await _confirmDelete(
      'Delete Academic Program',
      'Delete "$name"?',
    );
    if (!ok) return;

    try {
      await SupabaseConfig.client.from('programs').delete().eq('id', id);
      _showMessage('Program deleted.');
      await _loadData();
    } catch (error) {
      _showMessage('Unable to delete program: $error');
    }
  }

  Widget _buildDepartmentCard(Map<String, dynamic> department) {
    final collegeId = (department['id'] as num).toInt();
    final collegeName = department['department_name']?.toString() ?? 'Unnamed';
    final collegePrograms = _programs
        .where((p) => (p['college_id'] as num?)?.toInt() == collegeId)
        .toList();

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ExpansionTile(
        leading: const CircleAvatar(
          backgroundColor: AppColors.accent,
          child: Icon(Icons.business_outlined, color: AppColors.primary),
        ),
        title: Text(
          collegeName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text('${collegePrograms.length} program(s)'),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              tooltip: 'Edit college',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _editDepartment(department),
            ),
            IconButton(
              tooltip: 'Delete college',
              icon: const Icon(Icons.delete_outline, color: Colors.red),
              onPressed: () => _deleteDepartment(department),
            ),
          ],
        ),
        children: [
          const Divider(height: 1),
          if (collegePrograms.isEmpty)
            const Padding(
              padding: EdgeInsets.all(14),
              child: Text(
                'No academic programs added under this college yet.',
                style: TextStyle(color: Colors.grey),
              ),
            )
          else
            ...collegePrograms.map((program) {
              return ListTile(
                dense: true,
                leading: const Icon(
                  Icons.menu_book_outlined,
                  size: 18,
                  color: AppColors.primary,
                ),
                title: Text(program['program_name']?.toString() ?? ''),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      tooltip: 'Edit program',
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      onPressed: () => _editProgram(program),
                    ),
                    IconButton(
                      tooltip: 'Delete program',
                      icon: const Icon(
                        Icons.delete_outline,
                        size: 18,
                        color: Colors.red,
                      ),
                      onPressed: () => _deleteProgram(program),
                    ),
                  ],
                ),
              );
            }),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () => _addProgram(collegeId, collegeName),
                icon: const Icon(Icons.add),
                label: const Text('ADD PROGRAM TO THIS COLLEGE'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text('Colleges & Programs'),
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
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading ? null : _addDepartment,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Add College'),
      ),
      body: RefreshIndicator(
        onRefresh: _loadData,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 90),
          children: [
            const Text(
              'Manage Colleges & Academic Programs',
              style: TextStyle(
                fontSize: 21,
                fontWeight: FontWeight.bold,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Add, rename, or remove colleges and the programs displayed during student and faculty registration.',
              style: TextStyle(color: Colors.grey),
            ),
            const SizedBox(height: 18),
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
            else if (_departments.isEmpty)
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No colleges found. Tap "Add College" to create one.',
                      style: TextStyle(color: Colors.grey),
                    ),
                  ),
                ),
              )
            else
              ..._departments.map(_buildDepartmentCard),
          ],
        ),
      ),
    );
  }
}
