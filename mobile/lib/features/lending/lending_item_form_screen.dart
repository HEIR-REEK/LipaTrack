import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/ui.dart';
import 'lending_models.dart';

class LendingItemFormScreen extends ConsumerStatefulWidget {
  const LendingItemFormScreen({this.item, super.key});

  final LendingItem? item;

  @override
  ConsumerState<LendingItemFormScreen> createState() =>
      _LendingItemFormScreenState();
}

class _LendingItemFormScreenState extends ConsumerState<LendingItemFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _total;
  bool _busy = false;

  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.item?.name ?? '');
    _total = TextEditingController(text: widget.item?.total.toString() ?? '1');
  }

  @override
  void dispose() {
    _name.dispose();
    _total.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _formKey.currentState?.validate() != true) return;
    final total = int.tryParse(_total.text.trim());
    if (total == null) return;
    setState(() => _busy = true);
    try {
      final item = await saveLendingItem(
        ref,
        id: widget.item?.id,
        name: _name.text.trim(),
        total: total,
      );
      if (!mounted) return;
      ref.invalidate(lendingItemsProvider);
      Navigator.of(context).pop(item);
    } catch (error) {
      if (mounted) showErrorSnack(context, error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final inUse =
        widget.item == null ? 0 : widget.item!.total - widget.item!.available;
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit lending item' : 'New lending item'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            SectionCard(
              child: Column(
                children: [
                  TextFormField(
                    controller: _name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Item name',
                      hintText: 'e.g. Gas cylinder, drilling machine, crate',
                    ),
                    validator: (value) =>
                        (value ?? '').trim().isEmpty ? 'Enter a name' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _total,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'How many do you have?',
                      helperText: _editing
                          ? '$inUse currently out. You cannot reduce the total '
                              'below this.'
                          : 'How many of these does the business own?',
                    ),
                    validator: (value) {
                      final parsed = int.tryParse((value ?? '').trim());
                      if (parsed == null || parsed <= 0) {
                        return 'Enter a whole number greater than zero';
                      }
                      if (_editing && parsed < inUse) {
                        return 'At least $inUse are currently out';
                      }
                      return null;
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: _busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: Colors.white,
                      ),
                    )
                  : Text(_editing ? 'Save changes' : 'Add item'),
            ),
          ],
        ),
      ),
    );
  }
}
