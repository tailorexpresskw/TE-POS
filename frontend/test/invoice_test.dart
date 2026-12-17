import 'package:flutter_test/flutter_test.dart';
import 'package:tailor_express_pos/invoice.dart';

void main() {
  test('receipt paper, separate mobile layout, notes and HTML escaping', () {
    final order = {
      'bill': 'ZC-TEST',
      'customer_name': 'A <B>',
      'phone': '55551234',
      'cashier': 'Reception',
      'created_at': '2026-11-04T12:00:00Z',
      'kind': 'sale',
      'status': 'Ongoing',
      'total': 4000,
      'subtotal': 4000,
      'paid': 1000,
      'discount': 0,
      'extra': 0,
      'tailor_name': 'Private Tailor',
      'lines': [
        {
          'name': 'Hem <script>',
          'qty': 1,
          'price': 2000,
          'note': 'First skirt: 90 cm',
        },
        {'name': 'Hem', 'qty': 1, 'price': 2000, 'note': 'Second skirt: 95 cm'},
      ],
    };
    final receipt = invoiceHtml(order, 'Zahra');
    expect(receipt, contains('80mm 297mm'));
    expect(receipt, contains('72mm'));
    expect(receipt, contains('First skirt: 90 cm'));
    expect(receipt, contains('Second skirt: 95 cm'));
    expect(receipt, contains('A &lt;B&gt;'));
    expect(receipt, contains('Hem &lt;script&gt;'));
    expect(receipt, isNot(contains('Hem <script>')));
    final mobile = invoiceHtml(order, 'Zahra', mobile: true);
    expect(mobile, contains('108mm 180mm'));
    expect(mobile, contains('Save WhatsApp PDF'));
    expect(mobile, isNot(contains('Private Tailor')));
    expect(mobile, contains('3.000'));
  });

  test('dishdasha measurements print on the receipt and work slip', () {
    const notes =
        'Front length: 56.5"\nWaist: 29.5"\nWaist halfway: 14.5"\n'
        'Cuff width: 7.5"\nPen pocket: No';
    final order = {
      'bill': 'AV-TEST',
      'kind': 'sale',
      'status': 'Ongoing',
      'total': 20000,
      'subtotal': 20000,
      'paid': 20000,
      'lines': [
        {
          'name': 'Dishdasha Tailoring Express',
          'qty': 2,
          'price': 10000,
          'note': notes,
        },
      ],
    };
    final receipt = invoiceHtml(order, 'Aventura');
    final slips = workSlipsHtml(order, [
      {
        'name': 'Dishdasha Tailoring Express',
        'quantity': 2,
        'status': 'Pending',
        'note': notes,
      },
    ], 'Aventura');

    const printed =
        'Front length: 56.5&quot;\nWaist: 29.5&quot;\nWaist halfway: 14.5&quot;\n'
        'Cuff width: 7.5&quot;\nPen pocket: No';
    expect(receipt, contains(printed));
    expect(slips, contains(printed));
    expect(receipt, contains('20.000'));
    expect(receipt, isNot(contains('Customer signature')));
    final signature = invoiceHtml(order, 'Aventura', signature: true);
    expect(
      signature,
      contains('I approve the measurements shown on this invoice.'),
    );
    expect(signature, contains('توقيع العميل'));
    final signed = {
      'strokes': [
        [
          [100, 100],
          [200, 150],
          [300, 100],
        ],
      ],
      'signedAt': '2026-11-15T10:30:00Z',
    };
    for (final mobile in [false, true]) {
      final print = invoiceHtml(
        order,
        'Aventura',
        customerSignature: signed,
        mobile: mobile,
      );
      expect(print, contains('100,100 200,150 300,100'));
      expect(print, contains('توقيع العميل'));
      expect(print, contains('2026-11-15 13:30'));
    }
  });
}
