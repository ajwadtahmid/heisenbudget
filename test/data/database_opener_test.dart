import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/data/backup/backup_service.dart';
import 'package:heisenbudget/data/database/app_database.dart';
import 'package:heisenbudget/data/database/database_files.dart';
import 'package:heisenbudget/data/database/database_opener.dart';
import 'package:heisenbudget/data/repositories/settings_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../generated_migrations/schema_v3.dart' show DatabaseAtV3;

AppDatabase openFile(File file) => AppDatabase(NativeDatabase(file));

class _CopyFailure extends DatabaseFiles {
  _CopyFailure(super.directory);
  @override
  Future<void> copyBeforeUpgrade(int version) async {
    throw const FileSystemException('Copy unavailable');
  }
}

class _SwapFailure extends DatabaseFiles {
  _SwapFailure(super.directory);
  @override
  Future<void> deleteDatabase() async {
    await super.deleteDatabase();
    throw const FileSystemException('Interrupted swap');
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory dir;
  late DatabaseFiles files;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hb_opener');
    files = DatabaseFiles(dir);
  });
  tearDown(() => dir.delete(recursive: true));

  Future<SharedPreferences> prefs([Map<String, Object> values = const {}]) {
    SharedPreferences.setMockInitialValues(values);
    return SharedPreferences.getInstance();
  }

  /// A database file as an earlier schema would leave it: a real schema 3
  /// file, stamped with [userVersion] when that is something else (an older
  /// development build).
  Future<void> makeDatabaseFile({int userVersion = 3}) async {
    final db = DatabaseAtV3(NativeDatabase(files.database));
    await db.customSelect('SELECT 1').get();
    await db.close();
    if (userVersion == 3) return;
    final raw = sqlite.sqlite3.open(files.database.path);
    raw.execute('PRAGMA user_version = $userVersion');
    raw.close();
  }

  int userVersionOf(File file) {
    final raw = sqlite.sqlite3.open(file.path);
    final v = raw.select('PRAGMA user_version').first.values.first as int;
    raw.close();
    return v;
  }

  group('opening the database', () {
    test(
      'a new install creates it, remembers the schema, makes no copy',
      () async {
        final p = await prefs();
        final db = await openAppDatabase(
          prefs: p,
          files: files,
          open: openFile,
        );
        addTearDown(db.close);
        expect(p.getInt(schemaVersionPrefKey), currentSchemaVersion);
        expect(await files.copyVersion(), isNull);
        expect(await db.select(db.categories).get(), isNotEmpty);
      },
    );

    test('the same schema as last time makes no copy', () async {
      final initial = openFile(files.database);
      await initial.customSelect('SELECT 1').get();
      await initial.close();
      final p = await prefs({schemaVersionPrefKey: currentSchemaVersion});
      final db = await openAppDatabase(prefs: p, files: files, open: openFile);
      addTearDown(db.close);
      expect(await files.copyVersion(), isNull);
    });

    test('a journal left by an interrupted write is rolled back, not a '
        'reason to refuse the file', () async {
      final source = File('${dir.path}/source.sqlite');
      final initial = openFile(source);
      await initial.customSelect('SELECT 1').get();
      await initial.close();

      // Write more than the page cache holds, so SQLite starts changing the
      // file and has a journal on disk, then copy both as a kill would leave
      // them.
      final raw = sqlite.sqlite3.open(source.path);
      raw.execute('PRAGMA cache_size = 2');
      raw.execute('CREATE TABLE half_done (x BLOB)');
      raw.execute('BEGIN');
      for (var i = 0; i < 50; i++) {
        raw.execute('INSERT INTO half_done VALUES (zeroblob(8000))');
      }
      final journal = File('${source.path}-journal');
      expect(journal.existsSync(), isTrue);
      await source.copy(files.database.path);
      await journal.copy('${files.database.path}-journal');
      raw.execute('ROLLBACK');
      raw.close();

      final p = await prefs({schemaVersionPrefKey: currentSchemaVersion});
      final db = await openAppDatabase(prefs: p, files: files, open: openFile);
      addTearDown(db.close);
      expect(await db.select(db.categories).get(), isNotEmpty);
      final rows = await db
          .customSelect('SELECT count(*) AS n FROM half_done')
          .getSingle();
      expect(rows.read<int>('n'), 0);
    });

    test(
      'schema 3 is upgraded to 4, with the schema 3 file kept as a copy',
      () async {
        await makeDatabaseFile();
        final p = await prefs({schemaVersionPrefKey: 3});
        final db = await openAppDatabase(
          prefs: p,
          files: files,
          open: openFile,
        );
        addTearDown(db.close);

        expect(await files.copyVersion(), 3);
        expect(userVersionOf(files.database), 4);
        expect(userVersionOf((await files.safetyCopy)!), 3);
        // The copy has no goal tables; the live database has them, empty.
        final raw = sqlite.sqlite3.open((await files.safetyCopy)!.path);
        final tables = raw
            .select("SELECT name FROM sqlite_master WHERE type = 'table'")
            .map((r) => r['name'])
            .toList();
        raw.close();
        expect(tables, isNot(contains('savings_goals')));
        expect(await db.select(db.savingsGoals).get(), isEmpty);
        expect(await db.select(db.goalEntries).get(), isEmpty);
        expect(p.getInt(schemaVersionPrefKey), currentSchemaVersion);
      },
    );

    test('an app that was at an older schema copies the file first', () async {
      await makeDatabaseFile();
      final before = await files.database.readAsBytes();
      final p = await prefs({schemaVersionPrefKey: 2});
      final db = await openAppDatabase(prefs: p, files: files, open: openFile);
      addTearDown(db.close);

      expect(await files.copyVersion(), 3);
      final copy = (await files.safetyCopy)!;
      expect(await copy.readAsBytes(), before);
      expect(p.getInt(schemaVersionPrefKey), currentSchemaVersion);
    });

    test(
      'a database that will not open throws, and nothing is remembered',
      () async {
        await files.database.writeAsBytes(List.filled(2048, 7));
        final p = await prefs({schemaVersionPrefKey: currentSchemaVersion});
        await expectLater(
          openAppDatabase(prefs: p, files: files, open: openFile),
          throwsA(isA<DatabaseOpenException>()),
        );
        expect(p.getInt(schemaVersionPrefKey), currentSchemaVersion);
      },
    );

    test(
      'an upgrade that fails keeps the copy and leaves the file as it was',
      () async {
        await makeDatabaseFile(userVersion: 2);
        final before = await files.database.readAsBytes();
        final p = await prefs({schemaVersionPrefKey: 2});
        await expectLater(
          openAppDatabase(prefs: p, files: files, open: openFile),
          throwsA(isA<DatabaseOpenException>()),
        );
        expect(await files.copyVersion(), 2);
        expect(userVersionOf(files.database), 2);
        expect(await files.database.readAsBytes(), before);
        expect(p.getInt(schemaVersionPrefKey), 2, reason: 'not marked as done');
      },
    );

    test('a copy that cannot be made stops the upgrade', () async {
      await makeDatabaseFile();
      // A directory where the copy's file should go makes the copy fail.
      await Directory('${dir.path}/heisenbudget.copy-staging-block').create();
      files = _CopyFailure(dir);
      final p = await prefs({schemaVersionPrefKey: 2});
      var opened = false;
      await expectLater(
        openAppDatabase(
          prefs: p,
          files: files,
          open: (f) {
            opened = true;
            return openFile(f);
          },
        ),
        throwsA(isA<DatabaseOpenException>()),
      );
      expect(opened, isFalse, reason: 'never touched without its copy');
    });
  });

  for (final marker in <Object?>[null, 4, 2, 99, 'invalid']) {
    test('upgrade protects actual schema with preference $marker', () async {
      await makeDatabaseFile();
      final before = await files.database.readAsBytes();
      final p = await prefs({schemaVersionPrefKey: ?marker});
      final db = await openAppDatabase(prefs: p, files: files, open: openFile);
      try {
        expect(await files.copyVersion(), 3);
        expect(await (await files.safetyCopy)!.readAsBytes(), before);
        expect(userVersionOf(files.database), 4);
        expect(p.getInt(schemaVersionPrefKey), 4);
      } finally {
        await db.close();
      }
    });
  }

  group('the safety copy', () {
    test(
      'a failed new copy preserves the previous usable generation',
      () async {
        await makeDatabaseFile();
        await files.copyBeforeUpgrade(3);
        final previous = (await files.safetyCopy)!;
        final bytes = await previous.readAsBytes();
        await files.database.writeAsBytes([1, 2, 3]);
        await expectLater(
          files.copyBeforeUpgrade(4),
          throwsA(isA<Exception>()),
        );
        expect((await files.safetyCopy)!.path, previous.path);
        expect(await previous.readAsBytes(), bytes);
      },
    );

    test('invalid legacy copies cannot overwrite a usable original', () async {
      await makeDatabaseFile();
      final original = await files.database.readAsBytes();
      await File('${dir.path}/heisenbudget.before-v3.sqlite')
          .writeAsBytes([1, 2, 3]);
      await expectLater(files.restoreCopy(), throwsA(isA<Exception>()));
      expect(await files.database.readAsBytes(), original);
    });

    test(
      'a failed swap restores the original and keeps the safety copy',
      () async {
        await makeDatabaseFile();
        await files.copyBeforeUpgrade(3);
        final original = await files.database.readAsBytes();
        final interrupted = _SwapFailure(dir);
        await expectLater(
          interrupted.restoreCopy(),
          throwsA(isA<FileSystemException>()),
        );
        expect(await files.database.readAsBytes(), original);
        expect(await files.copyVersion(), 3);
      },
    );

    test(
      'startup rolls back an interrupted safety-copy installation',
      () async {
        await makeDatabaseFile();
        final original = await files.database.readAsBytes();
        final work = await Directory('${dir.path}/heisenbudget.copy-restore')
            .create();
        await files.database.copy('${work.path}/original.sqlite');
        await File('${work.path}/pending.json')
            .writeAsString('[""]', flush: true);
        await files.deleteDatabase();
        final p = await prefs();
        final db = await openAppDatabase(
          prefs: p,
          files: files,
          open: openFile,
        );
        await db.close();
        expect(userVersionOf(files.database), 4);
        expect(await files.copyVersion(), 3);
        expect(await (await files.safetyCopy)!.readAsBytes(), original);
      },
    );

    test('is replaced by the next one, and restored on request', () async {
      await makeDatabaseFile(userVersion: 2);
      await files.copyBeforeUpgrade(2);
      final copyBytes = await files.database.readAsBytes();
      await files.copyBeforeUpgrade(2);
      expect(await files.copyVersion(), 2);
      // Put the real copy back for the restore.
      await files.deleteCopies();
      await files.database.writeAsBytes(copyBytes);
      await files.copyBeforeUpgrade(2);
      await files.database.writeAsBytes([9, 9, 9]);

      expect(await files.restoreCopy(), 2);
      expect(await files.database.readAsBytes(), copyBytes);
      expect(await files.copyVersion(), 2, reason: 'the copy is kept');
    });

    test('restoring with no copy says so', () async {
      expect(files.restoreCopy(), throwsA(isA<StateError>()));
    });

    test('is deleted after $kKeep days, kept before', () async {
      await makeDatabaseFile();
      await files.copyBeforeUpgrade(2);
      final now = DateTime(2026, 11, 1);

      // The folder name holds when the copy was made.
      Future<void> madeAt(DateTime time) async {
        final folder = (await files.safetyCopy)!.parent;
        await folder.rename(
          '${dir.path}/heisenbudget.before-v2.'
          '${time.microsecondsSinceEpoch}.copy',
        );
      }

      await madeAt(now.subtract(const Duration(days: 13)));
      await files.pruneCopies(now);
      expect(await files.copyVersion(), 2);

      await madeAt(
        now.subtract(const Duration(days: DatabaseFiles.copyKeepDays)),
      );
      await files.pruneCopies(now);
      expect(await files.copyVersion(), isNull);
    });

    test('its age is when it was made, whatever the file time says', () async {
      await makeDatabaseFile();
      // As on an iPhone, where a copied file keeps the original's time.
      await files.database.setLastModified(
        DateTime.now().subtract(const Duration(days: 30)),
      );
      await files.copyBeforeUpgrade(2);
      await (await files.safetyCopy)!.setLastModified(
        DateTime.now().subtract(const Duration(days: 30)),
      );

      await files.pruneCopies(DateTime.now());
      expect(await files.copyVersion(), 2);
      final made = (await files.copyMadeAt())!;
      expect(DateTime.now().difference(made).inMinutes, lessThan(1));
    });

    test('Erase everything deletes it too', () async {
      await makeDatabaseFile();
      await files.copyBeforeUpgrade(2);
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase.memory();
      addTearDown(db.close);
      final service = BackupService(
        db,
        SettingsRepository(
          await SharedPreferences.getInstance(),
          defaultCurrency: 'USD',
        ),
        files: files,
      );
      await service.eraseEverything();
      expect(await files.copyVersion(), isNull);
    });
  });
}

const kKeep = DatabaseFiles.copyKeepDays;
