class Daemondex < Formula
  desc "Explains the background programs macOS ships, from the system itself"
  homepage "https://github.com/lolpopach/daemondex"
  url "https://github.com/lolpopach/daemondex/releases/download/v0.1.0/daemondex-0.1.0-macos.tar.gz"
  sha256 "0000000000000000000000000000000000000000000000000000000000000000"
  license "MIT"

  depends_on macos: :ventura
  depends_on :macos

  def install
    bin.install "bin/daemondex"
    pkgshare.install "share/daemondex/notes"
  end

  test do
    assert_match "launchd", shell_output("#{bin}/daemondex launchd")
    assert_match "programs", shell_output("#{bin}/daemondex access")
  end
end
