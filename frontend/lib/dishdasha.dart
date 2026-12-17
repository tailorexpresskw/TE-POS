part of 'app.dart';

String _inchesInput(String? value) => (value ?? '')
    .trim()
    .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (match) {
      final digit = match[0]!.codeUnitAt(0);
      return (digit >= 0x6f0 ? digit - 0x6f0 : digit - 0x660).toString();
    })
    .replaceAll(RegExp('[٫,]'), '.');

class _TailoringMeasurements extends StatelessWidget {
  const _TailoringMeasurements({
    required this.dishdashaOptions,
    required this.fields,
    required this.existing,
    required this.details,
  });

  final bool dishdashaOptions;
  final List<Json> fields;
  final Json existing;
  final Json details;

  @override
  Widget build(BuildContext context) {
    final saved = existing['measurements'] as Map? ?? {};
    final measurements = details['measurements'] as Map<String, String>;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 20),
        Text(
          'Measurements (inches)',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return Wrap(
              spacing: 12,
              runSpacing: 10,
              children: [
                for (final field in fields)
                  SizedBox(
                    width: width >= 420 ? (width - 12) / 2 : width,
                    child: TextFormField(
                      initialValue: saved[field['id']]?.toString(),
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: field['label'],
                        helperText: field['labelAr'],
                        suffixText: 'in',
                      ),
                      validator: (value) {
                        final inches = _inchesInput(value);
                        if (inches.isEmpty) return null;
                        final valid = RegExp(
                          r'^(?:[0-9]{1,3}(?:\.[0-9]{1,4})?|\.[0-9]{1,4})$',
                        ).hasMatch(inches);
                        return valid && double.parse(inches) > 0
                            ? null
                            : 'Enter a positive value in inches';
                      },
                      onSaved: (value) {
                        final inches = _inchesInput(value);
                        if (inches.isNotEmpty) {
                          measurements[field['id']] = inches;
                        }
                      },
                    ),
                  ),
              ],
            );
          },
        ),
        if (dishdashaOptions) ...[
          const SizedBox(height: 16),
          TextFormField(
            initialValue: existing['sleeveStyle'],
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Sleeve style',
              hintText: 'Classic',
            ),
            onSaved: (value) => details['sleeveStyle'] = value?.trim() ?? '',
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            initialValue: (existing['penPocket'] as String?) ?? '',
            decoration: const InputDecoration(labelText: 'Pen pocket'),
            items: const [
              DropdownMenuItem(value: '', child: Text('Not specified')),
              DropdownMenuItem(value: 'yes', child: Text('Yes')),
              DropdownMenuItem(value: 'no', child: Text('No')),
            ],
            onChanged: (_) {},
            onSaved: (value) => details['penPocket'] = value ?? '',
          ),
        ],
        FormField<bool>(
          initialValue: existing['customerAgreed'] == true,
          onSaved: (value) => details['customerAgreed'] = value == true,
          builder: (field) => CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Customer agreed to the measurements'),
            value: field.value == true,
            onChanged: field.didChange,
          ),
        ),
      ],
    );
  }
}
