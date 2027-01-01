class Octane < Formula
  desc "Conformance tests for the CSMS side of OCPP 1.6, 2.0.1 and 2.1"
  homepage "https://evcorehq.github.io/octane/"
  license "MIT"

  on_macos do
    on_arm do
      url "https://github.com/evcorehq/octane/releases/download/v0.6.0/octane_0.6.0_darwin_arm64.tar.gz"
      sha256 "70018311c2e0bf7a60a8445708c5b5a8e7f3d75233c7b9467eb36e7191419ece"
    end
    on_intel do
      url "https://github.com/evcorehq/octane/releases/download/v0.6.0/octane_0.6.0_darwin_amd64.tar.gz"
      sha256 "79620e2cb8d91fe83c70c301ad9b39b680d5e464c48f62d1f7dc9bf214314229"
    end
  end
  on_linux do
    on_arm do
      url "https://github.com/evcorehq/octane/releases/download/v0.6.0/octane_0.6.0_linux_arm64.tar.gz"
      sha256 "5d06e1fc7c13f70849efca41a99969d36d97638906bd3eb0b362891ef8284ae0"
    end
    on_intel do
      url "https://github.com/evcorehq/octane/releases/download/v0.6.0/octane_0.6.0_linux_amd64.tar.gz"
      sha256 "e198734e635df5e8d21055f4f70a1ae74891f5fb713b0243effd7c265e9b5e65"
    end
  end

  def install
    bin.install "octane"
    man1.install Dir["man/man1/*.1"]
    man5.install Dir["man/man5/*.5"]
    man7.install Dir["man/man7/*.7"]
    bash_completion.install "completions/octane.bash" => "octane"
    zsh_completion.install "completions/_octane"
  end

  test do
    assert_match version.to_s, shell_output("#{bin}/octane --version")
  end
end
