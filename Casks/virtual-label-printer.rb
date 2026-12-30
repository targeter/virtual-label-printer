cask "virtual-label-printer" do
  version "1.0.5"
  sha256 "c50f84e96b2f553eae1559dd57cbccd9ac28d21f483e89951d361b4b573ffed5"

  url "https://github.com/targeter/virtual-label-printer/releases/download/v#{version}/VirtualLabelPrinter-v#{version}.zip"
  name "Virtual Label Printer"
  desc "Test and demo label printer integrations on macOS"
  homepage "https://github.com/targeter/virtual-label-printer"

  depends_on arch: :arm64
  depends_on macos: :ventura

  app "Virtual Label Printer.app"
end
