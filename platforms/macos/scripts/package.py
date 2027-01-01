#!/usr/bin/env python3
"""Package the signed macOS app, binaries and installation scripts."""
import argparse,hashlib,subprocess,tarfile,tempfile,tomllib
args=argparse.ArgumentParser()
args.add_argument("--release-url", help="HTTPS URL of this exact archive after upload")
options=args.parse_args()
if options.release_url and not options.release_url.startswith("https://"):raise SystemExit("Release URL must be HTTPS")
from pathlib import Path
root=Path(__file__).resolve().parents[3];out=root/'target/macos'
subprocess.run(['codesign','--verify','--deep','--strict',str(out/'Rustboard.app')],check=True)
for name in ['rustboardd','rustboard']:
    subprocess.run(['codesign','--verify','--strict',str(out/'bin'/name)],check=True)
arch=subprocess.check_output(['lipo','-archs',str(out/'bin/rustboardd')],text=True).strip()
if arch not in ('arm64','x86_64'):raise SystemExit('Expected a single supported architecture')
version=tomllib.loads((root/'Cargo.toml').read_text())['package']['version']
assets=root/'target/release-assets'
assets.mkdir(parents=True,exist_ok=True)
archive=assets/f'rustboard-{version}-macos-{arch}.tar.gz'
def executable_scripts(info):
    if info.name.endswith('.sh'):info.mode=0o755
    return info
with tarfile.open(archive,'w:gz') as tar:
    for name in ['bin','Rustboard.app']:tar.add(out/name,arcname=name)
    for name in ['install.sh','uninstall.sh','purge.sh','restart.sh','path.py']:tar.add(root/'platforms/macos/scripts'/name,arcname='platforms/macos/scripts/'+name,filter=executable_scripts)
    tar.add(root/'LICENSE',arcname='LICENSE')
    tar.add(root/'README.md',arcname='README.md')
with tempfile.TemporaryDirectory() as check:
    subprocess.run(['tar','-xzf',archive,'-C',check],check=True)
    subprocess.run(['xcrun','stapler','validate',Path(check)/'Rustboard.app'],check=True)
    for item in ['Rustboard.app','bin/rustboard','bin/rustboardd']:
        subprocess.run(['codesign','--verify','--strict','--check-notarization',Path(check)/item],check=True)
hasher=hashlib.sha256()
with archive.open('rb') as stream:
    for block in iter(lambda: stream.read(1024*1024), b''):hasher.update(block)
digest=hasher.hexdigest()
archive.with_suffix(archive.suffix+'.sha256').write_text(digest+'  '+archive.name+'\n')
formula=(root/'platforms/macos/packaging/rustboard.rb.in').read_text().replace('@VERSION@',version).replace('@URL@',options.release_url or archive.as_uri()).replace('@SHA256@',digest).replace('@ARCH@','arm64' if arch=='arm64' else 'intel')
tap=out/'Casks';tap.mkdir(parents=True,exist_ok=True)
(tap/'rustboard.rb').write_text(formula)
print(archive);print('SHA256',digest)
