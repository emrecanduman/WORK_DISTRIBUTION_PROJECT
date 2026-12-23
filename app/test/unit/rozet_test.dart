import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gorev_akis/widgets/common_widgets.dart';

Widget _sar(Widget rozet) => MaterialApp(home: Scaffold(body: Center(child: rozet)));

void main() {
  group('OverdueBadge - gecikme bilgisi yalnızca renkle değil metinle de verilir (İOG-10)', () {
    testWidgets('ilk 24 saatte tam gün yazmaz', (tester) async {
      await tester.pumpWidget(_sar(const OverdueBadge(days: 0)));
      expect(find.text('! 1 günden az gecikti'), findsOneWidget);
    });

    testWidgets('2 gün gecikmede "! 2 gün gecikti" yazar', (tester) async {
      await tester.pumpWidget(_sar(const OverdueBadge(days: 2)));
      expect(find.text('! 2 gün gecikti'), findsOneWidget);
    });

    testWidgets('1 gün gecikmede "! 1 gün gecikti" yazar (sınır)', (tester) async {
      await tester.pumpWidget(_sar(const OverdueBadge(days: 1)));
      expect(find.text('! 1 gün gecikti'), findsOneWidget);
    });
  });

  group('RoleBadge - projedeki rol metinle gösterilir', () {
    testWidgets('proje üyesine "Üyesin" yazar', (tester) async {
      await tester.pumpWidget(_sar(const RoleBadge(isMember: true)));
      expect(find.text('Üyesin'), findsOneWidget);
      expect(find.text('İzleyicisin'), findsNothing);
    });

    testWidgets('üye olmayana "İzleyicisin" yazar', (tester) async {
      await tester.pumpWidget(_sar(const RoleBadge(isMember: false)));
      expect(find.text('İzleyicisin'), findsOneWidget);
      expect(find.text('Üyesin'), findsNothing);
    });
  });
}
