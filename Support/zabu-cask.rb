# typed: strict
# frozen_string_literal: true

# Template for Casks/zabu.rb in naay99999/homebrew-tap: fill in version and sha256 for each release.
# `scripts/make-dmg.sh` prints the sha256.
# The official casks only accept apps that Apple has notarized.
cask "zabu" do
  version "0.1.0"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"

  url "https://github.com/naay99999/zabu/releases/download/v#{version}/Zabu-#{version}.dmg"
  name "Zabu"
  desc "Thai and English dictation that runs on the device"
  homepage "https://github.com/naay99999/zabu"

  depends_on arch: :arm64
  depends_on macos: :sequoia

  app "Zabu.app"

  uninstall quit: "dev.zabu.Zabu"

  zap trash: [
    "~/Library/Application Support/Zabu",
    "~/Library/Preferences/dev.zabu.Zabu.plist",
  ]

  caveats <<~EOS
    Apple has not notarized Zabu. If macOS does not open it, try once, then go to
    System Settings > Privacy & Security and click Open Anyway.

    After an upgrade, macOS asks for the Microphone and Accessibility permissions
    again. If one is on but does not work, remove Zabu from the list and add it again.
  EOS
end
