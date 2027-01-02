cask "rustboard" do
  version "0.3.0"
  on_macos do
    sha256 arm: "da196cf3edf8bab4221d5a175058af9bdb9f2ed21ff8b218d621fbe2c8eef79b", intel: "50ee9c094cd43c5fd6355b626bb57a626ec47d9141f45dcf74bdbeaaffaab466"
    arch arm: "arm64", intel: "x86_64"
    url "https://github.com/myhades/rustboard/releases/download/v0.3.0/rustboard-#{version}-macos-#{arch}.tar.gz"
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
    sha256 "583a95274dfaaa27d463facb67fcbcaa099b88937c850510725296d70fc70d13"
    url "https://github.com/myhades/rustboard/releases/download/v0.3.0/rustboard-0.3.0-linux-x86_64.tar.gz"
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
