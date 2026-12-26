# deploy

EiN on one Linux machine with podman or Docker and their compose. The installer on
[einhq.eu](https://einhq.eu) asks how EiN is to be installed, fetches this repository into `~/ein`
and runs `setup.sh` with the answers as its options:

```bash
curl -fsSL https://einhq.eu/install.sh | bash              # asks, each default shown
curl -fsSL https://einhq.eu/install.sh | bash -s -- --yes  # the defaults, asking nothing
```

`setup.sh` asks nothing. Every setting is an option of it, and the secrets come in the environment,
off the command line: `INITIAL_ADMIN_PASSWORD`, the admin's first password at the install (made
here when it is not given), and `EIN_SOURCE_KEY` (below).

What is installed is EiN and its database. The media service, the assistant's language model, the
Devices module's sidecar, an address lookup server and the modules are added to it with options, at
the first install or any time after:

```bash
./setup.sh --ems              # the media service: every media tool and model, an image of about 30 GB
./setup.sh --llm              # the assistant's language model, Qwen3.5-4B in llama.cpp
./setup.sh --devices          # the Devices module's sidecar: an MQTT broker for its devices on port 1883,
                              # a listener for devices on the network, a restreamer for cameras
./setup.sh --nominatim europe/sweden
                              # an address lookup server of your own, Nominatim, with the map of a region
./setup.sh --module archive   # a module, which EiN installs at its start with the modules it needs (archive needs ems)
./setup.sh                    # update: this folder and the newest releases, pulled and restarted
./setup.sh --only core        # update one service, core, ems, db, llm, devices, nominatim or supervisor,
                              # and restart only it; --only core,db several
./setup.sh --only core --core-version 0.4.0
                              # EiN's release 0.4.0 instead of the newest, as EiN asks when it cannot update
                              # from the one here at once; ./setup.sh again then takes it to the newest
./setup.sh --no-supervisor    # leave the supervisor out (below); --supervisor adds it again
./setup.sh --http-port 8081   # the web interface's port; --ssh-port SSH and SFTP's
./setup.sh --bind 127.0.0.1   # listen on this machine alone, behind an HTTPS proxy of your own
./setup.sh --timezone Europe/Stockholm
                              # the time zone EiN shows times in and reads a camera's clock in when the picture
                              # names none; at the install this machine's, which on a server is often UTC
./setup.sh --name ein-test    # the installation's name (default ein), which names its containers, networks
                              # and volumes: a second installation on this machine, in a folder of its own,
                              # takes another; given to an installation, it renames it
```

At the first run only, when it writes `.env`: `--data DIR` names the data folder (default `./data`)
and `--engine podman|docker` the container engine.

The installer passes the same options on: `curl … | bash -s -- --ems --module archive`. An option
chosen once is kept in `.env`; `--no-ems`, `--no-llm`, `--no-devices` and `--no-nominatim` leave one
out again, and its data stays.
`./setup.sh --help` lists everything.

```
compose.yaml            EiN and PostgreSQL: the base every install runs
compose.ems.yaml        the media service, which --ems adds
compose.llm.yaml        the language model, which --llm adds
compose.devices.yaml    the Devices module's sidecar, which --devices adds
compose.nominatim.yaml  the address lookup server, which --nominatim adds
compose.supervisor.yaml the supervisor, which an installation from GitHub's einhq has
supervisor/             the supervisor's image: its server, supervisor.py, and what setup.sh needs to run in it
setup.sh                updates this folder, writes .env and compose.override.yaml, pulls or builds the images, starts

llm/                    the language model's chat template
src/                    the sources setup.sh fetches: ems with its option, and core, db and module-devices
                        from your own
.env                    the settings, with the passwords made at the install
compose.override.yaml   the options in .env as services, and podman's restart policy, written by setup.sh
data/                   your files, the installed modules and the database, unless --data named another folder at the install
```

The last four are made here and are not in the repository. Every run of `setup.sh` first brings this
folder up to date, and runs the new `setup.sh` when that changed it, so an update takes the compose
files and the script as they are now: from GitHub's `einhq` it moves to deploy's newest release (the
tag `v0.1.2`, say) whose supervisor image GitHub has built, and from another source to the newest
commit of its `main` (a fast-forward `git pull`). A local commit or change here that this cannot
pass stops it, and `git status` says why. One run at a time: a second waits for the first to end,
under `flock` on this folder.

Core, the database, the media service, this repository (with the supervisor) and the devices
sidecar have releases: each keeps its version in `version.json` (module-devices' in
`sidecar/version.json`), which the daily publish raises as their commits since the last release
call for. GitHub builds each release once, from its tag, and never again: EiN's as
`ghcr.io/einhq/core:0.1.1` with the web interface built in, the database's as `ghcr.io/einhq/db`,
the media service's as `ghcr.io/einhq/ems`, the sidecar's as `ghcr.io/einhq/devices` and the
supervisor's as `ghcr.io/einhq/supervisor`, each saying its version in the `eu.einhq.version`
label. There is no `:main`: a version names one image. From another source they are built here
instead (below). The model's is llama.cpp's own, named by digest in `compose.llm.yaml`, and the
address lookup server's mediagis/nominatim, named in `compose.nominatim.yaml`.

`.env` pins the release each service runs: `EIN_CORE_VERSION`, `EIN_DB_VERSION`,
`EIN_EMS_VERSION`, `EIN_DEVICES_VERSION` and `EIN_SUPERVISOR_VERSION`, which the compose files
read. A run pins each to the newest release on GitHub's registry and pulls it: EiN and the database
the newest of all, the supervisor this folder's own, and the media service and the sidecar the
newest release the modules installed in the data folder take, of the line they ask for in their
`mod.json` and no older than the version (`"services": { "ems": "^0.4.4" }`: the newest 0.4, 0.4.4
or later). A run after EiN comes up pins what its modules ask for then, and restarts that service; a
release not published yet leaves the service at the version it has. `./setup.sh --only ems` is the
update after a module's, when EiN's Status page says the media service is too old for it. An
installation from before releases ran `:main` and lines (`EIN_EMS_TAG`): its first update pins them,
and removes the images they named.

## Backup and restore

```bash
./setup.sh --backup /mnt/backup/ein --keep 14   # a backup in a new folder there, the newest 14 kept
./setup.sh --restore /mnt/backup/ein            # its newest put back, and EiN started on it
```

A backup is a folder named by the time it began, such as `2026-11-26-033000`, beside `latest`, which
points at the newest: the database as a dump (`ein.dump`), `.env` and `ems.keys` (`env`), and of the
data folder `files`, `old` and `modules`. The renditions are left out: after a restore EiN finds that
they are gone and makes them again, which takes as long as making them did the first time.
`--with-renditions` takes them along (`files-volatile`, wherever `EIN_VOLATILE_DIR` has them), and so
does a backup when EiN could not make them again, and `setup.sh` says why: it is not running, has no
media service, is, or has a module, from before it could do that, or something in their folder is made by
nothing, such as a rendition moved away from its file. Not made again are those of a folder whose processing no longer asks
for renditions, and of an original the media service cannot read. A file the backup before holds unchanged is a hard link to it there, so a backup takes
the room of what changed while each is whole on its own; `--keep N` removes all but the newest N. The model, Nominatim's map,
`src/` and `compose.override.yaml` are made again, and with the Album folders module its folders in
`files/albums`. It needs `rsync`, and it backs up a running EiN: the files are copied while EiN runs,
then EiN is paused while what changed is copied and the dump takes its snapshot, which is as long
as rsync takes to look through the files again (seconds for a family's archive, minutes for a
million files on a busy spinning disk), and goes on while the dump is written. Where the engine cannot pause it, EiN is stopped
until the dump is done. Put it on another disk, and on a timer of your own: the documentation's
[Your data](https://einhq.eu/docs/admin/data.html) has one, and how to copy the backups off the
machine, encrypted.

`--without-files` backs up what is not on the originals' disk: the database, the modules and `.env`, in
minutes and without a pause. It is for a database on one SSD beside originals on a mirror
(`--db-dir`), each night onto the mirror, in a folder of its own:

```bash
./setup.sh --backup /data/ein-backup --without-files --keep 14
```

It brings EiN back when the SSD is lost, not when the machine or the originals are. Its restore leaves the
files in the data folder as they are, and is refused where there are none. What came or went after
the dump then disagrees with the database: `restore-check`, in EiN's terminal, lists it, and with
`--apply --to FOLDER` puts the files that came later in a folder.

`--restore DIR` takes the newest backup in `DIR`, or the backup `DIR` is. Here, it replaces the
database and the files of the installation with the backup's; on a new machine, in a fresh clone of
this repository, it installs EiN from the backup, with `--data`, `--db-dir`, `--volatile-dir` and
`--engine` as at an install. It puts back `.env` with this machine's own settings in it, copies the
files into the data folder, and runs `setup.sh`, which loads the dump into the database before EiN starts on it, keeping
the database at the release the backup names, since a dump loads only into the TimescaleDB it was
made with. A run cut short while it copies the files is run again, `--restore` and all but for
`--data`, `--db-dir` and `--volatile-dir`, which `.env` has by then; one cut short after
that is finished by `./setup.sh`. From a backup without the renditions, those here from before the backup
stay, and the rest are made again.

## The supervisor

An installation from GitHub's `einhq` has the supervisor, unless `--no-supervisor` leaves it out
(`EIN_SUPERVISOR` in `.env`; `--supervisor` adds it to an installation from before it). It is the
one container that holds the container engine's socket, which EiN never gets: Docker's socket is
root on the machine, and rootless podman's the whole account, while EiN faces the network and runs
its modules' code. EiN asks it, on the compose network with `SUPERVISOR_KEY`, for a fixed set of
services by name: to install the media service, the language model, the sidecar or the address lookup
server with a region's map, to give that server another region, to remove any of the four, to update
any service, or how each stands. Settings → Modules in EiN shows them, and `supervisor status`,
`supervisor install`, `supervisor remove` and `supervisor update` in EiN's shell do the same.

It does each as a job, `setup.sh` with the options for it, run in a container of its own image
(`supervisor/`, `ghcr.io/einhq/supervisor`) with this folder, the data folder and the folders `.env`
names outside it mounted at their own paths, which goes on while the supervisor is made again; its
output is in `supervisor/` in the data folder. Once an hour it reads which releases GitHub's registry has, and says of each service
the newer release an update would install, when there is one; the model and the address lookup server
have one when `compose.llm.yaml` or `compose.nominatim.yaml` names another image than they run. A
region is checked before the job starts: Geofabrik has its map, and twice the map's file fits in
`NOMINATIM_MEMORY`. Unasked, it updates the media service or the
sidecar within a minute of a module asking for a version it does not run, another line or a newer
patch (`^0.4.6` while it runs 0.4.4), and each night at `EIN_UPDATE_AT` (04:00; `off` for never)
every service that has an update. Its updates leave a service that runs its newest release as it
is.

With the supervisor, every `setup.sh` runs in its image, the one run here too: this machine needs the
engine and its socket alone (setup.sh turns on `podman.socket` under podman), and the services are
made by the same compose whoever starts the run. The image has podman's remote client with
podman-compose 1.6.0, and Docker's CLI with its compose.

From another source the images are built here, and there is no supervisor.

`--only` puts a service whose new image does not come up (EiN does not answer, the database, the
media service or the model is not healthy, another service stops or restarts) back on the image it
ran, and fails, saying so.

## Running it

`setup.sh` picks podman when it is installed and Docker otherwise (`--engine docker` picks
Docker), and keeps the engine in `.env`: a later run uses it, whichever else is installed. After the
install, compose works from this folder as usual, and with every compose: each reads
`compose.override.yaml` beside `compose.yaml` on its own, so the options are always in.

```bash
podman compose ps               # or docker compose
podman compose logs -f core
podman compose down             # stop; `up -d` starts again
```

Port 8080 is the web interface and 2222 SSH and SFTP, on every address of the machine; when
something else on the machine has one, `setup.sh` takes the next free port and says so. Set
`EIN_BIND=127.0.0.1` in `.env` to keep them to the machine behind an HTTPS proxy of your own. The
database, the media service, the model and Nominatim are reached only by EiN, on the compose network; the
database is on a network of its own beside it, which EiN alone joins, isolated from the other. Each
wants a secret `setup.sh` made in `.env`: the database `POSTGRES_PASSWORD`, the media service
`EMS_KEY`, and the model `LLM_KEY`, which each run of `setup.sh` adds to a `.env` that lacks it.

A program on another machine that uses the media service, such as a scanning station, reaches it
when `.env` sets `EIN_EMS_BIND` to this machine's address on your network (or `0.0.0.0`): the media
service is then published there, at `EIN_EMS_PORT` (18181). It answers plain HTTP, so only on a
network you trust. Give such a caller a key of its own in `ems.keys` beside `.env`, a line
`<key> <name> [<weight>]`, which `setup.sh` mounts into the media service when the file is there;
the weight is the caller's share when requests wait, and EiN keeps `EMS_KEY`. Run `./setup.sh` after
either.

Under rootless podman a port published on the compose network reaches EiN from an address of that
network, so EiN would see every client as that one address. There EiN gets a network of its own
instead, which keeps each client's address: pasta, or slirp4netns with its own port handler under
podman-compose before 1.1, which knows no pasta. It then reaches the database, the media service, the
model and Nominatim on the machine's loopback, where they are published on 127.0.0.1 alone:
`EIN_DB_PORT` (15432), `EIN_EMS_PORT` (18181), `EIN_LLM_PORT` (18190) and `EIN_NOMINATIM_PORT`
(18280), each moved to the next free port like EiN's own. Under slirp4netns a proxy on the machine reaches EiN from 10.0.2.2, not from loopback, so
EiN believes the forwarding headers of 10.0.2.2 too (`TRUSTED_PROXIES`, which takes the addresses
`.env` names in it besides). When neither is installed, `setup.sh` says so, and
EiN stays on the compose network: install `passt`, which has pasta.

slirp4netns carries about a fifth of a gigabit network to a client on it: 20–25 MB/s, where pasta
carries 117. `setup.sh` says so when it gives EiN slirp4netns though pasta is installed. With the
supervisor every run has podman-compose 1.6.0, its image's; without it, a podman-compose 1.1 or
newer for your user (`pipx install podman-compose`) takes the place of Ubuntu 24.04's 1.0.6, and
the next `./setup.sh` moves EiN to pasta. Under pasta a program on the machine that reaches EiN at
the machine's own network address comes from the router's address instead, so a proxy there points
at 127.0.0.1, where it comes from loopback and EiN believes it.

The admin account's first password is `INITIAL_ADMIN_PASSWORD` in `.env`, which EiN takes at its
first start. One chosen at the install, `INITIAL_ADMIN_PASSWORD` in `setup.sh`'s environment, is
removed from `.env` once EiN has answered. One made by `setup.sh` is shown at the end of every run
while its line is there: sign in as `admin`, change the password, and delete the line.

EiN starts again when the machine does, and `setup.sh` ends by saying whether it will. Docker's
daemon starts it when Docker is enabled at boot. Under podman, `podman-restart.service` starts it,
and only containers whose policy is `restart: always`, which `compose.override.yaml` gives every
service there. `setup.sh` enables that unit; under rootless podman it is a user unit, which runs at
boot only for a user who lingers, and `setup.sh` enables lingering too when the system lets it, or
names the command that does (`sudo loginctl enable-linger $USER`). A container stopped with
`podman compose stop` starts again at the next boot; `podman compose down` removes it, and it stays
down.

`setup.sh` writes four files beside that unit, in `~/.config/systemd/user`, or `/etc/systemd/system`
for root's podman:

- `podman-restart.service.d/ein.conf` has the unit wait at boot for a default route, for a minute at
  most. Rootless podman's bridge networks keep the machine's address as it was when their first
  container started: without one, the media service cannot reach EiN's files at
  `host.containers.internal`, and a port bound to the machine's own address does not open. It also
  has a container that does not start leave the others alone: the unit would fail, and systemd end
  the port forwarding of them all.
- `ein-boot.service` runs after it. When the minute ran out, it waits on for a route, then gives the
  bridge networks the address, stopping no container. EiN, whose network is its own, it restarts when
  that took the address of another bridge on the machine, such as Docker's `docker0`: EiN would
  answer on the machine's loopback alone. It tries the containers that did not start again, for some
  ten minutes, and fails when one still does not. `journalctl --user -b -t ein-boot` has what it did,
  and why a container did not start.
- `ein-restart.service`, with `ein-restart.sh`, runs all the time, and starts a container that died and
  that podman could not restart. Podman tries once, at once, and under rootless podman the old `pasta`
  may still hold EiN's port then, which leaves the container down. The script looks every 15 seconds,
  and tries for ten minutes. A container stopped by hand stays down (under podman before 4.8, one that was running). While a `setup.sh` runs
  in the installation's folder its containers are left to that, and tried after it.
  `journalctl --user -t ein-restart` has what it started.

An update from EiN runs `setup.sh` in the supervisor's container, which cannot write them. So a run on
the machine keeps in `.boot-units`, in this folder, a hash of the text it wrote, and one the supervisor
starts compares that with its own. When they differ, or there is none, it leaves `old` there, and
Settings → Modules in EiN and `supervisor status` say to run `./setup.sh` here once.

## Modules

EiN installs its modules itself, from their repositories (`einhq/module-<name>` on GitHub, or the
source's own, below), into
`modules/` in the data folder, which is mounted into EiN, so they stay when EiN is updated or its
container is made again. `EIN_MODULES` in `.env` names the ones it installs at its start when they
are missing, with the modules they need; `--module` adds one there. Settings → Modules in the web
interface lists every published module, and installs, updates and removes them; `mod search` and
`mod install` in EiN's shell do the same. A module is installed at its newest release that EiN's core can run, which is older than the newest
published when the image is older than the module. At each start EiN replaces an installed module
its core cannot run, as after an update that changed the module API, with the newest release it
can. `setup.sh` ends by listing the installed modules, each with its version and release, and what
EiN's start said of those it could not install or run. Otherwise `setup.sh` does not update a
module: Settings → Modules does.

## Installing from your own Forgejo or Gitea

Everything comes from GitHub's `einhq` unless `--source` names another organisation that has EiN's
repositories under the same names: `deploy`, `core`, `db`, `ems` and the `module-*` ones,
such as a mirror on a Forgejo or a Gitea of your own, or the one EiN is developed on. Its token, when
the repositories are private, is `EIN_SOURCE_KEY` in the environment; a token that reads repositories
and organisations is enough. The installer takes both and fetches deploy from there too:

```bash
K=…   # the token
curl -fsSL -H "Authorization: token $K" 'https://forge.example:3000/api/v1/repos/ein/einhq.github.io/raw/install.sh?ref=main' \
  | EIN_SOURCE_KEY=$K bash -s -- --source https://forge.example:3000/ein --ems --module archive
```

The source is fetched over https. Over plain http anyone on the network between could read the
token and send code of their own, which setup.sh would run and build, so an `http://` source is
refused unless it is on this machine (`localhost`, `127.0.0.1`) or `--insecure-source` says the
network is yours alone. `.env` keeps that as `EIN_SOURCE_INSECURE=1` for the source's host, and
setup.sh names the host to EiN in `CFG_MODULE_SOURCES_INSECURE`, so the modules may come over http
from there too.

`.env` keeps them as `EIN_SOURCE` and `EIN_SOURCE_KEY`, so every update fetches from the same place;
`--source` again moves an installation to another. A source on another host, such as GitHub again,
drops the token, unless `EIN_SOURCE_KEY` gives a new one with it, and `--insecure-source`, unless
given again. git gets the token as a header for
each call, so it is in no `.git/config`. From any source but GitHub's `einhq`, the images of EiN,
the database, the media service and the devices sidecar are built here from the sources of core,
db, ems and module-devices, as `localhost/ein-core`, `localhost/ein-db`, `localhost/ein-ems` and
`localhost/ein-devices`, since the published images have none of their own commits. The media service's build fetches its wheels and models for about an
hour. From a Forgejo or a Gitea, EiN installs its modules from there too: setup.sh writes
`CFG_MODULE_SOURCES` and `CFG_MODULE_SOURCES_KEY` into `.env` for it, and Settings → Modules lists
that organisation's modules.

## The database

The database is the folder `db` in the data folder, which a new install writes as `EIN_DB_DIR` in
`.env`. `--db-dir` names another folder for it. On a machine
whose large disk is a spinning one, put it on the SSD: searching the archive reads its vector indexes
at random, a few milliseconds a page on an SSD and tens of milliseconds on a spinning disk under load.
An install whose `EIN_DB_DIR` is empty keeps it in the `ein_db` volume, in the container engine's
storage.

```bash
./setup.sh --db-dir /srv/ssd/ein-db
```

setup.sh gives the folder to the database image's postgres user before the database starts, so under
rootless podman it belongs to one of your subordinate ids: look into it with `podman unshare ls`. It
takes an empty folder, or one a database is in. A database already in the volume is not left
behind: setup.sh says how to copy it over first. A copy of the folder is no backup while the
database runs; `./setup.sh --backup` dumps it, wherever it is (above).

## The renditions

The thumbnails, playable videos and other renditions EiN makes from the originals are the folder
`files-volatile` in the data folder. `--volatile-dir` names another folder for them, kept in `.env` as
`EIN_VOLATILE_DIR`: on a machine with a small fast disk and a large slow one, the originals go on the
large one and the renditions, which every view reads at random, on the fast one, beside the database.

```bash
./setup.sh --volatile-dir /srv/ssd/ein-volatile
```

It takes a folder of their own, outside the data folder, that you can write. Renditions made already
are not left behind: setup.sh says how to copy them over first, and goes on once the folder holds
them. `--volatile-dir` with the data folder's own `files-volatile` is the way back. A restore on a new
machine has them in the data folder, unless given `--volatile-dir`. Their disk has to be mounted
before EiN starts: EiN makes the renditions it finds gone again, until it finds them back.

## Settings

`.env` is EiN's environment, so a `CFG_` setting for EiN goes there, and an `EMS_` one for the media
service; `podman compose up -d` applies it. Under podman-compose, a container that makes again has
no swap limit, which `setup.sh` gives each one: the media service's idle models then go to swap, and
a search waits for them. `./setup.sh` makes the containers again with it. A hosted language model instead of `--llm` is its
address, key and name there (`CFG_LLM_URL`, `CFG_LLM_KEY`, `CFG_LLM_PROVIDER`), with examples in the
file.

The media service mounts none of EiN's folders: it reaches the files of each request through EiN's
`ems-files` service, at `CFG_EMS_FILES_ADDRESS`, with an sshfs mount, for which its container has
`/dev/fuse`, the `SYS_ADMIN` capability and no AppArmor profile, since Docker's default one denies
the mount. It parses whatever file it is sent, so it has nothing more: it runs as a user of its own
with no capability of its own, which only the setuid `fusermount3` and Chromium's sandbox take up
(`compose.ems.yaml` names them all), does not reach the database, and of `.env` gets its `EMS_`
lines and `TZ` alone, which `./setup.sh` names to it. `./setup.sh` writes the address: EiN's name on the
compose network, or, when EiN has a network of its own under rootless podman, this machine's address
(`host.containers.internal`), where it publishes `CFG_EMS_FILES_PORT` (2224) on `EIN_BIND`. With a
published port it also writes `CFG_EMS_PAGE_ADDRESS`, where the media service opens EiN's pages for a
screen: the same host at `EIN_HTTP_PORT`, unless `.env` names one.

EiN uses a media service on another machine instead of `--ems` with three lines in `.env`, examples
of which are in the file: `CFG_EMS_URL`, its address; `EMS_KEY`, the key of this EiN among its
callers, a line in that service's `ems.keys`; and `CFG_EMS_FILES_ADDRESS`, the `host:port` it
reaches this machine's `ems-files` at. `./setup.sh` publishes that port on `EIN_BIND`, so that
machine reaches it there; with `EIN_BIND=127.0.0.1`, a compose file of your own beside the others
(named in `COMPOSE_FILE` in `.env`) publishes it on an address that machine reaches as well.

The kernel reads ahead only 128 KiB on such a mount; on the machine the media service runs on, a udev rule raises it for every
new one, a moment after the mount, when the setting holds:

```bash
echo 'ACTION=="add", SUBSYSTEM=="bdi", KERNEL=="0:*", RUN+="/bin/sh -c '\''sleep 1; echo 4096 > /sys/class/bdi/%k/read_ahead_kb'\''"' | sudo tee /etc/udev/rules.d/90-fuse-readahead.rules
sudo udevadm control --reload
```

`--devices` runs the Devices module's sidecar, one container on this machine's own network
with three services in it. Its broker takes no anonymous clients. EiN signs in as `ein` and the
devices as `device`, with the passwords `MQTT_EIN_PASSWORD` and `MQTT_DEVICE_PASSWORD` that
`./setup.sh` made in `.env`; give a device the broker's address (this machine, port `MQTT_PORT`,
1883), the user `device` and that password. Changing a password there takes effect at the next
`./setup.sh`. The broker is plain MQTT on your network, without TLS: keep port 1883 off the internet.

Its listener asks what is on the network every two minutes over mDNS and SSDP, hears mDNS
announcements in between on port 5353 beside any responder already there such as Avahi, and
publishes the answers on the broker, where the Devices module names them and offers the ones it
can take as devices (Devices → _found_). A Shelly is added from there: EiN gives it the broker's
address and the `device` account itself. It sends multicast on the network this machine is on, and
nothing leaves it.

Its restreamer, go2rtc, keeps one connection to each camera EiN has and serves it again to EiN on
`STREAMS_PORT` (1984), behind the account `ein` and `STREAMS_PASSWORD`: EiN shows it in the browser
and writes it into the camera's stream nodes, which the media service reads through EiN as it reads
any file, on this machine or another. EiN gives it the cameras itself; the camera's own password
stays with EiN and the sidecar. Of go2rtc's API it answers only the paths EiN uses, so the password
cannot change its config, and it runs as a user of its own. Keep these ports off the internet too.

Under Docker and rootful podman, EiN reaches the sidecar at this machine's address on the compose
network, so it needs `EIN_BIND` to be `0.0.0.0`; `setup.sh` says so when it is not.

## Addresses from a server of your own

EiN asks OpenStreetMap's Nominatim for the street address of each picture's position. The public
server answers one question a second, and blocks an installation that asks it for a large archive's
worth. `--nominatim` runs one here, with the map of one region of
[Geofabrik's](https://download.geofabrik.de): a country, or a part of one, by its path there, such as
`europe/sweden` or `north-america/us/california`.

```bash
./setup.sh --nominatim europe/sweden
```

EiN then asks it first, without a pause between questions, and the public server only about a place
it has no address for, such as a picture from a journey abroad, and for a place by its name alone.
`setup.sh` tells EiN so in `CFG_NOMINATIM_URL`, unless `.env` or Settings → System names servers of
its own.

At its first start it fetches the region's extract and imports it, which takes an hour or more for a
country, and it answers once that is done; `podman compose logs -f nominatim` shows how far it is. EiN's
lookups wait until then, and no picture fails for it. An import cut short starts again from the
beginning, and one that fails is tried again after six hours. The import needs memory for about twice
the extract, whose size Geofabrik's page gives: `NOMINATIM_MEMORY` in `.env` (`4g`) is the limit,
enough for an extract of up to 1.5 GB. It uses two processor threads, or `NOMINATIM_THREADS`. Sweden,
an extract of 1.1 GB, took 47 minutes on six threads of a desktop machine with an NVMe disk, 2 GB of
memory and 20 GB of disk, of which 5 GB stayed; it then answers about 100 questions a second.

Its database is a folder for each region, `nominatim/europe-sweden` in the data folder.
`EIN_NOMINATIM_DIR` in `.env` names another folder than `nominatim` for them: on a machine whose
large disk is a spinning one, a folder on the SSD, as for the database above. The map stays as it was
imported. For a newer one, stop the service, remove its region's folder and run setup.sh again:

```bash
podman compose stop nominatim
podman unshare rm -r data/nominatim/europe-sweden   # under Docker: sudo rm -r
./setup.sh --only nominatim
```

An EiN on another machine uses it when `.env` here sets `EIN_NOMINATIM_BIND` to this machine's address
on your network, where it is published at `EIN_NOMINATIM_PORT` (18280), and that EiN's **Address lookup
servers** setting lists `http://<this machine>:18280 https://nominatim.openstreetmap.org`. It answers
anyone who reaches it, over plain HTTP, so only on a network you trust.

## The graphics card

The first `setup.sh` gives an NVIDIA card to the media service and the model when it finds one with
its CDI spec (`EIN_GPU=1` in `.env`): podman passes it, Docker from Engine 28.2, where CDI is on by
default. The spec comes from nvidia-container-toolkit 1.18 and newer; ems's README sets it up.
Podman before 5 (4.9.3 on Ubuntu 24.04 and Mint 22) rejects the spec the toolkit 1.17 and newer
writes (`unknown field "additionalGids"`) and the containers find no card; with `--ems`,
`sudo bash src/ems/deploy/install-cdi-refresh.sh` makes the spec readable to it after every refresh.
The installer reports both. Without a card everything runs on the processor, more slowly.

## Licence

MIT (`LICENSE`).
