import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../core/api/form_models.dart';
import '../auth/auth_controller.dart';
import 'signature_pad.dart';

/// Renders whatever the server's schema says: no field name is hardcoded here.
class FormScreen extends StatefulWidget {
  const FormScreen({super.key, required this.auth, required this.formId});

  final AuthController auth;
  final int formId;

  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> {
  static const _hidden = {
    'name',
    'status',
    'operation_id',
    'signed',
    'person_ids',
    'customer_signed_by',
    'staff_signed_by',
    'signed_on',
    'start_date',
    'end_date',
  };

  FormDetail? _form;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, dynamic> _values = {};
  final Map<String, String> _selections = {};
  List<Map<String, dynamic>> _lines = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final form = await widget.auth.formDetail(widget.formId);
      for (final controller in _controllers.values) {
        controller.dispose();
      }
      _controllers.clear();
      _values
        ..clear()
        ..addAll(form.values);
      _selections.clear();
      for (final spec in form.fields) {
        final raw = form.values[spec.name];
        if (spec.type == 'selection') {
          _selections[spec.name] = raw is String ? raw : '';
        } else if (_isText(spec)) {
          _controllers[spec.name] = TextEditingController(text: plainText(raw));
        }
      }
      _lines = [
        for (final record
            in form.lines?.records ?? const <Map<String, dynamic>>[])
          Map<String, dynamic>.from(record),
      ];
      if (!mounted) return;
      setState(() {
        _form = form;
        _loading = false;
      });
    } on Exception catch (caught) {
      if (!mounted) return;
      setState(() {
        _error = caught.toString();
        _loading = false;
      });
    }
  }

  bool _isText(FormFieldSpec spec) =>
      spec.type == 'char' ||
      spec.type == 'text' ||
      spec.type == 'html' ||
      spec.type == 'integer' ||
      spec.type == 'float';

  List<FormFieldSpec> get _visibleFields =>
      (_form?.fields ?? const <FormFieldSpec>[])
          .where((spec) => !_hidden.contains(spec.name))
          .toList();

  Map<String, dynamic> _collectValues() {
    final values = <String, dynamic>{};
    for (final spec in _visibleFields) {
      if (_isText(spec)) {
        final text = _controllers[spec.name]?.text ?? '';
        values[spec.name] = spec.type == 'integer' || spec.type == 'float'
            ? num.tryParse(text.replaceAll(',', '.')) ?? 0
            : text;
      } else if (spec.type == 'boolean') {
        values[spec.name] = _values[spec.name] == true;
      } else if (spec.type == 'selection') {
        values[spec.name] = _selections[spec.name] ?? '';
      }
    }
    return values;
  }

  Future<bool> _save({bool quiet = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.auth.saveForm(
        widget.formId,
        _collectValues(),
        _form?.lines == null ? null : _lines,
      );
      if (!mounted) return false;
      final form = result.form;
      if (form != null) setState(() => _form = form);
      if (result.queued) {
        if (!quiet) {
          _toast(
            'Bağlantı yok. Form cihazda saklandı, bağlantı gelince gönderilecek.',
          );
        }
        return false;
      }
      if (!quiet) _toast('Kaydedildi');
      return true;
    } on Exception catch (caught) {
      if (!mounted) return false;
      setState(() => _error = caught.toString());
      return false;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _complete() async {
    // A queued save would make "Tamamla" report success while the office still
    // sees the old form: say it plainly instead.
    final saved = await _save(quiet: true);
    if (!saved || !mounted) {
      _toast('Form sunucuya ulaşmadı. Tamamlamak için bağlantı gerekiyor.');
      return;
    }
    setState(() => _busy = true);
    try {
      final form = await widget.auth.completeForm(widget.formId);
      if (!mounted) return;
      setState(() => _form = form);
      _toast('Form tamamlandı, ofise düştü');
    } on Exception catch (caught) {
      if (!mounted) return;
      setState(() => _error = caught.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _captureSignature() async {
    final form = _form;
    if (form == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: _SignatureSheet(
          onSigned: (kind, name, image) async {
            await widget.auth.signForm(
              formId: form.id,
              kind: kind,
              name: name,
              imageBase64: base64Encode(image),
            );
            if (!context.mounted) return;
            Navigator.of(context).pop();
            await _load();
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final form = _form;
    return Scaffold(
      appBar: AppBar(
        title: Text(form?.reference ?? 'Form'),
        actions: [
          if (form != null)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: Center(
                child: Chip(
                  label: Text(_statusLabel(form.status)),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : form == null
          ? Center(child: Text(_error ?? 'Form yüklenemedi'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
              children: [
                if (_error != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(_error!),
                  ),
                ..._visibleFields.map(_buildField),
                if (form.lines != null) _buildLines(form.lines!),
                const SizedBox(height: 16),
                _signatureSummary(form),
              ],
            ),
      bottomNavigationBar: form == null || !form.isOpen
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _busy ? null : _captureSignature,
                        icon: const Icon(Icons.draw_outlined),
                        label: const Text('İmza'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _save(),
                        child: const Text('Kaydet'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _complete,
                        child: const Text('Tamamla'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _buildField(FormFieldSpec spec) {
    final readonly = spec.readonly || _form?.isOpen == false;
    if (spec.type == 'boolean') {
      return SwitchListTile(
        value: _values[spec.name] == true,
        onChanged: readonly
            ? null
            : (value) => setState(() => _values[spec.name] = value),
        title: Text(spec.label),
        contentPadding: EdgeInsets.zero,
      );
    }
    if (spec.type == 'selection') {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          initialValue: _selections[spec.name]?.isEmpty ?? true
              ? null
              : _selections[spec.name],
          decoration: InputDecoration(labelText: spec.label),
          items: [
            for (final entry in spec.selection.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: readonly
              ? null
              : (value) => setState(() => _selections[spec.name] = value ?? ''),
        ),
      );
    }
    if (spec.isRelation) {
      final raw = _form?.values[spec.name];
      final label = raw is Map ? '${raw['name']}' : (raw?.toString() ?? '');
      return ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(spec.label),
        subtitle: Text(label.isEmpty ? '-' : label),
        trailing: const Icon(Icons.lock_outline, size: 16),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _controllers[spec.name],
        readOnly: readonly,
        maxLines: spec.type == 'char' ? 1 : 4,
        keyboardType: spec.type == 'integer' || spec.type == 'float'
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: spec.label,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _buildLines(FormLines lines) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                'Satırlar',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            TextButton.icon(
              onPressed: _form?.isOpen == false
                  ? null
                  : () => setState(() => _lines.add({})),
              icon: const Icon(Icons.add),
              label: const Text('Satır ekle'),
            ),
          ],
        ),
        for (var index = 0; index < _lines.length; index++)
          _LineCard(
            index: index,
            fields: lines.fields,
            record: _lines[index],
            readonly: _form?.isOpen == false,
            auth: widget.auth,
            onChanged: (name, value) =>
                setState(() => _lines[index][name] = value),
            onRemove: () => setState(() => _lines.removeAt(index)),
          ),
      ],
    );
  }

  Widget _signatureSummary(FormDetail form) {
    return Wrap(
      spacing: 8,
      children: [
        Chip(
          avatar: Icon(
            form.customerSigned ? Icons.check : Icons.close,
            size: 16,
          ),
          label: const Text('Müşteri imzası'),
        ),
        Chip(
          avatar: Icon(form.staffSigned ? Icons.check : Icons.close, size: 16),
          label: const Text('Personel imzası'),
        ),
      ],
    );
  }

  String _statusLabel(String status) => switch (status) {
    'new' => 'Yeni',
    'completed' => 'Tamamlandı',
    'done' => 'Kapandı',
    'cancel' => 'İptal',
    _ => status,
  };
}

class _LineCard extends StatelessWidget {
  const _LineCard({
    required this.index,
    required this.fields,
    required this.record,
    required this.readonly,
    required this.auth,
    required this.onChanged,
    required this.onRemove,
  });

  final int index;
  final List<FormFieldSpec> fields;
  final Map<String, dynamic> record;
  final bool readonly;
  final AuthController auth;
  final void Function(String name, dynamic value) onChanged;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Satır ${index + 1}')),
                if (!readonly)
                  IconButton(
                    tooltip: 'Sil',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: onRemove,
                  ),
              ],
            ),
            for (final spec in fields) _lineField(context, spec),
          ],
        ),
      ),
    );
  }

  Widget _lineField(BuildContext context, FormFieldSpec spec) {
    final value = record[spec.name];
    if (spec.isRelation) {
      final label = value is Map ? '${value['name']}' : (value ?? '');
      return ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(spec.label),
        subtitle: Text(label.toString().isEmpty ? '-' : '$label'),
        trailing: readonly
            ? null
            : TextButton(
                onPressed: () async {
                  final picked = await _pickRelation(context, spec, auth);
                  if (picked != null) onChanged(spec.name, picked);
                },
                child: const Text('Seç'),
              ),
      );
    }
    if (spec.type == 'boolean') {
      return SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(spec.label),
        value: value == true,
        onChanged: readonly ? null : (next) => onChanged(spec.name, next),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: TextFormField(
        initialValue: plainText(value),
        readOnly: readonly,
        keyboardType: spec.type == 'integer' || spec.type == 'float'
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: spec.label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (text) => onChanged(
          spec.name,
          spec.type == 'integer' || spec.type == 'float'
              ? num.tryParse(text.replaceAll(',', '.'))
              : text,
        ),
      ),
    );
  }
}

Future<Map<String, dynamic>?> _pickRelation(
  BuildContext context,
  FormFieldSpec spec,
  AuthController auth,
) {
  return showDialog<Map<String, dynamic>>(
    context: context,
    builder: (context) => _LookupDialog(spec: spec, auth: auth),
  );
}

class _LookupDialog extends StatefulWidget {
  const _LookupDialog({required this.spec, required this.auth});

  final FormFieldSpec spec;
  final AuthController auth;

  @override
  State<_LookupDialog> createState() => _LookupDialogState();
}

class _LookupDialogState extends State<_LookupDialog> {
  List<MapEntry<int, String>> _records = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search('');
  }

  Future<void> _search(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final records = await widget.auth.lookup(
        widget.spec.relation ?? '',
        query,
      );
      if (!mounted) return;
      setState(() {
        _records = records;
        _loading = false;
      });
    } on Exception catch (caught) {
      if (!mounted) return;
      setState(() {
        _error = caught.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.spec.label),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(hintText: 'Ara'),
              onSubmitted: _search,
              onChanged: (value) {
                if (value.length >= 2 || value.isEmpty) _search(value);
              },
            ),
            const SizedBox(height: 8),
            if (_loading)
              const Expanded(child: Center(child: CircularProgressIndicator()))
            else if (_error != null)
              Expanded(child: Center(child: Text(_error!)))
            else
              Expanded(
                child: ListView(
                  children: [
                    for (final record in _records)
                      ListTile(
                        title: Text(record.value),
                        onTap: () =>
                            Navigator.of(context)
                                .pop({'id': record.key, 'name': record.value}),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Vazgeç'),
        ),
      ],
    );
  }
}

class _SignatureSheet extends StatefulWidget {
  const _SignatureSheet({required this.onSigned});

  final Future<void> Function(String kind, String name, Uint8List image)
  onSigned;

  @override
  State<_SignatureSheet> createState() => _SignatureSheetState();
}

class _SignatureSheetState extends State<_SignatureSheet> {
  final _padKey = GlobalKey<SignaturePadState>();
  final _name = TextEditingController();
  String _kind = 'customer';
  Uint8List? _image;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('İmza', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'customer', label: Text('Müşteri')),
                ButtonSegment(value: 'staff', label: Text('Personel')),
              ],
              selected: {_kind},
              onSelectionChanged: (value) =>
                  setState(() => _kind = value.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'İmzalayanın adı',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            SignaturePad(key: _padKey, onChanged: (image) => _image = image),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final name = _name.text.trim();
                      final image = _image;
                      if (name.isEmpty || image == null) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Ad ve imza gerekli.')),
                        );
                        return;
                      }
                      setState(() => _busy = true);
                      try {
                        await widget.onSigned(_kind, name, image);
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              child: Text(_busy ? 'Gönderiliyor…' : 'İmzayı kaydet'),
            ),
          ],
        ),
      ),
    );
  }
}
