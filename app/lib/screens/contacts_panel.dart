import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/r2_service.dart';
import '../widgets/app_widgets.dart';

class ContactsPanel extends StatefulWidget {
  final AppSettings settings;
  final String userId;
  final List<SavedContact> contacts;
  final ValueChanged<List<SavedContact>> onContactsUpdated;

  const ContactsPanel({
    super.key,
    required this.settings,
    required this.userId,
    required this.contacts,
    required this.onContactsUpdated,
  });

  @override
  State<ContactsPanel> createState() => _ContactsPanelState();
}

class _ContactsPanelState extends State<ContactsPanel> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _groupCtrl = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _groupCtrl.dispose();
    super.dispose();
  }

  Future<void> _persist(List<SavedContact> updated) async {
    widget.onContactsUpdated(updated);
    setState(() => _saving = true);
    try {
      await R2Service(userId: widget.userId).saveContacts(updated);
      if (mounted) showMsg(context, 'Contacts saved to Cloud Storage.');
    } catch (e) {
      if (mounted) showMsg(context, 'Sync error: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addContact() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      showMsg(context, 'Enter a valid email address.', error: true);
      return;
    }
    final updated = List<SavedContact>.from(widget.contacts)
      ..add(
        SavedContact(
          name: _nameCtrl.text.trim(),
          email: email,
          group: _groupCtrl.text.trim(),
        ),
      );
    _nameCtrl.clear();
    _emailCtrl.clear();
    _groupCtrl.clear();
    await _persist(updated);
  }

  Future<void> _deleteContact(int index) async {
    final updated = List<SavedContact>.from(widget.contacts)..removeAt(index);
    await _persist(updated);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final groups = widget.contacts
        .map((c) => c.group.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 740),
          child: Column(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Add Saved Contact',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(labelText: 'Name (optional)'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'Email address'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _groupCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Group Name (optional, e.g. Clients, Team, VIP)',
                        ),
                        onSubmitted: (_) => _addContact(),
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: _saving ? null : _addContact,
                        icon: const Icon(Icons.person_add_outlined),
                        label: const Text('Save Contact'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Saved Contacts (${widget.contacts.length})',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (groups.isNotEmpty)
                            Text(
                              '${groups.length} group(s)',
                              style: const TextStyle(fontSize: 12, color: Colors.grey),
                            ),
                        ],
                      ),
                      if (groups.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: groups.map((g) {
                            final cnt = widget.contacts
                                .where((c) => c.group.trim() == g)
                                .length;
                            return Chip(
                              avatar: const Icon(Icons.groups_outlined, size: 15),
                              label: Text('$g ($cnt)', style: const TextStyle(fontSize: 11.5)),
                              visualDensity: VisualDensity.compact,
                            );
                          }).toList(),
                        ),
                      ],
                      const SizedBox(height: 12),
                      if (widget.contacts.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 20),
                          child: Center(
                            child: Text('No contacts saved yet.',
                                style: TextStyle(color: Colors.grey)),
                          ),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: widget.contacts.length,
                          separatorBuilder: (_, __) => const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final c = widget.contacts[i];
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: cs.primary.withOpacity(0.15),
                                child: Icon(Icons.person_outline,
                                    color: cs.primary, size: 20),
                              ),
                              title: Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      c.name.isEmpty ? c.email : c.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (c.group.trim().isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: cs.primary.withOpacity(0.14),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        c.group.trim(),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w600,
                                          color: cs.primary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              subtitle: Text(c.email),
                              trailing: IconButton(
                                icon: Icon(Icons.delete_outline, color: cs.error),
                                onPressed: () => _deleteContact(i),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
