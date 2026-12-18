import 'dart:convert';

import 'package:alam_alshmagh/main.dart';
import 'package:flutter_test/flutter_test.dart';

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

  test('pin hashing is stable and not the pin itself', () {
    expect(hashPin('1234'), hashPin('1234'));
    expect(hashPin('1234'), isNot('1234'));
    expect(hashPin('1234'), isNot(hashPin('4321')));
  });
}
