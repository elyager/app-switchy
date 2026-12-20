cask "app-switchy" do
  version "1.0.2"
  sha256 "dd580234b9972b99c05519b9e72619de3f6a64a68fd60cba87d2b3b8d62664f0"

  url "https://github.com/elyager/app-switchy/releases/download/v#{version}/App-Switchy-#{version}.dmg"
  name "App Switchy"
  desc "Space-aware Command-Tab application switcher for macOS"
  homepage "https://github.com/elyager/app-switchy"

  livecheck do
    url "https://elyager.github.io/app-switchy/appcast.xml"
    strategy :sparkle, &:short_version
  end

  auto_updates true
  depends_on macos: ">= :sequoia"

  app "App Switchy.app"

  zap trash: [
    "~/Library/Application Support/App Switchy",
    "~/Library/Preferences/com.elyager.AppSwitchy.plist",
  ]
end
