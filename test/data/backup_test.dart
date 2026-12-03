import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/core/constants.dart';
import 'package:heisenbudget/data/backup/backup_data.dart';
import 'package:heisenbudget/data/backup/backup_service.dart';
import 'package:heisenbudget/data/database/app_database.dart';
import 'package:heisenbudget/data/repositories/category_repository.dart';
import 'package:heisenbudget/data/recurring/recurring_service.dart';
import 'package:heisenbudget/data/repositories/favorite_repository.dart';
import 'package:heisenbudget/data/repositories/recurring_repository.dart';
import 'package:heisenbudget/data/repositories/settings_repository.dart';
import 'package:heisenbudget/data/repositories/transaction_repository.dart';
import 'package:heisenbudget/domain/recurrence.dart';
import 'package:heisenbudget/domain/transaction_type.dart';
import 'package:shared_preferences/shared_preferences.dart';

Uint8List bytesOf(Object json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

/// A small valid backup as a map, to be broken one field at a time.
Map<String, Object?> validBackup() => {
  'app': 'heisenbudget',
  'format': 1,
  'exportedAt': '2026-10-25T12:00:00Z',
  'settings': {'currency': 'BDT', 'themeMode': 'dark'},
  'categories': <Object?>[
    {'id': 1, 'name': 'Food', 'type': 'expense', 'icon': 'restaurant'},
    {'id': 2, 'name': 'Salary', 'type': 'income', 'icon': 'salary'},
  ],
  'transactions': <Object?>[
    {
      'id': 1,
      'amountCents': 1250,
      'type': 'expense',
      'date': '2026-10-05',
      'categoryId': 1,
      'note': 'Lunch',
      'createdAt': '2026-10-05T08:00:00Z',
      'updatedAt': '2026-10-05T08:00:00Z',
    },
  ],
};

Map<String, Object?> txOf(Map<String, Object?> b) =>
    (b['transactions']! as List).first as Map<String, Object?>;
Map<String, Object?> catOf(Map<String, Object?> b, [int i = 0]) =>
    (b['categories']! as List)[i] as Map<String, Object?>;

void main() {
  // Each test makes its own in-memory databases on purpose.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('BackupData.parse', () {
    test('reads a valid backup', () {
      final data = BackupData.parse(bytesOf(validBackup()));
      expect(data.categories, hasLength(2));
      expect(data.transactions.single.amountCents, 1250);
      expect(data.transactions.single.note, 'Lunch');
      expect(data.settings.currency, 'BDT');
      expect(data.exportedAt.toUtc(), DateTime.utc(2026, 10, 25, 12));
    });

    test('accepts a leading byte-order mark', () {
      final withBom = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...bytesOf(validBackup()),
      ]);
      expect(BackupData.parse(withBom).transactions, hasLength(1));
    });

    test('a blank note becomes null and a missing icon the general one', () {
      final b = validBackup();
      txOf(b)['note'] = '   ';
      catOf(b).remove('icon');
      final data = BackupData.parse(bytesOf(b));
      expect(data.transactions.single.note, isNull);
      expect(data.categories.first.icon, 'category');
    });

    void rejects(String why, void Function(Map<String, Object?> b) break_) {
      test('rejects: $why', () {
        final b = validBackup();
        break_(b);
        expect(
          () => BackupData.parse(bytesOf(b)),
          throwsA(isA<BackupFormatException>()),
        );
      });
    }

    rejects('another app', (b) => b['app'] = 'something-else');
    rejects('no format number', (b) => b.remove('format'));
    rejects('format 0', (b) => b['format'] = 0);
    rejects('no categories list', (b) => b.remove('categories'));
    rejects('no transactions list', (b) => b.remove('transactions'));
    rejects('repeated category id', (b) => catOf(b, 1)['id'] = 1);
    rejects('category without a name', (b) => catOf(b)['name'] = '  ');
    rejects('unknown category type', (b) => catOf(b)['type'] = 'loan');
    rejects('a protected category that is not Other', (b) {
      catOf(b)['isProtected'] = true;
    });
    test('accepts the protected Other of each type', () {
      final b = validBackup();
      (b['categories']! as List).addAll([
        {'id': 3, 'name': 'Other', 'type': 'expense', 'isProtected': true},
        {'id': 4, 'name': 'Other', 'type': 'income', 'isProtected': true},
      ]);
      final data = BackupData.parse(bytesOf(b));
      expect(data.categories.where((c) => c.isProtected), hasLength(2));
    });
    rejects('same name in the same type, any case', (b) {
      (b['categories']! as List).add({
        'id': 3,
        'name': 'FOOD',
        'type': 'expense',
      });
    });
    rejects('zero amount', (b) => txOf(b)['amountCents'] = 0);
    rejects('negative amount', (b) => txOf(b)['amountCents'] = -5);
    rejects('amount above the limit', (b) {
      txOf(b)['amountCents'] = maxAmountCents + 1;
    });
    rejects('amount as text', (b) => txOf(b)['amountCents'] = '12.50');
    rejects('amount as a decimal', (b) => txOf(b)['amountCents'] = 12.5);
    rejects('a day that does not exist', (b) => txOf(b)['date'] = '2026-02-31');
    rejects('a date in the wrong shape', (b) => txOf(b)['date'] = '5/10/2026');
    rejects('a year out of range', (b) => txOf(b)['date'] = '0001-01-01');
    rejects('a year before 1900', (b) => txOf(b)['date'] = '1899-12-31');
    rejects('a year after 2999', (b) => txOf(b)['date'] = '3000-01-01');
    test('accepts the first and last days of the allowed years', () {
      for (final date in ['1900-01-01', '2999-12-31']) {
        final b = validBackup();
        txOf(b)['date'] = date;
        expect(BackupData.parse(bytesOf(b)).transactions.single.date, date);
      }
    });
    rejects(
      'a category name over the stored limit',
      (b) => catOf(b)['name'] = 'x' * (maxCategoryNameLength + 1),
    );
    test('accepts a category name at the stored limit', () {
      final b = validBackup();
      catOf(b)['name'] = 'x' * maxCategoryNameLength;
      final data = BackupData.parse(bytesOf(b));
      expect(data.categories.first.name, hasLength(maxCategoryNameLength));
    });
    rejects('unknown category id', (b) => txOf(b)['categoryId'] = 99);
    rejects('category of the other type', (b) => txOf(b)['categoryId'] = 2);
    rejects('note over the limit', (b) {
      txOf(b)['note'] = 'x' * (maxNoteLength + 1);
    });
    rejects('note that is not text', (b) => txOf(b)['note'] = 5);
    rejects('bad timestamp', (b) => txOf(b)['createdAt'] = 'yesterday');
    rejects('repeated transaction id', (b) {
      (b['transactions']! as List).add(Map.of(txOf(b)));
    });
    rejects('a transaction that is not an object', (b) {
      (b['transactions']! as List).add(5);
    });

    test(
      'rejects text that is not JSON, JSON that is not an object, and binary',
      () {
        for (final bad in [
          Uint8List.fromList(utf8.encode('not json')),
          Uint8List.fromList(utf8.encode('[1,2,3]')),
          Uint8List.fromList([0xFF, 0xFE, 0x00, 0x80]),
          Uint8List(0),
        ]) {
          expect(
            () => BackupData.parse(bad),
            throwsA(isA<BackupFormatException>()),
          );
        }
      },
    );

    test('rejects a backup from a newer format, saying so', () {
      final b = validBackup()..['format'] = backupFormatVersion + 1;
      expect(
        () => BackupData.parse(bytesOf(b)),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            contains('newer version'),
          ),
        ),
      );
    });

    test('rejects a file that is far too large', () {
      expect(
        () => BackupData.parse(Uint8List(maxBackupBytes + 1)),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test('ignores settings it does not understand', () {
      final b = validBackup();
      b['settings'] = {
        'currency': 'ZZZ',
        'themeMode': 'neon',
        'accent': 7,
        'textFont': 'comic',
        'labFlavor': 'yes',
        'openingBalanceCents': maxAmountCents + 1,
        'weekMode': 'lunar',
        'weekStartDay': 9,
        'somethingNew': true,
      };
      final s = BackupData.parse(bytesOf(b)).settings;
      expect(s.toJson().values, everyElement(isNull));
    });

    test('a missing settings block is fine', () {
      final b = validBackup()..remove('settings');
      expect(BackupData.parse(bytesOf(b)).settings.currency, isNull);
    });
  });

  group('restore when only the settings step fails', () {
    test('says the data was restored, and it was', () async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final service = BackupService(
        db,
        _FailingSettings(await SharedPreferences.getInstance()),
      );
      await expectLater(
        service.restore(BackupData.parse(bytesOf(validBackup()))),
        throwsA(
          isA<BackupFormatException>().having(
            (e) => e.message,
            'message',
            contains('Your data was restored'),
          ),
        ),
      );
      expect(await TransactionRepository(db).getAll(), hasLength(1));
    });
  });

  group('snapshot and restore', () {
    late AppDatabase db;
    late SettingsRepository settings;
    late BackupService service;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      db = AppDatabase.memory();
      settings = SettingsRepository(
        await SharedPreferences.getInstance(),
        defaultCurrency: 'USD',
      );
      service = BackupService(db, settings);
    });

    tearDown(() => db.close());

    Future<void> fillWithData() async {
      final cats = CategoryRepository(db);
      final txs = TransactionRepository(db);
      final pets = await cats.add(
        'Pets',
        TransactionType.expense,
        icon: 'pets',
      );
      final all = await cats.watchAll().first;
      final food = all.firstWhere((c) => c.name == 'Food');
      final salary = all.firstWhere((c) => c.name == 'Salary');
      await cats.archive(food.id);
      Future<void> add(
        int cents,
        TransactionType t,
        int cat,
        String date, [
        String? note,
      ]) {
        return txs.add(
          TransactionInput(
            amountCents: cents,
            type: t,
            date: DateTime.parse(date),
            categoryId: cat,
            note: note,
          ),
        );
      }

      await add(
        1250,
        TransactionType.expense,
        food.id,
        '2026-10-05',
        'Lunch, "fancy"\nsecond line ৳',
      );
      await add(99, TransactionType.expense, pets.id, '2026-10-06');
      await add(500000, TransactionType.income, salary.id, '2026-10-01');
      await settings.setCurrencyCode('BDT');
      await settings.setOpeningBalanceCents(123456);
      await settings.setLabFlavor(false);
      await settings.setWeekStartDay(3);
    }

    test('a backup restores to an empty app exactly, ids included', () async {
      await fillWithData();
      final before = await service.snapshot(now: DateTime.utc(2026, 10, 25));
      final text = before.encode();

      final other = AppDatabase.memory();
      addTearDown(other.close);
      SharedPreferences.setMockInitialValues({});
      final otherSettings = SettingsRepository(
        await SharedPreferences.getInstance(),
        defaultCurrency: 'USD',
      );
      final target = BackupService(other, otherSettings);
      await target.restore(
        BackupData.parse(Uint8List.fromList(utf8.encode(text))),
      );

      final after = await target.snapshot(now: DateTime.utc(2026, 10, 25));
      expect(after.categories, before.categories);
      expect(after.transactions.length, before.transactions.length);
      for (var i = 0; i < before.transactions.length; i++) {
        final a = after.transactions[i];
        final b = before.transactions[i];
        expect(
          (a.id, a.amountCents, a.type, a.date, a.categoryId, a.note),
          (b.id, b.amountCents, b.type, b.date, b.categoryId, b.note),
        );
        expect(a.createdAt.isAtSameMomentAs(b.createdAt), isTrue);
      }
      final s = otherSettings.load();
      expect(s.currency.code, 'BDT');
      expect(s.openingBalanceCents, 123456);
      expect(s.labFlavor, isFalse);
      expect(s.weekStartDay, 3);
      expect(s.onboardingDone, isTrue);
    });

    test('restoring replaces what was there and leaves no old rows', () async {
      await fillWithData();
      final backup = await service.snapshot(now: DateTime.utc(2026, 10, 25));

      // Change things after the backup was taken.
      final txs = TransactionRepository(db);
      final cats = CategoryRepository(db);
      final extra = await cats.add('Gadgets', TransactionType.expense);
      await txs.add(
        TransactionInput(
          amountCents: 777,
          type: TransactionType.expense,
          date: DateTime(2026, 10, 20),
          categoryId: extra.id,
        ),
      );

      await service.restore(backup);
      final now = await service.snapshot(now: DateTime.utc(2026, 10, 25));
      expect(now.categories.map((c) => c.name), isNot(contains('Gadgets')));
      expect(now.transactions.map((t) => t.amountCents), [1250, 99, 500000]);
    });

    test('new rows after a restore get ids above the restored ones', () async {
      await fillWithData();
      final backup = await service.snapshot(now: DateTime.utc(2026, 10, 25));
      await service.restore(backup);
      final cat = backup.categories.last;
      final newId = await TransactionRepository(db).add(
        TransactionInput(
          amountCents: 1,
          type: cat.type,
          date: DateTime(2026, 10, 25),
          categoryId: cat.id,
        ),
      );
      expect(newId, greaterThan(backup.transactions.last.id));
    });

    test(
      'restore forgets last-used categories and marks the tour done',
      () async {
        await settings.setLastCategory(TransactionType.expense, 4);
        await settings.setLastCategory(TransactionType.income, 11);
        await service.restore(BackupData.parse(bytesOf(validBackup())));
        final s = settings.load();
        expect(s.lastExpenseCategoryId, isNull);
        expect(s.lastIncomeCategoryId, isNull);
        expect(s.onboardingDone, isTrue);
      },
    );

    test('settings missing from the file are left as they are', () async {
      await settings.setAccent(settings.load().accent);
      await settings.setOpeningBalanceCents(4200);
      final b = validBackup()..['settings'] = <String, Object?>{};
      await service.restore(BackupData.parse(bytesOf(b)));
      expect(settings.load().openingBalanceCents, 4200);
    });

    test('a restore that fails half-way changes nothing', () async {
      await fillWithData();
      final before = await service.snapshot(now: DateTime.utc(2026, 10, 25));

      // Bypass parsing to force a database error: a transaction that points
      // at a category that is not in the file.
      final broken = BackupData(
        exportedAt: DateTime.utc(2026, 10, 25),
        settings: const BackupSettings(currency: 'EUR'),
        categories: [before.categories.first],
        recurringRules: const [],
        favorites: const [],
        budgetLimits: const [],
        transactions: [
          TransactionRow(
            id: 1,
            amountCents: 100,
            type: TransactionType.expense,
            date: '2026-10-01',
            categoryId: 9999,
            note: null,
            createdAt: DateTime.utc(2026, 10, 1),
            updatedAt: DateTime.utc(2026, 10, 1),
          ),
        ],
      );
      await expectLater(service.restore(broken), throwsA(anything));

      final after = await service.snapshot(now: DateTime.utc(2026, 10, 25));
      expect(after.categories, before.categories);
      expect(after.transactions, before.transactions);
      expect(
        settings.load().currency.code,
        'BDT',
        reason: 'settings untouched',
      );
    });

    test('the file starts with the app id and a format number', () async {
      final text = (await service.snapshot(now: DateTime.utc(2026, 10, 25)))
          .encode();
      final json = jsonDecode(text) as Map<String, Object?>;
      expect(json['app'], 'heisenbudget');
      expect(json['format'], backupFormatVersion);
      expect(
        json.keys,
        containsAll(['settings', 'categories', 'transactions']),
      );
    });
  });

  group('repeating rules in backups', () {
    Map<String, Object?> withRule() {
      final b = validBackup();
      b['recurringRules'] = <Object?>[
        {
          'id': 4,
          'amountCents': 1250,
          'type': 'expense',
          'categoryId': 1,
          'note': 'Lunch club',
          'unit': 'week',
          'interval': 2,
          'startDate': '2026-10-05',
          'endDate': '2027-01-01',
          'isActive': false,
          'nextIndex': 3,
          'createdAt': '2026-10-05T08:00:00Z',
        },
      ];
      txOf(b)['recurringRuleId'] = 4;
      return b;
    }

    Map<String, Object?> ruleOf(Map<String, Object?> b) =>
        (b['recurringRules']! as List).first as Map<String, Object?>;

    test('reads a rule and the transaction linked to it', () {
      final data = BackupData.parse(bytesOf(withRule()));
      final rule = data.recurringRules.single;
      expect(rule.unit, RecurrenceUnit.week);
      expect(rule.interval, 2);
      expect(rule.isActive, isFalse);
      expect(rule.nextIndex, 3);
      expect(rule.endDate, '2027-01-01');
      expect(data.transactions.single.recurringRuleId, 4);
    });

    test('a backup from before repeating rules still restores, with none', () {
      final data = BackupData.parse(bytesOf(validBackup()));
      expect(data.recurringRules, isEmpty);
      expect(data.transactions.single.recurringRuleId, isNull);
    });

    void rejects(String why, void Function(Map<String, Object?> b) break_) {
      test('rejects: $why', () {
        final b = withRule();
        break_(b);
        expect(
          () => BackupData.parse(bytesOf(b)),
          throwsA(isA<BackupFormatException>()),
        );
      });
    }

    rejects('rules that are not a list', (b) => b['recurringRules'] = 5);
    rejects('two transactions of one rule on one day', (b) {
      (b['transactions']! as List).add({...txOf(b), 'id': 2});
    });
    rejects(
      'a schedule position thousands of years away',
      (b) => ruleOf(b)['nextIndex'] = 100000000,
    );
    rejects('a negative schedule position', (b) => ruleOf(b)['nextIndex'] = -1);
    test('a far but valid schedule position is accepted', () {
      final b = withRule();
      ruleOf(b)['nextIndex'] = 2000; // every 2 weeks, about 77 years
      expect(
        BackupData.parse(bytesOf(b)).recurringRules.single.nextIndex,
        2000,
      );
    });
    test('the schedule limit keeps every date representable', () {
      for (final unit in RecurrenceUnit.values) {
        var k = 0;
        while (scheduleIndexInRange(unit, 365, k + 1)) {
          k++;
          if (k > 100000) break;
        }
        final rule = Recurrence(
          unit: unit,
          interval: 365,
          start: DateTime(2999, 12, 31),
        );
        // The last allowed position still builds a real date.
        expect(rule.rawOccurrence(k).year, lessThan(300000));
      }
    });
    rejects('a repeated rule id', (b) {
      (b['recurringRules']! as List).add(Map.of(ruleOf(b)));
    });
    rejects(
      'a rule with an unknown category',
      (b) => ruleOf(b)['categoryId'] = 99,
    );
    rejects(
      'a rule whose category is the other type',
      (b) => ruleOf(b)['categoryId'] = 2,
    );
    rejects('a zero amount', (b) => ruleOf(b)['amountCents'] = 0);
    rejects('an unknown unit', (b) => ruleOf(b)['unit'] = 'fortnight');
    rejects('interval 0', (b) => ruleOf(b)['interval'] = 0);
    rejects('interval 366', (b) => ruleOf(b)['interval'] = 366);
    rejects(
      'a start date that is not real',
      (b) => ruleOf(b)['startDate'] = '2026-02-30',
    );
    rejects(
      'an end date before the start',
      (b) => ruleOf(b)['endDate'] = '2026-10-04',
    );
    rejects('a negative position', (b) => ruleOf(b)['nextIndex'] = -1);
    rejects(
      'a transaction pointing at a missing rule',
      (b) => txOf(b)['recurringRuleId'] = 9,
    );
    rejects('two transactions of one rule on one day', (b) {
      final second = Map<String, Object?>.of(txOf(b))..['id'] = 2;
      (b['transactions']! as List).add(second);
    });

    test('a rule can have several transactions on different days', () {
      final b = withRule();
      final second = Map<String, Object?>.of(txOf(b))
        ..['id'] = 2
        ..['date'] = '2026-10-19';
      (b['transactions']! as List).add(second);
      expect(BackupData.parse(bytesOf(b)).transactions, hasLength(2));
    });

    group('with a database', () {
      late AppDatabase db;
      late SettingsRepository settings;
      late BackupService service;

      setUp(() async {
        SharedPreferences.setMockInitialValues({});
        db = AppDatabase.memory();
        settings = SettingsRepository(
          await SharedPreferences.getInstance(),
          defaultCurrency: 'USD',
        );
        service = BackupService(db, settings);
      });
      tearDown(() => db.close());

      Future<void> addRule() async {
        final all = await CategoryRepository(db).watchAll().first;
        final rent = all.firstWhere((c) => c.name == 'Rent');
        await RecurringRepository(db).addWithRule(
          TransactionInput(
            amountCents: 120000,
            type: TransactionType.expense,
            date: DateTime(2026, 9, 1),
            categoryId: rent.id,
            note: 'Flat',
          ),
          RecurringInput(
            amountCents: 120000,
            type: TransactionType.expense,
            categoryId: rent.id,
            note: 'Flat',
            unit: RecurrenceUnit.month,
            interval: 1,
            start: DateTime(2026, 9, 1),
          ),
        );
        await RecurringService(db).catchUp(DateTime(2026, 10, 15));
      }

      test('rules and their links survive a backup and restore', () async {
        await addRule();
        final before = await service.snapshot(now: DateTime.utc(2026, 10, 25));
        final text = before.encode();

        final other = AppDatabase.memory();
        addTearDown(other.close);
        SharedPreferences.setMockInitialValues({});
        final target = BackupService(
          other,
          SettingsRepository(
            await SharedPreferences.getInstance(),
            defaultCurrency: 'USD',
          ),
        );
        await target.restore(
          BackupData.parse(Uint8List.fromList(utf8.encode(text))),
        );
        final after = await target.snapshot(now: DateTime.utc(2026, 10, 25));

        expect(after.recurringRules.length, 1);
        final a = after.recurringRules.single;
        final b = before.recurringRules.single;
        expect(
          (
            a.id,
            a.amountCents,
            a.unit,
            a.interval,
            a.startDate,
            a.nextIndex,
            a.isActive,
          ),
          (
            b.id,
            b.amountCents,
            b.unit,
            b.interval,
            b.startDate,
            b.nextIndex,
            b.isActive,
          ),
        );
        expect(
          after.transactions.map((t) => t.recurringRuleId),
          before.transactions.map((t) => t.recurringRuleId),
        );
        expect(after.transactions.map((t) => t.recurringRuleId).toSet(), {
          a.id,
        });
      });

      test('restoring replaces the rules that were there', () async {
        await addRule();
        final withRules = await service.snapshot(
          now: DateTime.utc(2026, 10, 25),
        );
        // A backup with no rules wipes the existing one.
        await service.restore(BackupData.parse(bytesOf(validBackup())));
        expect(await db.select(db.recurringRules).get(), isEmpty);
        // And a backup with the rule brings it back, links included.
        await service.restore(withRules);
        expect(await db.select(db.recurringRules).get(), hasLength(1));
        final linked = (await db.select(db.transactions).get()).where(
          (t) => t.recurringRuleId != null,
        );
        expect(linked, hasLength(withRules.transactions.length));
      });

      test(
        'after a restore the next catch-up continues without duplicates',
        () async {
          await addRule();
          final snap = await service.snapshot(now: DateTime.utc(2026, 10, 25));
          await service.restore(snap);
          final result = await RecurringService(db)
              .catchUp(DateTime(2026, 10, 15));
          expect(result.isEmpty, isTrue);
          final next = await RecurringService(db)
              .catchUp(DateTime(2026, 11, 2));
          expect(next.count, 1);
        },
      );
    });
  });

  group('favorites in backups', () {
    Map<String, Object?> withFavorite() {
      final b = validBackup();
      b['favorites'] = <Object?>[
        {
          'id': 3,
          'label': 'Coffee',
          'type': 'expense',
          'amountCents': 400,
          'categoryId': 1,
          'note': 'Flat white',
          'sortOrder': 0,
          'createdAt': '2026-10-05T08:00:00Z',
        },
        {
          'id': 5,
          'label': 'Pay',
          'type': 'income',
          'amountCents': null,
          'categoryId': 2,
          'note': null,
          'sortOrder': 1,
          'createdAt': '2026-10-05T08:00:00Z',
        },
      ];
      return b;
    }

    Map<String, Object?> favOf(Map<String, Object?> b, [int i = 0]) =>
        (b['favorites']! as List)[i] as Map<String, Object?>;

    test('reads favorites, including one with no fixed amount', () {
      final data = BackupData.parse(bytesOf(withFavorite()));
      expect(data.favorites.map((f) => f.label), ['Coffee', 'Pay']);
      expect(data.favorites.last.amountCents, isNull);
    });

    test('a backup from before favorites still restores, with none', () {
      expect(BackupData.parse(bytesOf(validBackup())).favorites, isEmpty);
    });

    void rejects(String why, void Function(Map<String, Object?> b) break_) {
      test('rejects: $why', () {
        final b = withFavorite();
        break_(b);
        expect(
          () => BackupData.parse(bytesOf(b)),
          throwsA(isA<BackupFormatException>()),
        );
      });
    }

    rejects('favorites that are not a list', (b) => b['favorites'] = 5);
    rejects('a repeated id', (b) => favOf(b, 1)['id'] = 3);
    rejects('a blank label', (b) => favOf(b)['label'] = '  ');
    rejects('a too long label', (b) => favOf(b)['label'] = 'x' * 31);
    rejects('an unknown type', (b) => favOf(b)['type'] = 'loan');
    rejects('a zero amount', (b) => favOf(b)['amountCents'] = 0);
    rejects('a decimal amount', (b) => favOf(b)['amountCents'] = 4.5);
    rejects('an unknown category', (b) => favOf(b)['categoryId'] = 99);
    rejects('the other type\'s category', (b) => favOf(b)['categoryId'] = 2);
    rejects('a bad timestamp', (b) => favOf(b)['createdAt'] = 'later');
    rejects('far too many', (b) {
      b['favorites'] = [
        for (var i = 1; i <= 101; i++) {...favOf(b), 'id': i},
      ];
    });

    test('favorites survive a backup and restore, in order', () async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final settings = SettingsRepository(
        await SharedPreferences.getInstance(),
        defaultCurrency: 'USD',
      );
      final service = BackupService(db, settings);
      final cats = await CategoryRepository(db).watchAll().first;
      final food = cats.firstWhere((c) => c.name == 'Food');
      final favs = FavoriteRepository(db);
      final a = await favs.add(
        FavoriteInput(
          label: 'A',
          type: TransactionType.expense,
          categoryId: food.id,
          amountCents: 100,
        ),
      );
      final b = await favs.add(
        FavoriteInput(
          label: 'B',
          type: TransactionType.expense,
          categoryId: food.id,
        ),
      );
      await favs.reorder([b, a]);

      final snap = await service.snapshot(now: DateTime.utc(2026, 10, 25));
      final text = snap.encode();
      // Wipe, then bring it back from the file's text.
      await service.restore(BackupData.parse(bytesOf(validBackup())));
      expect(await db.select(db.favorites).get(), isEmpty);
      await service.restore(
        BackupData.parse(Uint8List.fromList(utf8.encode(text))),
      );
      final back = await favs.watchAll().first;
      expect(back.map((f) => f.label), ['B', 'A']);
      expect(back.last.amountCents, 100);
      expect(back.first.amountCents, isNull);
    });
  });
  group('big backups', () {
    Map<String, Object?> bigBackup(int n) {
      final b = validBackup();
      final txs = b['transactions']! as List;
      for (var i = 2; i <= n; i++) {
        txs.add({...txOf(b), 'id': i, 'note': 'Lunch number $i, with a note'});
      }
      return b;
    }

    test('the cap is 32 MB', () {
      expect(maxBackupBytes, 32 * 1024 * 1024);
      expect(
        () => BackupData.parse(Uint8List(maxBackupBytes + 1)),
        throwsA(isA<BackupFormatException>()),
      );
    });

    test(
      'a big file is parsed off the main thread, with the same result',
      () async {
        final bytes = bytesOf(bigBackup(3000));
        expect(bytes.length, greaterThan(backgroundBackupBytes));
        final data = await BackupData.parseInBackground(bytes);
        expect(data.transactions, hasLength(3000));
        expect(data.transactions.last.note, 'Lunch number 3000, with a note');
        expect(data.categories, hasLength(2));
      },
    );

    test(
      'a bad big file still says what is wrong, in the same exception',
      () async {
        final bytes = Uint8List(backgroundBackupBytes + 10)
          ..fillRange(0, 100, 65);
        await expectLater(
          BackupData.parseInBackground(bytes),
          throwsA(
            isA<BackupFormatException>().having(
              (e) => e.message,
              'message',
              'That file is not a Heisenbudget backup.',
            ),
          ),
        );
        final damaged = bigBackup(3000);
        txOf(damaged)['amountCents'] = 0;
        await expectLater(
          BackupData.parseInBackground(bytesOf(damaged)),
          throwsA(isA<BackupFormatException>()),
        );
      },
    );

    test('a small file is parsed in place', () async {
      final data = await BackupData.parseInBackground(bytesOf(validBackup()));
      expect(data.transactions, hasLength(1));
    });

    test(
      'writing a big backup in the background gives the same bytes',
      () async {
        final data = BackupData.parse(bytesOf(bigBackup(2000)));
        final bytes = await data.toBytes();
        expect(utf8.decode(bytes), data.encode());
        final small = BackupData.parse(bytesOf(validBackup()));
        expect(utf8.decode(await small.toBytes()), small.encode());
        // And it reads back.
        expect(BackupData.parse(bytes).transactions, hasLength(2000));
      },
    );
  });
}

/// Settings storage that cannot be written, to test a restore that gets as far
/// as replacing the data.
class _FailingSettings extends SettingsRepository {
  _FailingSettings(super.prefs) : super(defaultCurrency: 'USD');

  @override
  Future<void> applyBackup(BackupSettings b) =>
      Future.error(StateError('disk full'));
}
