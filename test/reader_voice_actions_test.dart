import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_flutter_app/core/services/reader_voice_actions.dart';

void main() {
  testWidgets('spoken numbers and partial Surah names select only one current option', (tester) async {
    final actions=ReaderVoiceActions()..enable();addTearDown(actions.dispose);
    final tapped=<int>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Column(children:[
      TextButton(onPressed:()=>tapped.add(2),child:const Text('2. Sayakool')),
      TextButton(onPressed:()=>tapped.add(13),child:const Text("13. Ar-Ra'd")),
    ]))));await tester.pump();
    expect(await actions.perform(actions.match('دو',actions.collect())!),isTrue);await tester.pump();
    expect(await actions.perform(actions.match('raad',actions.collect())!),isTrue);await tester.pump();
    expect(tapped,[2,13]);
    actions.dispose();
  });
  testWidgets('percentage commands reach slider endpoints and reject out-of-range requests', (tester) async {
    final actions=ReaderVoiceActions()..enable();addTearDown(actions.dispose);var level=.5;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:StatefulBuilder(builder:(_,update)=>
      Semantics(label:'Brightness',child:Slider(value:level,divisions:10,onChanged:(value)=>update(()=>level=value)))))));
    await tester.pump();
    final maximum=actions.perform(actions.match('set Brightness to 100 percent',actions.collect())!,request:'set Brightness to 100 percent');
    await tester.pumpAndSettle();expect(await maximum,isTrue);expect(level,1);
    final minimum=actions.perform(actions.match('Brightness 0',actions.collect())!,request:'Brightness 0');
    await tester.pumpAndSettle();expect(await minimum,isTrue);expect(level,0);
    expect(actions.match('Brightness 101',actions.collect()),isNull);
    actions.dispose();
  });
  testWidgets('voice catalogue excludes hidden, disabled and password controls, not collecting input values', (tester) async {
    final actions = ReaderVoiceActions()..enable();
    addTearDown(actions.dispose);
    final input = TextEditingController(text:'private search value');
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      TextButton(onPressed: () {}, child: const Text('Visible')),
      const TextButton(onPressed: null, child: Text('Disabled')),
      Offstage(child: TextButton(onPressed: () {}, child: const Text('Hidden'))),
      TextField(controller: input, decoration: const InputDecoration(labelText:'Search')),
      const TextField(obscureText: true, decoration: InputDecoration(labelText:'Password')),
    ]))));
    await tester.pump();
    final labels = actions.collect().map((item) => item.choice.label).join('|');
    expect(labels, contains('Visible')); expect(labels, isNot(contains('Disabled')));
    expect(labels, isNot(contains('Hidden'))); expect(labels, isNot(contains('Password')));
    expect(labels, isNot(contains('private search value')));
    await tester.pumpWidget(const SizedBox()); input.dispose(); actions.dispose();
  });
  testWidgets('local labels support Urdu/Arabic, reject ambiguous labels and never execute stale nodes', (tester) async {
    final actions = ReaderVoiceActions()..enable(); addTearDown(actions.dispose);
    var taps = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [
      TextButton(onPressed: () { taps++; }, child: const Text('ترتیبات')),
      TextButton(onPressed: () {}, child: const Text('الإعدادات')),
      for (var i=0;i<2;i++) TextButton(onPressed: () {}, child: const Text('Edit')),
    ])))); await tester.pump();
    final choices = actions.collect();
    final selected = actions.match('ترتیبات کھول دو', choices)!;
    expect(actions.match('افتح الإعدادات', choices), isNotNull);
    expect(actions.match('Edit', choices), isNull);
    expect(actions.match('second Edit', choices), isNotNull);
    expect(await actions.perform(selected), isTrue); await tester.pump(); expect(taps,1);
    final stamp = actions.screenStamp();
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Another screen')))); await tester.pump();
    expect(actions.screenStamp(), isNot(stamp)); expect(await actions.perform(selected), isFalse); expect(taps,1);
    actions.dispose();
  });
  testWidgets('search text, toggle and slider actions use the real enabled controls', (tester) async {
    final actions = ReaderVoiceActions()..enable(); addTearDown(actions.dispose);
    final input = TextEditingController(); var checked = false; var level = .5;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: StatefulBuilder(builder: (context, update) => Column(children: [
      TextField(controller: input, decoration: const InputDecoration(labelText:'Search')),
      SwitchListTile(title: const Text('Reminders'), subtitle: Text('Reminder context. '*12), value: checked, onChanged: (value) => update(() => checked=value)),
      Semantics(label:'Brightness', child: Slider(value:level, onChanged:(value) => update(() => level=value))),
    ]))))); await tester.pump();
    final search = actions.collect().firstWhere((item) => item.choice.kind == 'setText');
    final setting = actions.perform(search, value:'الرحمن'); await tester.pump();
    expect(await setting, isTrue); await tester.pump(); expect(input.text,'الرحمن');
    final toggle = actions.match('Reminders', actions.collect())!;
    expect(await actions.perform(toggle), isTrue); await tester.pump(); expect(checked,isTrue);
    expect(await actions.perform(actions.match('Reminders',actions.collect())!,request:'enable Reminders'),isTrue);
    await tester.pump(); expect(checked,isTrue);
    expect(await actions.perform(actions.match('click on Reminders',actions.collect())!,request:'click on Reminders'),isTrue);
    await tester.pump(); expect(checked,isFalse);
    expect(await actions.perform(actions.match('Reminders',actions.collect())!,request:'Reminders بند کرو'),isTrue);
    await tester.pump(); expect(checked,isFalse);
    expect(await actions.perform(actions.match('Reminders',actions.collect())!,request:'تعطيل Reminders'),isTrue);
    await tester.pump(); expect(checked,isFalse);
    final slider = actions.collect().firstWhere((item) => item.choice.kind == 'increase');
    await actions.perform(slider); await tester.pump(); expect(level,greaterThan(.5));
    await tester.pumpWidget(const SizedBox()); input.dispose(); actions.dispose();
  });
}
