cask "rustboard" do
  version "0.3.1"
  on_macos do
    sha256 arm: "afd6df11aad688aeeb58979ebae27913d286150cb24bfaaaa3349193c73fd792", intel: "d29b36650f9e780293e2a77479bce8031276c6373a1af000ef61557d981d18a1"
    arch arm: "arm64", intel: "x86_64"
    url "https://github.com/myhades/rustboard/releases/download/v0.3.1/rustboard-#{version}-macos-#{arch}.tar.gz"
    name "Rustboard"
    desc "Native clipboard sync with lazy file transfer"
    homepage "https://github.com/myhades/rustboard"
    depends_on macos: :ventura
    depends_on formula: "python@3.13"
  
    installer script: {
      executable: "/bin/bash",
      args: ["#{staged_path}/platforms/macos/scripts/install.sh", "--no-path"],
      sudo: false,
    }
    binary "#{Dir.home}/Library/Application Support/Rustboard/bin/rustboard"
    postflight_steps do
      remove "bin/rustboard"
    end
    uninstall script: {
      executable: "/bin/bash",
      args: ["#{staged_path}/platforms/macos/scripts/uninstall.sh"],
      sudo: false,
    }
    zap script: {
      executable: "/bin/bash",
      args: ["#{staged_path}/platforms/macos/scripts/purge.sh"],
      sudo: false,
    }
  end
  on_linux do
    sha256 "eb6fdbfe39bd04be8981cb41efd9b673e4418882c1fba0b803665d9cabe6cbb3"
    url "https://github.com/myhades/rustboard/releases/download/v0.3.1/rustboard-0.3.1-linux-x86_64.tar.gz"
    name "Rustboard"
    desc "Native clipboard sync with lazy file transfer"
    homepage "https://github.com/myhades/rustboard"
    depends_on :linux
    depends_on arch: :intel
    depends_on formula: ["libsecret", "glib", "dbus", "patchelf"]
  
    installer script: {
      executable: "/bin/sh",
      args: ["#{staged_path}/platforms/linux/scripts/install.sh", "#{staged_path}/bin", "--no-path", "#{HOMEBREW_PREFIX}"],
      sudo: false,
    }
    binary "#{Dir.home}/.local/lib/rustboard/rustboard"
    uninstall script: {
      executable: "/bin/sh",
      args: ["#{staged_path}/platforms/linux/scripts/uninstall.sh"],
      sudo: false,
    }
    zap script: {
      executable: "/bin/sh",
      args: ["#{staged_path}/platforms/linux/scripts/purge.sh", "#{HOMEBREW_PREFIX}/bin/secret-tool"],
      sudo: false,
    }
  end
end
