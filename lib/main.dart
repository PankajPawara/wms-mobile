import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants/app_colors.dart';
import 'core/constants/app_strings.dart';
import 'core/router/app_router.dart';
import 'core/providers/theme_provider.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'shared/utils/local_notification_helper.dart';
import 'features/attendance/services/attendance_reminder_service.dart';

void Function(String payload)? _onLocalNotificationTap;
String? _pendingLaunchPayload;

@pragma('vm:entry-point')
Future<void> _notificationTapBackground(NotificationResponse response) async {
  final route = await AttendanceReminderService.handleAlarmNotificationResponse(
    response,
    initializeInBackground: true,
  );
  if (route != null && route.startsWith('/')) {
    _pendingLaunchPayload = route;
  }
}

@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
  debugPrint("Handling a background message: ${message.messageId}");

  final notification = message.notification;
  final title = notification?.title ?? message.data['title'];
  final body = notification?.body ?? message.data['body'] ?? message.data['message'];

  if (notification == null && body != null && body.isNotEmpty) {
    final localNotifications = FlutterLocalNotificationsPlugin();
    const androidDetails = AndroidNotificationDetails(
      'inventory_updates_channel_v2',
      'Inventory Updates',
      channelDescription: 'Notifications for location data updates.',
      icon: '@mipmap/ic_launcher',
      importance: Importance.max,
      priority: Priority.max,
      playSound: true,
      enableVibration: true,
    );
    await localNotifications.show(
      message.hashCode,
      title ?? 'Location Data Updated',
      body,
      const NotificationDetails(android: androidDetails),
    );
  }
}

Future<void> _setupFirebase() async {
  await Firebase.initializeApp();
  
  await FirebaseMessaging.instance.requestPermission();
  FirebaseMessaging.onBackgroundMessage(_firebaseMessagingBackgroundHandler);

  const AndroidInitializationSettings initializationSettingsAndroid =
      AndroidInitializationSettings('@mipmap/ic_launcher');
  const DarwinInitializationSettings initializationSettingsIOS =
      DarwinInitializationSettings();
  const InitializationSettings initializationSettings = InitializationSettings(
    android: initializationSettingsAndroid,
    iOS: initializationSettingsIOS,
  );
  
  await flutterLocalNotificationsPlugin.initialize(
    initializationSettings,
    onDidReceiveNotificationResponse: (NotificationResponse response) async {
      final route = await AttendanceReminderService.handleAlarmNotificationResponse(response);
      if (route != null && route.startsWith('/')) {
        if (_onLocalNotificationTap != null) {
          _onLocalNotificationTap!(route);
        } else {
          _pendingLaunchPayload = route;
        }
      }
    },
    onDidReceiveBackgroundNotificationResponse: _notificationTapBackground,
  );

  final launchDetails = await flutterLocalNotificationsPlugin.getNotificationAppLaunchDetails();
  if (launchDetails?.didNotificationLaunchApp == true && launchDetails?.notificationResponse != null) {
    final route = await AttendanceReminderService.handleAlarmNotificationResponse(
      launchDetails!.notificationResponse!,
    );
    if (route != null && route.startsWith('/')) {
      _pendingLaunchPayload = route;
    }
  }

  await AttendanceReminderService.ensureAlarmChannel();

  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'inventory_updates_channel_v2', // id
    'Inventory Updates', // name
    description: 'Notifications for location data updates.', // description
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  await flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>()
      ?.createNotificationChannel(channel);

  await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
    alert: true,
    badge: true,
    sound: true,
  );

  FirebaseMessaging.onMessage.listen((RemoteMessage message) {
    RemoteNotification? notification = message.notification;
    AndroidNotification? android = message.notification?.android;

    final title = notification?.title ?? message.data['title'] ?? 'Inventory Update';
    final body = notification?.body ?? message.data['body'] ?? message.data['message'];

    if (body != null && body.isNotEmpty) {
      final routePayload = message.data['route']?.toString();
      flutterLocalNotificationsPlugin.show(
        message.hashCode,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            icon: android?.smallIcon ?? '@mipmap/ic_launcher',
            playSound: true,
            enableVibration: true,
            priority: Priority.max,
            importance: Importance.max,
          ),
        ),
        payload: (routePayload != null && routePayload.startsWith('/')) ? routePayload : null,
      );
    }
  });

  FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
    final routePayload = message.data['route']?.toString();
    if (routePayload != null && routePayload.startsWith('/')) {
      if (_onLocalNotificationTap != null) {
        _onLocalNotificationTap!(routePayload);
      } else {
        _pendingLaunchPayload = routePayload;
      }
    }
  });

  final initialRemote = await FirebaseMessaging.instance.getInitialMessage();
  final initialRoute = initialRemote?.data['route']?.toString();
  if (initialRoute != null && initialRoute.startsWith('/')) {
    _pendingLaunchPayload = initialRoute;
  }

  // Subscribe to the global topic for inventory updates
  await FirebaseMessaging.instance.subscribeToTopic('inventory_updates');
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Gemini API key is injected at build time via --dart-define=GEMINI_API_KEY=<key>
  // or can be entered manually in the AI Vision settings screen.

  try {
    await _setupFirebase();
  } catch (e) {
    debugPrint("Failed to initialize Firebase (requires google-services.json setup): $e");
  }

  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  runApp(const ProviderScope(child: WmsApp()));
}

class WmsApp extends ConsumerWidget {
  const WmsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);

    _onLocalNotificationTap = (payload) {
      router.go(payload);
    };
    if (_pendingLaunchPayload != null) {
      final target = _pendingLaunchPayload!;
      _pendingLaunchPayload = null;
      WidgetsBinding.instance.addPostFrameCallback((_) => router.go(target));
    }

    return MaterialApp.router(
      title: AppStrings.appName,
      debugShowCheckedModeBanner: false,
      themeMode: themeMode,
      builder: (context, child) {
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: false),
          child: child ?? const SizedBox.shrink(),
        );
      },
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        fontFamily: 'Inter',
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.light,
          primary: AppColors.primary,
        ),
        scaffoldBackgroundColor: AppColors.background,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: AppColors.textPrimary,
          elevation: 0,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        fontFamily: 'Inter',
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        appBarTheme: const AppBarTheme(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          elevation: 6,
          shadowColor: Colors.black38,
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Inter',
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          color: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFF334155)),
          ),
        ),
        dialogTheme: DialogThemeData(
          backgroundColor: const Color(0xFF1E293B),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: Color(0xFF1E293B),
        ),
      ),
      routerConfig: router,
    );
  }
}
