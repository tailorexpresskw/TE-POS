import 'api.dart';

String documentLabel(Json order) => switch (order['document_type']) {
  'refund' => 'Refund credit note',
  'cancellation' => 'Cancellation note',
  'charge' =>
    order['charge_kind'] == 'delivery'
        ? 'Delivery invoice'
        : 'Additional charge invoice',
  _ => order['kind'] == 'quotation' ? 'Quotation' : 'Customer invoice',
};

String documentLabelArabic(Json order) => switch (order['document_type']) {
  'refund' => 'إشعار دائن',
  'cancellation' => 'إشعار إلغاء',
  'charge' =>
    order['charge_kind'] == 'delivery' ? 'فاتورة توصيل' : 'فاتورة رسوم إضافية',
  _ => order['kind'] == 'quotation' ? 'عرض سعر' : 'فاتورة العميل',
};

const _invoiceTranslations = {
  'Ongoing': 'قيد العمل',
  'Prepared': 'جاهز',
  'Packed': 'تم التغليف',
  'Out for Delivery': 'خرج للتوصيل',
  'Delivered': 'تم التسليم',
  'Closed': 'مغلق',
  'Voided': 'ملغى',
  'Refunded': 'مسترد',
  'Pending': 'قيد الانتظار',
  'In Progress': 'قيد العمل',
  'On Hold': 'معلّق',
  'Awaiting Review': 'بانتظار المراجعة',
  'Completed': 'جاهز',
  'Held': 'معلّق',
  'Quotation': 'عرض سعر',
  'Cash': 'نقدًا',
  'K-NET': 'كي نت',
  'Visa / Mastercard': 'فيزا / ماستركارد',
  'Bank transfer': 'تحويل بنكي',
};

String _translated(dynamic value) {
  final original = value?.toString() ?? '';
  final arabic = _invoiceTranslations[original];
  return arabic == null ? original : '$original / $arabic';
}

String workSlipsHtml(Json order, List<Json> tasks, String branch) {
  final open = tasks
      .where((task) => !['Completed', 'Cancelled'].contains(task['status']))
      .toList();
  final rows = open.isNotEmpty
      ? open
      : tasks
            .where(
              (task) =>
                  task['status'] != 'Cancelled' && task['is_latest'] == true,
            )
            .toList();
  final groups = <String, List<Json>>{};
  for (final task in rows) {
    (groups[task['tailor_name'] ?? 'Unassigned'] ??= []).add(task);
  }
  final fontBase = Api.uri(
    'boot',
  ).resolve('/pos/assets/assets/fonts').toString();
  return '''<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Work slips ${_html(order['bill'])}</title>
<style id="paper">@page{size:80mm 297mm;margin:4mm}</style><style>
@font-face{font-family:Work;src:url('${_html(fontBase)}/Roboto-Regular.ttf')}@font-face{font-family:Arabic;src:url('${_html(fontBase)}/NotoSansArabic.ttf')}
*{box-sizing:border-box}body{margin:0;font:13px Work,Arabic,Arial,sans-serif;color:#111}.slip{width:72mm;padding:3mm 0;overflow-wrap:anywhere;break-after:page}.slip:last-child{break-after:auto}.service{border-top:1px dashed #333;margin-top:12px;padding-top:10px;break-inside:avoid}.note{white-space:pre-wrap}h1{font-size:18px}h2{font-size:15px}button{margin:10px;padding:12px}@media print{button{display:none}.slip{width:100%}}
</style></head><body><button onclick="prepare().then(()=>window.print())">Print tailor work slips</button>
${groups.entries.map((group) => '<section class="slip"><h1>Tailor Express</h1><div>${_html(branch)} · Tailor work slip</div><h2>${_html(order['bill'])}</h2><b>Tailor: ${_html(group.key)}</b><div>Customer: ${_html(order['customer_name'])}</div><div>Collection: ${_html(order['due_date'])}</div>${group.value.map((task) => '<div class="service"><b>${_html(task['quantity'])} × ${_html(task['name'])}</b><div>${_html(task['kind'] == 'backjob' ? 'Backjob' : 'Service')} · ${_html(task['status'])}</div><div class="note" dir="auto">${_html(task['note'])}</div>${(task['reason'] ?? '') == '' ? '' : '<div class="note">Instructions: ${_html(task['reason'])}</div>'}</div>').join()}<p>Submit finished work for reception check.</p></section>').join()}
<script>async function prepare(){await document.fonts.ready;const heights=[...document.querySelectorAll('.slip')].map(s=>s.getBoundingClientRect().height*25.4/96);document.querySelector('#paper').textContent='@page{size:80mm '+Math.ceil(Math.max(100,...heights)+8)+'mm;margin:4mm}';}prepare();</script></body></html>''';
}

String _html(dynamic value) => (value ?? '')
    .toString()
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

String _receiptMeasurements(Map orderLine) {
  final tailoring = orderLine['tailoring'] as Map?;
  final fields = orderLine['measurementFields'] as List?;
  if (tailoring == null || fields == null || fields.isEmpty) return '';
  final values = tailoring['measurements'] as Map? ?? {};
  final lines = <String>[
    for (final field in fields)
      if (values[field['id']] != null)
        '${_html(field['label'])} / ${_html(field['labelAr'])} · ${_html(values[field['id']])} in',
    if ((tailoring['sleeveStyle'] ?? '') != '')
      'Sleeve style / نوع الكم · ${_html(tailoring['sleeveStyle'])}',
    if ((tailoring['penPocket'] ?? '') != '')
      'Pen pocket / جيب القلم · ${tailoring['penPocket'] == 'yes' ? 'Yes / نعم' : 'No / لا'}',
    if (tailoring['customerAgreed'] == true) 'Customer approved / وافق العميل',
    if ((tailoring['instructions'] ?? '') != '')
      _html(tailoring['instructions']),
  ];
  return lines.isEmpty ? '' : '<span class="note">${lines.join('\n')}</span>';
}

List<List<List<int>>> invoiceSignatureStrokes(Json? signature) {
  final input = signature?['strokes'];
  if (input is! List) return [];
  final strokes = <List<List<int>>>[];
  for (final stroke in input) {
    if (stroke is! List || stroke.isEmpty) return [];
    final points = <List<int>>[];
    for (final point in stroke) {
      if (point is! List || point.length != 2) return [];
      final [x, y] = point;
      if (x is! int || y is! int || x < 0 || x > 1000 || y < 0 || y > 400) {
        return [];
      }
      points.add([x, y]);
    }
    strokes.add(points);
  }
  return strokes;
}

String _signatureSection(Json? signature, bool blank) {
  final strokes = invoiceSignatureStrokes(signature);
  if (strokes.isNotEmpty) {
    final drawing = strokes.map((stroke) {
      if (stroke.length == 1) {
        final [x, y] = stroke.first;
        return '<circle cx="$x" cy="$y" r="3" fill="#111" stroke="none"/>';
      }
      return '<polyline points="${stroke.map((p) => '${p[0]},${p[1]}').join(' ')}"/>';
    }).join();
    final date = _html(displayDate(signature!['signedAt']));
    return '<section class="signature"><b>Customer signature / توقيع العميل</b>'
        '<div>I acknowledge this invoice and approve any measurements shown.</div>'
        '<div lang="ar" dir="rtl">أقرّ بهذه الفاتورة وأوافق على القياسات الواردة فيها.</div>'
        '<svg class="signature-ink" viewBox="0 0 1000 400" role="img" aria-label="Customer signature" fill="none" stroke="#111" stroke-width="6" stroke-linecap="round" stroke-linejoin="round">$drawing</svg>'
        '<div>Signed / تم التوقيع · $date</div></section>';
  }
  return blank
      ? '<section class="signature"><b>Measurement approval / الموافقة على القياسات</b><div>I approve the measurements shown on this invoice.</div><div lang="ar" dir="rtl">أوافق على القياسات الواردة في هذه الفاتورة.</div><div class="signature-line"></div><div>Customer signature / توقيع العميل</div><div>Date / التاريخ __________________</div></section>'
      : '';
}

/// 80 mm paper with a 72 mm printable receipt, or a separate phone invoice.
String invoiceHtml(
  Json order,
  String branch, {
  List<Json> payments = const [],
  bool mobile = false,
  bool signature = false,
  Json? customerSignature,
  String? fontBase,
}) {
  final lines = (order['lines'] as List? ?? []).cast<Map>();
  final deliveryFee = (order['delivery_fee'] as num?)?.toInt() ?? 0;
  final homeServiceFee = invoiceHomeServiceFee(order);
  final homeService = order['home_service_details'] as Map? ?? {};
  final delivery = order['delivery_details'] is Map
      ? order['delivery_details'] as Map
      : <String, dynamic>{};
  final reversed = ['Voided', 'Refunded'].contains(order['status']);
  final credit = ['refund', 'cancellation'].contains(order['document_type']);
  final refunded = (order['refunded_total'] as num?) ?? 0;
  final due = reversed || credit
      ? 0
      : (order['total'] as num) - refunded - (order['paid'] as num);
  final fonts = fontBase == null
      ? ''
      : '''
@font-face{font-family:Receipt;src:url('${_html(fontBase)}/Roboto-Regular.ttf')}
@font-face{font-family:Receipt;src:url('${_html(fontBase)}/Roboto-Bold.ttf');font-weight:700}
@font-face{font-family:Arabic;src:url('${_html(fontBase)}/NotoSansArabic.ttf')}
''';
  String row(String label, dynamic value, {bool bold = false}) =>
      '<div class="row${bold ? ' strong' : ''}"><span>$label</span><span dir="auto">${_html(value)}</span></div>';
  final logo =
      '<svg width="56" height="56" viewBox="0 0 64 64" aria-hidden="true"><circle cx="32" cy="32" r="31" fill="currentColor"/><path d="M14 14C28 20 43 38 50 50C36 44 22 29 14 14ZM50 14C44 28 29 43 14 50C20 36 38 21 50 14Z" fill="white"/></svg>';
  return '''<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>${_html(order['bill'])}${mobile ? ' - WhatsApp invoice' : ''}</title>
<style id="paper">@page{size:${mobile ? '108mm 180mm' : '80mm 297mm'};margin:4mm}</style>
<style>$fonts
*{box-sizing:border-box}body{margin:0;background:${mobile ? '#edf4ef' : '#eee'};color:#111;font:12px Receipt,Arabic,Arial,sans-serif;line-height:1.45}
.toolbar{max-width:440px;margin:18px auto;padding:0 12px;font:14px Arial,sans-serif}.toolbar button{border:0;background:#16834b;color:white;padding:12px 18px;border-radius:6px;cursor:pointer}.toolbar p{color:#444;font-size:13px}
.invoice{width:${mobile ? '100mm' : '72mm'};max-width:100%;margin:0 auto;background:white;padding:${mobile ? '6mm' : '0'};overflow-wrap:anywhere}
header{text-align:center}h1{font-size:${mobile ? '21' : '15'}px;margin:3px 0}h2{font-size:${mobile ? '20' : '15'}px;margin:8px 0;text-align:center}.branch{font-size:13px}.subtitle{margin:4px 0}section{margin-top:12px}.rule{border-top:1px dashed #222;margin:9px 0}.row{display:flex;justify-content:space-between;gap:10px;margin:5px 0}.row>span:last-child{text-align:right;max-width:64%;white-space:pre-wrap}.strong{font-weight:700}.total{font-size:${mobile ? '21' : '14'}px;font-weight:700}
table{width:100%;border-collapse:collapse;table-layout:fixed}thead{border-top:1px dashed #222;border-bottom:1px dashed #222}th,td{padding:5px 1px;vertical-align:top;text-align:right;font-size:11px;font-weight:400}th:first-child,td:first-child{text-align:left;width:49%}th:nth-child(2){width:12%}th:nth-child(3){width:18%}th:nth-child(4){width:21%}tr{break-inside:avoid}.arabic{font-family:Arabic,Arial,sans-serif;direction:rtl;unicode-bidi:plaintext}.note{display:block;margin-top:3px;white-space:pre-wrap;font-size:10px}.payments td,.payments th{border:1px solid #222;text-align:left;width:auto;padding:4px}.payments td:last-child{text-align:right}.signature{border:1px solid #444;padding:9px;break-inside:avoid}.signature-ink{display:block;width:100%;max-width:68mm;margin:3px 0}.signature-line{height:21mm;border-bottom:1px solid #444;margin-bottom:3px}.footer{text-align:center;margin-top:16px}.muted{color:#555;font-size:10px}
${mobile ? '.invoice{border-radius:12px;font-size:14px}th,td{font-size:12px}header{color:#16834b;border-bottom:2px solid #16834b;padding-bottom:12px}.total{color:#16834b}.rule{border-color:#ccc}thead{background:#eff7f1;border:0}.note{color:#444;font-size:11px}td{padding-top:10px;padding-bottom:10px}h2{text-align:left;font-size:16px}' : ''}
@media screen{.invoice{box-shadow:0 2px 18px #0001;padding-top:${mobile ? '6mm' : '4mm'};padding-bottom:4mm}}
@media print{body{background:white}.toolbar{display:none}.invoice{margin:0;width:100%;border-radius:0;box-shadow:none;padding:${mobile ? '4mm' : '0'}}}
</style></head><body>
<div class="toolbar"><button onclick="printInvoice()">${mobile ? 'Save WhatsApp PDF' : 'Print invoice'}</button><p>${mobile ? 'Choose Save as PDF, then attach the saved invoice manually in WhatsApp.' : '80 mm receipt paper · 72 mm content · print at 100% scale with browser headers and footers off.'}</p></div>
<main class="invoice"><header>$logo<h1>Tailor Express</h1><div class="branch">${_html(branch)}</div><div class="subtitle">${_html(documentLabel(order))} / <span lang="ar" dir="rtl">${_html(documentLabelArabic(order))}</span></div></header>
<div class="rule"></div><h2>ORDER #${_html(order['bill'])}</h2>
${(order['parent_bill'] ?? '').toString().isEmpty ? '' : row('Main invoice / الفاتورة الرئيسية', order['parent_bill'], bold: true)}
${mobile ? '' : row('Created by / أنشأها', order['cashier'])}
${row('Date / التاريخ', displayDate(order['created_at']))}
${row('Customer / العميل', order['customer_name'], bold: true)}
${row('Customer No. / تلفون', order['phone'])}
${(order['address'] ?? '').toString().isEmpty ? '' : row('Address / العنوان', order['address'])}
${(order['due_date'] ?? '').toString().isEmpty ? '' : '<section>${row('Collection / الاستلام', order['due_date'], bold: true)}</section>'}
<section><table><thead><tr><th># Description<br><span class="arabic">الوصف</span></th><th>Qty<br>كمية</th><th>Price<br>سعر</th><th>Amount<br>إجمالي</th></tr></thead><tbody>
${lines.indexed.map((entry) {
    final (i, l) = entry;
    final measurements = _receiptMeasurements(l);
    final note = measurements.isNotEmpty || (l['note'] ?? '').toString().isEmpty ? measurements : '<span class="note" dir="auto">${_html(l['note'])}</span>';
    return '<tr><td>${i + 1}. ${_html(l['name'])}${(l['arabic'] ?? '').toString().isEmpty ? '' : '<div class="arabic">${_html(l['arabic'])}</div>'}$note</td><td>${_html(l['qty'])}</td><td>${money(l['price'])}</td><td>${money(l['amount'] ?? l['price'] * l['qty'])}</td></tr>';
  }).join()}
</tbody></table></section><div class="rule"></div>
${row('Gross / الإجمالي', money(order['subtotal'] ?? order['total']), bold: true)}
${row('Discount / الخصم', money(order['discount'] ?? 0))}
${((order['extra'] ?? 0) - deliveryFee - homeServiceFee) == 0 ? '' : row('Extra / إضافات', money((order['extra'] ?? 0) - deliveryFee - homeServiceFee))}
${homeService.isEmpty ? '' : row('Home Service fee / رسوم الخدمة المنزلية', '${money(homeServiceFee)} KWD - ${homeService['areaName'] ?? ''}')}
${delivery.isEmpty ? '' : row('Home delivery / توصيل للمنزل', '${money(deliveryFee)} KWD · ${delivery['areaName'] ?? ''}')}
${(delivery['dueDate'] ?? '') == '' ? '' : row('Delivery date / تاريخ التوصيل', delivery['dueDate'])}
${(delivery['note'] ?? '') == '' ? '' : row('Delivery instructions / تعليمات التوصيل', delivery['note'])}
<div class="total">${row('Net Amount / المبلغ الصافي', money(order['total']))}</div>
${refunded == 0 ? '' : row('Refunds / المبالغ المستردة', money(refunded))}
${refunded == 0 ? '' : row('Current amount / المبلغ الحالي', money((order['total'] as num) - refunded), bold: true)}
${credit ? row('Cash returned / النقد المسترد', money(order['cash_returned'] ?? 0)) : row('Paid / المدفوع', money(order['paid']))}
${row('Balance Due / المتبقي', money(due), bold: true)}
${payments.isEmpty ? '' : '<section><table class="payments"><thead><tr><th>Payment type / نوع الدفع</th><th>Amount / المبلغ</th></tr></thead><tbody>${payments.map((p) => '<tr><td>${_html(_translated(p['method']))}</td><td>${money(p['amount'])}</td></tr>').join()}</tbody></table></section>'}
<section>${row('Status / الحالة', _translated(order['status']))}${(order['job_status'] ?? '').toString().isEmpty ? '' : row('Work status / حالة العمل', _translated(order['job_status']))}${mobile || credit ? '' : row('Tailor / الخياط', order['tailor_name'] ?? 'Unassigned / غير معيّن')}</section>
${(order['reason'] ?? '').toString().isEmpty ? '' : '<section>${row('Reason / السبب', order['reason_code'])}<div class="note">${_html(order['reason'])}</div></section>'}
${!mobile && (order['notes'] ?? '').toString().isNotEmpty ? '<section><b>Order notes / ملاحظات الطلب</b><div class="note" dir="auto">${_html(order['notes'])}</div></section>' : ''}
${_signatureSection(customerSignature, signature)}
<footer class="footer">Thank you for choosing Tailor Express.<br><span class="arabic">شكراً لاختياركم تيلور إكسبرس</span></footer></main>
<script>
async function sizePaper(){await document.fonts.ready;const h=Math.ceil(document.querySelector('.invoice').getBoundingClientRect().height*25.4/96+10);document.querySelector('#paper').textContent='@page{size:${mobile ? '108' : '80'}mm '+Math.max(h,${mobile ? '140' : '100'})+'mm;margin:4mm}';}
async function printInvoice(){await sizePaper();window.print();}
sizePaper();
</script></body></html>''';
}
