class Daemondex < Formula
  desc "Explains the background programs macOS ships, from the system itself"
  homepage "https://github.com/lolpopach/daemondex"
  url "https://github.com/lolpopach/daemondex/releases/download/v0.1.0/daemondex-0.1.0-macos.tar.gz"
  sha256 "92861f10cdfda2371f7d3a836e465cee79f12a388e9f94a8bd0e21605b85b8c3"
  license "MIT"

  depends_on :macos

  on_macos do
    depends_on macos: :ventura
  end

  def install
    bin.install "bin/daemondex"
    pkgshare.install "share/daemondex/notes"
  end

  test do
    assert_match "launchd", shell_output("#{bin}/daemondex launchd")
    assert_match "programs", shell_output("#{bin}/daemondex access")
  end
end
