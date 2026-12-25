// The PDF widget constructors include non-const nested values (e.g. BorderRadius.circular).
// Keep const lint suggestions from rejecting those valid PDF widgets.
// ignore_for_file: prefer_const_constructors

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/network/api_error.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/jalali.dart';
import '../../../core/utils/money.dart';
import '../../../core/utils/persian_digits.dart';
import '../../../core/widgets/gold_card.dart';
import '../../../core/widgets/state_views.dart';
import '../domain/order_models.dart';
import 'order_status.dart';
import 'orders_providers.dart';

/// Read-only order detail: items, totals, customer and shipping address. No editing in this stage.
class OrderDetailPage extends ConsumerWidget {
  const OrderDetailPage({super.key, required this.orderId, this.number = ''});
  final int orderId;
  final String number;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final detail = ref.watch(orderDetailProvider(orderId));
    final title = number.isEmpty ? 'جزئیات سفارش' : 'سفارش ${toPersianDigits('#$number')}';

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: 'اشتراک‌گذاری فاکتور',
            onPressed: detail.valueOrNull == null ? null : () => _shareOrderInvoice(context, detail.valueOrNull!),
            icon: const Icon(Icons.share_outlined, color: AppColors.gold),
          ),
        ],
      ),
      body: detail.when(
        loading: () => const LoadingView(message: 'در حال دریافت سفارش...'),
        error: (e, _) => ErrorView(
          title: 'دریافت سفارش ناموفق بود',
          message: e is ApiError ? e.userMessage : 'خطای نامشخص',
          onRetry: () => ref.invalidate(orderDetailProvider(orderId)),
        ),
        data: (order) => RefreshIndicator(
          color: AppColors.gold,
          onRefresh: () async {
            try {
              ref.invalidate(orderDetailProvider(orderId));
              await ref.read(orderDetailProvider(orderId).future);
            } catch (_) {
              // The error is shown by the provider state; the indicator just stops.
            }
          },
          child: _Content(order: order),
        ),
      ),
    );
  }
}

class _OrderActions extends ConsumerStatefulWidget {
  const _OrderActions({required this.orderId, required this.currentStatus});
  final int orderId;
  final String currentStatus;

  @override
  ConsumerState<_OrderActions> createState() => _OrderActionsState();
}

class _OrderActionsState extends ConsumerState<_OrderActions> {
  late Future<List<StatusCount>> _statuses;
  String? _selected;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _statuses = ref.read(ordersRepositoryProvider).orderStatuses();
    _selected = widget.currentStatus;
  }

  Future<void> _saveStatus() async {
    if (_selected == null || _selected == widget.currentStatus || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).updateOrderStatus(widget.orderId, _selected!);
      ref.invalidate(orderDetailProvider(widget.orderId));
      ref.invalidate(dashboardProvider);
      ref.invalidate(ordersListProvider(''));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('وضعیت سفارش تغییر کرد.')));
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addNote() async {
    final input = TextEditingController();
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('یادداشت داخلی سفارش'),
        content: TextField(controller: input, maxLines: 4, maxLength: 2000,
          decoration: const InputDecoration(hintText: 'این یادداشت برای مشتری ارسال نمی‌شود.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('انصراف')),
          TextButton(onPressed: () => Navigator.pop(context, input.text.trim()), child: const Text('ثبت')),
        ],
      ),
    );
    input.dispose();
    if (note == null || note.isEmpty || _busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(ordersRepositoryProvider).addPrivateNote(widget.orderId, note);
      ref.invalidate(orderNotesProvider(widget.orderId));
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('یادداشت داخلی ثبت شد.')));
    } on ApiError catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.userMessage)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('مدیریت سفارش', style: _title),
        const SizedBox(height: 8),
        FutureBuilder<List<StatusCount>>(
          future: _statuses,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return TextButton(onPressed: () => setState(() => _statuses = ref.read(ordersRepositoryProvider).orderStatuses()), child: const Text('بارگذاری وضعیت‌ها؛ تلاش دوباره'));
            }
            if (!snapshot.hasData) return const LinearProgressIndicator();
            final statuses = snapshot.data!;
            final current = statuses.any((x) => x.slug == _selected) ? _selected : (statuses.isEmpty ? null : statuses.first.slug);
            return DropdownButtonFormField<String>(
              initialValue: current,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'وضعیت جدید'),
              items: statuses.map((x) => DropdownMenuItem(value: x.slug, child: Text(orderStatusLabel(x.slug, x.label)))).toList(),
              onChanged: _busy ? null : (v) => setState(() => _selected = v),
            );
          },
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: FilledButton(onPressed: _busy || _selected == null || _selected == widget.currentStatus ? null : _saveStatus,
            child: Text(_busy ? 'در حال انجام...' : 'ذخیره وضعیت'))),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton(onPressed: _busy ? null : _addNote, child: const Text('یادداشت داخلی'))),
        ]),
        const Text('یادداشت داخلی برای مشتری ارسال نمی‌شود.', style: TextStyle(color: AppColors.textMuted, fontSize: 11)),
      ]),
    );
  }
}

class _Content extends StatelessWidget {
  const _Content({required this.order});
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final s = order.summary;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        GoldCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Expanded(child: Text('وضعیت', style: _muted)),
              StatusPill(slug: s.status, serverLabel: s.statusLabel),
            ]),
            const SizedBox(height: 12),
            _row('تاریخ ثبت', formatJalaliDateTime(s.dateCreated)),
            if (order.isPaid) _row('تاریخ پرداخت', formatJalaliDateTime(order.datePaid)),
            if (order.dateCompleted != null) _row('تاریخ تکمیل', formatJalaliDateTime(order.dateCompleted)),
            _row('پرداخت', order.isPaid ? 'پرداخت‌شده' : 'پرداخت‌نشده'),
            if (s.paymentMethodTitle.isNotEmpty) _row('روش پرداخت', s.paymentMethodTitle),
            if (order.shippingMethods.isNotEmpty) _row('روش ارسال', order.shippingMethods.join('، ')),
            if (order.coupons.isNotEmpty) _row('کد تخفیف', order.coupons.join('، ')),
          ]),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: () => _shareOrderInvoice(context, order),
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('ساخت و اشتراک‌گذاری فاکتور PDF'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.gold,
              foregroundColor: AppColors.background,
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
          ),
        ),
        const SizedBox(height: 12),
        _OrderActions(orderId: s.id, currentStatus: s.status),
        const SizedBox(height: 12),
        _OrderNotesSection(orderId: s.id),
        const SizedBox(height: 12),
        _ItemsCard(order: order),
        const SizedBox(height: 12),
        _TotalsCard(order: order),
        const SizedBox(height: 12),
        _CustomerCard(order: order),
        const SizedBox(height: 12),
        _AddressCard(title: 'آدرس ارسال', address: order.shipping, showPhone: order.contactVisible),
        if (order.billing != null && !order.billing!.isEmpty) ...[
          const SizedBox(height: 12),
          _AddressCard(title: 'آدرس صورت‌حساب', address: order.billing!, showPhone: false),
        ],
        if (order.customerNote.isNotEmpty) ...[
          const SizedBox(height: 12),
          GoldCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('یادداشت مشتری', style: _title),
              const SizedBox(height: 8),
              Text(order.customerNote, style: const TextStyle(height: 1.7)),
            ]),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

const TextStyle _title = TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.goldLight);
const TextStyle _muted = TextStyle(color: AppColors.textMuted);

Widget _row(String label, String value, {bool bold = false, Color? color}) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(label, style: _muted),
      const SizedBox(width: 12),
      Expanded(
        child: Text(value, textAlign: TextAlign.end, style: TextStyle(fontWeight: bold ? FontWeight.w700 : FontWeight.w400, color: color)),
      ),
    ]),
  );
}

class _OrderNotesSection extends ConsumerWidget {
  const _OrderNotesSection({required this.orderId});
  final int orderId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notes = ref.watch(orderNotesProvider(orderId));
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('تاریخچه یادداشت‌های داخلی', style: _title),
        const SizedBox(height: 8),
        notes.when(
          loading: () => const LinearProgressIndicator(),
          error: (e, _) => Row(children: [
            const Expanded(child: Text('دریافت یادداشت‌ها ناموفق بود.', style: _muted)),
            IconButton(onPressed: () => ref.invalidate(orderNotesProvider(orderId)), icon: const Icon(Icons.refresh, color: AppColors.gold)),
          ]),
          data: (items) => items.isEmpty
              ? const EmptyHint('هنوز یادداشت داخلی ثبت نشده است.')
              : Column(children: [
                  for (var i = 0; i < items.length; i++) ...[
                    if (i > 0) const Divider(color: AppColors.goldBorder, height: 20),
                    Align(alignment: Alignment.centerRight, child: Text(items[i].content, style: const TextStyle(height: 1.7))),
                    const SizedBox(height: 5),
                    Row(children: [
                      Expanded(child: Text(items[i].addedBy, style: const TextStyle(color: AppColors.textMuted, fontSize: 11))),
                      if (items[i].dateCreated != null)
                        Text(formatJalaliDateTime(items[i].dateCreated), style: const TextStyle(color: AppColors.textMuted, fontSize: 11)),
                    ]),
                  ],
                ]),
        ),
      ]),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order});
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final cur = order.summary.currency;
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('اقلام سفارش (${toPersianDigits(order.items.length)})', style: _title),
        const SizedBox(height: 8),
        if (order.items.isEmpty) const EmptyHint('قلمی برای این سفارش ثبت نشده است.'),
        for (var i = 0; i < order.items.length; i++) ...[
          if (i > 0) const Divider(color: AppColors.goldBorder, height: 20),
          _ItemRow(item: order.items[i], currency: cur),
        ],
      ]),
    );
  }
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.currency});
  final OrderItem item;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final meta = <String>[
      'تعداد: ${toPersianDigits(item.quantity)}',
      if (item.sku.isNotEmpty) 'کد: ${toPersianDigits(item.sku)}',
      if (item.variationId > 0) 'تنوع: ${toPersianDigits(item.variationId)}',
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(item.name.isEmpty ? 'محصول حذف‌شده' : item.name, style: const TextStyle(fontWeight: FontWeight.w700, height: 1.5)),
      const SizedBox(height: 4),
      Text(meta.join('  |  '), style: const TextStyle(color: AppColors.textMuted, fontSize: 12)),
      const SizedBox(height: 6),
      _row('مبلغ', formatMoney(item.subtotal, currency)),
      if (item.hasDiscount) _row('تخفیف', '− ${formatMoney(item.discount, currency)}', color: AppColors.turquoise),
      _row('مبلغ نهایی', formatMoney(item.total, currency), bold: true, color: AppColors.goldLight),
    ]);
  }
}

class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.order});
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final t = order.totals;
    final cur = order.summary.currency;
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('جمع مبالغ', style: _title),
        const SizedBox(height: 8),
        _row('جمع اقلام', formatMoney(t.subtotal, cur)),
        if (!OrderTotals.isZero(t.discount)) _row('تخفیف', '− ${formatMoney(t.discount, cur)}', color: AppColors.turquoise),
        if (!OrderTotals.isZero(t.shipping)) _row('هزینه ارسال', formatMoney(t.shipping, cur)),
        if (!OrderTotals.isZero(t.tax)) _row('مالیات', formatMoney(t.tax, cur)),
        const Divider(color: AppColors.goldBorder, height: 20),
        _row('مبلغ کل', formatMoney(t.total, cur), bold: true, color: AppColors.goldLight),
        if (!OrderTotals.isZero(t.refunded)) _row('مسترد‌شده', formatMoney(t.refunded, cur), color: AppColors.danger),
      ]),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({required this.order});
  final OrderDetail order;

  @override
  Widget build(BuildContext context) {
    final name = order.summary.customerName;
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('اطلاعات مشتری', style: _title),
        const SizedBox(height: 8),
        _row('نام', name.isEmpty ? '-' : name),
        if (order.contactVisible) ...[
          _row('تلفن', order.customerPhone.isEmpty ? '-' : toPersianDigits(order.customerPhone)),
          _row('ایمیل', order.customerEmail.isEmpty ? '-' : order.customerEmail),
        ] else
          const Padding(
            padding: EdgeInsets.only(top: 4),
            child: EmptyHint('دسترسی شما اجازه‌ی نمایش تلفن و ایمیل مشتری را نمی‌دهد.'),
          ),
      ]),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.title, required this.address, required this.showPhone});
  final String title;
  final OrderAddress address;
  final bool showPhone;

  @override
  Widget build(BuildContext context) {
    return GoldCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: _title),
        const SizedBox(height: 8),
        if (address.isEmpty)
          const EmptyHint('آدرسی ثبت نشده است (مثلاً سفارش دانلودی یا تحویل حضوری).')
        else ...[
          if (address.fullName.isNotEmpty) Text(address.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (address.company.isNotEmpty) Text(address.company, style: _muted),
          const SizedBox(height: 4),
          for (final line in address.lines) Text(toPersianDigits(line), style: const TextStyle(height: 1.7)),
          if (address.postcode.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('کد پستی: ${toPersianDigits(address.postcode)}', style: _muted),
          ],
          if (showPhone && address.phone.isNotEmpty) Text('تلفن: ${toPersianDigits(address.phone)}', style: _muted),
        ],
      ]),
    );
  }
}


Future<void> _shareOrderInvoice(BuildContext context, OrderDetail order) async {
  try {
  final s = order.summary;
  final font = await PdfGoogleFonts.notoNaskhArabicRegular();
  final document = pw.Document();
  final currency = s.currency;

  pw.Widget detailRow(String label, String value, {bool emphasize = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 4),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Text(value, textAlign: pw.TextAlign.left,
              style: pw.TextStyle(fontSize: 10, fontWeight: emphasize ? pw.FontWeight.bold : pw.FontWeight.normal)),
          ),
          pw.SizedBox(width: 12),
          pw.Text(label, textAlign: pw.TextAlign.right,
            style: pw.TextStyle(fontSize: 10, fontWeight: emphasize ? pw.FontWeight.bold : pw.FontWeight.normal)),
        ],
      ),
    );
  }

  document.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    theme: pw.ThemeData.withFont(base: font, bold: font),
    margin: const pw.EdgeInsets.all(34),
    build: (context) => [
      pw.Directionality(
        textDirection: pw.TextDirection.rtl,
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.stretch,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.all(16),
              decoration: pw.BoxDecoration(
                color: PdfColor.fromInt(0xFF171B1B),
                borderRadius: pw.BorderRadius.circular(10),
              ),
              child: pw.Column(children: [
                pw.Text('VIP HOMEE', style: const pw.TextStyle(color: PdfColors.amber300, fontSize: 18, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 5),
                pw.Text('فاکتور فروش', style: const pw.TextStyle(color: PdfColors.white, fontSize: 15)),
                pw.SizedBox(height: 5),
                pw.Text('شماره سفارش: ${toPersianDigits(s.number)}', style: const pw.TextStyle(color: PdfColors.white, fontSize: 10)),
              ]),
            ),
            pw.SizedBox(height: 16),
            detailRow('تاریخ ثبت', formatJalaliDateTime(s.dateCreated)),
            detailRow('وضعیت سفارش', orderStatusLabel(s.status, s.statusLabel)),
            detailRow('نام مشتری', s.customerName.isEmpty ? '-' : s.customerName),
            if (order.contactVisible && order.customerPhone.isNotEmpty)
              detailRow('شماره تماس', toPersianDigits(order.customerPhone)),
            pw.Divider(color: PdfColors.grey400),
            pw.Text('اقلام سفارش', style: const pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 8),
            for (var i = 0; i < order.items.length; i++) ...[
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(vertical: 7),
                decoration: const pw.BoxDecoration(
                  border: pw.Border(bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
                ),
                child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                  pw.Text(order.items[i].name, style: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
                  pw.SizedBox(height: 3),
                  detailRow('تعداد: ${toPersianDigits(order.items[i].quantity)}',
                    formatMoney(order.items[i].total, currency)),
                ]),
              ),
            ],
            pw.SizedBox(height: 12),
            detailRow('جمع اقلام', formatMoney(order.totals.subtotal, currency)),
            if (!OrderTotals.isZero(order.totals.discount))
              detailRow('تخفیف', '− ${formatMoney(order.totals.discount, currency)}'),
            if (!OrderTotals.isZero(order.totals.shipping))
              detailRow('هزینه ارسال', formatMoney(order.totals.shipping, currency)),
            if (!OrderTotals.isZero(order.totals.tax))
              detailRow('مالیات', formatMoney(order.totals.tax, currency)),
            pw.Divider(color: PdfColors.grey500),
            detailRow('مبلغ نهایی', formatMoney(order.totals.total, currency), emphasize: true),
            detailRow('روش پرداخت', s.paymentMethodTitle.isEmpty ? order.paymentMethod : s.paymentMethodTitle),
            detailRow('وضعیت پرداخت', order.isPaid ? 'پرداخت‌شده' : 'پرداخت‌نشده'),
            if (order.shipping.lines.isNotEmpty) ...[
              pw.SizedBox(height: 10),
              pw.Text('نشانی ارسال', style: const pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
              pw.Text(order.shipping.lines.join('، '), style: const pw.TextStyle(fontSize: 9)),
            ],
            pw.SizedBox(height: 18),
            pw.Center(child: pw.Text('viphomee.ir', style: const pw.TextStyle(fontSize: 10))),
          ],
        ),
      ),
    ],
  ));

  await Printing.sharePdf(
    bytes: await document.save(),
    filename: 'VIP-HOMEE-invoice-${s.number}.pdf',
  );
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('ساخت یا اشتراک‌گذاری فاکتور انجام نشد. اتصال اینترنت را بررسی کنید.')),
      );
    }
  }
}
