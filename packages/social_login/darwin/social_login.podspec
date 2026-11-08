Pod::Spec.new do |s|
  s.name             = 'social_login'
  s.version          = '0.1.0'
  s.summary          = 'Secure social sign-in (OAuth 2.0 + PKCE, Sign in with Apple).'
  s.description      = 'System-browser based OAuth 2.0 / OpenID Connect and native Sign in with Apple.'
  s.homepage         = 'https://github.com/nickdinges/fluttersociallogin'
  s.license          = { :file => '../LICENSE' }
  s.author           = { 'social_login' => 'noreply@example.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'social_login/Sources/social_login/**/*.swift'
  s.resource_bundles = { 'social_login_privacy' => ['social_login/Sources/social_login/PrivacyInfo.xcprivacy'] }
  s.frameworks       = 'AuthenticationServices'

  s.ios.dependency 'Flutter'
  s.osx.dependency 'FlutterMacOS'
  s.ios.deployment_target = '15.0'
  s.osx.deployment_target = '12.0'

  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version = '5.9'
end
