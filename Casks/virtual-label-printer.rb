cask "virtual-label-printer" do
  version "1.0.0"
  sha256 "59f5deede25025998301681cd85b019a1be744dc3c3b82088ba909955ce43839"

  url "https://github.com/targeter/virtual-label-printer/releases/download/v#{version}/VirtualLabelPrinter-v#{version}.zip"
  name "Virtual Label Printer"
  desc "Test and demo label printer integrations on macOS"
  homepage "https://github.com/targeter/virtual-label-printer"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Virtual Label Printer.app"
end
