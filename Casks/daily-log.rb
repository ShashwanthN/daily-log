# Homebrew Cask for Daily Log.
#
# Releases are Developer ID signed and notarized only when signing credentials
# are configured for the release workflow. Releases so far are ad-hoc signed
# and not notarized, so macOS may block the first launch. Right-click -> Open,
# or clear the quarantine attribute:
#   xattr -dr com.apple.quarantine "/Applications/Daily Log.app"
# Local unsigned builds can be installed with
#   ./scripts/install.sh --dmg build/Daily-Log-<version>.dmg --unsigned
#
# Update version and sha256 from build/Daily-Log-<version>.dmg.sha256 on release.
cask "daily-log" do
  version "1.1.0"
  sha256 "e2f45a947ea2ffab6e837676d5dbbea5b70b2c2d84e408cd014fc4506fa6e3a4"

  url "https://github.com/ShashwanthN/daily-log/releases/download/v#{version}/Daily-Log-#{version}.dmg",
      verified: "github.com/ShashwanthN/daily-log/"
  name "Daily Log"
  desc "Menu bar task logger with on-device Apple Intelligence"
  homepage "https://github.com/ShashwanthN/daily-log"

  livecheck do
    url :url
    strategy :github_latest
  end

  app "Daily Log.app"

  zap trash: [
    "~/Library/Application Support/Daily Log",
    "~/Library/Application Support/app.dailylog.mac",
    "~/Library/Caches/app.dailylog.mac",
    "~/Library/Preferences/app.dailylog.mac.plist",
    "~/Library/Saved Application State/app.dailylog.mac.savedState",
  ]
end
