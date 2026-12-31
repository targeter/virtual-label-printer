cask "virtual-label-printer" do
  version "1.0.6"
  sha256 "c258914199af048dfa89be4a553daff64b638e43f0b58ff4f4d9f7f26a3d0307"

  url "https://github.com/targeter/virtual-label-printer/releases/download/v#{version}/VirtualLabelPrinter-v#{version}.zip"
  name "Virtual Label Printer"
  desc "Test and demo label printer integrations on macOS"
  homepage "https://github.com/targeter/virtual-label-printer"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Virtual Label Printer.app"
end
