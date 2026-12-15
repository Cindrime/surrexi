# Aggiunge al progetto iOS (creato da `flutter create` su Codemagic/GitHub):
#  - l'estensione widget «MiraWidget» (Home e schermata bloccata);
#  - il file ChiediAMira.swift nel target Runner (Siri: «Chiedi a Mira», iOS 16+).
# Si lancia da apps/lab dopo aver copiato ios_extra/MiraWidget in ios/MiraWidget
# e ios_extra/SiriMira/ChiediAMira.swift in ios/Runner/. Argomenti: «widget», «siri».
require 'xcodeproj'

parti = ARGV.empty? ? %w[widget siri] : ARGV
progetto = Xcodeproj::Project.open('ios/Runner.xcodeproj')
app = progetto.targets.find { |t| t.name == 'Runner' } or abort('Target Runner mancante')

if parti.include?('siri')
  runner = progetto.main_group.children.find { |g| g.respond_to?(:path) && g.path == 'Runner' } || progetto.main_group['Runner']
  abort('Gruppo Runner mancante') unless runner
  ref = runner.new_reference('ChiediAMira.swift')
  app.add_file_references([ref])
  # Le frasi di Siri sono in italiano: la lingua base del progetto diventa l'italiano.
  progetto.root_object.development_region = 'it'
  regioni = progetto.root_object.known_regions
  progetto.root_object.known_regions = (regioni + ['it']).uniq
  puts 'Siri: ChiediAMira.swift aggiunto al target Runner'
end

if parti.include?('widget')
  abort('Widget già presente') if progetto.targets.any? { |t| t.name == 'MiraWidget' }
  ext = progetto.new_target(:app_extension, 'MiraWidget', :ios, '14.0', nil, :swift)
  gruppo = progetto.main_group.new_group('MiraWidget', 'MiraWidget')
  ext.add_file_references([gruppo.new_reference('MiraWidget.swift')])
  gruppo.new_reference('Info.plist')
  %w[SwiftUI WidgetKit].each do |fw|
    ref = progetto.frameworks_group.new_file("System/Library/Frameworks/#{fw}.framework", :sdk_root)
    ext.frameworks_build_phase.add_file_reference(ref, true)
  end

  ext.add_build_configuration('Profile', :release) unless ext.build_configurations.any? { |c| c.name == 'Profile' }
  ext.build_configurations.each do |c|
    s = c.build_settings
    s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.cindrime.surrexi.miraWidget'
    s['PRODUCT_NAME'] = 'MiraWidget'
    s['INFOPLIST_FILE'] = 'MiraWidget/Info.plist'
    s['GENERATE_INFOPLIST_FILE'] = 'NO'
    s['SWIFT_VERSION'] = '5.0'
    s['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'
    s['TARGETED_DEVICE_FAMILY'] = '1,2'
    s['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
    s['SKIP_INSTALL'] = 'YES'
    s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
    s['CODE_SIGN_STYLE'] = 'Automatic'
    s['CODE_SIGNING_ALLOWED'] = 'NO'
    s['CODE_SIGNING_REQUIRED'] = 'NO'
  end

  app.add_dependency(ext)
  # Stessa fase «Embed App Extensions» dell'estensione Condividi, se c'è già.
  incorpora = app.copy_files_build_phases.find { |f| f.name == 'Embed App Extensions' }
  nuova = incorpora.nil?
  if nuova
    incorpora = app.new_copy_files_build_phase('Embed App Extensions')
    incorpora.symbol_dst_subfolder_spec = :plug_ins
  end
  file = incorpora.add_file_reference(ext.product_reference, true)
  file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
  if nuova
    # Con Flutter la copia va prima dello script «Thin Binary» (evita il ciclo tra fasi).
    app.build_phases.delete(incorpora)
    sottile = app.build_phases.index { |f| f.respond_to?(:name) && f.name.to_s.include?('Thin Binary') }
    app.build_phases.insert(sottile || app.build_phases.length, incorpora)
  end
  puts 'Widget: estensione MiraWidget aggiunta'
end

progetto.save
