cask "virtual-label-printer" do
  version "1.0.4"
  sha256 "5c9417373cdde746763befe64b2db058dea3d5f4b56816f8178d6fd1f897bbb5"

  url "https://github.com/targeter/virtual-label-printer/releases/download/v#{version}/VirtualLabelPrinter-v#{version}.zip"
  name "Virtual Label Printer"
  desc "Test and demo label printer integrations on macOS"
  homepage "https://github.com/targeter/virtual-label-printer"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Virtual Label Printer.app"
end
