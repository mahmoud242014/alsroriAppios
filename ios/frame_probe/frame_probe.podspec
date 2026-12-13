Pod::Spec.new do |s|
  s.name             = 'frame_probe'
  s.version          = '1.0.0'
  s.summary          = 'A writable video frame hook for the Agora engine.'
  s.description      = 'Reaches the frame the SDK is about to encode and hands back a modified copy, which the Flutter Agora plugin cannot do from Dart.'
  s.homepage         = 'https://alsrori.com'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Alsrori' => 'app@alsrori.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*.{h,mm}'
  s.public_header_files = 'Classes/**/*.h'
  s.dependency 'Flutter'
  s.platform         = :ios, '16.0'
  s.libraries        = 'c++'
  s.pod_target_xcconfig = {
    'HEADER_SEARCH_PATHS' => '"${PODS_TARGET_SRCROOT}/include"',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY' => 'libc++',
  }
end
