part of 'trainer_devices.dart';

/// Eigene Sensoren von [TrainerDevices] (Auftrag vom 23.12.2026): Wattmesser und Trittfrequenzsensor. Ihre Werte gehen
/// denen des Trainers vor, solange sie frisch sind; der Trainer regelt ERG weiter nach seiner eigenen Messung.
extension _Sensors on TrainerDevices {
  _Slot _slotFor(FoundTrainerDevice device, PairedTrainerDevice paired) => switch (device.role!) {
    TrainerDeviceRole.trainer => _trainer,
    TrainerDeviceRole.controller => _controllerSlotFor(paired),
    TrainerDeviceRole.powerMeter => _powerMeter,
    TrainerDeviceRole.cadenceSensor => _cadenceSensor,
  };

  Future<void> _startSensor(_Slot slot, TrainerLink link) async {
    // Manche Wattmesser melden die Trittfrequenz nur über den zweiten Dienst; jeder Dienst zählt für sich.
    if (slot.role == TrainerDeviceRole.powerMeter) {
      final crank = CrankCadence();
      final data = await link.subscribe(CyclingPower.service, CyclingPower.measurement);
      slot.subscriptions.add(
        data.listen((bytes) {
          final measured = CyclingPowerMeasurement.parse(bytes);
          if (measured == null) return;
          slot.power = measured.power;
          if (measured.crank case final count?) slot.cadence = crank.update(count, _clock());
          _sensorTouched(slot);
        }, onError: (_) {}),
      );
      if (!link.hasService(CyclingCadence.service)) return;
    }
    final crank = CrankCadence();
    final data = await link.subscribe(CyclingCadence.service, CyclingCadence.measurement);
    slot.subscriptions.add(
      data.listen((bytes) {
        final count = parseCadenceSensor(bytes);
        if (count == null) return;
        slot.cadence = crank.update(count, _clock());
        // Beim Wattmesser zählt für die Frische allein die Leistung.
        if (slot.role == TrainerDeviceRole.cadenceSensor) _sensorTouched(slot);
      }, onError: (_) {}),
    );
  }

  void _sensorTouched(_Slot slot) {
    slot.readingAt = _clock();
    _notifyReading();
  }

  bool _sensorFresh(_Slot slot) {
    final at = slot.readingAt;
    return slot.state == TrainerLinkState.connected &&
        at != null &&
        _clock().difference(at) <= TrainerDevices.staleAfter;
  }

  SensorStatus? _sensorStatus(_Slot slot) {
    final paired = _paired(slot);
    if (paired == null) return null;
    final fresh = _sensorFresh(slot);
    return (
      role: slot.role,
      paired: paired,
      state: slot.state,
      power: fresh ? slot.power : null,
      cadence: fresh ? slot.cadence : null,
    );
  }
}
