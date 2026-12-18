platform :ios, '16.0'
use_frameworks! :linkage => :static

target 'NinebotDebug' do
  # GitHub open-source libraries managed via CocoaPods (no SwiftPM):
  # 1. KeychainAccess: Keychain hardware-encrypted storage for Encryption2 16-byte pairing keys
  pod 'KeychainAccess', :git => 'https://github.com/kishikawakatsumi/KeychainAccess.git', :tag => 'v4.2.2'
  # 2. ZIPFoundation: Pure Swift ZIP archive integrity verifier for TFT v607/D2X5 firmware payloads
  pod 'ZIPFoundation', :git => 'https://github.com/weichsel/ZIPFoundation.git', :tag => '0.9.21'
  # 3. SwiftyBeaver: Structured Swift logging for BLE / OTA real-time diagnostics
  pod 'SwiftyBeaver', :git => 'https://github.com/SwiftyBeaver/SwiftyBeaver.git', :tag => '2.1.1'

  target 'NinebotDebugTests' do
    inherit! :search_paths
  end
end

post_install do |installer|
  installer.pods_project.targets.each do |target|
    target.build_configurations.each do |config|
      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '16.0'
    end
  end
end
