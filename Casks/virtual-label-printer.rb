cask "virtual-label-printer" do
  version "1.0.1"
  sha256 "ea5e66b085f906b5a58146cad5e3565a717428fef63e7166b5da6630bb4546f0"

  url "https://github.com/targeter/virtual-label-printer/releases/download/v#{version}/VirtualLabelPrinter-v#{version}.zip"
  name "Virtual Label Printer"
  desc "Test and demo label printer integrations on macOS"
  homepage "https://github.com/targeter/virtual-label-printer"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Virtual Label Printer.app"
end
