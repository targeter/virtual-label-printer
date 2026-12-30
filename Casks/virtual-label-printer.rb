cask "virtual-label-printer" do
  version "1.0.3"
  sha256 "aad5c49052f1d168bcd7a7f9718c8aae954a3e03546641fd40d96a739d2d8c5a"

  url "https://github.com/targeter/virtual-label-printer/releases/download/v#{version}/VirtualLabelPrinter-v#{version}.zip"
  name "Virtual Label Printer"
  desc "Test and demo label printer integrations on macOS"
  homepage "https://github.com/targeter/virtual-label-printer"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Virtual Label Printer.app"
end
