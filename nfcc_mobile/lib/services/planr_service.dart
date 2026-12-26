import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Tells PLANR when a linked tag is tapped. PLANR owns every "when / then"
/// rule; NFCC only reports the tap. See PlanrBridge.kt for the contract.
class PlanrService {
  const PlanrService();

  static const _channel = MethodChannel('com.nfccontrol/planr');

  Future<bool> installed() async {
    try {
      return await _channel.invokeMethod<bool>('installed') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Returns true when the tap was handed to PLANR.
  Future<bool> tagTapped(String uid, {String? name}) async {
    try {
      return await _channel.invokeMethod<bool>(
              'tagTapped', {'uid': uid, 'name': name}) ??
          false;
    } catch (e) {
      debugPrint('NFCC: PLANR tagTapped error: $e');
      return false;
    }
  }

  Future<bool> open() async {
    try {
      return await _channel.invokeMethod<bool>('open') ?? false;
    } catch (_) {
      return false;
    }
  }
}
