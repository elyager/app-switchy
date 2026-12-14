cask "app-switchy" do
  version "1.0.0"
  sha256 "8a55437e4735371e93e6f50853b9f095875391f5c6fc9c39a8905d24b8a5c055"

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
