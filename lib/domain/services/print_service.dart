import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import 'sales_query_service.dart';
import 'settings_service.dart';

class PrintService {
  PrintService(this._settings);

  final SettingsService _settings;

  /// Builds an A4 Sales Invoice PDF matching exact saved database totals.
  Future<Uint8List> buildA4InvoicePdf(SaleDetail sale) async {
    final doc = pw.Document();
    final cfg = _settings.getAll();
    final bizName = cfg['business_name'] ?? 'Business';
    final bizAddress = cfg['business_address'] ?? '';
    final bizPhone = cfg['business_phone'] ?? '';
    final symbol = cfg['currency_symbol'] ?? 'Rs.';
    final footer = cfg['receipt_footer'] ?? 'Thank you for your business!';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      bizName,
                      style: pw.TextStyle(
                        fontSize: 20,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    if (bizAddress.isNotEmpty) pw.Text(bizAddress),
                    if (bizPhone.isNotEmpty) pw.Text('Tel: $bizPhone'),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'SALES INVOICE',
                      style: pw.TextStyle(
                        fontSize: 16,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                    pw.Text('Invoice #: ${sale.invoiceNumber}'),
                    pw.Text('Date: ${sale.saleDate.substring(0, 10)}'),
                    pw.Text('Status: ${sale.paymentStatus.toUpperCase()}'),
                  ],
                ),
              ],
            ),
            pw.SizedBox(height: 16),
            pw.Divider(),
            pw.SizedBox(height: 8),
            pw.Text(
              'Bill To: ${sale.customerName}${sale.customerPhone != null ? ' (${sale.customerPhone})' : ''}',
              style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
            ),
            pw.SizedBox(height: 14),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold),
              headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
              cellAlignment: pw.Alignment.centerLeft,
              headers: ['Item', 'SKU', 'Qty', 'Unit Price', 'Discount', 'Total'],
              data: sale.items
                  .map(
                    (i) => [
                      i.productName,
                      i.sku,
                      i.quantity.toString(),
                      i.unitPrice.format(symbol: symbol),
                      i.discount.format(symbol: symbol),
                      i.lineTotal.format(symbol: symbol),
                    ],
                  )
                  .toList(),
            ),
            pw.SizedBox(height: 18),
            pw.Align(
              alignment: pw.Alignment.centerRight,
              child: pw.SizedBox(
                width: 220,
                child: pw.Column(
                  children: [
                    _totalRow('Subtotal', sale.subtotal.format(symbol: symbol)),
                    _totalRow(
                      'Discounts',
                      (sale.itemDiscount + sale.invoiceDiscount).format(symbol: symbol),
                    ),
                    _totalRow('Tax', sale.tax.format(symbol: symbol)),
                    pw.Divider(),
                    _totalRow(
                      'Grand Total',
                      sale.grandTotal.format(symbol: symbol),
                      bold: true,
                    ),
                    _totalRow('Paid', sale.paid.format(symbol: symbol)),
                    _totalRow('Balance Due', sale.due.format(symbol: symbol), bold: true),
                  ],
                ),
              ),
            ),
            pw.Spacer(),
            pw.Divider(),
            pw.Center(child: pw.Text(footer)),
          ],
        ),
      ),
    );
    return doc.save();
  }

  /// Builds an 80mm Thermal Receipt PDF.
  Future<Uint8List> buildThermalReceiptPdf(SaleDetail sale) async {
    final doc = pw.Document();
    final cfg = _settings.getAll();
    final bizName = cfg['business_name'] ?? 'Business';
    final bizPhone = cfg['business_phone'] ?? '';
    final symbol = cfg['currency_symbol'] ?? 'Rs.';
    final footer = cfg['receipt_footer'] ?? 'Thank you!';

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.roll80,
        margin: const pw.EdgeInsets.all(8),
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Center(
              child: pw.Text(
                bizName,
                style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
              ),
            ),
            if (bizPhone.isNotEmpty)
              pw.Center(child: pw.Text(bizPhone, style: const pw.TextStyle(fontSize: 9))),
            pw.Divider(),
            pw.Text('Inv: ${sale.invoiceNumber}', style: const pw.TextStyle(fontSize: 9)),
            pw.Text('Customer: ${sale.customerName}', style: const pw.TextStyle(fontSize: 9)),
            pw.Text('Date: ${sale.saleDate.substring(0, 16)}', style: const pw.TextStyle(fontSize: 9)),
            pw.Divider(),
            ...sale.items.map(
              (i) => pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Text(
                      '${i.productName} x${i.quantity}',
                      style: const pw.TextStyle(fontSize: 9),
                    ),
                  ),
                  pw.Text(
                    i.lineTotal.format(symbol: symbol),
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ),
            pw.Divider(),
            _totalRow('Total', sale.grandTotal.format(symbol: symbol), bold: true, fontSize: 10),
            _totalRow('Paid', sale.paid.format(symbol: symbol), fontSize: 9),
            _totalRow('Due', sale.due.format(symbol: symbol), fontSize: 9),
            pw.SizedBox(height: 8),
            pw.Center(child: pw.Text(footer, style: const pw.TextStyle(fontSize: 9))),
          ],
        ),
      ),
    );
    return doc.save();
  }

  Future<void> printPdf(Uint8List bytes, String jobName) async {
    await Printing.layoutPdf(onLayout: (_) async => bytes, name: jobName);
  }

  pw.Widget _totalRow(String label, String value, {bool bold = false, double fontSize = 11}) {
    final style = pw.TextStyle(
      fontSize: fontSize,
      fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
    );
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [pw.Text(label, style: style), pw.Text(value, style: style)],
      ),
    );
  }
}

final printServiceProvider = Provider<PrintService>((ref) {
  return PrintService(ref.watch(settingsServiceProvider));
});
