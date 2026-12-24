# typed: strict
# frozen_string_literal: true

# For a Homebrew tap: copy to Casks/zabu.rb there, and fill in OWNER, version and sha256.
# `scripts/make-dmg.sh` prints the sha256.
# The official casks only accept apps that Apple has notarized.
cask "zabu" do
  version "0.1.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/OWNER/zabu/releases/download/v#{version}/Zabu-#{version}.dmg"
  name "Zabu"
  desc "Thai and English dictation that runs on the device"
  homepage "https://github.com/OWNER/zabu"

  depends_on arch: :arm64
  depends_on macos: ">= :sequoia"

  app "Zabu.app"

  uninstall quit: "dev.zabu.Zabu"

  zap trash: [
    "~/Library/Application Support/Zabu",
    "~/Library/Preferences/dev.zabu.Zabu.plist",
  ]
end
