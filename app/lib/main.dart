// عالم الشماغ للمستلزمات الرجالية — تطبيقان من قاعدة كود واحدة:
// - تطبيق الزبائن (main_customer.dart): عرض فقط، بلا إدارة أو رموز.
//   يقرأ أحدث data.json من مستودع GitHub العام عند فتحه،
//   وعند غياب النت يعرض آخر نسخة محفوظة على الجهاز أو المدمجة.
// - تطبيق الإدارة (main_admin.dart): لماركو فقط، محمي برمز يعيّنه
//   أول مرة. التعديلات تُحفظ على جواله فوراً، وعند «نشر التعديلات»
//   يرفع data.json وصور المنتجات الجديدة إلى المستودع بتوكن يضعه
//   في الإعدادات ويبقى على جهازه فقط، فيقرأه تطبيق الزبائن.
// - ملفات الموقع في جذر المشروع باقية لتفعيلها لاحقاً متى طلب ماركو.

import 'dart:convert';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringDescription, SpringSimulation;
import 'package:flutter/services.dart' show HapticFeedback, rootBundle;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

// ---------------------------------------------------------------- models

class ProductColor {
  ProductColor({
    required this.id,
    required this.name,
    this.hex = '#D2D2D7',
    List<String>? images,
    this.price,
    this.description = '',
  }) : images = images ?? [];

  String id;
  String name;
  String hex;
  List<String> images;
  num? price; // إن وُجد يتجاوز سعر المنتج عند اختيار اللون
  String description;

  factory ProductColor.fromJson(Map<String, dynamic> j) => ProductColor(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        hex: '${j['hex'] ?? '#D2D2D7'}',
        images: ((j['images'] as List?) ?? []).map((e) => '$e').toList(),
        price: j['price'] is num ? j['price'] as num : null,
        description: '${j['description'] ?? ''}',
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'hex': hex,
        'images': images,
        'price': price,
        'description': description,
      };
}

class Product {
  Product({
    required this.id,
    required this.name,
    this.price,
    this.priceNote = '',
    this.description = '',
    List<String>? images,
    List<ProductColor>? colors,
    this.hidden = false,
  })  : images = images ?? [],
        colors = colors ?? [];

  String id;
  String name;
  num? price;
  String priceNote;
  String description;
  // images/x.jpg | https://… | مسار ملف محلي قبل النشر
  List<String> images;
  List<ProductColor> colors;
  bool hidden;

  String get firstImage => images.isEmpty ? '' : images.first;

  factory Product.fromJson(Map<String, dynamic> j) {
    final imgs = ((j['images'] as List?) ?? []).map((e) => '$e').toList();
    // توافق مع الصيغة القديمة: صورة واحدة في حقل image.
    if (imgs.isEmpty && '${j['image'] ?? ''}'.isNotEmpty) {
      imgs.add('${j['image']}');
    }
    return Product(
      id: '${j['id'] ?? ''}',
      name: '${j['name'] ?? ''}',
      price: j['price'] is num ? j['price'] as num : null,
      priceNote: '${j['priceNote'] ?? ''}',
      description: '${j['description'] ?? ''}',
      images: imgs,
      colors: ((j['colors'] as List?) ?? [])
          .map((e) => ProductColor.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList(),
      hidden: j['hidden'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'price': price,
        'priceNote': priceNote,
        'description': description,
        'images': images,
        'colors': colors.map((c) => c.toJson()).toList(),
        'hidden': hidden,
      };
}

class Category {
  Category({
    required this.id,
    required this.name,
    this.note = '',
    this.hidden = false,
    List<Product>? products,
  }) : products = products ?? [];

  String id;
  String name;
  String note;
  bool hidden;
  List<Product> products;

  factory Category.fromJson(Map<String, dynamic> j) => Category(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        note: '${j['note'] ?? ''}',
        hidden: j['hidden'] == true,
        products: ((j['products'] as List?) ?? [])
            .map((e) => Product.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'note': note,
        'hidden': hidden,
        'products': products.map((p) => p.toJson()).toList(),
      };
}

class Catalog {
  Catalog({required this.store, required this.categories});

  Map<String, String> store;
  List<Category> categories;

  factory Catalog.fromJson(Map<String, dynamic> j) => Catalog(
        store: ((j['store'] as Map?) ?? {})
            .map((k, v) => MapEntry('$k', '${v ?? ''}')),
        categories: ((j['categories'] as List?) ?? [])
            .map((e) => Category.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
        'store': store,
        'categories': categories.map((c) => c.toJson()).toList(),
      };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}

// ---------------------------------------------------------------- storage

/// المستودع العام الذي يعيش فيه data.json؛ تطبيق الزبائن يقرأ منه
/// مباشرة دون توكن، وتطبيق الإدارة ينشر إليه بتوكن ماركو.
const kDefaultOwner = '15taif';
const kDefaultRepo = 'alam-alshmagh';
const kDefaultBranch = 'main';

enum AppMode { customer, admin }

class Store {
  static const _kData = 'catalog_json';
  static const _kPin = 'admin_pin_hash';
  static const _kOwner = 'gh_owner';
  static const _kRepo = 'gh_repo';
  static const _kBranch = 'gh_branch';
  static const _kToken = 'gh_token';

  SharedPreferences? _prefs;
  static String? _bundled; // نسخة البيانات المدمجة، تُقرأ مرة واحدة

  Future<void> init() async => _prefs = await SharedPreferences.getInstance();

  Future<Catalog> loadCatalog() async {
    final saved = _prefs?.getString(_kData);
    if (saved != null && saved.isNotEmpty) {
      try {
        return Catalog.fromJson(jsonDecode(saved) as Map<String, dynamic>);
      } catch (_) {
        // بيانات محلية تالفة: ارجع للنسخة المدمجة مع التطبيق.
      }
    }
    _bundled ??= await rootBundle.loadString('assets/data.json');
    return Catalog.fromJson(jsonDecode(_bundled!) as Map<String, dynamic>);
  }

  Future<void> saveCatalog(Catalog c) async =>
      _prefs?.setString(_kData, c.encode());

  String? get pinHash => _prefs?.getString(_kPin);
  Future<void> setPin(String pin) async =>
      _prefs?.setString(_kPin, hashPin(pin));

  String get owner {
    final v = _prefs?.getString(_kOwner) ?? '';
    return v.isEmpty ? kDefaultOwner : v;
  }

  String get repo {
    final v = _prefs?.getString(_kRepo) ?? '';
    return v.isEmpty ? kDefaultRepo : v;
  }

  String get branch {
    final v = _prefs?.getString(_kBranch) ?? '';
    return v.isEmpty ? kDefaultBranch : v;
  }
  String get token => _prefs?.getString(_kToken) ?? '';

  Future<void> saveGithub({
    required String owner,
    required String repo,
    required String branch,
    required String token,
  }) async {
    await _prefs?.setString(_kOwner, owner.trim());
    await _prefs?.setString(_kRepo, repo.trim());
    await _prefs?.setString(_kBranch, branch.trim().isEmpty ? 'main' : branch.trim());
    await _prefs?.setString(_kToken, token.trim());
  }

  bool get githubReady => token.isNotEmpty;
}

String hashPin(String pin) {
  // تجزئة بسيطة حتى لا يُحفظ الرمز صريحاً على الجهاز.
  var h = 5381;
  for (final unit in 'alam-alshmagh:$pin'.codeUnits) {
    h = ((h << 5) + h + unit) & 0x7fffffff;
  }
  return '$h';
}

// ---------------------------------------------------------------- github

class GithubSync {
  GithubSync(this.store);
  final Store store;

  Future<Map<String, dynamic>?> _request(
    String method,
    String path, {
    Map<String, dynamic>? body,
    bool allow404 = false,
  }) async {
    final client = HttpClient();
    try {
      final uri = Uri.parse('https://api.github.com$path');
      final req = await client.openUrl(method, uri);
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer ${store.token}');
      req.headers.set('X-GitHub-Api-Version', '2022-11-28');
      if (body != null) {
        final bytes = utf8.encode(jsonEncode(body));
        req.headers.contentType = ContentType.json;
        req.add(bytes);
      }
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode == 404 && allow404) return null;
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('GitHub ${res.statusCode}: $text');
      }
      if (text.isEmpty) return {};
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  String get _base => '/repos/${store.owner}/${store.repo}/contents';

  Future<String?> _shaOf(String path) async {
    final j = await _request(
      'GET',
      '$_base/$path?ref=${Uri.encodeComponent(store.branch)}',
      allow404: true,
    );
    return j?['sha'] as String?;
  }

  Future<void> _putFile(String path, List<int> bytes, String message) async {
    final sha = await _shaOf(path);
    await _request('PUT', '$_base/$path', body: {
      'message': message,
      'content': base64Encode(bytes),
      'branch': store.branch,
      if (sha != null) 'sha': sha,
    });
  }

  /// يرفع صور المنتجات المحلية الجديدة (المنتج وألوانه) ثم data.json.
  Future<void> publish(Catalog catalog) async {
    Future<List<String>> uploadAll(String ownerId, List<String> images) async {
      final out = <String>[];
      for (final img in images) {
        if (img.isEmpty ||
            img.startsWith('images/') ||
            img.startsWith('http') ||
            img.startsWith('data:')) {
          out.add(img);
          continue;
        }
        final file = File(img);
        if (await file.exists()) {
          final ext = img.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
          final path =
              'images/$ownerId-${DateTime.now().millisecondsSinceEpoch}-${out.length}.$ext';
          await _putFile(path, await file.readAsBytes(), 'صورة منتج');
          out.add(path);
        }
      }
      return out;
    }

    for (final cat in catalog.categories) {
      for (final p in cat.products) {
        p.images = await uploadAll(p.id, p.images);
        for (final color in p.colors) {
          color.images = await uploadAll('${p.id}-${color.id}', color.images);
        }
      }
    }
    await _putFile('data.json', utf8.encode(catalog.encode()),
        'تحديث منتجات عالم الشماغ من التطبيق');
  }

  /// يجلب أحدث data.json من المستودع (مثلاً بعد تعديل من جهاز آخر).
  Future<Catalog> pull() async {
    final j = await _request(
      'GET',
      '$_base/data.json?ref=${Uri.encodeComponent(store.branch)}',
    );
    final content = ('${j?['content'] ?? ''}').replaceAll('\n', '');
    final text = utf8.decode(base64Decode(content));
    return Catalog.fromJson(jsonDecode(text) as Map<String, dynamic>);
  }
}

/// يقرأ أحدث data.json من المستودع العام دون توكن (تطبيق الزبائن).
/// يعيد null عند غياب النت أو أي خطأ، فيبقى العرض على النسخة المحلية.
Future<Catalog?> fetchRemoteCatalog(Store store) async {
  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8);
  try {
    final uri = Uri.parse(
        'https://raw.githubusercontent.com/${store.owner}/${store.repo}/${store.branch}/data.json');
    final req = await client.getUrl(uri);
    req.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) return null;
    final text = await res.transform(utf8.decoder).join();
    final remote =
        Catalog.fromJson(jsonDecode(text) as Map<String, dynamic>);
    // نسخة بعيدة فارغة لا تمسح الأقسام المعروضة من النسخة المدمجة.
    return remote.categories.isEmpty ? null : remote;
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

// ---------------------------------------------------------------- app

const kBlue = Color(0xFF0071E3);
const kBand = Color(0xFFF5F5F7);
const kInk = Color(0xFF1D1D1F);
const kMuted = Color(0xFF6E6E73);

void main() => runAlamApp(AppMode.customer);

void runAlamApp(AppMode mode) => runApp(AlamApp(mode: mode));

class AlamApp extends StatelessWidget {
  const AlamApp({super.key, required this.mode});
  final AppMode mode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: mode == AppMode.admin ? 'إدارة عالم الشماغ' : 'عالم الشماغ',
      debugShowCheckedModeBanner: false,
      locale: const Locale('ar'),
      supportedLocales: const [Locale('ar'), Locale('en')],
      // بدون هذه المفوّضات تنهار الحوارات وحقول الإدخال مع اللغة العربية.
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.fromSeed(seedColor: kBlue),
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: kInk,
          elevation: 0,
          centerTitle: true,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: kBlue,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(980)),
            padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 14),
          ),
        ),
        // انتقالات صفحات سلسة: تلاشٍ وانزلاق خفيف يستقر بنعومة.
        pageTransitionsTheme: const PageTransitionsTheme(builders: {
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.android: FadeUpwardsPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
        }),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: kBand,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide.none,
          ),
        ),
      ),
      home: HomePage(mode: mode),
    );
  }
}

Future<void> openLink(String url) async {
  if (url.isEmpty) return;
  await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
}

class ProductImage extends StatelessWidget {
  const ProductImage({
    super.key,
    required this.image,
    required this.label,
    required this.store,
  });
  final String image;
  final String label;
  final Store store;

  @override
  Widget build(BuildContext context) {
    final img = image;
    Widget placeholder() => Container(
          color: kBand,
          alignment: Alignment.center,
          child: Text(
            label.trim().isEmpty ? '؟' : label.trim()[0],
            style: const TextStyle(
                fontSize: 56, fontWeight: FontWeight.w700, color: Color(0xFFC7C7CC)),
          ),
        );
    if (img.isEmpty) return placeholder();
    if (img.startsWith('data:')) {
      // صورة مضمّنة في data.json (المنتجات الأولى قبل رفع ملفات الصور).
      try {
        return Image.memory(base64Decode(img.split(',').last),
            fit: BoxFit.cover, errorBuilder: (_, __, ___) => placeholder());
      } catch (_) {
        return placeholder();
      }
    }
    if (img.startsWith('http')) {
      return Image.network(img, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => placeholder());
    }
    if (img.startsWith('images/')) {
      // صورة منشورة حديثاً قد لا تكون داخل نسخة التطبيق: جرّب المستودع أولاً.
      final url =
          'https://raw.githubusercontent.com/${store.owner}/${store.repo}/${store.branch}/$img';
      return Image.network(url, fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Image.asset('assets/$img',
              fit: BoxFit.cover,
              errorBuilder: (_, __, ___) => placeholder()));
    }
    return Image.file(File(img), fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => placeholder());
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.mode});
  final AppMode mode;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final Store store = Store();
  Catalog? catalog;
  bool unlocked = false;
  bool get admin => widget.mode == AppMode.admin && unlocked;
  bool busy = false;
  String query = '';
  int _tab = 0; // تبويب شريط التنقل الزجاجي السائل
  // إدخال الرمز ظاهر في شاشة القفل نفسها، لا حوار قد لا يظهر.
  final _pinCtrl = TextEditingController();
  final _pinConfirmCtrl = TextEditingController();
  String? _pinError;

  @override
  void dispose() {
    _pinCtrl.dispose();
    _pinConfirmCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? _loadError;

  Future<void> _load() async {
    try {
      await store.init();
      // اعرض النسخة المحلية/المدمجة فوراً، ثم حدّث من النت في الخلفية.
      final c = await store.loadCatalog();
      if (mounted) {
        setState(() {
          catalog = c;
          _loadError = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _loadError =
            'تعذّر تحميل المنتجات. أغلق التطبيق وافتحه من جديد، وإن استمرت المشكلة حدّث التطبيق.');
      }
      return;
    }
    if (widget.mode == AppMode.customer) {
      await _refreshRemote();
    }
  }

  /// تطبيق الزبائن: جلب أحدث نسخة من المستودع وحفظها محلياً؛
  /// عند غياب النت تبقى النسخة المحلية/المدمجة معروضة.
  Future<void> _refreshRemote() async {
    final remote = await fetchRemoteCatalog(store);
    if (remote == null || !mounted) return;
    setState(() => catalog = remote);
    await store.saveCatalog(remote);
  }

  Future<void> _save() async {
    if (catalog != null) await store.saveCatalog(catalog!);
    if (mounted) setState(() {});
  }

  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  Future<void> _toggleAdmin() async {
    if (admin) {
      setState(() {
        unlocked = false;
        _pinCtrl.clear();
        _pinConfirmCtrl.clear();
        _pinError = null;
      });
      _snack('قُفل تطبيق الإدارة.');
    }
  }

  /// تعيين الرمز أول مرة أو الدخول به، من حقول شاشة القفل الظاهرة.
  Future<void> _submitPin() async {
    final firstTime = store.pinHash == null;
    final pin = _pinCtrl.text.trim();
    if (pin.length < 4) {
      setState(() => _pinError = 'الرمز قصير، اجعله 4 أحرف أو أرقام أو أكثر.');
      return;
    }
    if (firstTime && pin != _pinConfirmCtrl.text.trim()) {
      setState(() => _pinError = 'الرمزان غير متطابقين، أعد كتابتهما.');
      return;
    }
    if (firstTime) {
      await store.setPin(pin);
      if (!mounted) return;
      setState(() {
        unlocked = true;
        _pinError = null;
      });
      _snack('تم تعيين رمز الإدارة. احفظه، ستحتاجه كل مرة.');
    } else if (hashPin(pin) == store.pinHash) {
      setState(() {
        unlocked = true;
        _pinError = null;
      });
    } else {
      setState(() => _pinError = 'الرمز غير صحيح، حاول مرة أخرى.');
    }
    _pinCtrl.clear();
    _pinConfirmCtrl.clear();
  }

  Future<void> _publish() async {
    if (catalog == null) return;
    if (!store.githubReady) {
      _snack('أدخل بيانات GitHub والتوكن من الإعدادات أولاً.');
      _openSettings();
      return;
    }
    setState(() => busy = true);
    try {
      await GithubSync(store).publish(catalog!);
      await _save();
      _snack('تم النشر. تطبيق الزبائن يقرأ أحدث نسخة عند فتحه.');
    } catch (e) {
      _snack('تعذّر النشر: تأكد من الإنترنت والتوكن واسم المستودع.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _openSettings() {
    if (catalog == null) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => SettingsPage(
        store: store,
        catalog: catalog!,
        onChanged: _save,
        onPulled: (c) async {
          setState(() => catalog = c);
          await _save();
        },
      ),
    ));
  }

  Future<void> _editCategory(Category? cat) async {
    final result = await showDialog<Category>(
      context: context,
      builder: (_) => CategoryDialog(category: cat),
    );
    if (result == null || catalog == null) return;
    if (cat == null) catalog!.categories.add(result);
    await _save();
  }

  @override
  Widget build(BuildContext context) {
    final c = catalog;
    if (c == null) {
      return Scaffold(
        appBar: AppBar(
            title: Text(widget.mode == AppMode.admin
                ? 'إدارة عالم الشماغ'
                : 'عالم الشماغ')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: _loadError == null
                ? const Column(mainAxisSize: MainAxisSize.min, children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('جارٍ تحميل المنتجات…',
                        style: TextStyle(fontSize: 17, color: kMuted)),
                  ])
                : Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline, size: 56, color: kMuted),
                    const SizedBox(height: 16),
                    Text(_loadError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 17, height: 1.6)),
                    const SizedBox(height: 20),
                    FilledButton(
                        onPressed: _load, child: const Text('حاول من جديد')),
                  ]),
          ),
        ),
      );
    }
    if (widget.mode == AppMode.admin && !unlocked) {
      return Scaffold(
        appBar: AppBar(title: const Text('إدارة عالم الشماغ')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.lock_outline, size: 64, color: kMuted),
                const SizedBox(height: 16),
                const Text('تطبيق الإدارة خاص بصاحب المحل',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                const SizedBox(height: 8),
                Text(
                    store.pinHash == null
                        ? 'عيّن رمزك أول مرة، وبه تدخل كل مرة.'
                        : 'أدخل رمزك للدخول.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: kMuted, fontSize: 16)),
                const SizedBox(height: 24),
                TextField(
                  key: const Key('pin-field'),
                  controller: _pinCtrl,
                  obscureText: true,
                  keyboardType: TextInputType.visiblePassword,
                  textAlign: TextAlign.center,
                  decoration: const InputDecoration(
                      hintText: 'اكتب الرمز هنا'),
                  onSubmitted: (_) => _submitPin(),
                ),
                if (store.pinHash == null) ...[
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('pin-confirm-field'),
                    controller: _pinConfirmCtrl,
                    obscureText: true,
                    keyboardType: TextInputType.visiblePassword,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                        hintText: 'أعد كتابة الرمز للتأكيد'),
                    onSubmitted: (_) => _submitPin(),
                  ),
                ],
                if (_pinError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(_pinError!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: Colors.red, fontSize: 16)),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _submitPin,
                  child: Text(store.pinHash == null ? 'تعيين الرمز والدخول' : 'دخول'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    final cats = c.categories
        .where((cat) => admin || !cat.hidden)
        .where((cat) =>
            query.isEmpty ||
            cat.name.contains(query) ||
            cat.products.any((p) => p.name.contains(query)))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(admin ? 'إدارة عالم الشماغ' : 'عالم الشماغ'),
        actions: [
          if (admin)
            IconButton(
              icon: const Icon(Icons.settings_outlined),
              tooltip: 'الإعدادات والمزامنة',
              onPressed: _openSettings,
            ),
          if (widget.mode == AppMode.customer)
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'تحديث المنتجات',
              onPressed: _refreshRemote,
            ),
          if (widget.mode == AppMode.admin)
            IconButton(
              icon: const Icon(Icons.lock_open),
              tooltip: 'قفل الإدارة',
              onPressed: _toggleAdmin,
            ),
        ],
      ),
      extendBody: true,
      bottomNavigationBar: LiquidGlassNavBar(
        index: _tab,
        onSelected: (i) => setState(() => _tab = i),
        items: [
          (Icons.home_outlined, Icons.home, 'الرئيسية'),
          (Icons.grid_view_outlined, Icons.grid_view, 'الأقسام'),
          if (admin)
            (Icons.settings_outlined, Icons.settings, 'الإدارة')
          else
            (Icons.call_outlined, Icons.call, 'تواصل'),
        ],
      ),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 380),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
                    begin: const Offset(0, 0.03), end: Offset.zero)
                .animate(animation),
            child: child,
          ),
        ),
        child: ListView(
        key: ValueKey<int>(_tab),
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 130),
        children: [
          if (_tab == 0) ...[
          Text(c.store['name'] ?? 'عالم الشماغ',
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 44, fontWeight: FontWeight.w800, color: kInk)),
          Text(c.store['subtitle'] ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, color: kMuted)),
          const SizedBox(height: 8),
          Text(c.store['tagline'] ?? '',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, color: kMuted)),
          const SizedBox(height: 20),
          ],
          if (_tab != 2)
          TextField(
            decoration: const InputDecoration(
              hintText: 'ابحث عن منتج…',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (v) => setState(() => query = v.trim()),
          ),
          const SizedBox(height: 16),
          if (_tab != 1) ContactButtons(store: c.store),
          const SizedBox(height: 24),
          if (_tab == 2 && admin) ...[
            FilledButton.icon(
              onPressed: busy ? null : _publish,
              icon: busy
                  ? const SizedBox(
                      width: 20, height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.publish),
              label: const Text('نشر التعديلات'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _openSettings,
              icon: const Icon(Icons.settings_outlined),
              label: const Text('الإعدادات والمزامنة'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _toggleAdmin,
              icon: const Icon(Icons.lock_outline),
              label: const Text('قفل الإدارة'),
            ),
          ] else if (_tab == 2) ...[
            const Text('تواصل مع المحل',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            const Text('اتصال وواتساب وموقع المحل من الأزرار أعلاه.',
                textAlign: TextAlign.center,
                style: TextStyle(color: kMuted, fontSize: 16)),
          ] else if (admin) ...[
            const Text('الأقسام — اسحب لإعادة الترتيب',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            ReorderableListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: cats.length,
              onReorder: (oldIndex, newIndex) async {
                if (newIndex > oldIndex) newIndex--;
                final moved = cats.removeAt(oldIndex);
                cats.insert(newIndex, moved);
                // أعد ترتيب القائمة الكاملة بنفس ترتيب الظاهرة هنا.
                final rest = c.categories.where((x) => !cats.contains(x));
                c.categories = [...cats, ...rest];
                await _save();
              },
              itemBuilder: (_, i) => _categoryTile(cats[i], key: ValueKey(cats[i].id)),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => _editCategory(null),
              icon: const Icon(Icons.add),
              label: const Text('إضافة قسم جديد'),
            ),
          ] else if (cats.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Text('لا توجد أقسام للعرض الآن. اسحب زر التحديث أعلى الشاشة أو حاول بعد قليل.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 17, color: kMuted, height: 1.6)),
            )
          else
            ...cats.map((cat) => _categoryTile(cat)),
        ],
        ),
      ),
    );
  }

  Widget _categoryTile(Category cat, {Key? key}) {
    final visibleCount =
        cat.products.where((p) => admin || !p.hidden).length;
    return Card(
      key: key,
      elevation: 0,
      color: kBand,
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: ListTile(
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        title: Text(cat.name,
            style: TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w700,
              color: cat.hidden ? kMuted : kInk,
            )),
        subtitle: Text([
          if (cat.note.isNotEmpty) cat.note,
          '$visibleCount منتج',
          if (cat.hidden) 'مخفي عن الزبائن',
        ].join(' • ')),
        trailing: admin
            ? Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  icon: Icon(cat.hidden
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined),
                  tooltip: cat.hidden ? 'إظهار القسم' : 'إخفاء القسم',
                  onPressed: () async {
                    cat.hidden = !cat.hidden;
                    await _save();
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined),
                  tooltip: 'تعديل اسم القسم',
                  onPressed: () => _editCategory(cat),
                ),
                const Icon(Icons.drag_handle, color: kMuted),
              ])
            : const Icon(Icons.chevron_left, color: kMuted),
        onTap: () {
          Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => CategoryPage(
              category: cat,
              admin: admin,
              store: store,
              onChanged: _save,
            ),
          ));
        },
      ),
    );
  }
}

class ContactButtons extends StatelessWidget {
  const ContactButtons({super.key, required this.store});
  final Map<String, String> store;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String, bool)>[
      if ((store['whatsapp'] ?? '').isNotEmpty)
        ('تواصل واتساب', store['whatsapp']!, true),
      if ((store['phone'] ?? '').isNotEmpty)
        ('اتصال بالمحل', 'tel:${store['phone']}', false),
      if ((store['instagram'] ?? '').isNotEmpty)
        ('إنستجرام', store['instagram']!, false),
      if ((store['tiktok'] ?? '').isNotEmpty)
        ('تيك توك', store['tiktok']!, false),
      if ((store['snapchat'] ?? '').isNotEmpty)
        ('سناب شات', store['snapchat']!, false),
      if ((store['x'] ?? '').isNotEmpty) ('إكس', store['x']!, false),
      if ((store['facebook'] ?? '').isNotEmpty)
        ('فيسبوك', store['facebook']!, false),
      if ((store['locationUrl'] ?? '').isNotEmpty)
        (store['locationLabel']?.isNotEmpty == true
            ? store['locationLabel']!
            : 'موقع المحل', store['locationUrl']!, false),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Wrap(
      alignment: WrapAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: items
          .map((e) => e.$3
              ? FilledButton(
                  onPressed: () => openLink(e.$2), child: Text(e.$1))
              : OutlinedButton(
                  onPressed: () => openLink(e.$2), child: Text(e.$1)))
          .toList(),
    );
  }
}

// ---------------------------------------------------------------- category

class CategoryPage extends StatefulWidget {
  const CategoryPage({
    super.key,
    required this.category,
    required this.admin,
    required this.store,
    required this.onChanged,
  });
  final Category category;
  final bool admin;
  final Store store;
  final Future<void> Function() onChanged;

  @override
  State<CategoryPage> createState() => _CategoryPageState();
}

class _CategoryPageState extends State<CategoryPage> {
  Future<void> _editProduct(Product? p) async {
    final result = await Navigator.of(context).push<Product>(
      MaterialPageRoute(builder: (_) => ProductEditPage(product: p)),
    );
    if (result == null) return;
    if (p == null) widget.category.products.add(result);
    await widget.onChanged();
    if (mounted) setState(() {});
  }

  Future<void> _deleteProduct(Product p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('حذف المنتج؟'),
        content: Text('سيُحذف «${p.name}» من الإدارة، ومن تطبيق الزبائن بعد النشر.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('إلغاء')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('حذف')),
        ],
      ),
    );
    if (ok == true) {
      widget.category.products.remove(p);
      await widget.onChanged();
      if (mounted) setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = widget.category;
    final products =
        cat.products.where((p) => widget.admin || !p.hidden).toList();
    return Scaffold(
      appBar: AppBar(title: Text(cat.name)),
      floatingActionButton: widget.admin
          ? FloatingActionButton.extended(
              onPressed: () => _editProduct(null),
              icon: const Icon(Icons.add),
              label: const Text('إضافة منتج'),
            )
          : null,
      body: products.isEmpty
          ? const Center(child: Text('لا توجد منتجات في هذا القسم بعد.'))
          : widget.admin
              ? ReorderableListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
                  itemCount: products.length,
                  onReorder: (oldIndex, newIndex) async {
                    if (newIndex > oldIndex) newIndex--;
                    final moved = products.removeAt(oldIndex);
                    products.insert(newIndex, moved);
                    final rest =
                        cat.products.where((x) => !products.contains(x));
                    cat.products = [...products, ...rest];
                    await widget.onChanged();
                    if (mounted) setState(() {});
                  },
                  itemBuilder: (_, i) =>
                      _productRow(products[i], key: ValueKey(products[i].id)),
                )
              : GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  gridDelegate:
                      const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 14,
                    mainAxisSpacing: 14,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: products.length,
                  itemBuilder: (_, i) => _productCard(products[i]),
                ),
    );
  }

  Widget _productCard(Product p) {
    return GestureDetector(
      onTap: () {
        Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => ProductPage(product: p, store: widget.store),
        ));
      },
      child: Container(
      decoration: BoxDecoration(
          color: kBand, borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(child: ProductImage(image: p.firstImage, label: p.name, store: widget.store)),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p.name,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w700)),
                if (p.colors.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Row(children: [
                      for (final c in p.colors)
                        Container(
                          width: 16, height: 16,
                          margin: const EdgeInsetsDirectional.only(end: 6),
                          decoration: BoxDecoration(
                            color: hexColor(c.hex),
                            shape: BoxShape.circle,
                            border: Border.all(color: const Color(0xFFD2D2D7)),
                          ),
                        ),
                    ]),
                  ),
                if (p.description.isNotEmpty)
                  Text(p.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: kMuted, fontSize: 13)),
                if (p.price != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      '${_fmtPrice(p.price!)} ريال${p.priceNote.isEmpty ? '' : ' • ${p.priceNote}'}',
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.w800),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _productRow(Product p, {Key? key}) {
    return Card(
      key: key,
      elevation: 0,
      color: kBand,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      child: ListTile(
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
              width: 56,
              height: 56,
              child: ProductImage(image: p.firstImage, label: p.name, store: widget.store)),
        ),
        title: Text(p.name,
            style: TextStyle(
                fontWeight: FontWeight.w700,
                color: p.hidden ? kMuted : kInk)),
        subtitle: Text([
          if (p.price != null) '${_fmtPrice(p.price!)} ريال',
          if (p.hidden) 'مخفي',
        ].join(' • ')),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            icon: Icon(p.hidden
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined),
            tooltip: p.hidden ? 'إظهار' : 'إخفاء',
            onPressed: () async {
              p.hidden = !p.hidden;
              await widget.onChanged();
              if (mounted) setState(() {});
            },
          ),
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'تعديل',
            onPressed: () => _editProduct(p),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'حذف',
            onPressed: () => _deleteProduct(p),
          ),
          const Icon(Icons.drag_handle, color: kMuted),
        ]),
      ),
    );
  }
}

String _fmtPrice(num v) =>
    v == v.roundToDouble() ? '${v.toInt()}' : '$v';


// ---------------------------------------------------------------- product page

Color hexColor(String hex) {
  var h = hex.replaceAll('#', '').trim();
  if (h.length == 6) h = 'FF$h';
  final v = int.tryParse(h, radix: 16);
  return v == null ? const Color(0xFFD2D2D7) : Color(v);
}

class ProductPage extends StatefulWidget {
  const ProductPage({super.key, required this.product, required this.store});
  final Product product;
  final Store store;
  @override
  State<ProductPage> createState() => _ProductPageState();
}

class _ProductPageState extends State<ProductPage> {
  int _colorIndex = -1; // -1 = بلا لون محدد
  int _page = 0;

  ProductColor? get _color => _colorIndex >= 0 &&
          _colorIndex < widget.product.colors.length
      ? widget.product.colors[_colorIndex]
      : null;

  List<String> get _images {
    final c = _color;
    if (c != null && c.images.isNotEmpty) return c.images;
    return widget.product.images;
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.product;
    final color = _color;
    final price = color?.price ?? p.price;
    final desc = (color != null && color.description.isNotEmpty)
        ? color.description
        : p.description;
    final images = _images;
    return Scaffold(
      appBar: AppBar(title: Text(p.name)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(28),
            child: AspectRatio(
              aspectRatio: 1,
              child: images.isEmpty
                  ? ProductImage(image: '', label: p.name, store: widget.store)
                  : PageView.builder(
                      key: ValueKey('gallery-$_colorIndex'),
                      itemCount: images.length,
                      onPageChanged: (i) => setState(() => _page = i),
                      itemBuilder: (_, i) => ProductImage(
                          image: images[i], label: p.name, store: widget.store),
                    ),
            ),
          ),
          if (images.length > 1) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < images.length; i++)
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i == _page
                          ? kInk
                          : kInk.withOpacity(0.22),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 20),
          Text(p.name,
              style: const TextStyle(
                  fontSize: 30, fontWeight: FontWeight.w800, color: kInk)),
          if (p.colors.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Text('الألوان',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (var i = 0; i < p.colors.length; i++)
                  ChoiceChip(
                    selected: _colorIndex == i,
                    onSelected: (sel) => setState(() {
                      _colorIndex = sel ? i : -1;
                      _page = 0;
                    }),
                    avatar: CircleAvatar(
                        backgroundColor: hexColor(p.colors[i].hex), radius: 10),
                    label: Text(p.colors[i].name),
                  ),
              ],
            ),
          ],
          if (desc.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(desc,
                style: const TextStyle(
                    fontSize: 17, height: 1.7, color: kMuted)),
          ],
          if (price != null) ...[
            const SizedBox(height: 20),
            Text('${_fmtPrice(price)} ريال',
                style: const TextStyle(
                    fontSize: 28, fontWeight: FontWeight.w800)),
            if (p.priceNote.isNotEmpty)
              Text(p.priceNote, style: const TextStyle(color: kMuted)),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- dialogs

class PinDialog extends StatefulWidget {
  const PinDialog({super.key, required this.firstTime});
  final bool firstTime;
  @override
  State<PinDialog> createState() => _PinDialogState();
}

class _PinDialogState extends State<PinDialog> {
  final _ctrl = TextEditingController();
  final _confirm = TextEditingController();
  String? error;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.firstTime ? 'عيّن رمز الإدارة' : 'رمز الإدارة'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(widget.firstTime
            ? 'اختر رمزاً من 4 أحرف أو أرقام أو أكثر. به تدخل تطبيق الإدارة كل مرة.'
            : 'أدخل رمزك للدخول إلى تطبيق الإدارة.'),
        const SizedBox(height: 16),
        TextField(
          controller: _ctrl,
          obscureText: true,
          keyboardType: TextInputType.visiblePassword,
          textAlign: TextAlign.center,
          decoration: const InputDecoration(hintText: 'الرمز'),
        ),
        if (widget.firstTime) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _confirm,
            obscureText: true,
            keyboardType: TextInputType.visiblePassword,
            textAlign: TextAlign.center,
            decoration: const InputDecoration(hintText: 'أعد كتابة الرمز'),
          ),
        ],
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(error!, style: const TextStyle(color: Colors.red)),
          ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final pin = _ctrl.text.trim();
            if (pin.length < 4) {
              setState(() => error = 'الرمز قصير، اجعله 4 أحرف أو أرقام أو أكثر.');
              return;
            }
            if (widget.firstTime && pin != _confirm.text.trim()) {
              setState(() => error = 'الرمزان غير متطابقين.');
              return;
            }
            Navigator.pop(context, pin);
          },
          child: Text(widget.firstTime ? 'تعيين الرمز' : 'دخول'),
        ),
      ],
    );
  }
}

class CategoryDialog extends StatefulWidget {
  const CategoryDialog({super.key, this.category});
  final Category? category;
  @override
  State<CategoryDialog> createState() => _CategoryDialogState();
}

class _CategoryDialogState extends State<CategoryDialog> {
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late final _note = TextEditingController(text: widget.category?.note ?? '');
  late bool _hidden = widget.category?.hidden ?? false;

  @override
  Widget build(BuildContext context) {
    final isNew = widget.category == null;
    return AlertDialog(
      title: Text(isNew ? 'قسم جديد' : 'تعديل القسم'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'اسم القسم')),
        const SizedBox(height: 12),
        TextField(
            controller: _note,
            decoration: const InputDecoration(
                labelText: 'ملاحظة تحت الاسم (اختياري)',
                hintText: 'مثال: شبابي وولادي ورجالي')),
        SwitchListTile(
          title: const Text('إخفاء القسم عن الزبائن'),
          value: _hidden,
          onChanged: (v) => setState(() => _hidden = v),
        ),
      ]),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            final cat = widget.category ??
                Category(
                    id: 'cat-${DateTime.now().millisecondsSinceEpoch}',
                    name: name);
            cat.name = name;
            cat.note = _note.text.trim();
            cat.hidden = _hidden;
            Navigator.pop(context, cat);
          },
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}


// ---------------------------------------------------------------- images editor

/// إدارة قائمة صور: إضافة من الجوال (عدة صور دفعة واحدة)،
/// حذف، وإعادة ترتيب بالأسهم. الأولى هي صورة العرض الرئيسية.
class ImagesEditor extends StatelessWidget {
  const ImagesEditor({
    super.key,
    required this.images,
    required this.onChanged,
  });
  final List<String> images;
  final VoidCallback onChanged;

  Future<void> _add() async {
    final picked = await ImagePicker().pickMultiImage(
      maxWidth: 1400,
      imageQuality: 85,
    );
    if (picked.isNotEmpty) {
      images.addAll(picked.map((f) => f.path));
      onChanged();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (images.isEmpty)
          const Text('لا توجد صور بعد. صوّر المنتج وأضف صوره هنا.',
              style: TextStyle(color: kMuted)),
        for (var i = 0; i < images.length; i++)
          Card(
            elevation: 0,
            color: kBand,
            margin: const EdgeInsets.only(bottom: 8),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: SizedBox(
                  width: 52,
                  height: 52,
                  child: images[i].startsWith('data:')
                      ? Image.memory(
                          base64Decode(images[i].split(',').last),
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.image_outlined))
                      : images[i].startsWith('http')
                      ? Image.network(images[i], fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) =>
                              const Icon(Icons.image_outlined))
                      : images[i].startsWith('images/')
                          ? Image.asset('assets/${images[i]}',
                              fit: BoxFit.cover,
                              errorBuilder: (_, __, ___) =>
                                  const Icon(Icons.image_outlined))
                          : Image.file(File(images[i]), fit: BoxFit.cover),
                ),
              ),
              title: Text(i == 0 ? 'الصورة الرئيسية' : 'صورة ${i + 1}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                IconButton(
                  icon: const Icon(Icons.arrow_upward, size: 20),
                  tooltip: 'تقديم',
                  onPressed: i == 0
                      ? null
                      : () {
                          final tmp = images[i - 1];
                          images[i - 1] = images[i];
                          images[i] = tmp;
                          onChanged();
                        },
                ),
                IconButton(
                  icon: const Icon(Icons.arrow_downward, size: 20),
                  tooltip: 'تأخير',
                  onPressed: i == images.length - 1
                      ? null
                      : () {
                          final tmp = images[i + 1];
                          images[i + 1] = images[i];
                          images[i] = tmp;
                          onChanged();
                        },
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, size: 20),
                  tooltip: 'حذف الصورة',
                  onPressed: () {
                    images.removeAt(i);
                    onChanged();
                  },
                ),
              ]),
            ),
          ),
        OutlinedButton.icon(
          onPressed: _add,
          icon: const Icon(Icons.add_a_photo_outlined),
          label: const Text('إضافة صور من الجوال'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- color dialog

class ColorDialog extends StatefulWidget {
  const ColorDialog({super.key, this.color});
  final ProductColor? color;
  @override
  State<ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<ColorDialog> {
  late final _name = TextEditingController(text: widget.color?.name ?? '');
  late final _hex =
      TextEditingController(text: widget.color?.hex ?? '#B22234');
  late final _price = TextEditingController(
      text: widget.color?.price == null
          ? ''
          : _fmtPrice(widget.color!.price!));
  late final _desc =
      TextEditingController(text: widget.color?.description ?? '');
  late final List<String> _images = [...?widget.color?.images];

  static const _swatches = [
    '#B22234', '#FFFFFF', '#1D1D1F', '#6E6E73', '#8B5A2B', '#C8A15E',
    '#1F4E79', '#2E7D5B', '#7A4E7E', '#D9C7A7',
  ];

  @override
  Widget build(BuildContext context) {
    final isNew = widget.color == null;
    return AlertDialog(
      title: Text(isNew ? 'لون جديد' : 'تعديل اللون'),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: _name,
              decoration: const InputDecoration(
                  labelText: 'اسم اللون *', hintText: 'مثال: أحمر')),
          const SizedBox(height: 14),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                for (final hex in _swatches)
                  InkWell(
                    onTap: () => setState(() => _hex.text = hex),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: hexColor(hex),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _hex.text.toUpperCase() == hex
                              ? kBlue
                              : const Color(0xFFD2D2D7),
                          width: _hex.text.toUpperCase() == hex ? 3 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _hex,
              decoration: const InputDecoration(
                  labelText: 'درجة اللون (HEX)', hintText: '#B22234'),
              onChanged: (_) => setState(() {})),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'سعر هذا اللون (اختياري)'),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _desc,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'وصف هذا اللون (اختياري)')),
          const SizedBox(height: 16),
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text('صور هذا اللون',
                style: TextStyle(fontWeight: FontWeight.w700)),
          ),
          const SizedBox(height: 8),
          ImagesEditor(
              images: _images, onChanged: () => setState(() {})),
        ]),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('إلغاء')),
        FilledButton(
          onPressed: () {
            final name = _name.text.trim();
            if (name.isEmpty) return;
            final color = widget.color ??
                ProductColor(
                    id: 'c-${DateTime.now().millisecondsSinceEpoch}',
                    name: name);
            color.name = name;
            color.hex =
                _hex.text.trim().isEmpty ? '#D2D2D7' : _hex.text.trim();
            color.price = num.tryParse(_price.text.trim());
            color.description = _desc.text.trim();
            color.images = _images;
            Navigator.pop(context, color);
          },
          child: const Text('حفظ اللون'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- product edit

class ProductEditPage extends StatefulWidget {
  const ProductEditPage({super.key, this.product});
  final Product? product;
  @override
  State<ProductEditPage> createState() => _ProductEditPageState();
}

class _ProductEditPageState extends State<ProductEditPage> {
  late final _name = TextEditingController(text: widget.product?.name ?? '');
  late final _price = TextEditingController(
      text: widget.product?.price == null
          ? ''
          : _fmtPrice(widget.product!.price!));
  late final _priceNote =
      TextEditingController(text: widget.product?.priceNote ?? '');
  late final _desc =
      TextEditingController(text: widget.product?.description ?? '');
  late final List<String> _images = [...?widget.product?.images];
  late final List<ProductColor> _colors = [...?widget.product?.colors];
  late bool _hidden = widget.product?.hidden ?? false;

  Future<void> _editColor(ProductColor? color) async {
    final result = await showDialog<ProductColor>(
      context: context,
      builder: (_) => ColorDialog(color: color),
    );
    if (result == null) return;
    setState(() {
      if (color == null) _colors.add(result);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isNew = widget.product == null;
    return Scaffold(
      appBar: AppBar(title: Text(isNew ? 'منتج جديد' : 'تعديل المنتج')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'اسم المنتج *')),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(
                labelText: 'السعر بالريال (اتركه فارغاً إن لم ترد إظهاره)'),
          ),
          const SizedBox(height: 12),
          TextField(
              controller: _priceNote,
              decoration: const InputDecoration(
                  labelText: 'ملاحظة السعر', hintText: 'مثال: شامل الضريبة')),
          const SizedBox(height: 12),
          TextField(
            controller: _desc,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'وصف قصير'),
          ),
          const SizedBox(height: 24),
          const Text('صور المنتج',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const Text('أضف أكثر من صورة؛ الزبون يمرّر بينها في تطبيقه.',
              style: TextStyle(color: kMuted)),
          const SizedBox(height: 10),
          ImagesEditor(images: _images, onChanged: () => setState(() {})),
          const SizedBox(height: 24),
          const Text('الألوان',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
          const Text(
              'اختياري. لكل لون زر في تطبيق الزبائن يعرض صوره وسعره ووصفه.',
              style: TextStyle(color: kMuted)),
          const SizedBox(height: 10),
          for (var i = 0; i < _colors.length; i++)
            Card(
              elevation: 0,
              color: kBand,
              margin: const EdgeInsets.only(bottom: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              child: ListTile(
                leading: CircleAvatar(
                    backgroundColor: hexColor(_colors[i].hex), radius: 16),
                title: Text(_colors[i].name),
                subtitle: Text([
                  '${_colors[i].images.length} صورة',
                  if (_colors[i].price != null)
                    '${_fmtPrice(_colors[i].price!)} ريال',
                ].join(' • ')),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_upward, size: 20),
                    tooltip: 'تقديم',
                    onPressed: i == 0
                        ? null
                        : () => setState(() {
                              final tmp = _colors[i - 1];
                              _colors[i - 1] = _colors[i];
                              _colors[i] = tmp;
                            }),
                  ),
                  IconButton(
                    icon: const Icon(Icons.arrow_downward, size: 20),
                    tooltip: 'تأخير',
                    onPressed: i == _colors.length - 1
                        ? null
                        : () => setState(() {
                              final tmp = _colors[i + 1];
                              _colors[i + 1] = _colors[i];
                              _colors[i] = tmp;
                            }),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit_outlined, size: 20),
                    tooltip: 'تعديل اللون',
                    onPressed: () => _editColor(_colors[i]),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20),
                    tooltip: 'حذف اللون',
                    onPressed: () => setState(() => _colors.removeAt(i)),
                  ),
                ]),
              ),
            ),
          OutlinedButton.icon(
            onPressed: () => _editColor(null),
            icon: const Icon(Icons.palette_outlined),
            label: const Text('إضافة لون'),
          ),
          SwitchListTile(
            title: const Text('إخفاء المنتج عن الزبائن'),
            value: _hidden,
            onChanged: (v) => setState(() => _hidden = v),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              final name = _name.text.trim();
              if (name.isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('اكتب اسم المنتج أولاً.')));
                return;
              }
              final p = widget.product ??
                  Product(
                      id: 'p-${DateTime.now().millisecondsSinceEpoch}',
                      name: name);
              p.name = name;
              p.price = num.tryParse(_price.text.trim());
              p.priceNote = _priceNote.text.trim();
              p.description = _desc.text.trim();
              p.images = _images;
              p.colors = _colors;
              p.hidden = _hidden;
              Navigator.pop(context, p);
            },
            child: const Text('حفظ المنتج'),
          ),
          const SizedBox(height: 8),
          const Text(
            'الحفظ هنا على جوالك. لظهور التعديل عند الزبائن اضغط «نشر التعديلات» من الشاشة الرئيسية.',
            textAlign: TextAlign.center,
            style: TextStyle(color: kMuted, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- settings

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.store,
    required this.catalog,
    required this.onChanged,
    required this.onPulled,
  });
  final Store store;
  final Catalog catalog;
  final Future<void> Function() onChanged;
  final Future<void> Function(Catalog) onPulled;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final Map<String, TextEditingController> _c = {};
  bool busy = false;

  TextEditingController _ctrl(String key, String initial) =>
      _c.putIfAbsent(key, () => TextEditingController(text: initial));

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _snack(String msg) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  Widget _field(String key, String label, String initial,
      {String? hint, bool obscure = false, TextInputType? keyboard}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _ctrl(key, initial),
        obscureText: obscure,
        keyboardType: keyboard,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
  }

  Future<void> _saveContact() async {
    for (final key in [
      'name', 'subtitle', 'tagline', 'phone', 'whatsapp', 'instagram',
      'tiktok', 'snapchat', 'x', 'facebook', 'locationUrl', 'locationLabel',
    ]) {
      widget.catalog.store[key] = _ctrl(key, '').text.trim();
    }
    await widget.onChanged();
    _snack('حُفظت بيانات المحل على جوالك. انشرها من الشاشة الرئيسية.');
  }

  Future<void> _saveGithub() async {
    await widget.store.saveGithub(
      owner: _ctrl('owner', '').text,
      repo: _ctrl('repo', '').text,
      branch: _ctrl('branch', 'main').text,
      token: _ctrl('token', '').text,
    );
    _snack('حُفظت بيانات GitHub على جوالك فقط.');
  }

  Future<void> _pull() async {
    await _saveGithub();
    if (!widget.store.githubReady) {
      _snack('أكمل اسم الحساب والمستودع والتوكن أولاً.');
      return;
    }
    setState(() => busy = true);
    try {
      final fresh = await GithubSync(widget.store).pull();
      await widget.onPulled(fresh);
      _snack('تم جلب أحدث نسخة من المستودع.');
      if (mounted) Navigator.pop(context);
    } catch (_) {
      _snack('تعذّر الجلب: تأكد من الإنترنت والتوكن واسم المستودع.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _changePin() async {
    final pin = await showDialog<String>(
      context: context,
      builder: (_) => const PinDialog(firstTime: true),
    );
    if (pin != null && pin.isNotEmpty) {
      await widget.store.setPin(pin);
      _snack('تم تغيير رمز الإدارة.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.catalog.store;
    return Scaffold(
      appBar: AppBar(title: const Text('الإعدادات والمزامنة')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text('بيانات المحل وأزرار التواصل',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          const Text(
            'اترك أي رابط فارغاً وسيختفي زره من تطبيق الزبائن.',
            style: TextStyle(color: kMuted),
          ),
          const SizedBox(height: 16),
          _field('name', 'اسم المحل', s['name'] ?? ''),
          _field('subtitle', 'السطر الصغير تحت الاسم', s['subtitle'] ?? ''),
          _field('tagline', 'عبارة ترحيبية', s['tagline'] ?? ''),
          _field('phone', 'رقم الاتصال', s['phone'] ?? '',
              keyboard: TextInputType.phone),
          _field('whatsapp', 'رابط واتساب', s['whatsapp'] ?? '',
              hint: 'https://wa.me/9665…', keyboard: TextInputType.url),
          _field('instagram', 'رابط إنستجرام', s['instagram'] ?? '',
              keyboard: TextInputType.url),
          _field('tiktok', 'رابط تيك توك', s['tiktok'] ?? '',
              keyboard: TextInputType.url),
          _field('snapchat', 'رابط سناب شات', s['snapchat'] ?? '',
              keyboard: TextInputType.url),
          _field('x', 'رابط إكس', s['x'] ?? '', keyboard: TextInputType.url),
          _field('facebook', 'رابط فيسبوك', s['facebook'] ?? '',
              keyboard: TextInputType.url),
          _field('locationUrl', 'رابط موقع المحل على الخريطة',
              s['locationUrl'] ?? '',
              hint: 'الصق رابط خرائط جوجل هنا',
              keyboard: TextInputType.url),
          _field('locationLabel', 'نص زر الموقع', s['locationLabel'] ?? ''),
          FilledButton(
              onPressed: _saveContact,
              child: const Text('حفظ بيانات المحل')),
          const SizedBox(height: 36),
          const Text('المزامنة مع تطبيق الزبائن (GitHub)',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          const Text(
            'ببساطة: منتجاتك تعيش في ملف data.json داخل مستودع '
            'GitHub العام. تطبيق الزبائن يقرأه عند فتحه، وأنت تنشر '
            'تعديلاتك إليه من هنا.\n\n'
            '١) من إعدادات GitHub أنشئ توكن (Fine-grained) لمستودع '
            'alam-alshmagh فقط، بصلاحية Contents: Read and write.\n'
            '٢) الصق التوكن هنا. يبقى على جوالك فقط ولا يُرفع لأي مكان.\n'
            '٣) عدّل منتجاتك، ثم اضغط «نشر التعديلات» في الشاشة '
            'الرئيسية، وسيقرأ تطبيق الزبائن النسخة الجديدة عند فتحه.',
            style: TextStyle(height: 1.7, color: kInk),
          ),
          const SizedBox(height: 16),
          _field('owner', 'اسم حساب GitHub', widget.store.owner,
              hint: 'مثال: 15taif'),
          _field('repo', 'اسم المستودع', widget.store.repo,
              hint: 'مثال: alam-alshmagh'),
          _field('branch', 'الفرع', widget.store.branch),
          _field('token', 'التوكن (يبقى على جوالك)', widget.store.token,
              obscure: true),
          Row(children: [
            Expanded(
              child: FilledButton(
                  onPressed: _saveGithub,
                  child: const Text('حفظ بيانات GitHub')),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton(
                onPressed: busy ? null : _pull,
                child: Text(busy ? 'جاري الجلب…' : 'جلب أحدث نسخة'),
              ),
            ),
          ]),
          const SizedBox(height: 36),
          OutlinedButton.icon(
            onPressed: _changePin,
            icon: const Icon(Icons.pin_outlined),
            label: const Text('تغيير رمز الإدارة'),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

// ------------------------------------------------------- liquid glass nav

/// شريط تنقل سفلي زجاجي سائل مثل تطبيق دعوة لغير المسلمين:
/// كبسولة ضبابية شفافة تطفو فوق المحتوى، وعدسة زجاجية تنزلق
/// بمرونة (spring) وتتمدد مع سرعتها، وحافة مضيئة رقيقة بلا
/// لمعة مبالغ فيها. يدعم الضغط والسحب عبر الكبسولة.
class LiquidGlassNavBar extends StatefulWidget {
  const LiquidGlassNavBar({
    super.key,
    required this.index,
    required this.onSelected,
    required this.items,
  });
  final int index;
  final ValueChanged<int> onSelected;
  final List<(IconData, IconData, String)> items;
  @override
  State<LiquidGlassNavBar> createState() => _LiquidGlassNavBarState();
}

class _LiquidGlassNavBarState extends State<LiquidGlassNavBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _lens = AnimationController(
    vsync: this,
    lowerBound: -0.6,
    upperBound: 12,
    value: widget.index.toDouble(),
  );
  double? _drag;

  @override
  void didUpdateWidget(LiquidGlassNavBar old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index && _drag == null) _springTo(widget.index);
  }

  void _springTo(int target) {
    if (MediaQuery.of(context).disableAnimations) {
      _lens.value = target.toDouble();
      return;
    }
    _lens.animateWith(SpringSimulation(
      const SpringDescription(mass: 1, stiffness: 170, damping: 14),
      _lens.value,
      target.toDouble(),
      0,
    ));
  }

  @override
  void dispose() {
    _lens.dispose();
    super.dispose();
  }

  double _fractionAt(double dx, double width, bool rtl) {
    final raw = (dx / width).clamp(0.0, 1.0);
    final logical = rtl ? 1 - raw : raw;
    return logical * widget.items.length - 0.5;
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reduced = MediaQuery.of(context).disableAnimations;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                gradient: LinearGradient(
                  colors: [
                    Colors.white.withAlpha(168),
                    Colors.white.withAlpha(118),
                  ],
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                ),
                border: Border.all(
                    color: Colors.white.withAlpha(190), width: 1.1),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withAlpha(38),
                    blurRadius: 28,
                    spreadRadius: -8,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: SizedBox(
                height: 72,
                child: LayoutBuilder(builder: (context, constraints) {
                  final itemWidth =
                      constraints.maxWidth / widget.items.length;
                  const inset = 5.0;
                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onHorizontalDragStart: (d) {
                      _drag = _fractionAt(
                          d.localPosition.dx, constraints.maxWidth, rtl);
                      _lens.stop();
                      setState(() {});
                    },
                    onHorizontalDragUpdate: (d) => setState(() => _drag =
                        _fractionAt(
                            d.localPosition.dx, constraints.maxWidth, rtl)),
                    onHorizontalDragEnd: (_) {
                      final target = (_drag ?? widget.index.toDouble())
                          .round()
                          .clamp(0, widget.items.length - 1);
                      _lens.value = _drag ?? widget.index.toDouble();
                      _drag = null;
                      if (target != widget.index) {
                        HapticFeedback.selectionClick();
                        widget.onSelected(target);
                      }
                      _springTo(target);
                      setState(() {});
                    },
                    onHorizontalDragCancel: () {
                      _drag = null;
                      _springTo(widget.index);
                      setState(() {});
                    },
                    child: Stack(children: [
                      AnimatedBuilder(
                        animation: _lens,
                        builder: (context, _) {
                          final fraction = (_drag ?? _lens.value).clamp(
                              -0.35, widget.items.length - 0.65);
                          final speed =
                              reduced ? 0.0 : _lens.velocity.abs();
                          final stretch =
                              1 + (speed * 0.22).clamp(0, 0.65).toDouble();
                          final squash =
                              1 - (speed * 0.06).clamp(0, 0.18).toDouble();
                          final lensWidth = (itemWidth - inset * 2) * stretch;
                          final lensHeight = (72 - inset * 2) * squash;
                          final logicalLeft = fraction * itemWidth +
                              inset -
                              (lensWidth - (itemWidth - inset * 2)) / 2;
                          final left = rtl
                              ? constraints.maxWidth - logicalLeft - lensWidth
                              : logicalLeft;
                          return Positioned(
                            left: left,
                            top: inset + (72 - inset * 2 - lensHeight) / 2,
                            width: lensWidth,
                            height: lensHeight,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(28),
                              child: BackdropFilter(
                                filter:
                                    ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(28),
                                    gradient: LinearGradient(
                                      colors: [
                                        Colors.white.withAlpha(118),
                                        kBlue.withAlpha(30),
                                        Colors.white.withAlpha(72),
                                      ],
                                      begin: Alignment.topRight,
                                      end: Alignment.bottomLeft,
                                    ),
                                    border: Border.all(
                                        color: Colors.white.withAlpha(160)),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withAlpha(30),
                                        blurRadius: 16,
                                        spreadRadius: -4,
                                        offset: const Offset(0, 6),
                                      ),
                                    ],
                                  ),
                                  child: Align(
                                    alignment: const Alignment(0, -0.72),
                                    child: Container(
                                      width: lensWidth * 0.38,
                                      height: 2,
                                      decoration: BoxDecoration(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                        color: Colors.white.withAlpha(96),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                      Row(children: [
                        for (var i = 0; i < widget.items.length; i++)
                          Expanded(
                            child: Semantics(
                              button: true,
                              selected: i == widget.index,
                              label: widget.items[i].$3,
                              child: ExcludeSemantics(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(28),
                                  splashColor: kBlue.withAlpha(28),
                                  highlightColor: Colors.transparent,
                                  onTap: () {
                                    if (i != widget.index) {
                                      HapticFeedback.selectionClick();
                                      widget.onSelected(i);
                                    }
                                  },
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      AnimatedScale(
                                        scale:
                                            i == widget.index && !reduced
                                                ? 1.08
                                                : 1,
                                        duration:
                                            const Duration(milliseconds: 460),
                                        curve: Curves.easeOutBack,
                                        child: Icon(
                                          i == widget.index
                                              ? widget.items[i].$2
                                              : widget.items[i].$1,
                                          size: 22,
                                          color: i == widget.index
                                              ? kBlue
                                              : kMuted,
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.only(top: 2),
                                        child: Text(
                                          widget.items[i].$3,
                                          maxLines: 1,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            height: 1.25,
                                            fontWeight: i == widget.index
                                                ? FontWeight.w700
                                                : FontWeight.w500,
                                            color: i == widget.index
                                                ? kBlue
                                                : kMuted,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ]),
                    ]),
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
