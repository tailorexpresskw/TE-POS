part of 'app.dart';

extension FormDatePicker on AppState {
  Future<void> chooseFormDate(
    BuildContext context,
    TextEditingController controller,
  ) async {
    final initial =
        DateTime.tryParse(controller.text) ?? DateTime.parse(today());
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(min(2000, initial.year)),
      lastDate: DateTime(initial.year > 2100 ? initial.year : 2100, 12, 31),
    );
    if (picked != null && context.mounted) {
      controller.text = picked.toIso8601String().substring(0, 10);
    }
  }
}

// Keeps search text in sync with screen filters, including category resets.
class SearchInput extends StatefulWidget {
  final String value;
  final String? hint, label;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  const SearchInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.hint,
    this.label,
    this.onSubmitted,
  });

  @override
  State<SearchInput> createState() => _SearchInputState();
}

class _SearchInputState extends State<SearchInput> {
  late final controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(SearchInput oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (controller.text != widget.value) {
      controller.value = TextEditingValue(
        text: widget.value,
        selection: TextSelection.collapsed(offset: widget.value.length),
      );
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: widget.hint,
      labelText: widget.label,
      prefixIcon: const Icon(Icons.search, size: 18),
      suffixIcon: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              icon: const Icon(Icons.clear, size: 18),
              onPressed: () {
                setState(controller.clear);
                widget.onChanged('');
                widget.onSubmitted?.call('');
              },
            ),
          if (widget.onSubmitted != null)
            IconButton(
              tooltip: 'Search',
              onPressed: () => widget.onSubmitted!(controller.text),
              icon: const Icon(Icons.arrow_forward, size: 18),
            ),
        ],
      ),
    ),
    onChanged: (value) {
      setState(() {});
      widget.onChanged(value);
    },
    onSubmitted: widget.onSubmitted,
  );
}
