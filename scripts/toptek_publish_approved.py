#!/usr/bin/env python3
"""Publish a locally reviewed Windows binary. Run as root on Toptek Ubuntu.
Requires explicit SHA-256 approval. Does not download or execute binaries."""
import argparse, base64, fcntl, hashlib, json, os, pathlib, re, shutil, subprocess, tempfile

def main():
    p=argparse.ArgumentParser()
    p.add_argument('channel',choices=['clientes','tecnicos'])
    p.add_argument('build',type=int)
    p.add_argument('exe',type=pathlib.Path)
    p.add_argument('--approved-sha256',required=True)
    p.add_argument('--publish',action='store_true',required=True)
    a=p.parse_args()
    if os.geteuid()!=0: p.error('Run as root')
    if a.build<100 or not re.fullmatch('[0-9a-f]{64}',a.approved_sha256): p.error('Invalid build or hash')
    root=pathlib.Path('/var/www/toptek-updates')
    keys=pathlib.Path('/opt/toptek-updates/keys')
    backup=pathlib.Path('/opt/toptek-updates/backup')
    backup.mkdir(mode=0o700,exist_ok=True)
    with open('/opt/toptek-updates/publish.lock','a') as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        manifest=root/(a.channel+'.json')
        with tempfile.TemporaryDirectory(dir=root) as tmp:
            t=pathlib.Path(tmp)
            def verify(payload,sig):
                (t/'verify-payload').write_bytes(payload)
                (t/'verify-signature').write_bytes(sig)
                subprocess.run(['openssl','pkeyutl','-verify','-rawin','-pubin','-inkey',str(keys/'public.pem'),'-in',str(t/'verify-payload'),'-sigfile',str(t/'verify-signature')],check=True)
            old=json.loads(manifest.read_text())
            raw=base64.b64decode(old['payload'],validate=True)
            verify(raw,base64.b64decode(old['signature'],validate=True))
            prior=json.loads(raw)
            if prior['channel']!=a.channel or a.build<=prior['build']: p.error('Build must increase in the same channel')
            staged=t/'candidate.exe'
            shutil.copyfile(a.exe,staged)
            with staged.open('rb') as stream:
                if stream.read(2)!=b'MZ': p.error('Not a Windows executable')
                stream.seek(0)
                digest=hashlib.file_digest(stream,'sha256').hexdigest()
            if digest!=a.approved_sha256: p.error('Approved hash mismatch')
            dest=root/f'{a.channel}-{a.build}.exe'
            if dest.exists(): p.error('Build already exists; refusing overwrite')
            payload=json.dumps(dict(channel=a.channel,build=a.build,version=f'R{a.build//100}.{a.build%100}',size=staged.stat().st_size,sha256=digest),separators=(',',':')).encode()
            (t/'payload').write_bytes(payload)
            subprocess.run(['openssl','pkeyutl','-sign','-rawin','-inkey',str(keys/'private.pem'),'-in',str(t/'payload'),'-out',str(t/'signature')],check=True)
            sig=(t/'signature').read_bytes()
            verify(payload,sig)
            new=t/'manifest.json'
            new.write_text(json.dumps(dict(payload=base64.b64encode(payload).decode(),signature=base64.b64encode(sig).decode())))
            saved=backup/f'{a.channel}-before-{a.build}.json'
            with saved.open('xb') as out: out.write(manifest.read_bytes())
            saved.chmod(0o600)
            staged.chmod(0o644)
            new.chmod(0o644)
            os.replace(staged,dest)
            os.replace(new,manifest)
            print(f'Published {a.channel} build {a.build} SHA256 {digest}')

if __name__=='__main__':
    main()
