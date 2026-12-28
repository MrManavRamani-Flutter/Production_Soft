import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:production_pulse/core/database/app_database.dart';
import 'package:production_pulse/core/utils/password_hasher.dart';
import 'package:production_pulse/providers/auth_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ProductionPulse AuthProvider login, password change, and logout work', () async {
    AppDatabase.instance.configureTestPath(inMemoryDatabasePath);
    await AppDatabase.instance.closeForTest();

    final auth = AuthProvider();
    await auth.initialize();

    expect(auth.isAuthenticated, isFalse);
    expect(await auth.login('OMMAVTAR36', 'wrong'), isFalse);
    expect(await auth.login('OMMAVTAR36', 'OMMAVTAR36'), isTrue);
    expect(auth.isAuthenticated, isTrue);
    expect(auth.verifyPassword('OMMAVTAR36'), isTrue);

    expect(await auth.changeMasterPassword('OMMAVTAR36', 'NEWPASS99'), isTrue);
    expect(PasswordHasher.isHashed(auth.masterPassword), isTrue);
    expect(auth.masterPassword, isNot('NEWPASS99'));
    expect(auth.verifyPassword('NEWPASS99'), isTrue);
    expect(auth.verifyPassword('OMMAVTAR36'), isFalse);

    await auth.logout();
    expect(auth.isAuthenticated, isFalse);

    await AppDatabase.instance.closeForTest();
  });
}

