part of 'app.dart';

extension HomeServiceFee on AppState {
  bool isHomeServiceItem(Json item) =>
      ['1358', '01505', '10333'].contains(item['id']);

  Future<void> editHomeServiceFee() async {
    if (branch == null || homeServiceFeeOpen) return;
    homeServiceFeeOpen = true;
    final branchId = branch!['id'];
    try {
      final prices = Json.from(
        await Api.get(
          'home-service-prices?branch=${Uri.encodeQueryComponent(branchId)}',
        ),
      );
      if (!mounted || !authenticated || branch?['id'] != branchId) return;
      final areas = AppState.maps(prices['areas']);
      if (areas.isEmpty) {
        throw Exception('Booking has no active Home Service areas.');
      }
      String label(Json area) => '${area['name']} - ${money(area['fee'])} KWD';
      final selected =
          areas
              .where((area) => area['name'] == draftHomeService?['areaName'])
              .firstOrNull ??
          areas.first;
      final result = await form(
        'Home Service fee',
        [
          Field(
            'area',
            'Home Service area',
            options: areas.map(label).toList(),
            initial: label(selected),
          ),
        ],
        help:
            'Select the customer area. The fee comes from Home Service booking and is checked again when the invoice is saved.',
        submit: 'Add fee to invoice',
      );
      if (result == null ||
          !mounted ||
          !authenticated ||
          branch?['id'] != branchId) {
        return;
      }
      final area = areas.firstWhere((area) => label(area) == result['area']);
      update(
        () => draftHomeService = {'areaName': area['name'], 'fee': area['fee']},
      );
    } catch (error) {
      if (!handleShiftError(error) &&
          !(error is ApiException && error.code == 'STALE_SESSION')) {
        notice(error, error: true);
      }
    } finally {
      homeServiceFeeOpen = false;
    }
  }
}
