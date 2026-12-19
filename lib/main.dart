import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'data/chat_store.dart';
import 'nearby/ble_radio.dart';
import 'nearby/nearby_service.dart';
import 'pages/chatlist.dart';
import 'pages/signin.dart';
import 'widgets/widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  final store = ChatStore(prefs);
  final hasRadio =
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  runApp(
    MyApp(
      store: store,
      nearby: NearbyService(store, hasRadio ? BleRadio() : null),
    ),
  );
}

class MyApp extends StatelessWidget {
  const MyApp({super.key, required this.store, required this.nearby});

  final ChatStore store;
  final NearbyService nearby;

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: store,
      child: NearbyScope(
        service: nearby,
        child: MaterialApp(
          title: 'Chattee',
          debugShowCheckedModeBanner: false,
          theme: chatteeTheme(),
          home: Builder(
            builder: (context) => StoreScope.of(context).me == null
                ? const SignIn()
                : const ChatList(),
          ),
        ),
      ),
    );
  }
}
