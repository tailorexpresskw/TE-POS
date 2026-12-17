part of 'app.dart';

class _InvoiceSignatureDialog extends StatefulWidget {
  const _InvoiceSignatureDialog({required this.order});

  final Json order;

  @override
  State<_InvoiceSignatureDialog> createState() =>
      _InvoiceSignatureDialogState();
}

class _InvoiceSignatureDialogState extends State<_InvoiceSignatureDialog> {
  final _strokes = <List<List<int>>>[];
  int? _pointer;
  int _points = 0;
  bool _saving = false;
  String? _error;

  bool get _canSave => _strokes.any((stroke) => stroke.length > 1);

  void _record(Offset location, Size size, {bool start = false}) {
    if (_points >= 2400 || (start && _strokes.length >= 128)) {
      setState(() => _error = 'Signature is too long. Clear and sign again.');
      return;
    }
    final x = (location.dx / size.width * 1000).round().clamp(0, 1000);
    final y = (location.dy / size.height * 400).round().clamp(0, 400);
    if (!start) {
      final previous = _strokes.last.last;
      if ((previous[0] - x).abs() + (previous[1] - y).abs() < 3) return;
    }
    setState(() {
      if (start) _strokes.add([]);
      _strokes.last.add([x, y]);
      _points++;
    });
  }

  Future<void> _save() async {
    if (!_canSave || _pointer != null || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final signature = Json.from(
        await Api.post('orders/${widget.order['id']}', {
          'action': 'sign',
          'version': widget.order['version'],
          'strokes': _strokes,
        }),
      );
      if (mounted) Navigator.pop(context, signature);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Dialog(
      child: SizedBox(
        width: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            modalHeader(
              'Sign invoice ${widget.order['bill']}',
              context,
              close: !_saving,
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${money(widget.order['total'])} KWD',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const Text(
                      'I acknowledge this invoice and approve any measurements shown.',
                    ),
                    const Text(
                      'أقرّ بهذه الفاتورة وأوافق على القياسات الواردة فيها.',
                      textDirection: TextDirection.rtl,
                    ),
                    const SizedBox(height: 12),
                    AspectRatio(
                      aspectRatio: 2.5,
                      child: LayoutBuilder(
                        builder: (context, constraints) {
                          final size = constraints.biggest;
                          return Semantics(
                            label: 'Customer signature pad',
                            child: Listener(
                              key: const ValueKey('customer-signature-pad'),
                              behavior: HitTestBehavior.opaque,
                              onPointerDown: (event) {
                                if (_pointer != null ||
                                    _saving ||
                                    _strokes.length >= 128 ||
                                    _points >= 2400) {
                                  return;
                                }
                                _pointer = event.pointer;
                                _record(event.localPosition, size, start: true);
                              },
                              onPointerMove: (event) {
                                if (_pointer == event.pointer) {
                                  _record(event.localPosition, size);
                                }
                              },
                              onPointerUp: (event) {
                                if (_pointer == event.pointer) {
                                  setState(() => _pointer = null);
                                }
                              },
                              onPointerCancel: (event) {
                                if (_pointer == event.pointer) {
                                  setState(() => _pointer = null);
                                }
                              },
                              child: RawGestureDetector(
                                gestures: {
                                  EagerGestureRecognizer:
                                      GestureRecognizerFactoryWithHandlers<
                                        EagerGestureRecognizer
                                      >(EagerGestureRecognizer.new, (_) {}),
                                },
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    border: Border.all(color: muted),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: ClipRect(
                                    child: CustomPaint(
                                      painter: _SignatureInk(_strokes),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text(
                          _error!,
                          style: const TextStyle(color: Colors.red),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: _saving ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                  TextButton.icon(
                    onPressed: _saving || _pointer != null || _strokes.isEmpty
                        ? null
                        : () => setState(() {
                            _strokes.clear();
                            _points = 0;
                            _error = null;
                          }),
                    icon: const Icon(Icons.backspace_outlined, size: 17),
                    label: const Text('Clear'),
                  ),
                  FilledButton.icon(
                    key: const ValueKey('save-customer-signature'),
                    onPressed: _canSave && _pointer == null && !_saving
                        ? _save
                        : null,
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(_saving ? 'Saving…' : 'Save signature'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SignatureInk extends CustomPainter {
  const _SignatureInk(this.strokes);

  final List<List<List<int>>> strokes;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    canvas.save();
    canvas.scale(size.width / 1000, size.height / 400);
    for (final stroke in strokes) {
      final first = stroke.first;
      final path = Path()..moveTo(first[0].toDouble(), first[1].toDouble());
      if (stroke.length == 1) {
        path.lineTo(first[0].toDouble() + 0.1, first[1].toDouble());
      }
      for (final point in stroke.skip(1)) {
        path.lineTo(point[0].toDouble(), point[1].toDouble());
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SignatureInk oldDelegate) => true;
}
