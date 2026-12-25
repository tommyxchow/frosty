import 'package:flutter_test/flutter_test.dart';
import 'package:frosty/models/category.dart';

import '../support/cases.dart';

void main() {
  runCases('records/categories', (c) {
    final page = CategoriesTwitch.fromJson(c.given['reply']);
    expect({
      'categories': [
        for (final category in page.data)
          {
            'id': category.id,
            'name': category.name,
            'boxArt': category.boxArtUrl,
          },
      ],
      'nextPage': page.pagination?['cursor'],
    }, c.then);
  });
}
