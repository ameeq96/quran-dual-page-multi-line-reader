import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:my_flutter_app/app/reader_localization.dart';
import 'package:my_flutter_app/features/quran_reader/presentation/widgets/reader_searchable_dropdown.dart';

Widget _app(Widget child, {TextDirection direction = TextDirection.ltr}) =>
    MaterialApp(
      home: Scaffold(
          body: Directionality(
              textDirection: direction,
              child: Padding(padding: const EdgeInsets.all(16), child: child))),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('alternate spellings and Surah prefix keep selection explicit', (tester) async {
    int? selected;
    await tester.pumpWidget(_app(ReaderSearchableDropdown<int>(initialValue:1,
      items:const [DropdownMenuItem(value:1,child:Text('Al-Fatihah')),DropdownMenuItem(value:55,child:Text('Ar-Rahman'))],
      onChanged:(value)=>selected=value)));
    await tester.tap(find.byType(ReaderSearchableDropdown<int>)); await tester.pumpAndSettle();
    for (final query in ['reh','Surah Rehman','رَحْمٰن']) {
      await tester.enterText(find.byType(TextField),query); await tester.pump();
      expect(find.widgetWithText(ListTile,'Ar-Rahman'),findsOneWidget);
      expect(find.widgetWithText(ListTile,'Al-Fatihah'),findsNothing);
      expect(selected,isNull);
    }
    await tester.tap(find.widgetWithText(ListTile,'Ar-Rahman')); await tester.pumpAndSettle();
    expect(selected,55);
  });

  testWidgets('selector semantics exclude surrounding card text', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
    await tester.pumpWidget(_app(Semantics(container: true, child: Column(
      children: [
        const Text('Reading preferences'),
        ReaderSearchableDropdown<int>(
          initialValue: 1,
          decoration: const InputDecoration(labelText: 'Surah'),
          items: const [DropdownMenuItem(value: 1, child: Text('Al-Fatihah'))],
          onChanged: (_) {},
        ),
        const Text('Unrelated card help'),
      ],
    ))));
    await tester.pumpAndSettle();
    final data = tester.getSemantics(find.descendant(
        of: find.byType(ReaderSearchableDropdown<int>),
        matching: find.byWidgetPredicate((widget) => widget is Semantics && widget.properties.button == true)).first)
        .getSemanticsData();
    expect(data.label, contains('Al-Fatihah'));
    expect(data.label, isNot(contains('Reading preferences')));
    expect(data.label, isNot(contains('Unrelated card help')));
    expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('filters by label and commits only the chosen value',
      (tester) async {
    int? result;
    await tester.pumpWidget(_app(ReaderSearchableDropdown<int>(
      initialValue: 1,
      decoration: const InputDecoration(labelText: 'Surah'),
      items: const [
        DropdownMenuItem(value: 1, child: Text('Al-Fatihah')),
        DropdownMenuItem(value: 2, child: Text('Al-Baqarah')),
        DropdownMenuItem(value: 3, child: Text('Ali Imran')),
      ],
      onChanged: (value) => result = value,
    )));
    await tester.tap(find.byType(ReaderSearchableDropdown<int>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'BAQ');
    await tester.pump();
    expect(
        find.descendant(
            of: find.byType(Dialog), matching: find.text('Al-Fatihah')),
        findsNothing);
    expect(find.text('Al-Baqarah'), findsOneWidget);
    expect(result, isNull);
    await tester.tap(find.text('Al-Baqarah'));
    await tester.pumpAndSettle();
    expect(result, 2);
    expect(find.byType(Dialog), findsNothing);
    expect(find.text('Al-Baqarah'), findsOneWidget);
  });

  testWidgets('Arabic search ignores vowels and handles no results and cancel',
      (tester) async {
    String? result;
    await tester.pumpWidget(_app(
        ReaderSearchableDropdown<String>(
          initialValue: 'one',
          items: const [
            DropdownMenuItem(value: 'one', child: Text('الفَاتِحَة')),
            DropdownMenuItem(value: 'two', child: Text('البَقَرَة')),
          ],
          onChanged: (value) => result = value,
        ),
        direction: TextDirection.rtl));
    await tester.tap(find.byType(ReaderSearchableDropdown<String>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'البقر');
    await tester.pump();
    expect(find.text('البَقَرَة'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'not present');
    await tester.pump();
    expect(find.text('No results found'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(result, isNull);
    expect(find.text('الفَاتِحَة'), findsOneWidget);
  });

  testWidgets('disabled fields and disabled options cannot change settings',
      (tester) async {
    final items = [
      const DropdownMenuItem(value: 1, child: Text('Enabled')),
      const DropdownMenuItem(value: 2, enabled: false, child: Text('Disabled')),
    ];
    await tester.pumpWidget(_app(ReaderSearchableDropdown<int>(
      initialValue: 1,
      items: items,
      onChanged: null,
    )));
    await tester.tap(find.byType(ReaderSearchableDropdown<int>));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsNothing);
    int? selected;
    await tester.pumpWidget(_app(ReaderSearchableDropdown<int>(
      initialValue: 1,
      items: items,
      onChanged: (v) => selected = v,
    )));
    await tester.tap(find.byType(ReaderSearchableDropdown<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disabled'));
    await tester.pump();
    expect(selected, isNull);
    expect(find.byType(Dialog), findsOneWidget);
  });

  testWidgets('boolean false selection, external updates and form reset work',
      (tester) async {
    final formKey = GlobalKey<FormState>();
    bool? selected;
    Widget host(bool initial) => _app(Form(
        key: formKey,
        child: ReaderSearchableDropdown<bool>(
          initialValue: initial,
          items: const [
            DropdownMenuItem(value: true, child: Text('On')),
            DropdownMenuItem(value: false, child: Text('Off')),
          ],
          onChanged: (value) => selected = value,
        )));
    await tester.pumpWidget(host(true));
    await tester.tap(find.byType(ReaderSearchableDropdown<bool>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(selected, false);
    formKey.currentState!.reset();
    await tester.pump();
    expect(selected, true);
    expect(find.text('On'), findsOneWidget);
    await tester.pumpWidget(host(false));
    expect(find.text('Off'), findsOneWidget);
  });

  testWidgets('long list searches all options and preserves selected builders',
      (tester) async {
    int? selected;
    await tester.pumpWidget(_app(ReaderSearchableDropdown<int>(
      initialValue: 1,
      selectedItemBuilder: (_) =>
          List.generate(114, (i) => Text('Selected ${i + 1}')),
      items: List.generate(114,
          (i) => DropdownMenuItem(value: i + 1, child: Text('Surah ${i + 1}'))),
      onChanged: (v) => selected = v,
    )));
    expect(find.text('Selected 1'), findsOneWidget);
    await tester.tap(find.byType(ReaderSearchableDropdown<int>));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '114');
    await tester.pump();
    await tester.tap(find.text('Surah 114'));
    await tester.pumpAndSettle();
    expect(selected, 114);
    expect(find.text('Selected 114'), findsOneWidget);
  });

  testWidgets('RTL large text and keyboard fit a small screen', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.runAsync(
        () => ReaderLocalization.instance.setLanguage(ReaderLanguage.urdu));
    addTearDown(() => tester.runAsync(
        () => ReaderLocalization.instance.setLanguage(ReaderLanguage.english)));
    await tester.pumpWidget(MaterialApp(
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!),
      home: Scaffold(
          body: ReaderSearchableDropdown<int>(
        decoration: const InputDecoration(labelText: 'سورت منتخب کریں'),
        items: const [DropdownMenuItem(value: 1, child: Text('الفاتحة'))],
        onChanged: (_) {},
      )),
    ));
    await tester.tap(find.byType(ReaderSearchableDropdown<int>));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(find.text('تلاش کریں'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('landscape keyboard does not overflow the selector',
      (tester) async {
    tester.view.physicalSize = const Size(740, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpWidget(_app(ReaderSearchableDropdown<int>(
      items: const [DropdownMenuItem(value: 1, child: Text('First option'))],
      onChanged: (_) {},
    )));
    await tester.tap(find.byType(ReaderSearchableDropdown<int>));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 180);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
