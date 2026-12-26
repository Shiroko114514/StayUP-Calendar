# Configure only the Runner Release target in the CI checkout, leaving Debug
# and CocoaPods targets untouched. CocoaPods provides the xcodeproj gem.
require 'xcodeproj'

project = Xcodeproj::Project.open(ARGV.fetch(0))
runner = project.targets.find { |target| target.name == 'Runner' }
abort 'Runner target not found' unless runner
release = runner.build_configurations.find { |config| config.name == 'Release' }
abort 'Runner Release configuration not found' unless release

settings = release.build_settings
settings['CODE_SIGN_STYLE'] = 'Manual'
settings['DEVELOPMENT_TEAM'] = ENV.fetch('STAYUP_SIGNING_TEAM')
settings['CODE_SIGN_IDENTITY'] = 'Apple Distribution'
settings['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = 'Apple Distribution'
settings['PROVISIONING_PROFILE_SPECIFIER'] = ENV.fetch('STAYUP_PROFILE_UUID')
settings.delete('PROVISIONING_PROFILE')
project.save
