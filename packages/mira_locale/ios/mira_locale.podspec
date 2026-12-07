# Mira sul telefono: ponte C (Classes/mira_locale.c) + llama.cpp come xcframework.
# Frameworks/llama.xcframework NON è nel repo: lo compila la build iOS
# (codemagic.yaml, passo «llama.cpp per Mira sul telefono») dal commit fissato lì.
Pod::Spec.new do |s|
  s.name             = 'mira_locale'
  s.version          = '0.1.0'
  s.summary          = 'Mira sul telefono con llama.cpp'
  s.description      = 'Esegue Mira (Qwen4 MoE) sull\'iPhone leggendo gli esperti dal disco.'
  s.homepage         = 'https://github.com/Cindrime/surrexi'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Cindrime' => 'cindrime' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.vendored_frameworks = 'Frameworks/llama.xcframework'
  s.dependency 'Flutter'
  s.platform         = :ios, '16.4'
  s.frameworks       = 'Accelerate', 'Metal', 'Foundation', 'UIKit'
  s.library          = 'c++'
  s.pod_target_xcconfig = {
    'DEFINES_MODULE' => 'YES',
    'GCC_PREPROCESSOR_DEFINITIONS' => '$(inherited) GGML_USE_METAL=1',
    # 7/12: senza queste righe il pod compila ma non si collega a llama.framework (simboli mancanti)
    'FRAMEWORK_SEARCH_PATHS' => '$(inherited) "${PODS_XCFRAMEWORKS_BUILD_DIR}/mira_locale" "${PODS_TARGET_SRCROOT}/Frameworks/llama.xcframework/ios-arm64"',
    'OTHER_LDFLAGS' => '$(inherited) -framework llama',
  }
end
