"""pagecopy_mt_do.py <command> ... - run shards of the multi-threaded page copy tests on DigitalOcean droplets
(PAGE-COPY-MT-TEST-PLAN-2026-12-20.md, section 3.3). Runs on the developer machine; needs doctl (logged in)
and OpenSSH. Every droplet has the tag pagecopy-mt. Droplets cost money while they exist: "collect" deletes a
droplet as soon as its results are copied, "down" deletes all of them.

  up <bundle.tar.gz> <shard> [<shard> ...]   create one droplet per shard, copy the bundle, start the shard
  status                                    one line per droplet: shard, last progress line, DONE or not
  collect <results folder>                  copy the results of finished droplets, then delete them
  down                                      delete all droplets with the tag, the firewall and the guard task

The bundle (made on the build machine): fb/ (gen/Release/firebird of the test build) and scripts/ (the
pagecopy_mt_*.py files). Options (environment): PMT_SIZE (default s-8vcpu-16gb), PMT_REGION (fra1),
PMT_SCALE (1.0), PMT_KEY (path of the public ssh key, default ~/.ssh/id_ed25519.pub)."""
import datetime
import json
import os
import shutil
import subprocess
import sys
import time
import urllib.request

TAG = "pagecopy-mt"
FW = "pmt-fw"
GUARD = "pmt-guard"
SIZE = os.environ.get("PMT_SIZE", "s-8vcpu-16gb")
REGION = os.environ.get("PMT_REGION", "fra1")
SCALE = os.environ.get("PMT_SCALE", "1.0")
KEY = os.environ.get("PMT_KEY", os.path.expanduser("~/.ssh/id_ed25519.pub"))
SSH = r"C:\Windows\System32\OpenSSH\ssh.exe" if os.name == "nt" else "ssh"
SCP = r"C:\Windows\System32\OpenSSH\scp.exe" if os.name == "nt" else "scp"
SSH_OPT = ["-o", "StrictHostKeyChecking=no", "-o", "UserKnownHostsFile=" + os.devnull, "-o", "ConnectTimeout=15",
           "-o", "LogLevel=ERROR", "-i", KEY[:-4] if KEY.endswith(".pub") else KEY]
DOCTL = shutil.which("doctl") or "doctl"

CLOUD_INIT = """#cloud-config
package_update: true
packages: [libicu74, libtommath1, libtomcrypt1, libedit2, zlib1g, libncurses6, python3-venv, libgssapi-krb5-2]
runcmd:
  - python3 -m venv /root/venv
  - /root/venv/bin/pip install -q firebird-driver==2.0.3
  - touch /root/CLOUD_INIT_DONE
"""

RUN_SHARD = """#!/bin/bash
# run_shard.sh <shard> <scale>: unpack the bundle, make the roots, run the shard (at most 6 hours)
set -u
cd /root
mkdir -p pmt && tar xzf bundle.tar.gz -C pmt
P=/root/venv/bin/python
$P pmt/scripts/pagecopy_mt_roots.py /root/pmt/fb /root/pmt/fb/plugins/libEngine13.so /root/w > /root/roots.log 2>&1
mkdir -p /root/out
timeout 6h $P -u pmt/scripts/pagecopy_mt_shard.py "$1" /root/w/roots /root/out scale="$2" > /root/out/shard.out 2>&1
[ -f /root/out/DONE ] || echo "timeout or crash rc=$?" > /root/out/DONE
"""


def doctl(*args, parse=True):
    r = subprocess.run([DOCTL, *args] + (["-o", "json"] if parse else []), capture_output=True, text=True)
    if r.returncode:
        raise SystemExit("doctl %s: %s" % (" ".join(args[:3]), (r.stderr or r.stdout).strip()[:500]))
    return json.loads(r.stdout or "null") if parse else r.stdout


def droplets():
    return [d for d in (doctl("compute", "droplet", "list", "--tag-name", TAG) or [])]


def ip_of(d):
    for net in d["networks"]["v4"]:
        if net["type"] == "public":
            return net["ip_address"]
    return None


def ssh(ip, command, timeout=60):
    return subprocess.run([SSH, *SSH_OPT, "root@" + ip, command], capture_output=True, text=True, timeout=timeout)


def scp(src, dst, timeout=900):
    return subprocess.run([SCP, *SSH_OPT, "-q", src, dst], capture_output=True, text=True, timeout=timeout)


def key_id():
    """The id of the account ssh key that is the local key; import the local key if there is none."""
    local = open(KEY, encoding="ascii").read().split()[1]
    for k in doctl("compute", "ssh-key", "list") or []:
        if k["public_key"].split()[1] == local:
            return str(k["id"])
    return str(doctl("compute", "ssh-key", "import", "pmt-key", "--public-key-file", KEY)[0]["id"])


def firewall():
    for fw in doctl("compute", "firewall", "list") or []:
        if fw["name"] == FW:
            return
    my_ip = urllib.request.urlopen("https://api.ipify.org", timeout=20).read().decode().strip()
    doctl("compute", "firewall", "create", "--name", FW, "--tag-names", TAG,
          "--inbound-rules", "protocol:tcp,ports:22,address:%s/32" % my_ip,
          "--outbound-rules", "protocol:tcp,ports:all,address:0.0.0.0/0 protocol:udp,ports:all,address:0.0.0.0/0 "
                              "protocol:icmp,address:0.0.0.0/0")


def guard(hours=8):
    """A Windows scheduled task that deletes the tagged droplets if this session forgets them."""
    if os.name != "nt":
        return
    t = datetime.datetime.now() + datetime.timedelta(hours=hours)
    cmd = '"%s" compute droplet delete --tag-name %s --force' % (DOCTL, TAG)
    subprocess.run(["schtasks", "/create", "/f", "/tn", GUARD, "/sc", "once", "/sd", t.strftime("%m/%d/%Y"),
                    "/st", t.strftime("%H:%M"), "/tr", cmd], capture_output=True, text=True)


def up(bundle, shards):
    kid = key_id()
    firewall()
    guard()
    ci = os.path.join(os.path.dirname(os.path.abspath(bundle)), "cloud-init.yaml")
    open(ci, "w", newline="\n").write(CLOUD_INIT)
    rs = os.path.join(os.path.dirname(os.path.abspath(bundle)), "run_shard.sh")
    open(rs, "w", newline="\n").write(RUN_SHARD)
    names = ["pmt-" + s.lower() for s in shards]
    doctl("compute", "droplet", "create", *names, "--size", SIZE, "--image", "ubuntu-24-04-x64", "--region", REGION,
          "--tag-names", TAG, "--ssh-keys", kid, "--user-data-file", ci, "--wait")
    by_name = {d["name"]: d for d in droplets()}
    for shard, name in zip(shards, names):
        ip = ip_of(by_name[name])
        for _ in range(60):          # ssh up and cloud-init finished
            try:
                if ssh(ip, "test -f /root/CLOUD_INIT_DONE && echo ok").stdout.strip() == "ok":
                    break
            except subprocess.TimeoutExpired:
                pass
            time.sleep(10)
        else:
            print(name, ip, "cloud-init not finished, shard not started")
            continue
        for f in (bundle, rs):
            r = scp(f, "root@%s:/root/%s" % (ip, "bundle.tar.gz" if f == bundle else "run_shard.sh"))
            if r.returncode:
                print(name, "scp failed", r.stderr[-300:])
        ssh(ip, "chmod +x /root/run_shard.sh; setsid nohup /root/run_shard.sh %s %s > /root/run.out 2>&1 "
                "< /dev/null &" % (shard, SCALE))
        print(name, ip, "started", shard)


def status():
    rows = []
    for d in droplets():
        ip = ip_of(d)
        try:
            r = ssh(ip, "tail -1 /root/out/progress.txt 2>/dev/null; test -f /root/out/DONE && cat /root/out/DONE; "
                        "grep -c END /root/out/progress.txt 2>/dev/null; uptime | sed 's/.*load/load/'")
            out = r.stdout.strip().splitlines()
        except subprocess.TimeoutExpired:
            out = ["ssh timeout"]
        rows.append((d["name"], d["status"], " | ".join(out)[:250]))
    for row in rows:
        print("%-12s %-8s %s" % row)
    if not rows:
        print("no droplets with tag", TAG)
    return rows


def collect(results):
    for d in droplets():
        ip = ip_of(d)
        if ssh(ip, "test -f /root/out/DONE && echo done").stdout.strip() != "done":
            continue
        shard = d["name"][4:].upper()
        dest = os.path.join(results, shard)
        os.makedirs(dest, exist_ok=True)
        ssh(ip, "cd /root/out && tar czf /root/out.tgz --exclude=db *.jsonl *.log progress.txt DONE shard.out "
                "/root/roots.log /root/run.out 2>/dev/null; ls -la /root/out.tgz")
        r = scp("root@%s:/root/out.tgz" % ip, os.path.join(dest, "out.tgz"))
        if r.returncode == 0 and os.path.getsize(os.path.join(dest, "out.tgz")) > 0:
            subprocess.run(["tar", "xzf", "out.tgz"], cwd=dest)
            doctl("compute", "droplet", "delete", str(d["id"]), "--force", parse=False)
            print(d["name"], "collected to", dest, "and deleted")
        else:
            print(d["name"], "copy failed, droplet kept:", r.stderr[-300:])


def down():
    for d in droplets():
        doctl("compute", "droplet", "delete", str(d["id"]), "--force", parse=False)
        print("deleted", d["name"])
    for fw in doctl("compute", "firewall", "list") or []:
        if fw["name"] == FW:
            doctl("compute", "firewall", "delete", fw["id"], "--force", parse=False)
            print("deleted firewall", FW)
    for k in doctl("compute", "ssh-key", "list") or []:
        if k["name"] == "pmt-key":
            doctl("compute", "ssh-key", "delete", str(k["id"]), "--force", parse=False)
    if os.name == "nt":
        subprocess.run(["schtasks", "/delete", "/f", "/tn", GUARD], capture_output=True)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    c = sys.argv[1]
    if c == "up":
        up(sys.argv[2], sys.argv[3:])
    elif c == "status":
        status()
    elif c == "collect":
        collect(sys.argv[2])
    elif c == "down":
        down()
    else:
        raise SystemExit(__doc__)
