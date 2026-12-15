# Transistor Software CocoaPods Specs

CocoaPods trunk has accepted no new podspecs since December 2, 2026. New versions of Transistor Software's pods are
published here instead, starting with TSLocationManager 4.9.2.

Apps that build with Swift Package Manager don't need this repo.

## CocoaPods

Add both sources at the top of your `Podfile`. Keep the CocoaPods CDN: your app's other pods still come from it.

```ruby
source 'https://github.com/transistorsoft/Specs.git'
source 'https://cdn.cocoapods.org/'
```

Then run `pod update TSLocationManager` once.

If you added a `pod 'TSLocationManager', :podspec => '…'` line earlier, remove it: it pins that one version.

## Expo

With `expo-build-properties`, add this entry to `ios.extraPods` in your app config, then run `npx expo prebuild`:

```json
{ "name": "TSLocationManager", "source": "https://github.com/transistorsoft/Specs.git" }
```

## Contact

info@transistorsoft.com
