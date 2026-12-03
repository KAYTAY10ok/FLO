# Ajoute au projet Xcode de FLŌ la cible « ShareExtension » (Partager › FLŌ)
# et l'intègre à l'app (dépendance + copie dans PlugIns). Sans effet si elle
# existe déjà.
#
#   gem install xcodeproj
#   ruby tools/add_share_extension.rb
require 'xcodeproj'

project_path = File.expand_path('../app/ios/Runner.xcodeproj', __dir__)
project = Xcodeproj::Project.open(project_path)
runner = project.targets.find { |t| t.name == 'Runner' }
abort 'Cible Runner introuvable' unless runner
if project.targets.any? { |t| t.name == 'ShareExtension' }
  puts 'ShareExtension déjà présente'
  exit 0
end

ext = project.new_target(:app_extension, 'ShareExtension', :ios, '15.0', nil, :swift)
# Swift lie Foundation et UIKit tout seul : pas de référence à un SDK précis.
ext.frameworks_build_phase.files.dup.each do |f|
  ref = f.file_ref
  f.remove_from_project
  ref&.remove_from_project
end
project.frameworks_group.children.select { |g| g.isa == 'PBXGroup' && g.children.empty? }.each(&:remove_from_project)
project.frameworks_group.remove_from_project if project.frameworks_group.children.empty?
ext.add_build_configuration('Profile', :release) unless ext.build_configurations.any? { |c| c.name == 'Profile' }

group = project.main_group.new_group('ShareExtension', 'ShareExtension')
source = group.new_file('ShareViewController.swift')
group.new_file('Info.plist')
xcconfig = group.new_file('ShareExtension.xcconfig')
ext.add_file_references([source])

ext.build_configurations.each do |config|
  config.base_configuration_reference = xcconfig
  s = config.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'app.flo.music.ShareExtension'
  s['PRODUCT_NAME'] = '$(TARGET_NAME)'
  s['INFOPLIST_FILE'] = 'ShareExtension/Info.plist'
  s['GENERATE_INFOPLIST_FILE'] = 'NO'
  s['MARKETING_VERSION'] = '$(FLUTTER_BUILD_NAME)'
  s['CURRENT_PROJECT_VERSION'] = '$(FLUTTER_BUILD_NUMBER)'
  s['SWIFT_VERSION'] = '5.0'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
  s['TARGETED_DEVICE_FAMILY'] = '1,2'
  # L'extension ouvre FLŌ via UIApplication (trouvée dans la chaîne des répondeurs).
  s['APPLICATION_EXTENSION_API_ONLY'] = 'NO'
  s['CODE_SIGN_STYLE'] = 'Automatic'
  s['SKIP_INSTALL'] = 'YES'
  s['LD_RUNPATH_SEARCH_PATHS'] = ['$(inherited)', '@executable_path/Frameworks', '@executable_path/../../Frameworks']
  s['SWIFT_OPTIMIZATION_LEVEL'] = config.name == 'Debug' ? '-Onone' : '-O'
end

runner.add_dependency(ext)
embed = runner.new_copy_files_build_phase('Embed Foundation Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
file = embed.add_file_reference(ext.product_reference, true)
file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
# Avant « Thin Binary » (script Flutter) : évite le cycle de dépendances de Xcode.
runner.build_phases.delete(embed)
thin = runner.build_phases.index { |p| p.respond_to?(:name) && p.name == 'Thin Binary' } || runner.build_phases.size
runner.build_phases.insert(thin, embed)

project.save

# xcodeproj réécrit le commentaire du paquet Swift de Flutter : remis à l'identique.
pbx = File.join(project_path, 'project.pbxproj')
text = File.read(pbx)
text.gsub!('/* XCLocalSwiftPackageReference "FlutterGeneratedPluginSwiftPackage" */',
           '/* XCLocalSwiftPackageReference "Flutter/ephemeral/Packages/FlutterGeneratedPluginSwiftPackage" */')
File.write(pbx, text)
puts 'ShareExtension ajoutée'
