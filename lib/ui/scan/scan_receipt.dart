import 'dart:typed_data';

import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/currencies.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/receipt_parser.dart';
import '../../services/ocr.dart';
import '../../services/temp_files.dart';
import '../../state/providers.dart';
import '../split/shared_expense_form.dart';
import '../theme.dart';
import '../transactions/txn_form.dart';
import '../widgets/adaptive.dart';
import '../widgets/attachments.dart';
import '../widgets/common.dart';

class ScanResult {
  const ScanResult({required this.receipt, this.image, this.split = false});

  final ParsedReceipt receipt;
  final Uint8List? image;

  /// The user chose to split this bill with friends.
  final bool split;
}

/// Captures a receipt, reads it and lets the user check what was found.
Future<ScanResult?> scanReceipt(BuildContext context, WidgetRef ref, {bool offerSplit = false}) =>
    openModal<ScanResult>(context, ScanReceiptPage(offerSplit: offerSplit));

/// Scans a receipt and then opens the right form with everything filled in.
Future<void> startScanFlow(BuildContext context, WidgetRef ref) async {
  final result = await scanReceipt(context, ref, offerSplit: true);
  if (result == null || !context.mounted) return;
  final r = result.receipt;
  if (result.split) {
    await openSharedExpenseForm(
      context,
      draft: SharedExpenseDraft(
        description: r.merchant ?? '',
        amount: r.total ?? 0,
        currency: r.currency,
        date: r.date,
        categoryId: matchCategory(ref.read(categoriesProvider), r.categoryHint)?.id,
        items: r.items,
        receiptImage: result.image,
      ),
    );
    return;
  }
  final settings = ref.read(settingsProvider);
  final account =
      ref.read(accountMapProvider)[settings.defaultAccountId] ?? ref.read(activeAccountsProvider).firstOrNull;
  await openTxnForm(
    context,
    receiptImage: result.image,
    template: Txn(
      id: '',
      type: TxType.expense,
      amount: r.total ?? 0,
      currency: r.currency,
      accountId: account?.id ?? '',
      accountAmount: r.total ?? 0,
      categoryId: matchCategory(ref.read(categoriesProvider), r.categoryHint)?.id,
      date: r.date ?? DateTime.now(),
      payee: r.merchant ?? '',
      items: r.items,
      createdAt: DateTime.now(),
    ),
  );
}

class ScanReceiptPage extends ConsumerStatefulWidget {
  const ScanReceiptPage({super.key, this.offerSplit = false});

  final bool offerSplit;

  @override
  ConsumerState<ScanReceiptPage> createState() => _ScanReceiptPageState();
}

class _ScanReceiptPageState extends ConsumerState<ScanReceiptPage> {
  Uint8List? _image;
  ParsedReceipt? _receipt;
  bool _busy = false;
  bool _pasting = false;
  String? _message;
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  bool get _monthFirst => (Intl.defaultLocale ?? '').endsWith('US');

  ParsedReceipt _parse(String text) =>
      parseReceipt(text, defaultCurrency: ref.read(settingsProvider).baseCurrency, monthFirst: _monthFirst);

  Future<void> _capture(ImageSource source) async {
    XFile? file;
    try {
      file = await ImagePicker().pickImage(source: source, maxWidth: 2200, imageQuality: 85);
    } catch (_) {
      setState(() => _message = 'The camera or photo library could not be opened.');
      return;
    }
    if (file == null) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    final bytes = await file.readAsBytes();
    setState(() => _image = bytes);

    var text = '';
    if (ocrAvailable) {
      try {
        text = await recognizeReceiptText(file.path);
      } catch (_) {
        text = '';
      }
    }
    await clearTempFiles();
    if (!mounted) return;
    setState(() {
      _busy = false;
      _receipt = _parse(text);
      if (!ocrAvailable) {
        _message =
            'Reading text from photos works in the Android and iOS apps. '
            'The photo is attached, so you can fill in the details yourself.';
      } else if (_receipt!.isEmpty) {
        _message = 'No text could be read. Try again with more light and the receipt flat.';
      }
    });
  }

  void _parsePasted() {
    final text = _text.text.trim();
    if (text.isEmpty) return;
    setState(() {
      _receipt = _parse(text);
      _pasting = false;
      _message = _receipt!.isEmpty ? 'No amount was found in that text.' : null;
    });
  }

  void _finish({required bool split}) =>
      Navigator.pop(context, ScanResult(receipt: _receipt!, image: _image, split: split));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(Icons.close_rounded),
        tooltip: 'Close',
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text('Scan a receipt'),
      actions: [
        if (_receipt != null)
          TextButton(
            onPressed: () => setState(() {
              _receipt = null;
              _image = null;
              _message = null;
            }),
            child: const Text('Start over'),
          ),
      ],
    ),
    body: SafeArea(
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: _busy
            ? _scanning(context)
            : _receipt != null
            ? _review(context, _receipt!)
            : _pasting
            ? _pasteView(context)
            : _start(context),
      ),
    ),
  );

  Widget _start(BuildContext context) => ListView(
    key: const ValueKey('start'),
    padding: const EdgeInsets.all(24),
    children: [
      const SizedBox(height: 12),
      Center(
        child: Container(
          width: 120,
          height: 120,
          decoration: BoxDecoration(color: context.colors.accent, borderRadius: BorderRadius.circular(40)),
          child: Icon(Icons.document_scanner_rounded, size: 56, color: context.colors.onAccent),
        ).animate().scale(begin: const Offset(0.8, 0.8), duration: 400.ms, curve: Curves.easeOutBack),
      ),
      const SizedBox(height: 24),
      Text('Snap it, and it is logged', style: context.text.headlineSmall, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(
        'The shop, date, total, tax and each item are read from the receipt on your device. '
        'Nothing is uploaded.',
        style: context.text.bodyMedium?.copyWith(color: context.scheme.onSurfaceVariant),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 28),
      if (hasCamera)
        _SourceTile(
          icon: Icons.photo_camera_rounded,
          title: 'Take a photo',
          subtitle: 'Lay the receipt flat in good light',
          onTap: () => _capture(ImageSource.camera),
        ),
      _SourceTile(
        icon: Icons.photo_library_rounded,
        title: 'Choose a photo',
        subtitle: 'From your gallery or files',
        onTap: () => _capture(ImageSource.gallery),
      ),
      _SourceTile(
        icon: Icons.content_paste_rounded,
        title: 'Paste receipt text',
        subtitle: 'From an email or online order',
        onTap: () => setState(() => _pasting = true),
      ),
      if (_message != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _message!,
            style: TextStyle(color: context.scheme.error),
            textAlign: TextAlign.center,
          ),
        ),
    ],
  );

  Widget _pasteView(BuildContext context) => Padding(
    key: const ValueKey('paste'),
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            autofocus: true,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            decoration: const InputDecoration(hintText: 'Paste the receipt or order confirmation here'),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(onPressed: () => setState(() => _pasting = false), child: const Text('Back')),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(onPressed: _parsePasted, child: const Text('Read it')),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _scanning(BuildContext context) => Center(
    key: const ValueKey('scanning'),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_image != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              width: 220,
              height: 300,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Image.memory(_image!, fit: BoxFit.cover),
                  // A light bar sweeping down the receipt while it is read.
                  Align(
                    alignment: Alignment.topCenter,
                    child:
                        Container(
                              height: 60,
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    context.scheme.primary.withValues(alpha: 0),
                                    context.scheme.primary.withValues(alpha: 0.55),
                                  ],
                                ),
                              ),
                            )
                            .animate(onPlay: (c) => c.repeat())
                            .moveY(begin: -60, end: 300, duration: 1200.ms, curve: Curves.easeInOut),
                  ),
                ],
              ),
            ),
          )
        else
          const CircularProgressIndicator(),
        const SizedBox(height: 20),
        Text('Reading the receipt…', style: context.text.titleMedium),
      ],
    ),
  );

  Widget _review(BuildContext context, ParsedReceipt r) {
    final muted = context.scheme.onSurfaceVariant;
    Widget row(IconData icon, String label, Widget value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, size: 20, color: muted),
          const SizedBox(width: 12),
          Text(label, style: context.text.bodyMedium?.copyWith(color: muted)),
          const SizedBox(width: 12),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: value),
          ),
        ],
      ),
    );
    Widget text(String? v) => Text(
      v ?? 'Not found',
      style: context.text.bodyLarge?.copyWith(
        fontWeight: FontWeight.w600,
        color: v == null ? context.scheme.outline : null,
      ),
      textAlign: TextAlign.end,
    );
    Widget money(int? v) => v == null
        ? text(null)
        : MoneyText(v, r.currency, style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w700));

    return Column(
      key: const ValueKey('review'),
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
            children: [
              if (_message != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Panel(
                    color: context.scheme.secondaryContainer,
                    padding: const EdgeInsets.all(14),
                    child: Text(_message!, style: TextStyle(color: context.scheme.onSecondaryContainer)),
                  ),
                ),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_image != null) ...[
                    GestureDetector(
                      onTap: () => showPhoto(context, _image!),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: Image.memory(_image!, width: 96, height: 128, fit: BoxFit.cover),
                      ),
                    ),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Total', style: context.text.labelLarge?.copyWith(color: muted)),
                        if (r.total == null)
                          Text('Not found', style: context.text.headlineMedium?.copyWith(color: context.scheme.outline))
                        else
                          MoneyText(r.total!, r.currency, style: context.text.headlineMedium),
                        const SizedBox(height: 6),
                        Text(r.merchant ?? 'Unknown shop', style: context.text.titleMedium),
                        if (r.categoryHint != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Pill(r.categoryHint!, icon: Icons.auto_awesome_rounded),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Panel(
                child: Column(
                  children: [
                    row(
                      Icons.event_rounded,
                      'Date',
                      text(
                        r.date == null
                            ? null
                            : '${friendlyDay(r.date!)}${r.date!.hour + r.date!.minute > 0 ? ', ${timeOfDay(r.date!)}' : ''}',
                      ),
                    ),
                    row(
                      Icons.payments_rounded,
                      'Currency',
                      text('${currencyOf(r.currency).flag} ${r.currency}${r.currencyDetected ? '' : ' (assumed)'}'),
                    ),
                    if (r.subtotal != null) row(Icons.functions_rounded, 'Subtotal', money(r.subtotal)),
                    if (r.tax != null) row(Icons.receipt_long_rounded, 'Tax', money(r.tax)),
                    if (r.tip != null) row(Icons.volunteer_activism_rounded, 'Tip or service', money(r.tip)),
                    if (r.discount != null) row(Icons.sell_rounded, 'Discount', money(r.discount)),
                  ],
                ),
              ),
              if (r.items.isNotEmpty) ...[
                const SizedBox(height: 16),
                SectionTitle('${r.items.length} items'),
                Panel(
                  child: Column(
                    children: [
                      for (final (i, item) in r.items.indexed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  item.quantity == 1
                                      ? item.name
                                      : '${item.quantity.toStringAsFixed(item.quantity.truncateToDouble() == item.quantity ? 0 : 1)} × ${item.name}',
                                ),
                              ),
                              MoneyText(
                                item.amount,
                                r.currency,
                                style: context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ).entrance(i),
                    ],
                  ),
                ),
              ],
              if (r.rawText.trim().isNotEmpty) ...[
                const SizedBox(height: 8),
                ExpansionTile(
                  tilePadding: const EdgeInsets.symmetric(horizontal: 4),
                  shape: const Border(),
                  title: Text('Text that was read', style: context.text.titleSmall),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(
                        r.rawText,
                        style: context.text.bodySmall?.copyWith(fontFamily: 'monospace', color: muted),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Row(
            children: [
              if (widget.offerSplit) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _finish(split: true),
                    icon: const Icon(Icons.call_split_rounded),
                    label: const Text('Split it'),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: () => _finish(split: false),
                  icon: const Icon(Icons.check_rounded),
                  label: const Text('Use these details'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.icon, required this.title, required this.subtitle, required this.onTap});

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Panel(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          IconBadge(icon: icon, color: context.scheme.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleMedium),
                Text(subtitle, style: context.text.bodySmall?.copyWith(color: context.scheme.onSurfaceVariant)),
              ],
            ),
          ),
          Icon(Icons.chevron_right_rounded, color: context.scheme.onSurfaceVariant),
        ],
      ),
    ),
  );
}
