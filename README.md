# Linux User Management System

A web page for managing the people on a shared Linux server, such as a lab machine, GPU box, class server or small company host. Add people one at a time or in bulk, reset passwords, give or take admin rights, manage SSH keys and groups, lock or delete accounts, and let a health check find risky or forgotten accounts.

It is **one Python file** with no dependencies to install. It doesn't need a database or Docker. It makes every change with the same standard commands a sysadmin would type (`useradd`, `usermod`, `chpasswd`, `gpasswd`).

![The users list](docs/users.png)

*(Screenshots use made-up demo accounts.)*

## Quick start

```bash
curl -fsSL https://raw.githubusercontent.com/JODE-HRK/Linux-User-Management-System/main/install.sh | sudo bash
sudo usermgr
```

It prints a link like `http://127.0.0.1:8787/#t=…`; open it. The part after `#t=` is a secret key, so keep the link private.

By default the page only accepts connections from the server itself. To use it from your own computer, pick one of these:

**A. Open it to other computers over HTTPS.** This is the simplest option:

```bash
sudo usermgr --public --address 203.0.113.7      # your server's public IP
```

It prints `https://203.0.113.7:8787/#t=…`, which you open on any computer.
- It makes its own encryption certificate, so the browser warns once ("not private"). Click **Advanced → Proceed**.
- On a cloud server (Tencent, Alibaba, AWS, …), also allow **TCP port 8787** in the provider's web console, under Firewall or Security group.
- Add `--allow-ip YOUR.IP` so that only your own computer or network can reach the page.

**B. Use an SSH tunnel.** Nothing is exposed to the internet. On your laptop, run:

```bash
ssh -L 8787:127.0.0.1:8787 you@your-server
```

then open the printed `http://127.0.0.1:8787/#t=…` link on your laptop.

**Want it always on?** Install it as a service that starts at boot:

```bash
curl -fsSL https://raw.githubusercontent.com/JODE-HRK/Linux-User-Management-System/main/install.sh | sudo bash -s -- --service
# or, reachable from other computers over HTTPS:
curl -fsSL https://raw.githubusercontent.com/JODE-HRK/Linux-User-Management-System/main/install.sh | sudo bash -s -- --service --public --address 203.0.113.7
sudo usermgr url          # shows the link again at any time
```

## Cloud server or your own machine?

usermgr works the same on any Linux machine: a rented cloud server, a lab server under a desk, a university machine, your own PC or a Raspberry Pi. What differs is the login account and how other computers reach the page.

### `root` and your login account

- **`root`** is the built-in system administrator (UID 0) and exists on every Linux machine. usermgr lists it under **System** and never changes it.
- **Your login account** is the account you use every day, with admin rights through `sudo`:
  - on cloud servers, the provider creates it, for example `lighthouse` (Tencent Cloud Lighthouse), `ubuntu` (Ubuntu images) or `ec2-user` (AWS);
  - on your own machine, it is the account made when Linux was installed (Ubuntu's installer adds it to the `sudo` group).

When you start usermgr with `sudo`, it **protects the account you're logged in as**, so you can't lock or delete yourself from the page. If you log in directly as `root`, add `--protect YOUR-ACCOUNT`.

### Reaching the page from other computers

| Situation | What to do |
|---|---|
| **Cloud server** (Tencent, Alibaba, AWS, …) | `sudo usermgr --public --address PUBLIC-IP`, then allow **TCP 8787** in the provider's web console (Firewall / Security group). |
| **Own machine, same network** (office, lab or home Wi-Fi) | `sudo usermgr --public`. The link uses the machine's local IP, like `https://192.168.1.20:8787/#t=…`, and works from any computer on that network. No `--address` and no web console needed. |
| **Own machine, from outside** (from home, over the internet) | The machine is usually behind a router, so it has no public address of its own. Best to worst:<br>• connect through your organisation's **VPN** (most universities have one), then use the local-IP link;<br>• use an **SSH tunnel** (option B above), if you can SSH in from outside;<br>• set up **port forwarding** on the router (TCP 8787 to this machine) and run `--address ROUTER-PUBLIC-IP`. This puts the page on the internet, so add `--allow-ip`. |

**Firewall on the machine itself:** if it runs `ufw` (Ubuntu) or `firewalld` (Fedora, RHEL, Rocky), usermgr detects it and prints the command that opens the port, for example `sudo ufw allow 8787/tcp`.

**A good lab setup:** `sudo usermgr --public --allow-ip 192.168.1.0/24`. Anyone on the lab network can open the page with the link, and nobody outside it can even connect.

## What it does

| | |
|---|---|
| **Users list** | Search, and filter by people, admins, online, or locked. Shows status, groups, last login and home folder size, and exports to CSV. |
| **New user** | Suggests a username from the full name. Generates a password that is **shown once** and makes them choose their own at first login. Can also set groups, sudo, an **expiry date** (for students, interns, visitors) and an SSH key. |
| **Add many** | Paste one person per line (`alice`, `bob, Bob Chen`, `carol, Carol Wu, docker`). Everyone gets a password, and you can download the list as a CSV. |
| **Per person** | Edit name, shell and expiry date. Turn sudo on or off, add or remove groups, reset the password. Add or remove SSH keys, with fingerprints shown; pasted private keys are refused. Stop their running programs. |
| **Lock** | Blocks password **and** SSH-key logins but keeps all their files. Can be undone, and unlocking restores their previous expiry date. |
| **Delete** | Asks you to type the name to confirm. Can save a `.tar.gz` copy of the home folder first. Won't delete a home folder that is shared or owned by someone else, and suggests locking instead. |
| **Groups** | Create groups and add or remove people. Warns before adding someone to groups that amount to root access (`docker`, `lxd`, `libvirt`, `disk`, …). |
| **Health check** | Flags extra root (UID 0) accounts, empty passwords, accounts unused for 90+ days, locked accounts with programs still running, home folders anyone can write to, `.ssh` permissions that break key login, sudo rules or group entries for people who no longer exist, and home folders left behind by deleted users. |
| **History** | Every change, with who, when, from where and the result, kept in `/var/log/usermgr.log`. Passwords are never logged. |

Light and dark themes follow your system, and the page works on a phone.

<table>
<tr><td><img src="docs/user.png" alt="One person's page"></td><td><img src="docs/add-many.png" alt="Adding many people at once"></td></tr>
<tr><td><img src="docs/health.png" alt="Health check"></td><td><img src="docs/users-dark.png" alt="Dark theme"></td></tr>
</table>

## From the terminal

```bash
usermgr list               # people: admin, status, last login, groups   (--all adds system accounts, --json)
sudo usermgr check         # the health check; exit code 1 if something needs attention (good for cron)
sudo usermgr url           # link of the running service
usermgr --help
```

## Safety

Root access through a web page deserves care, so the defaults are strict:

- **It listens only on this machine** (`127.0.0.1`) unless you ask for `--public`. Plain HTTP on the network is refused: `--public` always uses HTTPS (TLS 1.2+), and visitors who type `http://` are redirected.
- **`--allow-ip`** limits which addresses can connect at all. Use it when the page is public.
- **Every request needs the secret key** from the link. The key is never stored in the page address after loading, and it changes every time `usermgr` starts, unless it runs as a service or with `--token-file`.
- **It won't hand out root.** It never changes `root` or system accounts (UID below 1000), unless started with `--allow-system`.
- **It won't lock you out.** It refuses to lock, delete or remove admin rights from the account that started it (or the one given with `--protect`).
- **It runs nothing as root inside a user's home folder.** SSH key files are written as that user, so a planted symlink can't trick it into overwriting system files.
- **It's hardened against malicious names.** Names and comments users can set themselves (like their full name) are escaped, and a strict Content Security Policy blocks injected scripts.
- **Without root**, or with `--read-only`, the page is view-only.

## Options

```
sudo usermgr [serve] [options]
  --public            reachable from other computers over HTTPS (creates a self-signed certificate)
  --address IP        your public IP or domain, for the printed link and the certificate
  --allow-ip IP[/NET] only these addresses may connect (repeat, or separate with commas)
  --port N            port (default 8787; 0 = any free port)
  --host ADDR         address to listen on (default 127.0.0.1, or 0.0.0.0 with --public)
  --open              open the page in a browser
  --read-only         view only
  --allow-system      also allow changing system accounts
  --protect USER      never lock/delete/demote this account (default: whoever ran sudo)
  --token-file FILE   keep the key in a file so the link survives restarts
  --cert C --key K    use your own certificate (e.g. from Let's Encrypt) instead of a self-signed one
```

Files it uses:
- `/etc/usermgr/`: the key (`token`), the self-signed certificate (`cert.pem`, `key.pem`) and the last link settings. When not run as root, this is `~/.config/usermgr/`.
- `/var/log/usermgr.log`: the history.
- `/var/lib/usermgr/state.json`: remembers expiry dates while accounts are locked.
- `/var/backups/usermgr/`: home-folder copies made when deleting.

You can move them with the `USERMGR_LOG`, `USERMGR_STATE` and `USERMGR_BACKUPS` environment variables.

## Install options

```bash
sudo bash install.sh                    # from a clone; installs to /usr/local/bin
bash install.sh                         # without sudo: installs to ~/.local/bin (view-only unless run with sudo)
sudo bash install.sh --service --port 9000
sudo bash install.sh --service --public --address 203.0.113.7 --allow-ip 198.51.100.0/24
sudo bash install.sh --uninstall        # removes the command and the service, keeps the log and backups
```

## Requirements

- Linux with Python 3.8 or newer.
- The standard `useradd`/`usermod`/`chpasswd`/`gpasswd` tools, which are already installed on Debian, Ubuntu, RHEL, Rocky, Fedora, openSUSE, Arch and others.
- systemd only for `--service`; `openssl` only for `--public` (it creates the certificate).

## Tests

```bash
tests/run.sh            # safe: changes nothing on your machine
REAL=1 tests/run.sh     # also creates, changes and deletes a throwaway user (needs root or passwordless sudo)
```

GitHub Actions runs both on every push, on Python 3.8 and 3.12.

## Related

[Linux-Tools](https://github.com/JODE-HRK/Linux-Tools) has more small tools for shared Linux servers: run programs at boot or on a schedule, see who is using the GPUs, get a phone notification when a job finishes, and more.

## License

MIT. See [LICENSE](LICENSE).
