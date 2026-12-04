import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:heisenbudget/providers/app_info_providers.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  test('the version comes from the installed app', () async {
    PackageInfo.setMockInitialValues(
      appName: 'Heisenbudget',
      packageName: 'com.ajwadtahmid.heisenbudget',
      version: '1.2.0',
      buildNumber: '3',
      buildSignature: '',
    );
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(appVersionProvider, (_, _) {});
    expect(await container.read(appVersionProvider.future), '1.2.0');
  });
}
