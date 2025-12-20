import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:ui';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'package:arakli_alsat/screens/auth/login_screen.dart';
import 'package:arakli_alsat/screens/home/home_screen.dart';
import 'package:arakli_alsat/screens/chat/chat_detail_screen.dart';
import 'package:arakli_alsat/screens/splash_screen.dart';

// 🔥 YÖNETİCİ EKRAN İMPORTLARI (Tümü)
import 'package:arakli_alsat/screens/admin/admin_dashboard.dart';
import 'package:arakli_alsat/screens/admin/admin_statistics_screen.dart'; // Finansal Rapor
import 'package:arakli_alsat/screens/admin/admin_moderation_feed_screen.dart'; // Onay Akışı
import 'package:arakli_alsat/screens/admin/admin_users_screen.dart'; // Kullanıcı Listesi
import 'package:arakli_alsat/screens/admin/admin_messages_screen.dart'; // Mesaj Yönetimi

// --- PROVIDER İMPORTLARI (Tümü) ---
import 'package:arakli_alsat/providers/auth_provider.dart';
import 'package:arakli_alsat/providers/product_provider.dart';
import 'package:arakli_alsat/providers/chat_provider.dart';
import 'package:arakli_alsat/providers/settings_provider.dart';
import 'package:arakli_alsat/providers/story_provider.dart';
import 'package:arakli_alsat/providers/category_provider.dart';
import 'package:arakli_alsat/providers/review_provider.dart';
import 'package:arakli_alsat/providers/admin_provider.dart';

import 'package:arakli_alsat/models/product.dart';
import 'package:arakli_alsat/models/chat_message.dart';

// YENİ MİMARİ İMPORTLARI (Tüm Repository'ler)
import 'package:arakli_alsat/core/services/api_service.dart';
import 'package:arakli_alsat/core/services/settings_repository.dart';
import 'package:arakli_alsat/core/services/category_repository.dart';
import 'package:arakli_alsat/core/services/product_repository.dart';
import 'package:arakli_alsat/core/services/auth_repository.dart';
import 'package:arakli_alsat/core/services/chat_repository.dart';
import 'package:arakli_alsat/core/services/story_repository.dart';
import 'package:arakli_alsat/core/services/review_repository.dart';
import 'package:arakli_alsat/core/services/admin_repository.dart'; // AdminRepository importu
import 'package:arakli_alsat/core/services/chat_api_service.dart'; // 🔥 YENİ: ChatApiService importu

// GLOBAL KEY: Uygulamanın herhangi bir yerinden sayfa değiştirmek için gerekli
final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

// SADECE MOBİL İÇİN: ARKA PLAN MESSAGING İŞLEYİCİSİ
@pragma('vm:entry-point')
Future<void> _firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Firebase'i kullanmadan önce başlatmak zorundayız.
  await Firebase.initializeApp();
  debugPrint("Arka plan mesajı alındı: ${message.messageId}");
}

// Firebase Başlatma İşlemi (Tüm platformlarda çalışır)
Future<void> _initializeFirebase() async {
  try {
    // KRİTİK: Firebase başlatma
    await Firebase.initializeApp();
    debugPrint("Firebase servisi başlatıldı.");
  } catch (e) {
    // Windows/masaüstü platformlarda config eksikliğinden hata alabiliriz.
    debugPrint("Firebase başlatma hatası: $e");
  }
}

// DÜZELTME: main fonksiyonu artık runZonedGuarded içinde çalışıyor
void main() {
  // Uygulamayı korumalı bir alan (Zone) içinde başlatıyoruz
  runZonedGuarded(() async {
    // Flutter widget'larının başlatıldığından emin olunur
    WidgetsFlutterBinding.ensureInitialized();

    // KRİTİK DÜZELTME: Tarih formatlama verilerini (tr) yükle
    await initializeDateFormatting('tr', null);

    // Firebase başlatma komutu Windows dahil tüm platformlarda çalışacak
    await _initializeFirebase();

    // CRASHLYTICS KRİTİK ENTEGRASYONU (Sadece Firebase başlatıldıysa çalışır)
    if (Firebase.apps.isNotEmpty) {
      // 1. Flutter tarafında (UI/Widget) oluşan hataları yakalar.
      FlutterError.onError =
          FirebaseCrashlytics.instance.recordFlutterFatalError;

      // 2. Dart dilinde oluşan (senkron) hataları yakalar.
      PlatformDispatcher.instance.onError = (error, stack) {
        // Hata türüne göre kayıt yapıyoruz
        FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
        return true; // Hatanın daha ileriye yayılmasını engelle
      };

      // SADECE MOBİL İÇİN: Arka plan mesaj işleyicisini ayarla
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
        FirebaseMessaging.onBackgroundMessage(
            _firebaseMessagingBackgroundHandler);
        debugPrint("Firebase Messaging mobil platformda ayarlandı.");
      }
    }

    // YENİ MİMARİ: Tüm Bağımlılıkları oluştur (Dependency Injection)
    final apiService = ApiService();
    // 🔥 YENİ: Chat için özel API servisini oluştur
    final chatApiService = ChatApiService();
    
    final settingsRepository = SettingsRepository(apiService);
    final categoryRepository = CategoryRepository(apiService);
    final productRepository = ProductRepository(apiService);
    final authRepository = AuthRepository(apiService);
    
    // 🔥 KRİTİK DÜZELTME: ChatRepository'ye ApiService yerine ChatApiService gönderildi.
    final chatRepository = ChatRepository(chatApiService);
    
    final storyRepository = StoryRepository(apiService);
    final reviewRepository = ReviewRepository(apiService);
    final adminRepository = AdminRepository(apiService); // AdminRepository oluşturuldu

    // Uygulamanın ana widget'ını çalıştırır
    runApp(
      MultiProvider(
        providers: [
          // 1. AuthProvider (Diğer Provider'lar buna bağlıdır, ilk olmalı)
          ChangeNotifierProvider<AuthProvider>(
              create: (_) => AuthProvider(authRepository)),

          // 2. ChatProvider (Auth'a bağlıdır, context kullanarak AuthProvider'ı çeker)
          ChangeNotifierProxyProvider<AuthProvider, ChatProvider>(
            // ProxyProvider, AuthProvider değiştiğinde ChatProvider'ı yeniden oluşturur
            create: (context) => ChatProvider(
                chatRepository, Provider.of<AuthProvider>(context, listen: false)),
            update: (context, auth, previous) => ChatProvider(chatRepository, auth),
          ),

          // 3. ProductProvider
          ChangeNotifierProvider<ProductProvider>(
              create: (_) => ProductProvider(productRepository)),

          // 4. SettingsProvider
          ChangeNotifierProvider<SettingsProvider>(
              create: (_) => SettingsProvider(settingsRepository)),

          // 5. CategoryProvider
          ChangeNotifierProvider<CategoryProvider>(
              create: (_) => CategoryProvider(categoryRepository)),

          // 6. StoryProvider
          ChangeNotifierProvider<StoryProvider>(
              create: (_) => StoryProvider(storyRepository)),

          // 7. ReviewProvider
          ChangeNotifierProvider<ReviewProvider>(
              create: (_) => ReviewProvider(reviewRepository)),

          // 8. AdminProvider
          ChangeNotifierProvider<AdminProvider>(
              create: (_) => AdminProvider(adminRepository)),
        ],
        child: const MyApp(), // Ana uygulama widget'ı
      ),
    );
  }, (Object error, StackTrace stack) {
    // --- BURASI GLOBAL HATA YAKALAMA MERKEZİ ---
    debugPrint("------------------------------------------------");
    debugPrint("⚠️ KRİTİK HATA YAKALANDI (ZONE GUARD)!");
    debugPrint("HATA: $error");
    debugPrint("STACK TRACE:\n$stack");
    debugPrint("------------------------------------------------");

    // Crashlytics'e raporla (garanti olsun diye)
    if (Firebase.apps.isNotEmpty) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
    }
  });
}

// 🔥 KRİTİK DÜZELTME: Rota tanımını MyApp dışına taşıyarak kapsam (scope) hatasını çözüyoruz.
final Map<String, WidgetBuilder> _routes = {
  '/': (context) => const SplashScreen(),
  '/login': (context) => const LoginScreen(),
  '/home': (context) => const HomeScreen(),

  // ADMIN ROTLARI (Hepsi non-const ve statik haritada)
  '/admin-dashboard': (context) => const AdminDashboardScreen(),
  '/admin-statistics-revenue': (context) => AdminStatisticsScreen(),
  '/admin-moderation-feed': (context) => AdminModerationFeedScreen(),
  '/admin-user-list': (context) => AdminUsersScreen(),
  '/admin-messages-screen': (context) => AdminMessagesScreen(),
};

// MyApp sınıfı, uygulamanın ana yapısını ve tema ayarlarını tanımlar.
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void initState() {
    super.initState();

    // SADECE MOBİL İÇİN: ARKA PLAN MESSAGING
    if (!kIsWeb && (Platform.isAndroid || Platform.isIOS) && Firebase.apps.isNotEmpty) {
      _setupFirebaseNotifications();
    }
  }

  // Bildirim fonksiyonlarını ayrı bir metoda aldık
  void _setupFirebaseNotifications() async {
    try {
      FirebaseMessaging messaging = FirebaseMessaging.instance;

      // İzin iste
      await messaging.requestPermission(alert: true, badge: true, sound: true);

      // FCM Token'ı al ve AuthProvider'a kaydet (API'ye göndermek için)
      final fcmToken = await messaging.getToken();
      if (fcmToken != null) {
        debugPrint("FCM Token alındı: $fcmToken");
        if (mounted) {
          Provider.of<AuthProvider>(context, listen: false).updateFcmToken(fcmToken);
        }
      }

      // Uygulama kapalıyken (terminated) mesaj gelip açılma (getInitialMessage)
      RemoteMessage? initialMessage = await messaging.getInitialMessage();
      if (initialMessage != null) {
        _handleMessage(initialMessage);
      }

      // Uygulama arka plandayken veya ön plandayken tıklanma (onMessageOpenedApp)
      FirebaseMessaging.onMessageOpenedApp.listen(_handleMessage);

      // Uygulama ön plandayken mesaj gelirse (local notification için kullanılabilir)
      FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        debugPrint("Ön plan mesajı alındı: ${message.messageId}");

        if (mounted) {
          // Sohbet ekranı açıksa, mesajı doğrudan ChatProvider'a ilet
          if (message.data.containsKey('sender_id') &&
              message.data.containsKey('product_id')) {
            final chatProvider = Provider.of<ChatProvider>(context, listen: false);
            final productId = message.data['product_id'];

            try {
              // DÜZELTME: `id` yerine `uid` kullanıldı.
              final currentUserId = Provider.of<AuthProvider>(context, listen: false)
                  .currentUser
                  ?.uid;

              // Eğer kullanıcı oturum açmışsa ve o anda doğru ürünün sohbetindeyse
              if (currentUserId != null && chatProvider.currentProductId == productId) {
                final newMessage = ChatMessage.fromJson(message.data);
                chatProvider.receiveNewMessage(newMessage);
              } else {
                // Değilse, genel konuşma listesini yenile
                if (currentUserId != null) {
                  chatProvider.fetchThreads();
                }
              }
            } catch (e) {
              debugPrint("FCM Mesaj işleme hatası: $e");
            }
          }
        }
      });
    } catch (e) {
      debugPrint("Bildirim servisi hatası: $e");
    }
  }

  // Gelen bildirime göre sayfaya yönlendirme fonksiyonu (FCM Bildirimine Tıklama)
  void _handleMessage(RemoteMessage message) {
    // PHP'den gelen veride 'receiver_id' varsa işlem yap (Chat bildirimleri için)
    if (message.data.containsKey('receiver_id')) {
      try {
        final String partnerId = message.data['receiver_id'] ?? '0';
        final String partnerName = message.data['sender_name'] ?? 'Bilinmeyen Kullanıcı';
        final String productId = message.data['product_id'] ?? '0';
        final String productTitle = message.data['product_title'] ?? 'Bilinmeyen İlan';

        // Notification data'dan categoryId çekmeye çalış, string olarak al
        final String categoryIdStr = message.data['category_id']?.toString() ?? '0';
        final int categoryId = int.tryParse(categoryIdStr) ?? 0;

        // ChatDetailScreen Product modelinin zorunlu parametrelerini kullanarak geçici nesne oluştur.
        final tempProduct = Product(
          id: productId,
          title: productTitle,
          description: '',
          price: 0,
          location: 'Bilinmiyor',
          latitude: null, // Zorunlu alan, null olabilir
          longitude: null, // Zorunlu alan, null olabilir
          category: '',
          categoryId: categoryId,
          imageUrls: const [],
          userId: partnerId,
          status: 'approved',
          sellerName: partnerName, // Zorunlu alan
          sellerPhone: '', // Zorunlu alan (bilinmiyor)
          createdAt: DateTime.now(),
        );

        // NavigatorKey kullanarak ChatDetailScreen'e git
        navigatorKey.currentState?.push(
          MaterialPageRoute(
            builder: (context) => ChatDetailScreen(
              chatPartnerId: partnerId,
              chatPartnerUsername: partnerName,
              product: tempProduct,
            ),
          ),
        );
      } catch (e) {
        debugPrint("Yönlendirme hatası: $e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: navigatorKey, // Bildirimden yönlendirme için
      title: 'Araklı Al-Sat',
      debugShowCheckedModeBanner: false,

      // Yerelleştirme ayarları
      supportedLocales: const [
        Locale('tr', 'TR'),
        Locale('en', 'US'),
      ],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      locale: const Locale('tr', 'TR'), // Varsayılan dil Türkçe

      theme: ThemeData(
        // primarySwatch yerine colorScheme kullanmak daha modern bir yaklaşımdır.
        colorScheme: ColorScheme.fromSwatch(primarySwatch: Colors.blue)
            .copyWith(secondary: Colors.redAccent),
        visualDensity: VisualDensity.adaptivePlatformDensity,
        fontFamily: 'Inter',

        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 0,
        ),
        floatingActionButtonTheme: FloatingActionButtonThemeData(
          backgroundColor: Colors.blueAccent,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16.0)),
        ),
        buttonTheme: ButtonThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8.0)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(8.0)),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8.0),
            borderSide: const BorderSide(color: Colors.blueAccent, width: 2.0),
          ),
        ),

        // KRİTİK DÜZELTME: CardThemeData atanmış olmalı.
        cardTheme: const CardThemeData(
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(12.0))),
          elevation: 2.0,
        ),
      ),

      initialRoute: '/', // Başlangıç rotası
      // 🔥 KRİTİK DÜZELTME: Rotaları statik haritadan çekiyoruz.
      routes: _routes,
    );
  }
}