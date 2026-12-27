import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'services/database_service.dart';
import 'services/nfc_service.dart';
import 'services/nfc_intent_service.dart';
import 'services/silent_executor.dart';
import 'services/pc_connection_service.dart';
import 'services/device_requests.dart';
import 'services/orbtr_service.dart';
import 'services/phone_alerts_service.dart';
import 'services/clipboard_share_service.dart';
import 'ui/theme/app_theme.dart';
import 'ui/screens/home_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await DatabaseService().database;
  await SilentExecutor().init();
  unawaited(DatabaseService().syncClipboardTriggers());

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: AppColors.background,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  // Start listening for NFC intents immediately (silent execution)
  // Start NFC listener - silent execution on tag tap
  // ORBTR: find and stay linked to paired computers.
  unawaited(OrbtrService().start());
  // Calls and chosen notifications on the computer, when turned on.
  unawaited(PhoneAlertsService().start());
  // Shared clipboard with paired devices, when turned on.
  unawaited(ClipboardShareService().start());
  DeviceRequests.instance.init();

  NfcIntentService().startListening(
    onTagDetected: (uid, ndefText) {
      debugPrint('NFCC MAIN: Tag detected! UID=$uid NDEF=$ndefText');
      SilentExecutor().onTagDetected(uid, ndefText);
    },
  );

  // Auto-reconnect to the last paired PC so users don't re-pair every
  // app launch. Runs in the background; failures drop into the normal
  // reconnect loop (UDP rediscovery on every 3rd attempt) so it comes
  // up as soon as the PC is on the LAN.
  unawaited(PcConnectionService().restoreStoredPairing());

  runApp(const NfccApp());
}

class NfccApp extends StatelessWidget {
  const NfccApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        Provider<DatabaseService>(create: (_) => DatabaseService()),
        Provider<NfcService>(create: (_) => NfcService()),
        Provider<SilentExecutor>(create: (_) => SilentExecutor()),
        ChangeNotifierProvider<OrbtrService>.value(value: OrbtrService()),
        ChangeNotifierProvider<PcConnectionService>(
            create: (_) => PcConnectionService()),
      ],
      child: MaterialApp(
        title: 'ORBTR',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.0)),
          child: child!,
        ),
        home: const PermissionWrapper(),
      ),
    );
  }
}

class PermissionWrapper extends StatefulWidget {
  const PermissionWrapper({super.key});

  @override
  State<PermissionWrapper> createState() => _PermissionWrapperState();
}

class _PermissionWrapperState extends State<PermissionWrapper> {
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _requestPermissions();
  }

  Future<void> _requestPermissions() async {
    await [
      Permission.location,
      Permission.bluetooth,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
      Permission.camera,
      Permission.notification,
    ].request();
    if (mounted) setState(() => _ready = true);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return const Scaffold(
        backgroundColor: AppColors.background,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('ORBTR',
                  style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w800)),
              SizedBox(height: 8),
              Text('Tags and devices',
                  style: TextStyle(color: AppColors.textSecondary)),
              SizedBox(height: 32),
              CircularProgressIndicator(color: AppColors.accentBlue),
            ],
          ),
        ),
      );
    }
    return const HomeScreen();
  }
}
