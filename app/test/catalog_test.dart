import 'dart:convert';

import 'package:alam_alshmagh/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void phoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) async {
  // تحميل الأصول المدمجة يحتاج وقتاً حقيقياً خارج ساعة الاختبار الوهمية.
  await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pump(const Duration(milliseconds: 600));
}

void main() {
  test('catalog survives a JSON round trip', () {
    final catalog = Catalog.fromJson(jsonDecode('''
      {"store": {"name": "عالم الشماغ", "phone": "0502369172"},
       "categories": [{"id": "a", "name": "الأشمغة", "note": "", "hidden": false,
         "products": [{"id": "p1", "name": "شماغ أحمر", "price": null,
           "priceNote": "", "description": "", "image": "", "hidden": false},
          {"id": "p2", "name": "ساعة", "price": 115, "priceNote": "شامل الضريبة",
           "description": "", "images": ["images/x.jpg", "images/y.jpg"],
           "colors": [{"id": "c1", "name": "ذهبي", "hex": "#C8A15E",
             "images": ["images/g.jpg"], "price": null, "description": ""}],
           "hidden": true}]}]}
    ''') as Map<String, dynamic>);

    expect(catalog.store['name'], 'عالم الشماغ');
    expect(catalog.categories.single.products.length, 2);
    expect(catalog.categories.single.products.first.price, isNull);
    expect(catalog.categories.single.products.last.price, 115);

    final again = Catalog.fromJson(
        jsonDecode(catalog.encode()) as Map<String, dynamic>);
    expect(again.categories.single.products.last.hidden, isTrue);
    expect(again.categories.single.products.last.images.length, 2);
    expect(again.categories.single.products.last.colors.single.name, 'ذهبي');
  });

  testWidgets('customer app shows bundled categories immediately',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    phoneViewport(tester);
    await tester.pumpWidget(AlamApp(key: UniqueKey(), mode: AppMode.customer));
    // انتظر ظهور البيانات المدمجة فعلياً مهما تأخر تحميل الأصول.
    for (var i = 0;
        i < 15 && find.text('ابحث عن منتج…').evaluate().isEmpty;
        i++) {
      await settle(tester);
    }

    expect(find.text('عالم الشماغ'), findsWidgets);
    expect(find.text('ابحث عن منتج…'), findsOneWidget);
    expect(find.text('الأشمغة'), findsOneWidget);
    expect(find.byType(LiquidGlassNavBar), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 11));
  });

  testWidgets('admin lock screen shows pin fields and sets pin first time',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    phoneViewport(tester);
    await tester.pumpWidget(AlamApp(key: UniqueKey(), mode: AppMode.admin));
    await settle(tester);

    // حقول إدخال الرمز ظاهرة في شاشة القفل نفسها دون ضغط أي زر.
    expect(find.byKey(const Key('pin-field')), findsOneWidget);
    expect(find.byKey(const Key('pin-confirm-field')), findsOneWidget);
    expect(find.text('تعيين الرمز والدخول'), findsOneWidget);

    // رمز قصير: رسالة خطأ عربية واضحة ويبقى مقفلاً.
    await tester.enterText(find.byKey(const Key('pin-field')), '12');
    await tester.enterText(find.byKey(const Key('pin-confirm-field')), '12');
    await tester.tap(find.text('تعيين الرمز والدخول'));
    await settle(tester);
    expect(find.textContaining('الرمز قصير'), findsOneWidget);
    expect(find.byKey(const Key('pin-field')), findsOneWidget);

    // رمز صالح متطابق: يُعيَّن ويدخل الإدارة.
    await tester.enterText(find.byKey(const Key('pin-field')), 'Aa123456');
    await tester.enterText(
        find.byKey(const Key('pin-confirm-field')), 'Aa123456');
    await tester.tap(find.text('تعيين الرمز والدخول'));
    await settle(tester);
    expect(find.byKey(const Key('pin-field')), findsNothing);
    expect(find.byType(LiquidGlassNavBar), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  test('pin hashing is stable and not the pin itself', () {
    expect(hashPin('1234'), hashPin('1234'));
    expect(hashPin('1234'), isNot('1234'));
    expect(hashPin('1234'), isNot(hashPin('4321')));
  });
}
