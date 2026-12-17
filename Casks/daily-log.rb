# Homebrew Cask for Daily Log.
#
# Release builds are Developer ID signed, hardened-runtime enabled, and
# notarized + stapled, so macOS opens them without any quarantine workaround.
# If you install an unsigned/ad-hoc local build instead, use
#   ./scripts/install.sh --dmg build/Daily-Log-<version>.dmg --unsigned
# or clear the quarantine manually:
#   xattr -dr com.apple.quarantine "/Applications/Daily Log.app"
#
# Update version and sha256 from build/Daily-Log-<version>.dmg.sha256 on release.
cask "daily-log" do
  version "1.0.0"
  sha256 "REPLACE_WITH_SHA256_OF_RELEASE_DMG"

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
