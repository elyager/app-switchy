cask "app-switchy" do
  version "1.0.1"
  sha256 "9accdb98e2060fd4c5cfe3fe34d4969978bf9cd1b3e66262bbeeacc20ff3b4fe"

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
