# Aggiunge al progetto iOS (creato da `flutter create` su Codemagic) l'estensione
# «Condividi con Mira». Si lancia da apps/lab dopo aver copiato
# ios_extra/CondividiConMira in ios/CondividiConMira.
require 'xcodeproj'

progetto = Xcodeproj::Project.open('ios/Runner.xcodeproj')
app = progetto.targets.find { |t| t.name == 'Runner' } or abort('Target Runner mancante')
abort('Estensione già presente') if progetto.targets.any? { |t| t.name == 'CondividiConMira' }

ext = progetto.new_target(:app_extension, 'CondividiConMira', :ios, '14.0', nil, :swift)
gruppo = progetto.main_group.new_group('CondividiConMira', 'CondividiConMira')
ext.add_file_references([gruppo.new_reference('ShareViewController.swift')])
gruppo.new_reference('Info.plist')

# Flutter usa anche la configurazione Profile.
ext.add_build_configuration('Profile', :release) unless ext.build_configurations.any? { |c| c.name == 'Profile' }
ext.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.cindrime.surrexi.condividi'
  s['PRODUCT_NAME'] = 'CondividiConMira'
  s['INFOPLIST_FILE'] = 'CondividiConMira/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['SWIFT_VERSION'] = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '14.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  # NO: serve per aprire Surrexi con UIApplication.open dalla catena dei responder (app installata a mano, non dall'App Store).
  s['APPLICATION_EXTENSION_API_ONLY'] = 'NO'
  s['SKIP_INSTALL'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['CODE_SIGNING_ALLOWED'] = 'NO'
  s['CODE_SIGNING_REQUIRED'] = 'NO'
end

# L'app contiene l'estensione (cartella PlugIns) e la compila prima di sé.
app.add_dependency(ext)
incorpora = app.new_copy_files_build_phase('Embed App Extensions')
incorpora.symbol_dst_subfolder_spec = :plug_ins
file = incorpora.add_file_reference(ext.product_reference, true)
file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }

# Con Flutter la copia va prima dello script «Thin Binary», altrimenti Xcode
# segnala un ciclo tra le fasi del target Runner.
app.build_phases.delete(incorpora)
sottile = app.build_phases.index { |f| f.respond_to?(:name) && f.name.to_s.include?('Thin Binary') }
app.build_phases.insert(sottile || app.build_phases.length, incorpora)

progetto.save
puts "Estensione CondividiConMira aggiunta (fasi Runner: #{app.build_phases.map { |f| f.respond_to?(:name) && f.name ? f.name : f.isa }.join(', ')})"
