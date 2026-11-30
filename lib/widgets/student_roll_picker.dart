import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

/// A reusable widget that lets an admin or CR pick student roll IDs for a
/// subject. The picker reads its initial values from the department document
/// (`rollTemplate: { startRoll, endRoll, extraRolls }` and the `students`
/// array) so the user only has to enter the IDs once and can re-use them on
/// every subsequent subject creation.
///
/// Callers must wire up [onConfirm] which fires with the chosen ranges when
/// the user taps "Use these IDs". The widget itself never writes to Firestore
/// — the caller decides whether to (a) immediately create the subject and
/// pass the ranges to that write, or (b) persist the ranges back to the
/// department doc as a template.
class StudentRollPicker extends StatefulWidget {
  /// Full path used to read/write the department doc's `rollTemplate`.
  final DocumentReference departmentRef;

  /// Fired when the user taps "Use these IDs" with the resolved ranges.
  final void Function(StudentRollSelection selection) onConfirm;

  /// Fired when the user taps "Save as template" — caller persists the
  /// resolved ranges to the department doc so they appear next time.
  final void Function(StudentRollSelection selection)? onSaveTemplate;

  /// Show a compact header describing where the values came from.
  final String title;

  const StudentRollPicker({
    super.key,
    required this.departmentRef,
    required this.onConfirm,
    this.onSaveTemplate,
    this.title = 'Student IDs for this course',
  });

  @override
  State<StudentRollPicker> createState() => _StudentRollPickerState();
}

class _StudentRollPickerState extends State<StudentRollPicker> {
  final TextEditingController _startCtrl = TextEditingController();
  final TextEditingController _endCtrl = TextEditingController();
  final TextEditingController _extraCtrl = TextEditingController();

  List<int> _departmentStudents = [];
  Map<String, dynamic>? _savedTemplate;
  bool _loading = true;
  String? _templateAppliedFor; // signature so we know if the user edited it

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _startCtrl.dispose();
    _endCtrl.dispose();
    _extraCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final snap = await widget.departmentRef.get();
      if (snap.exists) {
        final data = snap.data() as Map<String, dynamic>?;
        final arr = data?['students'];
        if (arr is List) {
          _departmentStudents =
              arr
                  .map((e) => e is int ? e : int.tryParse(e.toString()))
                  .whereType<int>()
                  .toSet()
                  .toList()
                ..sort();
        }
        final tpl = data?['rollTemplate'];
        if (tpl is Map<String, dynamic>) {
          _savedTemplate = tpl;
        } else {
          _savedTemplate = null;
        }
      } else {
        _savedTemplate = null;
        _departmentStudents = [];
      }
      _applyTemplateIfAvailable();
    } catch (_) {
      // Non-fatal — leave fields empty so the user can still type manually.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyTemplateIfAvailable() {
    final tpl = _savedTemplate;
    if (tpl == null) return;
    final start = tpl['startRoll'];
    final end = tpl['endRoll'];
    final extras = tpl['extraRolls'];
    final int? startRoll = start is int
        ? start
        : int.tryParse(start?.toString() ?? '');
    final int? endRoll = end is int ? end : int.tryParse(end?.toString() ?? '');
    if (startRoll != null) _startCtrl.text = startRoll.toString();
    if (endRoll != null) _endCtrl.text = endRoll.toString();
    if (extras is List && extras.isNotEmpty) {
      _extraCtrl.text = extras
          .map((e) => e is int ? e.toString() : e?.toString() ?? '')
          .where((s) => s.isNotEmpty)
          .join(', ');
    }
    _templateAppliedFor =
        '${_startCtrl.text}-${_endCtrl.text}-${_extraCtrl.text}';
  }

  void _useDepartmentStudents() {
    if (_departmentStudents.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No students saved on this department yet. Add some via "Manage Students".',
          ),
        ),
      );
      return;
    }
    // Take min/max for a contiguous range, dump the rest into extras.
    final first = _departmentStudents.first;
    final last = _departmentStudents.last;
    final extras = _departmentStudents
        .where((r) => r != first && r != last)
        .map((r) => r.toString())
        .join(', ');
    setState(() {
      _startCtrl.text = first.toString();
      _endCtrl.text = last.toString();
      _extraCtrl.text = extras;
    });
  }

  void _confirm() {
    final int? start = int.tryParse(_startCtrl.text.trim());
    final int? end = int.tryParse(_endCtrl.text.trim());
    if (start == null || end == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Start and End Student IDs are required')),
      );
      return;
    }
    if (start > end) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Start ID must be <= End ID')),
      );
      return;
    }
    final List<int> extras = _extraCtrl.text.trim().isEmpty
        ? <int>[]
        : _extraCtrl.text
              .split(',')
              .map((e) => int.tryParse(e.trim()))
              .whereType<int>()
              .toList();
    widget.onConfirm(
      StudentRollSelection(startRoll: start, endRoll: end, extraRolls: extras),
    );
  }

  void _saveTemplate() {
    final int? start = int.tryParse(_startCtrl.text.trim());
    final int? end = int.tryParse(_endCtrl.text.trim());
    if (start == null || end == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter Start and End IDs before saving as template'),
        ),
      );
      return;
    }
    final List<int> extras = _extraCtrl.text.trim().isEmpty
        ? <int>[]
        : _extraCtrl.text
              .split(',')
              .map((e) => int.tryParse(e.trim()))
              .whereType<int>()
              .toList();
    final cb = widget.onSaveTemplate;
    if (cb == null) return;
    cb(
      StudentRollSelection(startRoll: start, endRoll: end, extraRolls: extras),
    );
  }

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(12),
                child: Center(child: CircularProgressIndicator()),
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.people_alt, color: primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.title,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_savedTemplate != null)
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.green.shade50,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.green.shade200),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.bookmark_added,
                            color: Colors.green,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Saved template loaded. You can edit or use as-is.',
                              style: TextStyle(fontSize: 13),
                            ),
                          ),
                          TextButton(
                            onPressed: _applyTemplateIfAvailable,
                            child: const Text('Reset'),
                          ),
                        ],
                      ),
                    ),
                  if (_savedTemplate != null) const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _startCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Start Student ID',
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _endCtrl,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'End Student ID',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _extraCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Extra Student IDs (comma separated)',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      OutlinedButton.icon(
                        onPressed: _useDepartmentStudents,
                        icon: const Icon(Icons.people),
                        label: Text(
                          _departmentStudents.isEmpty
                              ? 'Use department students (none)'
                              : 'Use department students '
                                    '(${_departmentStudents.length})',
                        ),
                      ),
                      if (widget.onSaveTemplate != null)
                        OutlinedButton.icon(
                          onPressed: _saveTemplate,
                          icon: const Icon(Icons.bookmark_add),
                          label: const Text('Save as template'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _confirm,
                      icon: const Icon(Icons.check),
                      label: const Text('Use these IDs'),
                    ),
                  ),
                  if (_templateAppliedFor != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Template signature: $_templateAppliedFor',
                      style: const TextStyle(
                        fontSize: 11,
                        color: Colors.black45,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

/// Immutable selection emitted by [StudentRollPicker] when the user confirms.
class StudentRollSelection {
  final int startRoll;
  final int endRoll;
  final List<int> extraRolls;

  const StudentRollSelection({
    required this.startRoll,
    required this.endRoll,
    required this.extraRolls,
  });

  Map<String, dynamic> toMap() => {
    'startRoll': startRoll,
    'endRoll': endRoll,
    'extraRolls': extraRolls,
  };
}
