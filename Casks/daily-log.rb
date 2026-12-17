# Homebrew Cask for Daily Log.
#
# Releases are Developer ID signed and notarized only when signing credentials
# are configured for the release workflow. The v1.0.0 release is ad-hoc signed
# and not notarized, so macOS may block the first launch. Right-click -> Open,
# or clear the quarantine attribute:
#   xattr -dr com.apple.quarantine "/Applications/Daily Log.app"
# Local unsigned builds can be installed with
#   ./scripts/install.sh --dmg build/Daily-Log-<version>.dmg --unsigned
#
# Update version and sha256 from build/Daily-Log-<version>.dmg.sha256 on release.
cask "daily-log" do
  version "1.0.0"
  sha256 "0d7ea7fce5f9ac81d1e94665ac17093bbf28a7843f08397ff75034d12763cbd7"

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
