#!/usr/bin/env bash
# Installs EiN on this machine, and updates it when run again: brings this folder up to date from
# the source's deploy, writes .env the first time, fetches the sources it needs under src/, pulls
# the images or builds them from those sources, and starts them with compose.
#
#   ./setup.sh                    EiN and its database; run again, the newest release of what is here
#   ./setup.sh --ems              also the media service: every media tool and model, about 30 GB
#   ./setup.sh --llm              also the assistant's language model
#   ./setup.sh --devices          also the Devices module's sidecar: an MQTT broker for its devices,
#                                 a listener for devices on the network, a restreamer for cameras
#   ./setup.sh --nominatim europe/sweden  also an address lookup server of your own, OpenStreetMap's
#                                 Nominatim, with the map of a region of https://download.geofabrik.de
#   ./setup.sh --module archive   also a module, which EiN installs at its start with the modules it needs
#   ./setup.sh --no-ems --no-llm  leave an option out again (--no-devices and --no-nominatim too); its
#                                 data stays
#   ./setup.sh --only core        update one service, core, ems, db, llm, devices, nominatim or
#                                 supervisor, and restart only it; --only core,db several, one after
#                                 another
#   ./setup.sh --core-version X   update EiN to its release X instead of the newest, as EiN asks when
#                                 it cannot update from the one here at once: --only core
#                                 --core-version 0.4.0, then ./setup.sh again for the newest
#   ./setup.sh --no-supervisor    leave the supervisor out, which installs, updates and removes the
#                                 services when EiN asks; --supervisor adds it again
#   ./setup.sh --source URL       fetch the sources and the modules from this organisation instead
#   ./setup.sh --insecure-source  let --source be plain http:// on another machine (see below)
#   ./setup.sh --db-dir DIR       keep the database in this folder instead of db under the data folder
#   ./setup.sh --volatile-dir DIR keep the renditions in this folder instead of files-volatile under
#                                 the data folder, such as on a faster disk than the originals'
#   ./setup.sh --http-port N      the web interface's port (default: 8080, or the next free one)
#   ./setup.sh --ssh-port N       SSH and SFTP's port (default: 2222, or the next free one)
#   ./setup.sh --bind ADDRESS     the address they listen on: 0.0.0.0, every one (default), or
#                                 127.0.0.1, this machine alone, behind an HTTPS proxy of your own
#   ./setup.sh --timezone ZONE    the time zone EiN shows times in and reads a camera's clock in when
#                                 the picture names none, such as Europe/Stockholm (default: this
#                                 machine's at the install, which on a server is often UTC)
#   ./setup.sh --name NAME        the installation's name, which names its containers, networks and
#                                 volumes (default: ein): a second installation on this machine takes
#                                 another; given to an installation, it renames it
#   ./setup.sh --backup DIR       back up EiN into a new folder in DIR: the database, the files, the
#                                 modules and .env; --keep N removes all but the newest N, and
#                                 --with-renditions takes the renditions along, which EiN otherwise
#                                 makes again after a restore; --without-files leaves the originals out
#                                 too, for a backup of what is not on their disk: the database, the
#                                 modules and .env, while EiN runs on
#   ./setup.sh --restore DIR      put a backup back, the newest in DIR or the one DIR is, and start EiN on it:
#                                 here, replacing what this installation holds, or on a new machine; one
#                                 --without-files goes onto a data folder whose files are still there
#                                 (with --data, --db-dir, --volatile-dir and --engine, as at an install)
#
# The first run only, when it writes .env:
#   --data DIR                    the folder for your originals, the renditions, scratch space, the
#                                 model, the modules and the database (default: ./data)
#   --engine podman|docker        the container engine (default: podman when it is installed)
#   INITIAL_ADMIN_PASSWORD        in the environment, never on a command line: the admin account's
#                                 first password, 8 characters or more, without ' or \; without it
#                                 one is made, and shown at the end
#
# An option once chosen is kept in .env, so a later run without it keeps it. With podman or Docker,
# whichever is here (podman first), and its compose: `podman compose` or `docker compose`, which
# work from this folder afterwards as usual (ps, logs, down, up -d). The engine is kept in .env too:
# a later run uses it, whichever else is installed. Under podman-compose,
# a container that `podman compose up -d` makes again, after a change to .env, has no swap limit:
# this script gives each one (see start), and a run of it gives it back. An update that came up
# removes the images it replaced, and says how much that freed.
#
# --source names an organisation on GitHub, Forgejo or Gitea that has EiN's repositories under their
# own names (default: https://github.com/einhq), such as https://forge.example:3000/ein. When it is a
# Forgejo or a Gitea, EiN installs its modules from there too. The images of EiN, its database and
# the media service are pulled from GitHub's registry only from https://github.com/einhq, which
# publishes them, and built here from any other source's core, db and ems. EIN_SOURCE_KEY in the
# environment is the token that reads the source, when its repositories are private; it is kept in
# .env with the source, and a --source on another host without a token of its own drops it.
#
# A source is fetched over https. Over plain http anyone on the network between could read its
# token and answer with code of their own, which this script would run and build: an http:// source
# is refused but on this machine (localhost, 127.0.0.1), unless --insecure-source says the network
# is trusted. That is kept in .env (EIN_SOURCE_INSECURE) for the source, and EiN is told it may
# reach that host over http for its modules too (CFG_MODULE_SOURCES_INSECURE); a --source on
# another host drops it, unless --insecure-source comes with it again.
#
# From GitHub's einhq every service runs a release, an image GitHub builds once for it and never
# again, at the version .env pins: EIN_CORE_VERSION, EIN_DB_VERSION, EIN_EMS_VERSION,
# EIN_DEVICES_VERSION and EIN_SUPERVISOR_VERSION (ghcr.io/einhq/core:0.1.1). A run pins each to the
# newest release GitHub's registry has: the media service and the sidecar the newest the installed
# modules take, of the line they ask for in their mod.json and no older than the version (`"services":
# { "ems": "^0.4.4" }`: 0.4.4 or a newer 0.4), and the supervisor the release of this folder. A run
# after a module's update in EiN pins what it asks for then. This folder itself is moved to the
# newest release of deploy whose supervisor GitHub has built.
#
# --only puts a service whose new image does not come up back on the version it ran, and fails,
# saying so. Run by the supervisor (EIN_KEEP_CURRENT=1), it leaves a service that runs its newest
# release as it is; run here, it starts it again, so a setting changed in .env takes effect.
#
# An installation from GitHub's einhq has the supervisor (compose.supervisor.yaml), unless
# --no-supervisor leaves it out: a container holding the engine's socket, which installs the media
# service, the language model, the sidecar and the address lookup server when EiN asks, or removes
# them, and updates the services with their modules and each night at EIN_UPDATE_AT in .env (04:00;
# off for never). There every run, its own and this one alike, runs in the supervisor's image, with
# the compose that comes with it, so this machine needs the engine alone. What starts EiN at boot
# under podman is written on this machine itself, which a run the supervisor starts cannot do: when
# that is missing or old, EiN says to run ./setup.sh here once.
#
# The secrets come in the environment, every other setting as an option. setup.sh asks nothing:
# the installer asks, and passes the answers on.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
cd "$here"

main() {
  local args=("$@") want_ems= want_llm= want_devices= nominatim= modules=() source= insecure= db_dir= volatile_dir= only= key=${EIN_SOURCE_KEY:-} options=0 unknown=
  local http_port= ssh_port= bind= timezone= want_supervisor= updating= backup_dir= restore_dir= keep= with_renditions= without_files= name=
  core_version=
  data_dir= want_engine= files_left=
  while [ $# -gt 0 ]; do
    case $1 in
      --supervisor) want_supervisor=1 ;;
      --no-supervisor) want_supervisor=0 ;;
      --ems) want_ems=1 ;;
      --no-ems) want_ems=0 ;;
      --llm) want_llm=1 ;;
      --no-llm) want_llm=0 ;;
      --devices) want_devices=1 ;;
      --no-devices) want_devices=0 ;;
      --nominatim)
        [ $# -ge 2 ] && [[ $2 =~ ^[a-z0-9-]+(/[a-z0-9-]+)*$ ]] ||
          fail "--nominatim takes a region of https://download.geofabrik.de, such as europe/sweden or north-america/us/california"
        nominatim=$2
        shift
        ;;
      --no-nominatim) nominatim=none ;;
      --module)
        [ $# -ge 2 ] || fail "--module needs a name, such as archive"
        modules+=("$2")
        shift
        ;;
      --source)
        [ $# -ge 2 ] || fail "--source needs an organisation's address, such as https://github.com/einhq"
        source=${2%/}
        [[ $source =~ ^https?://[A-Za-z0-9.-]+(:[0-9]+)?/[A-Za-z0-9._-]+$ ]] ||
          fail "--source takes an organisation's address, such as https://github.com/einhq or https://forge.example:3000/ein: $2"
        shift
        ;;
      --insecure-source) insecure=1 ;;
      --db-dir)
        [ $# -ge 2 ] && [[ $2 == /?* ]] || fail "--db-dir takes a folder's absolute path, such as /srv/ssd/ein-db"
        db_dir=${2%/}
        shift
        ;;
      --volatile-dir)
        [ $# -ge 2 ] && [[ $2 == /?* ]] || fail "--volatile-dir takes a folder's absolute path, such as /srv/ssd/ein-volatile"
        volatile_dir=$(realpath -ms "$2")
        shift
        ;;
      --data)
        [ $# -ge 2 ] || fail "--data needs a folder"
        data_dir=$2
        shift
        ;;
      --http-port | --ssh-port)
        [ $# -ge 2 ] && is_port "$2" || fail "$1 takes a port, 1 to 65535"
        if [ "$1" = --http-port ]; then http_port=$2; else ssh_port=$2; fi
        shift
        ;;
      --bind)
        [ $# -ge 2 ] && [[ $2 =~ ^[0-9a-fA-F.:]+$ ]] ||
          fail "--bind takes an address of this machine: 0.0.0.0, every one, or 127.0.0.1, this machine alone"
        bind=$2
        shift
        ;;
      --timezone)
        [ $# -ge 2 ] && valid_timezone "$2" ||
          fail "--timezone takes a time zone by its name, such as Europe/Stockholm or America/New_York: timedatectl list-timezones lists them"
        timezone=$2
        shift
        ;;
      --name)
        [ $# -ge 2 ] && valid_name "$2" ||
          fail "--name takes lower-case letters, digits, - and _, starting with a letter or a digit, such as ein-demo"
        name=$2
        shift
        ;;
      --engine)
        [ $# -ge 2 ] || fail "--engine needs podman or docker"
        want_engine=$2
        shift
        ;;
      --backup | --restore)
        [ $# -ge 2 ] || fail "$1 needs a folder"
        if [ "$1" = --backup ]; then backup_dir=$2; else restore_dir=$2; fi
        shift
        ;;
      --keep)
        [ $# -ge 2 ] && [[ $2 =~ ^[1-9][0-9]*$ ]] || fail "--keep takes how many backups to keep, 1 or more"
        keep=$2
        shift
        ;;
      --with-renditions) with_renditions=1 ;;
      --without-files) without_files=1 ;;
      --core-version)
        [ $# -ge 2 ] && [[ $2 =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || fail "--core-version takes a release of EiN, such as 0.4.0"
        core_version=$2
        shift 2
        continue
        ;;
      --only)
        [ $# -ge 2 ] || fail "--only needs a service: core, ems, db, llm, devices, nominatim or supervisor"
        only=$2
        shift 2
        continue
        ;;
      -h | --help)
        sed -n '2,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//'
        return
        ;;
      # Refused once this folder is up to date: the newer setup.sh may know it.
      *) unknown=${unknown:-$1} ;;
    esac
    options=$((options + 1))
    shift
  done

  one_at_a_time "${args[@]}"
  pick_project "$name"
  # A backup and a restore are of the installation as it is: this folder is not updated first.
  if [ -n "$backup_dir$restore_dir" ]; then
    [ -z "$unknown" ] || fail "unknown option $unknown (--help lists them)"
    [ -z "$core_version" ] || fail "--core-version updates EiN, and a backup and a restore leave it as it is"
    [ -z "$backup_dir" ] || [ -z "$restore_dir" ] || fail "--backup and --restore go one at a time"
  fi
  if [ -n "$backup_dir" ]; then
    [ "$options" = "$((${keep:+1} + ${with_renditions:+1} + ${without_files:+1} + 1))" ] ||
      fail "--backup takes --keep and --with-renditions or --without-files beside it, and no other option"
    [ -z "$with_renditions" ] || [ -z "$without_files" ] || fail "--with-renditions and --without-files exclude each other"
    backup "$backup_dir" "$keep" "$with_renditions" "$without_files"
    return
  fi
  [ -z "$keep" ] || fail "--keep goes with --backup"
  [ -z "$with_renditions$without_files" ] || fail "--with-renditions and --without-files go with --backup"
  if [ -n "$restore_dir" ]; then
    [ "$options" = "$((${data_dir:+1} + ${db_dir:+1} + ${volatile_dir:+1} + ${want_engine:+1} + 1))" ] ||
      fail "--restore takes --data, --db-dir, --volatile-dir and --engine beside it, and no other option"
    restore "$restore_dir" "$db_dir" "$volatile_dir"
    # The backup's .env names the installation it was.
    pick_project
  fi
  check_source "$source" "$insecure"
  update_self "$source" "${args[@]}"
  [ -z "$unknown" ] || fail "unknown option $unknown (--help lists them)"
  pick_engine
  supervise "$want_supervisor" "$source" "$only" "$db_dir" "$volatile_dir" "${args[@]}"
  [ -z "${EIN_KEEP_CURRENT:-}" ] || check_boot_units
  pick_compose
  if [ -n "$only" ]; then
    [ "$options" = 0 ] || fail "--only updates what is installed: give the other options without it"
    [ -z "$core_version" ] || [[ ,$only, == *,core,* ]] || fail "--core-version updates core: --only core --core-version $core_version"
    [ -f .env ] || fail "--only updates an installation: run ./setup.sh first"
    load_env
    ! restoring || fail "a restore is not finished here: ./setup.sh finishes it"
    check_core_version
    # podman-compose 1.0 hashes the whole project's config: after a change to any compose file, or
    # to a version .env pins, starting one service makes every container again, with that one's
    # swap limit, which the database's start refuses. So the services named are pinned first, and
    # when that or anything else changed the config, every service starts again, each on its own
    # (start), and only those named are updated. Later podman-compose hashes each service's own.
    write_override
    local service option
    if podman_compose_1_0 && ! built; then
      for service in ${only//,/ }; do
        option=EIN_${service^^}
        case $service in
          core | db) pin_newest "$service" ;;
          ems | devices | supervisor) [ "${!option:-0}" != 1 ] || pin_newest "$service" ;;
        esac
      done
    fi
    if ! podman_compose_1_0 || [ "$(config_hash)" = "$(running_hash)" ]; then
      for service in ${only//,/ }; do update_one "$service"; done
      [ -n "${EIN_SUPERVISOR_JOB:-}" ] || after_reboot
      core_version_note
      return
    fi
    echo "The compose files changed, so every service is started again, and ${only//,/ and } updated"
    built || updating=${only//,/ }
  fi

  if [ -f .env ]; then
    # The data folder holds the database and everything else: it is chosen once.
    local kept_data
    kept_data=$(sed -n 's/^EIN_DATA=//p' .env)
    [ -z "$data_dir" ] || [ "$(cd "$data_dir" 2>/dev/null && pwd)" = "$kept_data" ] ||
      fail "--data is chosen at the install, and the data folder here is $kept_data"
    [ -z "$name" ] || [ "$name" = "$project" ] || rename "$name"
  else
    write_env
  fi
  [ -z "$http_port" ] || set_env EIN_HTTP_PORT "$http_port"
  [ -z "$ssh_port" ] || set_env EIN_SSH_PORT "$ssh_port"
  [ -z "$bind" ] || set_env EIN_BIND "$bind"
  [ -z "$timezone" ] || set_timezone "$timezone"
  [ -z "$want_ems" ] || set_env EIN_EMS "$want_ems"
  [ -z "$want_llm" ] || set_env EIN_LLM "$want_llm"
  [ -z "$want_devices" ] || set_env EIN_DEVICES "$want_devices"
  [ -z "$nominatim" ] || set_nominatim "$nominatim"
  [ ${#modules[@]} = 0 ] || add_modules "${modules[@]}"
  [ -z "$source" ] || set_source "$source"
  [ -z "$insecure" ] || set_env EIN_SOURCE_INSECURE 1
  [ -z "$key" ] || set_env EIN_SOURCE_KEY "$key"
  [ -z "$db_dir" ] || set_env EIN_DB_DIR "$db_dir"
  [ -z "$volatile_dir" ] || set_volatile_dir "$volatile_dir"
  load_env
  check_core_version
  module_sources
  [ "$EIN_DEVICES" != 1 ] || devices_secrets
  check_devices_bind
  write_override

  # The media service's source comes with its image too: its deploy/ has the fix for the card's CDI
  # spec under podman before 5.
  local repo repos=()
  ! built || repos+=(core db)
  ! built || [ "$EIN_DEVICES" != 1 ] || repos+=(module-devices)
  [ "$EIN_EMS" != 1 ] || repos+=(ems)
  [ ${#repos[@]} = 0 ] || step "Fetching the sources"
  for repo in "${repos[@]}"; do fetch "$repo" "src/$repo"; done

  step "Getting the images$([ "$EIN_EMS" != 1 ] || echo ' (the media service the first time: about 30 GB)')"
  local old
  old=$(built_images)
  # shellcheck disable=SC2086
  build ${updating:-}

  step "Starting EiN"
  data_folders
  prepare_db_dir
  free_ports
  # A network podman made otherwise than compose.override.yaml says now keeps as it was: it goes
  # once its containers are down, and up makes it again.
  local stale network
  stale=$(stale_networks)
  if [ -n "$stale" ]; then
    compose down
    for network in $stale; do ! podman network exists "$network" || podman network rm "$network" >/dev/null; done
  fi
  # On an update, --force-recreate: older podman-compose starts the new images only when the config
  # changed. --remove-orphans: an option left out stops its service. podman-compose's
  # --force-recreate takes every service down first anyway, so there they are taken down and started
  # one by one (start). A restore loads the database before EiN starts on it (restore_db).
  if [ "$compose_tool" = podman-compose ]; then
    compose down --remove-orphans
    if restoring; then
      start db
      restore_db
      start devices core ems llm nominatim supervisor
    else
      start db devices core ems llm nominatim supervisor
    fi
  else
    local recreate=() id
    [ -z "$("$engine" ps -aq --filter "label=com.docker.compose.project=$project")" ] || recreate=(--force-recreate)
    if restoring; then
      # Removed, so that nothing starts EiN on a database loaded halfway.
      id=$(service_container core)
      [ -z "$id" ] || { "$engine" stop -t 60 "$id" >/dev/null; "$engine" rm "$id" >/dev/null; }
      compose up -d db
      restore_db
    fi
    compose up -d "${recreate[@]}" --remove-orphans
  fi
  check_db_mount
  wait_for_ein || exit 1
  follow_modules
  drop_old_names
  remove_replaced $old
  [ -n "${EIN_SUPERVISOR_JOB:-}" ] || after_reboot
  modules_report
  modules_need
  nominatim_report
  timezone_report
  core_version_note
  [ -z "$files_left" ] || files_left_note
}

# One service fetched, built and restarted, the others left running: an update of EiN alone does not
# restart the media service, the model or the database. One whose new image does not come up goes
# back to the version it ran, and one that runs its newest release already is left as it is when
# EIN_KEEP_CURRENT is set, as the supervisor's runs set it.
update_one() {
  case $1 in
    core) ! built || fetch core src/core ;;
    db) ! built || fetch db src/db ;;
    ems | llm)
      local option=EIN_${1^^}
      [ "${!option}" = 1 ] || fail "$1 is not installed here: ./setup.sh --$1 adds it"
      [ "$1" = llm ] || fetch ems src/ems
      ;;
    nominatim)
      [ "$EIN_NOMINATIM" = 1 ] || fail "nominatim is not installed here: ./setup.sh --nominatim europe/sweden adds it"
      data_folders
      ;;
    devices)
      [ "$EIN_DEVICES" = 1 ] || fail "the devices sidecar is not installed here: ./setup.sh --devices adds it"
      devices_secrets
      ! built || fetch module-devices src/module-devices
      ;;
    supervisor) [ "${EIN_SUPERVISOR:-0}" = 1 ] || fail "the supervisor is not installed here: ./setup.sh --supervisor adds it" ;;
    *) fail "--only takes core, ems, db, llm, devices, nominatim or supervisor, not $1" ;;
  esac
  step "Getting $1's image"
  local old ran version
  old=$(built_images)
  ran=$(running_image "$1")
  version=$(pinned "$1")
  build "$1"
  [ "$1" != db ] || prepare_db_dir
  if [ -n "${EIN_KEEP_CURRENT:-}" ] && ! named_in_compose "$1" && [ -n "$ran" ] && [ "$ran" = "$(image_id "$1")" ] &&
    [ "$(running_name "$1")" = "$(image_of "$1")" ]; then
    echo "$1 runs its newest release already${version:+, $version}"
    # Compose makes it again only when its definition changed, podman-compose with its swap limit
    # (start); podman-compose 1.0 would make it again whatever, and its changed definition takes
    # the whole project again (main).
    if [ "$compose_tool" != podman-compose ]; then
      compose up -d --no-deps "$1"
    elif ! podman_compose_1_0; then
      start "$1"
    fi
  else
    restart_service "$1"
    came_up "$1" || roll_back "$1" "$ran" "$version"
    echo "$1 is up on its new image$([ -z "$(pinned "$1")" ] || echo ", $(pinned "$1")")"
  fi
  [ "$1" != core ] || modules_report
  drop_old_names
  remove_replaced $old
}

# Whether a service's image is another project's, named by digest in its compose file: the model's and
# Nominatim's. Its update is that file.
named_in_compose() { [ "$1" = llm ] || [ "$1" = nominatim ]; }

# EiN goes and comes back with the database: podman keeps a container that another requires, so
# the one that requires it goes first.
restart_service() { if [ "$1" = db ]; then recreate core db; else recreate "$1"; fi; }

# Whether a service came up on the image it was made again from: EiN answers, the database and the
# media service and the model report healthy, and the others run without restarting.
came_up() {
  case $1 in
    core) wait_for_ein ;;
    db) container_up db 300 && check_db_mount && wait_for_ein ;;
    ems | llm) container_up "$1" 900 ;;
    *) container_up "$1" 60 ;;
  esac
}

# A service's container healthy within so many seconds, or, where it has no health check, still
# running 20 seconds after it started and never restarted. podman reports a container without a
# check as starting, so its verdict counts only where the container has a check.
container_up() {
  local id status health restarts waited=0
  echo "Waiting for $1 to come up"
  while [ "$waited" -lt "$2" ]; do
    id=$(service_container "$1")
    status= health= restarts=0
    [ -z "$id" ] || IFS=/ read -r status health restarts \
      <<<"$("$engine" inspect --format '{{.State.Status}}/{{if .Config.Healthcheck}}{{if .Config.Healthcheck.Test}}{{.State.Health.Status}}{{end}}{{end}}/{{.RestartCount}}' "$id" 2>/dev/null)"
    case $status/$health in
      */healthy) return 0 ;;
      */unhealthy | exited/* | dead/*) break ;;
    esac
    [ "${restarts:-0}" -lt 3 ] || break
    [ -n "$health" ] || [ "$status" != running ] || [ "${restarts:-0}" != 0 ] || [ "$waited" -lt 20 ] || return 0
    sleep 5
    waited=$((waited + 5))
  done
  echo "$1 did not come up: ${status:-no container}${health:+, $health}$([ "${restarts:-0}" = 0 ] || echo ", restarted $restarts times")" >&2
  return 1
}

# A service whose new image did not come up, put back on the image it ran (ran), at the version it
# was pinned to (version). The update fails, saying so; the new image goes.
roll_back() {
  local service=$1 ran=$2 version=$3 new id
  [ -n "$ran" ] && ! named_in_compose "$service" || fail "$service did not come up: $engine compose logs $service"
  id=$(service_container "$service")
  [ -z "$id" ] || { echo "Its log:"; "$engine" logs --tail 30 "$id" 2>&1 | sed 's/^/  /'; } >&2
  step "Putting $service back on the image it ran"
  new=$(image_id "$service")
  [ -z "$version" ] || [ "$version" = "$(pinned "$service")" ] || pin "$service" "$version"
  "$engine" tag "$ran" "$(image_of "$service")"
  restart_service "$service"
  came_up "$service" || fail "$service does not come up on the image it ran before either: $engine compose logs $service"
  [ -z "$new" ] || [ "$new" = "$ran" ] || "$engine" rmi "$new" >/dev/null 2>&1 || true
  fail "$service did not come up on its new image, and runs on the one it ran before; its log above says why"
}

# The container of a service, its image, and the image it would run now.
service_container() { "$engine" ps -aq --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$1" | head -1; }
running_image() {
  local id
  id=$(service_container "$1")
  [ -z "$id" ] || "$engine" inspect --format '{{.Image}}' "$id"
}
image_id() { "$engine" image inspect --format '{{.Id}}' "$(image_of "$1")" 2>/dev/null || true; }
# The name of the image a service's container was made from: one from before releases names :main.
running_name() {
  local id
  id=$(service_container "$1")
  [ -z "$id" ] || "$engine" inspect --format '{{.Config.Image}}' "$id" | sed 's/:latest$//'
}

# The services' containers replaced by new ones from their images, and nothing else touched. Not
# compose's own --force-recreate: podman-compose 1.0 takes the services' dependencies down with
# them, --no-deps or not.
recreate() {
  step "Restarting $*"
  local service ids
  for service in "$@"; do
    ids=$("$engine" ps -aq --filter "label=com.docker.compose.project=$project" --filter "label=com.docker.compose.service=$service")
    [ -z "$ids" ] || { "$engine" stop -t 60 $ids >/dev/null && "$engine" rm $ids >/dev/null; }
  done
  if [ "$compose_tool" = podman-compose ]; then start "$@"; else compose up -d --no-deps "$@"; fi
}

# The services named, of those installed, started one by one in the order a service needs the one
# before it, under podman-compose. It never reads memswap_limit, and podman then lets a container
# swap as much again as its memory limit: EMS's idle search models went to swap, and a search waited
# for them. Each service is started on its own, its swap limit the memory limit podman-compose gives
# it (from a dry run), as every compose file here has it. Kept in the container's config, it holds
# through a restart; a plain `podman compose up -d` that creates a container leaves it out.
start() {
  local service mem verbose=()
  podman_compose_1_0 || verbose=(--verbose)
  for service in db devices core ems llm nominatim supervisor; do
    [[ " $* " == *" $service "* ]] || continue
    case $service in ems | llm | devices | nominatim | supervisor) local option=EIN_${service^^}; [ "${!option:-0}" = 1 ] || continue ;; esac
    # The dry run writes its commands to stderr, the services this one needs too: 1.0 ignores
    # --no-deps, and runs each container where later ones log creating it, with --verbose alone.
    mem=$(compose --dry-run "${verbose[@]}" up -d --no-deps "$service" 2>&1 |
      sed -n "/podman \(run\|create\) .* --label com.docker.compose.service=$service /s/.* -m \([^ ]*\) .*/\1/p" | tail -1)
    if [ -n "$mem" ]; then
      compose --podman-run-args="--memory-swap=$mem" up -d --no-deps "$service"
    else
      compose up -d --no-deps "$service"
    fi
  done
}

# The modules EiN runs from its modules folder, each at the release it was installed at, and what
# its start said of those it could not install or run. EiN installs a module's newest release that
# its core runs, which is older than the newest published when the image is older than the module.
modules_report() {
  local dir version ref id lines=()
  for dir in "$EIN_DATA"/modules/*/; do
    [ -f "$dir/mod.json" ] || continue
    version=$(json_field version "$dir/mod.json")
    ref=$(json_field ref "$dir/.install.json")
    lines+=("$(basename "$dir") ${version:-?}${ref:+ ($ref)}")
  done
  [ ${#lines[@]} != 0 ] || return 0
  echo "The modules installed:"
  printf '  %s\n' "${lines[@]}"
  id=$("$engine" ps -q --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=core | head -1)
  [ -n "$id" ] || return 0
  # Its log lines are "[time] [level] [component] text", the level coloured.
  "$engine" logs "$id" 2>&1 | sed -E 's/\x1b\[[0-9;]*m//g; s/^\[[^]]*\] \[[^]]*\] \[[^]]*\] //' |
    grep -E 'needs core API|^mod (install|setup): ' | sed 's/^/  /' || true
}

# A string field of a JSON file as JSON.stringify writes it, a field to a line; nothing when the
# file or the field is not there.
json_field() { [ ! -f "$2" ] || sed -n "s/^ *\"$1\": *\"\([^\"]*\)\".*/\1/p" "$2" | head -1; }

# A module that talks to a service which is not installed here, said last, where it is read: the
# services its mod.json names. The Archive's photos, videos and documents are analysed by the media
# service, which the ems module, which it needs, talks to.
modules_need() {
  local service option module
  local -A what=([ems]="the media service" [devices]="the devices sidecar" [llm]="the language model")
  for service in ems devices llm; do
    option=EIN_${service^^}
    [ "${!option:-0}" != 1 ] || continue
    # A media service elsewhere, which .env names.
    [ "$service" != ems ] || [ -z "${CFG_EMS_URL:-}" ] || continue
    for module in $(modules_asking "$service"); do
      echo "The $module module talks to ${what[$service]}, which is not installed here: $([ "${EIN_SUPERVISOR:-0}" != 1 ] || echo "Settings → Modules in EiN installs it, or ")./setup.sh --$service adds it."
    done
  done
}

# The installed modules whose mod.json names a service, and the version of it each asks for, as
# "<module> <major.minor[.patch]>" lines: a caret range's version, which modules are held to.
modules_services() {
  local file
  for file in "$EIN_DATA"/modules/*/mod.json; do
    [ -f "$file" ] || continue
    sed -n '/^  "services": {/,/^  }/s/^ *"\([a-z][a-z0-9-]*\)": *"^\([0-9][0-9.]*\)".*/\1 \2/p' "$file" |
      sed "s|^|$(basename "$(dirname "$file")") |"
  done
}
modules_asking() { modules_services | awk -v s="$1" '$2 == s { print $1 }'; }

# A version's line, the part a caret range holds: 0.4 for 0.4.x, 1 for 1.x.
line_of() {
  local major=${1%%.*} rest=${1#*.}
  if [ "$major" = 0 ]; then echo "0.${rest%%.*}"; else echo "$major"; fi
}

# The version of a service the installed modules ask for, the highest asked for (0.6.3 for ^0.6.1 and
# ^0.6.3), nothing when none names it. Modules that ask for different lines are said, and the newest
# is taken: the older module's checks then say it is out of date.
wanted_version() {
  local module service version versions=() asked=()
  while read -r module service version; do
    [ "$service" = "$1" ] || continue
    asked+=("$module ^$version")
    versions+=("$version")
  done < <(modules_services)
  [ ${#versions[@]} != 0 ] || return 0
  if [ "$(for version in "${versions[@]}"; do line_of "$version"; done | sort -u | wc -l)" -gt 1 ]; then
    echo "The modules ask for different versions of $1 ($(IFS=,; echo "${asked[*]}" | sed 's/,/, /g')); the newest is taken" >&2
  fi
  printf '%s\n' "${versions[@]}" | sort -V | tail -1
}

# Whether version $1 is what modules asking for ^$2 take: of $2's line, and $2 or newer.
meets() { [ "$(line_of "$1")" = "$(line_of "$2")" ] && version_at_most "$2" "$1"; }

# The version of a service's source under src/, which a built image has: the media service's
# version.json, the sidecar's.
source_version() {
  case $1 in
    ems) json_field version src/ems/version.json ;;
    devices) json_field version src/module-devices/sidecar/version.json ;;
  esac
}

# Each service installed here pinned to the newest release its modules take, once EiN has installed
# them, and started again when that moved it. Built, the source is main's: what it is and what the
# modules ask for are only compared.
follow_modules() {
  local service option wanted version
  for service in ems devices; do
    option=EIN_${service^^}
    [ "${!option:-0}" = 1 ] || continue
    if built; then
      wanted=$(wanted_version "$service")
      version=$(source_version "$service")
      [ -z "$wanted" ] || [ -z "$version" ] || meets "$version" "$wanted" ||
        echo "The modules here ask for $service ^$wanted, and its source is $version: their checks in EiN say which is behind"
      continue
    fi
    version=$(pinned "$service")
    pin_newest "$service"
    [ "$(pinned "$service")" != "$version" ] || continue
    step "Starting $service $(pinned "$service"), which the modules ask for"
    recreate "$service"
  done
}

# The release versions GitHub's registry has of an einhq image, x.y.z a line, oldest first; false
# when the registry does not answer.
published_versions() {
  local token tags
  token=$(curl -fsS --max-time 30 "https://ghcr.io/token?scope=repository:einhq/$1:pull" | sed -n 's/.*"token" *: *"\([^"]*\)".*/\1/p') &&
    [ -n "$token" ] || return 1
  tags=$(curl -fsS --max-time 30 -H "Authorization: Bearer $token" "https://ghcr.io/v2/einhq/$1/tags/list?n=10000") || return 1
  grep -o '"[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*"' <<<"$tags" | tr -d '"' | sort -uV || true
}

# Whether version $1 is $2 or older.
version_at_most() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -1)" = "$1" ]; }

# This folder's release, its version.json.
deploy_version() { json_field version version.json; }

# The release a service is to run, of those published: the newest its modules take (the media
# service and the sidecar; the newest of all when none asks), this folder's or the newest
# before it (the supervisor, built from it), the newest of all (the database, and EiN but with
# --core-version, which check_core_version found published). Nothing when none is; false when the
# registry does not answer.
newest_release() {
  local versions wanted version
  versions=$(published_versions "$1") || return 1
  case $1 in
    ems | devices)
      wanted=$(wanted_version "$1")
      [ -z "$wanted" ] || versions=$(for version in $versions; do ! meets "$version" "$wanted" || echo "$version"; done)
      ;;
    core) [ -z "$core_version" ] || versions=$core_version ;;
    supervisor)
      local kept=()
      for version in $versions; do ! version_at_most "$version" "$(deploy_version)" || kept+=("$version"); done
      versions=$(printf '%s\n' "${kept[@]}")
      ;;
  esac
  tail -1 <<<"$versions"
}

# The version .env pins a service to, and pinning it: kept in .env and in this script's environment,
# which compose reads before .env.
pinned() { local option=EIN_${1^^}_VERSION; echo "${!option:-}"; }
pin() {
  local option=EIN_${1^^}_VERSION
  set_env "$option" "$2"
  export "$option=$2"
}

# A service pinned to its newest release, and its image pulled. Where the registry does not answer,
# or has no release its modules take (yet: a module's release can come before its service's image),
# it stays at the version it has, and says so; a service with none fails.
pin_newest() {
  local newest
  if ! newest=$(newest_release "$1"); then
    echo "GitHub's registry did not answer for $1$([ -z "$(pinned "$1")" ] || echo ": it stays at $(pinned "$1")")"
  elif [ -z "$newest" ] && [ -n "$(wanted_version "$1")" ]; then
    echo "The modules here ask for $1 ^$(wanted_version "$1"), which is not published yet$([ -z "$(pinned "$1")" ] || echo ": it stays at $(pinned "$1")")"
  elif [ -n "$newest" ] && [ "$newest" != "$(pinned "$1")" ]; then
    echo "  $1 $newest$([ -z "$(pinned "$1")" ] || echo ", after $(pinned "$1")")"
    pin "$1" "$newest"
  fi
  [ -n "$(pinned "$1")" ] || fail "no release of $1 could be had from GitHub's registry"
  pull_pinned "$1"
}

# --core-version checked against what is published and what runs: a release GitHub's registry has,
# and not older than the one here, since the database is changed in place as EiN starts and going
# back is restoring the backup from before the update. Built, fetch checks its tag the same way.
check_core_version() {
  [ -n "$core_version" ] && ! built || return 0
  local versions
  versions=$(published_versions core) || fail "GitHub's registry did not answer, so EiN's release $core_version could not be had"
  grep -qxF "$core_version" <<<"$versions" || fail "EiN has no release $core_version on GitHub's registry; its newest is $(tail -1 <<<"$versions")"
  [ -z "$(pinned core)" ] || [ "$(pinned core)" = "$core_version" ] || ! version_at_most "$core_version" "$(pinned core)" ||
    fail "EiN runs $(pinned core) here, newer than $core_version: an update goes forward, and going back is restoring the backup from before it (./setup.sh --restore)"
}

# After --core-version, what comes next.
core_version_note() {
  [ -n "$core_version" ] || return 0
  echo "EiN runs its release $core_version. Run ./setup.sh again to update it to the newest"
}

# A service's image at the version .env pins, pulled when it is not here. A release is never built
# again, so the image here is it.
pull_pinned() {
  "$engine" image inspect "$(image_of "$1")" >/dev/null 2>&1 || "$engine" pull "$(image_of "$1")" ||
    fail "$(image_of "$1") could not be pulled"
}

# The names of the services' images other than the release each runs taken off (an older release,
# and :main and the lines of an installation from before releases), so the images they named go
# with the others replaced. A name a container still uses stays.
drop_old_names() {
  local service name
  built && return 0
  for service in core db ems devices supervisor; do
    [ -n "$(pinned "$service")" ] || continue
    while read -r name; do
      [ -n "$name" ] && [ "$name" != "ghcr.io/einhq/$service:$(pinned "$service")" ] || continue
      "$engine" rmi "$name" >/dev/null 2>&1 || true
    done < <("$engine" images --format '{{.Repository}}:{{.Tag}}' "ghcr.io/einhq/$service" 2>/dev/null)
  done
  # Their lines, from before releases.
  unset_env EIN_EMS_TAG
  unset_env EIN_DEVICES_TAG
}

# The engine kept in .env, or on the first run --engine, else podman, else Docker. Under the other
# engine EiN would be a second one beside the first, without its database.
pick_engine() {
  local kept=
  [ ! -f .env ] || kept=$(sed -n 's/^EIN_ENGINE=//p' .env)
  if [ -n "$kept" ] && [ -n "$want_engine" ] && [ "$want_engine" != "$kept" ]; then
    fail "EiN here runs under $kept (EIN_ENGINE in .env); under $want_engine it would be a second, empty EiN beside it. Run ./setup.sh without --engine $want_engine"
  fi
  engine=${kept:-$want_engine}
  if [ -z "$engine" ]; then
    if command -v podman >/dev/null; then engine=podman; elif command -v docker >/dev/null; then engine=docker; else
      fail "neither podman nor Docker is installed"
    fi
  fi
  case $engine in podman | docker) ;; *) fail "--engine takes podman or docker, not $engine" ;; esac
  command -v "$engine" >/dev/null || fail "EiN here runs under $engine, which is not installed"
  compose_tool=
  compose_version=
  # Under podman's older network backend, CNI, containers find each other by name only with its
  # dnsname plugin, and EiN finds its database by the name db. A run in the supervisor's image
  # has none of this machine's plugin folders to look in: the run that started it looked.
  if [ "$engine" = podman ] && [ -z "${EIN_SUPERVISOR_JOB:-}" ] && [ "$(podman info --format '{{.Host.NetworkBackend}}')" = cni ] && ! has_dnsname; then
    fail "podman's networks here give no names, which EiN needs to find its database: install podman's CNI plugin dnsname (Debian and Ubuntu: golang-github-containernetworking-plugin-dnsname; Fedora: podman-plugins), then ./setup.sh again"
  fi
  [ ! -f .env ] || [ -n "$kept" ] || set_env EIN_ENGINE "$engine"
}

# An installation with the supervisor runs every setup.sh in the supervisor's image, with the
# compose that comes with it: this machine needs the engine alone, and the services are made by the
# same compose whoever starts the run, this machine or the supervisor. This run goes on there, and
# this returns only when it goes on here: in that image already, or without the supervisor.
#
# A new installation has the supervisor when its sources are GitHub's einhq, whose images it pulls,
# and an installation from before it gets it with --supervisor. One whose image cannot be had, or
# whose engine has no socket to give it, goes on without it, and says so.
supervise() {
  local want=$1 source=$2 only=$3 db=$4 volatile=$5 kept= from status=0 data folder mounts=()
  shift 5
  [ -z "${EIN_SUPERVISOR_JOB:-}" ] || return 0
  [ -f .env ] || [ -z "$only" ] || return 0
  if [ -f .env ]; then
    kept=$(sed -n 's/^EIN_SUPERVISOR=//p' .env)
    from=$(sed -n 's/^EIN_SOURCE=//p' .env)
  fi
  from=${source:-${from:-https://github.com/einhq}}
  if [ -z "$want" ]; then
    want=$kept
    [ -n "$want" ] || [ -f .env ] || ! published "$from" || want=1
  fi
  if [ "$want" != 1 ]; then
    [ ! -f .env ] || [ "${kept:-0}" = 0 ] || set_env EIN_SUPERVISOR 0
    return 0
  fi
  published "$from" ||
    fail "the supervisor runs the images GitHub's einhq publishes, and the sources here are $from, whose images are built here: run ./setup.sh --no-supervisor"
  [ -f .env ] || write_env
  if ! supervisor_settings; then
    set_env EIN_SUPERVISOR 0
    echo "This run goes on without the supervisor; ./setup.sh --supervisor tries again"
    return 0
  fi
  set_env EIN_SUPERVISOR 1
  data=$(sed -n 's/^EIN_DATA=//p' .env)
  [ -z "$volatile" ] || own_volatile_dir "$volatile" "$data" "${db:-$(sed -n 's/^EIN_DB_DIR=//p' .env)}"
  mounts=(-v "$(sed -n 's/^EIN_SOCKET=//p' .env):/run/engine.sock" -v "$here:$here" -v "$data:$data")
  # Those outside the data folder, and the ones this run's options name, which .env gets there.
  while read -r folder; do
    [ -n "$folder" ] || continue
    mkdir -p "$folder"
    mounts+=(-v "$folder:$folder")
  done < <({
    sed -n 's/^\(EIN_DB_DIR\|EIN_VOLATILE_DIR\|EIN_NOMINATIM_DIR\)=//p' .env
    printf '%s\n' "$db" "$volatile"
  } | sort -u)
  local user gid
  user=$(sed -n 's/^EIN_SUPERVISOR_USER=//p' .env)
  gid=$(sed -n 's/^EIN_SOCKET_GID=//p' .env)
  mkdir -p "$data"
  # Its network and name are this machine's, so it sees the ports taken here and EiN's own.
  supervisor_image
  "$engine" run --rm --name ein-setup --network host --uts host --security-opt label=disable \
    --user "$user" ${gid:+--group-add "$gid"} "${mounts[@]}" \
    -e EIN_SETUP_LOCKED=1 -e EIN_SUPERVISOR_JOB=1 -e EIN_DEPLOY="$here" ${EIN_SOURCE_KEY:+-e EIN_SOURCE_KEY} \
    -w "$here" --entrypoint "$here/setup.sh" "$SUPERVISOR_IMAGE" "$@" || status=$?
  [ "$status" != 0 ] || after_reboot
  exit "$status"
}

# The supervisor's image, at the version .env pins, and the first time at this folder's release or
# the newest before it.
supervisor_image() {
  local version
  version=$(sed -n 's/^EIN_SUPERVISOR_VERSION=//p' .env)
  if [ -z "$version" ]; then
    version=$(newest_release supervisor) || true
    [ -n "$version" ] || version=$(deploy_version)
    set_env EIN_SUPERVISOR_VERSION "$version"
  fi
  SUPERVISOR_IMAGE=ghcr.io/einhq/supervisor:$version
}

# Whether the container engine answers on the socket at this path.
answers() { [ -S "$1" ] && curl -sf -o /dev/null --max-time 10 --unix-socket "$1" http://d/_ping; }

# Whether an organisation's address is GitHub's einhq, which publishes the images.
published() {
  local owner=${1##*/}
  is_github "$1" && [ "${owner,,}" = einhq ]
}

# What the supervisor's containers are given, kept in .env for compose.supervisor.yaml and for the
# runs it starts: the engine's socket, which podman is made to listen on; the user they run as, who
# owns this folder: root in the container where the engine is this user's (rootless podman, whose
# root in a container is this user), else this user with the socket's group (Docker's); this
# folder's path; the key EiN asks with; and the image, pulled. False, saying why, without them.
# podman's socket is started when it does not answer, which a file left by a stopped service does not.
supervisor_settings() {
  local socket user=0:0 gid=
  if [ "$engine" = podman ]; then
    socket=$(podman info --format '{{.Host.RemoteSocket.Path}}')
    socket=${socket#unix://}
    if ! answers "$socket"; then
      local scope=(--user)
      [ "$(id -u)" != 0 ] || scope=()
      systemctl "${scope[@]}" enable --now podman.socket >/dev/null 2>&1 || true
    fi
  else
    socket=$(docker context inspect --format '{{.Endpoints.docker.Host}}' 2>/dev/null || true)
    socket=${socket#unix://}
    socket=${socket:-/var/run/docker.sock}
  fi
  if ! answers "$socket"; then
    echo "The supervisor needs $engine's socket, which does not answer at $socket$([ "$engine" != podman ] || echo ": systemctl --user enable --now podman.socket makes it")"
    return 1
  fi
  if [ "$(id -u)" != 0 ] && [ "$(stat -c %u "$socket")" != "$(id -u)" ]; then
    user=$(id -u):$(id -g)
    gid=$(stat -c %g "$socket")
  fi
  set_env EIN_SOCKET "$socket"
  set_env EIN_SUPERVISOR_USER "$user"
  set_env EIN_SOCKET_GID "$gid"
  set_env EIN_DEPLOY "$here"
  grep -q '^SUPERVISOR_KEY=.' .env || set_env SUPERVISOR_KEY "$(secret)"
  grep -q '^EIN_UPDATE_AT=' .env || set_env EIN_UPDATE_AT 04:00
  supervisor_image
  "$engine" image inspect "$SUPERVISOR_IMAGE" >/dev/null 2>&1 && return 0
  "$engine" pull "$SUPERVISOR_IMAGE" && return 0
  echo "The supervisor's image, $SUPERVISOR_IMAGE, could not be pulled"
  return 1
}

# The engine's compose, which runs the services: here, or in the supervisor's image (supervise).
pick_compose() {
  "$engine" compose version >/dev/null 2>&1 ||
    fail "'$engine compose' does not run: install podman-compose (or docker-compose) for podman, or the compose plugin for Docker"
  # docker-compose under podman, when it is installed and podman-compose is not: it reaches podman
  # through podman's socket, and builds through it too rather than with a docker command.
  if [ "$engine" = podman ] && [[ $(podman compose version 2>&1) == *podman-compose* ]]; then
    compose_tool=podman-compose
    compose_version=$(podman compose version 2>&1 | sed -n 's/^podman-compose version:* //p')
  fi
  if [ "$engine" = podman ] && [ "$compose_tool" != podman-compose ]; then
    export COMPOSE_DOCKER_CLI_BUILD=0
    curl -sf -o /dev/null --unix-socket "$(podman info --format '{{.Host.RemoteSocket.Path}}')" http://d/_ping ||
      fail "'podman compose' runs docker-compose here, which needs podman's socket: systemctl --user enable --now podman.socket, then ./setup.sh again"
  fi
  pick_ein_network
}

# Whether compose is podman-compose 1.0 or older, which hashes the whole project's config rather
# than each service's, and knows no pasta.
podman_compose_1_0() { [ "$compose_tool" = podman-compose ] && [[ $compose_version =~ ^(0\.|1\.0\.) ]]; }

# EiN's network under rootless podman, where a port published on the compose network reaches EiN
# through rootlessport, from an address of that network, so every client would look like one: pasta,
# or slirp4netns with its own port handler under podman-compose before 1.1, which knows no pasta.
# Both keep the client's address, but slirp4netns carries about a fifth of a gigabit network to a
# client on it, and pasta all of it. EiN then reaches the database, the media service and the model on
# this machine's loopback, where they are published for it (the loopback ports below). Empty under
# Docker and rootful podman, whose published ports keep the address, and where podman has neither.
pick_ein_network() {
  ein_network=
  [ "$engine" = podman ] && [ "$(podman info --format '{{.Host.Security.Rootless}}')" = true ] || return 0
  if [ -n "$(podman info --format '{{.Host.Pasta.Executable}}' 2>/dev/null)" ] && ! podman_compose_1_0; then
    ein_network=pasta
  elif [ -n "$(podman info --format '{{.Host.Slirp4NetNS.Executable}}' 2>/dev/null)" ]; then
    ein_network=slirp4netns
    [ -n "$(podman info --format '{{.Host.Pasta.Executable}}' 2>/dev/null)" ] &&
      echo "EiN is on slirp4netns, which carries about a fifth of a gigabit network to a client on it, since podman-compose $compose_version knows no pasta: podman-compose 1.1 or newer gives it pasta"
  else
    echo "Neither pasta nor slirp4netns is here, so EiN sees every client as one address of its network: install passt, which has pasta"
  fi
}

# The loopback ports EiN reaches the database, the media service, the model, Nominatim and the
# supervisor on, when it has a network of its own (pick_ein_network): each published on 127.0.0.1
# alone, and moved to the next free one like EiN's own ports.
declare -A loopback_ports=([EIN_DB_PORT]=15432 [EIN_EMS_PORT]=18181 [EIN_LLM_PORT]=18190 [EIN_SUPERVISOR_PORT]=18199 [EIN_NOMINATIM_PORT]=18280)

# A service's loopback port as compose reads it in compose.override.yaml: from .env, or the default.
loopback_port() { echo "\${EIN_${1^^}_PORT:-${loopback_ports[EIN_${1^^}_PORT]}}"; }

has_dnsname() {
  local dir
  for dir in /usr/local/libexec/cni /usr/libexec/cni /usr/local/lib/cni /usr/lib/cni /opt/cni/bin; do
    [ ! -x "$dir/dnsname" ] || return 0
  done
  return 1
}

compose() { "$engine" compose -p "$project" "$@"; }

# The installation's name, the compose project's: COMPOSE_PROJECT_NAME in .env, which --name gives
# at the install, else ein. Every container, network and volume of the installation carries it, so
# two installations on one machine each act on their own alone.
project=ein
pick_project() {
  local kept=
  [ ! -f .env ] || kept=$(sed -n 's/^COMPOSE_PROJECT_NAME=//p' .env | tail -1)
  if [ -f .env ]; then project=${kept:-ein}; else project=${1:-ein}; fi
}
valid_name() { [[ $1 =~ ^[a-z0-9][a-z0-9_-]{0,62}$ ]]; }

# The installation renamed: its containers taken down under the name it had, and .env given the new
# one, under which this run starts them again. The database and the files are folders, which keep no
# name; a database in the engine's volume would be left behind under the old one, so that is refused.
rename() {
  [ -n "$(sed -n 's/^EIN_DB_DIR=//p' .env | tail -1)" ] ||
    fail "the database is in the volume ${project}_db, which a new name would leave behind: move it to a folder with --db-dir first, then rename"
  echo "Renaming the installation from $project to $1: its containers stop, and start again under the new name"
  compose down --remove-orphans
  set_env COMPOSE_PROJECT_NAME "$1"
  project=$1
}

# Whether the compose networks are isolated from one another only when compose.override.yaml says
# so: under podman's netavark, which otherwise routes between its bridges, so the media service
# would reach the database by its address. Docker isolates them itself; podman's older CNI has no
# such option, and there they are not.
isolates_networks() { [ "$engine" = podman ] && [ "$(podman info --format '{{.Host.NetworkBackend}}')" = netavark ]; }

# The networks podman keeps as they were made, which this compose.override.yaml would make otherwise:
# one made before podman could give names, or before EiN's networks were isolated from one another.
stale_networks() {
  [ "$engine" = podman ] || return 0
  local network
  for network in "${project}_default" "${project}_db"; do
    podman network exists "$network" || continue
    if [ "$(podman network inspect --format '{{.DNSEnabled}}' "$network")" = false ] ||
      { isolates_networks && [ "$(podman network inspect --format '{{index .Options "isolate"}}' "$network")" != true ]; }; then
      echo "$network"
    fi
  done
}

# The config hash podman-compose labels the containers it makes with, for the compose files as they
# are now, from a dry run; and the one the running containers were made from.
config_hash() {
  compose --dry-run up -d --no-deps db 2>&1 | grep -o 'io.podman.compose.config-hash=[0-9a-f]*' | head -1 | cut -d= -f2
}
running_hash() {
  local hashes
  hashes=$("$engine" ps -a --filter "label=com.docker.compose.project=$project" --format '{{index .Labels "io.podman.compose.config-hash"}}' | sort -u)
  # Containers made from different configs, as after one service was made again alone.
  if [ "$(wc -l <<<"$hashes")" -gt 1 ]; then echo mixed; else echo "$hashes"; fi
}

# The settings, with passwords made here: nothing else keeps them, so this file is the one to back up.
write_env() {
  local data=${data_dir:-$here/data} gpu=0 password=${INITIAL_ADMIN_PASSWORD:-}
  # .env is read by bash, by compose and by podman-compose's dotenv, which each take a backslash in
  # quotes their own way.
  if [ -n "$password" ]; then
    [ ${#password} -ge 8 ] || fail "INITIAL_ADMIN_PASSWORD is shorter than 8 characters"
    [[ $password != *[\'\\]* && $password != *$'\n'* ]] ||
      fail "INITIAL_ADMIN_PASSWORD holds a ' or a \\, which .env cannot keep as they are: choose one without"
  fi
  mkdir -p "$data"
  data=$(cd "$data" && pwd)
  no_earlier_db "$data/db"
  ! gpu_here || gpu=1
  cat >.env <<EOF
# EiN's settings, written by setup.sh on $(date +%F). Keep this file: the passwords below are in it
# and nowhere else. compose reads it, EiN gets it as its environment, and the media service its
# EMS_ lines and TZ alone, so a CFG_ line for EiN or an EMS_ line for the media service goes here
# too. Apply a change with ./setup.sh, or \`$engine compose up -d\` when no option changed and no
# EMS_ line was added.$(swap_note)

# The compose project's name, which names its containers, network and volumes.
COMPOSE_PROJECT_NAME=$project

# This machine's name, which EiN's container takes: EiN shows this machine as the device of that
# name, with its CPU, memory, disks and temperatures.
EIN_HOSTNAME=$(machine_name)

# The container engine, podman or docker, which setup.sh picked at the install and keeps to: under
# the other one EiN would be a second, empty one.
EIN_ENGINE=$engine

# The options: the media service, the assistant's language model, and the graphics card for both.
# setup.sh --ems / --llm sets the first two; it found a card with its CDI spec, or did not.
EIN_EMS=0
EIN_LLM=0
EIN_GPU=$gpu

# The Devices module's sidecar, with setup.sh --devices, on this machine's own network: its
# MQTT broker, on the port the devices on this network reach it on, of EIN_BIND, with the passwords
# EiN (\`ein\`) and the devices (\`device\`) sign in with; and its restreamer for cameras, with
# its API's port, and the password EiN signs in to it with.
EIN_DEVICES=0
MQTT_PORT=1883
MQTT_EIN_PASSWORD=$(secret)
MQTT_DEVICE_PASSWORD=$(secret 12)
STREAMS_PORT=1984
STREAMS_PASSWORD=$(secret)

# The address lookup server, Nominatim, with setup.sh --nominatim: the region of
# https://download.geofabrik.de whose map it has, such as europe/sweden, and the folder its database
# is in, on a disk with fast random reads if there is one (empty: nominatim under EIN_DATA).
# NOMINATIM_MEMORY (4g) is its memory limit, about twice the size of the region's extract or more.
EIN_NOMINATIM=0
EIN_NOMINATIM_REGION=
EIN_NOMINATIM_DIR=
NOMINATIM_PASSWORD=$(secret)

# The supervisor, which installs the media service, the language model and the sidecar when EiN asks,
# and updates the services: with their modules, and each night at EIN_UPDATE_AT (off: only when
# asked). setup.sh --supervisor / --no-supervisor sets it; it is for installations from GitHub's einhq.
EIN_SUPERVISOR=0
EIN_UPDATE_AT=04:00

# The modules EiN installs at its start when it lacks them, with the modules they need, into the
# modules folder under EIN_DATA; setup.sh --module adds one. Settings → Modules lists the published
# ones, and installs, updates and removes them.
EIN_MODULES=""

# Your originals, the renditions, scratch space, the model and the modules, each in a folder of its
# own here.
EIN_DATA=$data
POSTGRES_PASSWORD=$(secret)
EMS_KEY=$(secret)
LLM_KEY=$(secret)

# The time zone EiN shows times in, and reads a camera's clock in when the picture names none: this
# machine's at the install, unless one was given. setup.sh --timezone changes it.
TZ=${timezone:-$(machine_timezone)}

$(admin_password "$password")

# The web interface and SSH, on every address of this machine. 127.0.0.1 keeps them to this machine,
# behind an HTTPS proxy of your own.
EIN_BIND=0.0.0.0
EIN_HTTP_PORT=8080
EIN_SSH_PORT=2222

# The media service, for EiN alone on 127.0.0.1. A caller on another machine reaches it with
# EIN_EMS_BIND set to this machine's address on your network, at EIN_EMS_PORT (18181), and a key of
# its own in ems.keys beside this file, a line \`<key> <name> [<weight>]\` (the weight is its share
# when callers wait). It answers plain HTTP: only on a network you trust.
# EIN_EMS_BIND=127.0.0.1

# A media service on another machine instead of --ems: its address, with EMS_KEY above the key of
# this EiN in its ems.keys, and the host:port it reaches this machine's ems-files at, which setup.sh
# publishes on EIN_BIND.
# CFG_EMS_URL=http://media.example:18181
# CFG_EMS_FILES_ADDRESS=ein.example:2224

# Another machine's EiN reaches the address lookup server with EIN_NOMINATIM_BIND set to this
# machine's address on your network, at EIN_NOMINATIM_PORT (18280), over plain HTTP and without a key:
# only on a network you trust. That EiN's CFG_NOMINATIM_URL lists its address before the public
# server's, with a comma between them in its .env.
# EIN_NOMINATIM_BIND=127.0.0.1
# CFG_NOMINATIM_URL=http://ein.example:18280,https://nominatim.openstreetmap.org

# A hosted language model instead of --llm: its address (without /v1), key, name and model.
# CFG_LLM_URL=https://api.openai.com
# CFG_LLM_KEY=
# CFG_LLM_PROVIDER=OpenAI
# CFG_LLM_MODEL=

# Where the sources come from: an organisation with EiN's repositories under their own names, and
# the token that reads them when they are private. setup.sh --source sets both; a Forgejo or a Gitea
# is where EiN finds its modules too (CFG_MODULE_SOURCES below, which setup.sh keeps in step). Over
# https: plain http, which anyone on the network between can read and change, needs
# --insecure-source, which sets EIN_SOURCE_INSECURE=1.
EIN_SOURCE=https://github.com/einhq
EIN_SOURCE_KEY=

# The database's folder, beside your files so a backup of EIN_DATA holds it too. setup.sh --db-dir
# moves it, such as onto a faster disk than the one the files are on; empty keeps it in the container
# engine's storage, as the volume <name>_db.
EIN_DB_DIR=$data/db

# The renditions' folder, the thumbnails and playable videos EiN makes from your originals, which every
# view reads: on a disk with fast random reads if there is one. setup.sh --volatile-dir sets it;
# empty keeps them in files-volatile under EIN_DATA.
EIN_VOLATILE_DIR=
EOF
  chmod 600 .env
  echo "Wrote .env: your files go under $data"
}

# No database of an earlier install where a new .env's goes, in the volume <name>_db or in the folder
# named: it has the password of that install's .env, which the new one does not know, and EiN would
# not get in. The folder belongs to the database's postgres user, which this user cannot read under
# rootless podman or Docker: one that cannot be read holds a database.
no_earlier_db() {
  ! "$engine" volume inspect "${project}_db" >/dev/null 2>&1 ||
    fail "the database of an earlier install is here, the volume ${project}_db, and its password was in the .env that is gone. Put that .env back, or remove the database for a new one: $engine volume rm ${project}_db"
  [ ! -d "$1" ] || { [ -r "$1" ] && [ -z "$(ls -A "$1")" ]; } ||
    fail "the database of an earlier install is here, in $1, and its password was in the .env that is gone. Put that .env back, or remove the database for a new one: $(remove_dir_command) $1"
}

# Whether this machine has an NVIDIA card with its CDI spec, which the media service and the model
# are given (EIN_GPU).
gpu_here() { nvidia-smi >/dev/null 2>&1 && { [ -s /var/run/cdi/nvidia.yaml ] || compgen -G '/etc/cdi/nvidia*.yaml' >/dev/null; }; }

# The command that removes a folder the database's postgres user owns: under rootless podman it
# belongs to one of this user's subordinate ids, under Docker to root's.
remove_dir_command() { if [ "$engine" = podman ] && [ "$(id -u)" != 0 ]; then echo "podman unshare rm -rf"; else echo "sudo rm -rf"; fi; }

# .env's lines for the admin account's first password: the one chosen at the install, which
# setup.sh removes once EiN has taken it, or one made here, which it shows until you delete it.
admin_password() {
  if [ -n "$1" ]; then
    printf '%s\n' "$CHOSEN_PASSWORD" \
      "# EiN takes it at its first start, and setup.sh removes these lines once EiN has answered." \
      "INITIAL_ADMIN_PASSWORD='$1'"
  else
    printf '%s\n' \
      "# The admin account's first password, which EiN takes at its first start; changing it here later" \
      "# does nothing. setup.sh shows it at the end of each run until you delete this line: do that once" \
      "# you have changed the password in EiN." \
      "INITIAL_ADMIN_PASSWORD=$(secret 8)"
  fi
}
CHOSEN_PASSWORD="# The admin account's first password, chosen at the install."

# A random secret for .env, in hex: 24 bytes, or as many as given.
secret() { head -c "${1:-24}" /dev/urandom | od -An -tx1 | tr -d ' \n'; }

# For .env's head under podman-compose: `up -d` leaves out the swap limit start gives each container.
swap_note() {
  [ "$compose_tool" = podman-compose ] || return 0
  printf '\n%s' \
    "# Under podman-compose, a container that \`podman compose up -d\` makes again has no swap limit," \
    "# which setup.sh gives it: the media service's idle models then go to swap, and a search waits" \
    "# for them. ./setup.sh makes the containers again with it."
}

# This machine's time zone, by its name.
machine_timezone() {
  local zone
  zone=$(timedatectl show -p Timezone --value 2>/dev/null || true)
  [ -n "$zone" ] || zone=$(cat /etc/timezone 2>/dev/null || true)
  echo "${zone:-UTC}"
}

# A name of the time zone database, looked up where this machine has it.
valid_timezone() {
  [[ $1 =~ ^[A-Za-z][A-Za-z0-9_+-]*(/[A-Za-z0-9_+-]+)*$ ]] || return 1
  [ ! -d /usr/share/zoneinfo ] || [ -f "/usr/share/zoneinfo/$1" ]
}

# The time zone changed in .env, remembering the one it was for timezone_report.
set_timezone() {
  timezone_was=$(sed -n 's/^TZ=//p' .env | tail -1)
  [ "$timezone_was" != "$1" ] || timezone_was=
  set_env TZ "$1"
}

# The time zone EiN runs in; on UTC, the zone of a server nobody gave one, how to give it yours; and
# after a change, how the pictures dated in the zone it was get their times again.
timezone_report() {
  case ${TZ:-UTC} in
    UTC | Etc/UTC | UCT | Etc/UCT | Universal | Etc/Universal | Zulu | Etc/Zulu | GMT | Etc/GMT)
      echo "EiN runs in the time zone ${TZ:-UTC}: it shows times in it, and a picture whose camera wrote no time zone is sorted as if its clock was on it. If that is not yours, give EiN yours, best before you add pictures: ./setup.sh --timezone Europe/Stockholm"
      ;;
    *) echo "EiN runs in the time zone $TZ; ./setup.sh --timezone changes it." ;;
  esac
  [ -z "${timezone_was:-}" ] ||
    echo "It was $timezone_was, and the Archive's pictures keep the times it gave them until you run media-resolve-time in EiN's shell; media-resolve-time --dry-run says how many change."
}

is_port() { [[ $1 =~ ^[0-9]+$ ]] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }

set_env() {
  if grep -q "^$1=" .env; then sed -i "s|^$1=.*|$1=$2|" .env; else echo "$1=$2" >>.env; fi
}
unset_env() { sed -i "/^$1=/d" .env; }

# .env as this script's variables, with the options an older .env does not name; this machine's
# name, the language model's key and Nominatim's password are written into it.
load_env() {
  local name
  for name in LLM_KEY NOMINATIM_PASSWORD; do grep -q "^$name=." .env || set_env "$name" "$(secret)"; done
  # shellcheck disable=SC1091
  set -a && . ./.env && set +a
  : "${EIN_DEVICES:=0}" "${EIN_NOMINATIM:=0}"
  [ -n "${EIN_HOSTNAME:-}" ] || { EIN_HOSTNAME=$(machine_name); set_env EIN_HOSTNAME "$EIN_HOSTNAME"; export EIN_HOSTNAME; }
  [ -n "${EIN_USER:-}" ] || pick_user
}

# The renditions' folder: the one EIN_VOLATILE_DIR names, or files-volatile in the data folder.
volatile_dir() { echo "${EIN_VOLATILE_DIR:-$EIN_DATA/files-volatile}"; }

# Where a folder of a name is in the data folder or in a backup: in it, but for the renditions
# of a data folder, which may be elsewhere.
folder_in() { if [ "$1" = "$EIN_DATA" ] && [ "$2" = files-volatile ]; then volatile_dir; else echo "$1/$2"; fi; }

# The folders of the data folder that EiN and the sidecar write, which belong to EIN_USER.
OWNED_FOLDERS=(files files-volatile modules mqtt)

# The user EiN and the sidecar run as, with no capabilities, EIN_USER in .env: root in the container
# where the engine is this user's (rootless podman or Docker, whose root in a container is this
# user), else this user, and when root runs setup.sh, the images' own user, ein (65532). It owns the
# folders they write. It is chosen once, by the first run without EIN_USER, which gives it what was
# written there as another user, such as by an EiN that ran as root, in a container of the
# database's image when the image is here (ein/core#1385).
pick_user() {
  local user folder path
  if rootless; then user=0:0; elif [ "$(id -u)" != 0 ]; then user=$(id -u):$(id -g); else user=65532:65532; fi
  if "$engine" image inspect "$(image_of db)" >/dev/null 2>&1; then
    for folder in "${OWNED_FOLDERS[@]}"; do
      path=$(folder_in "$EIN_DATA" "$folder")
      [ -d "$path" ] || continue
      db_sh "$path" z "find /d \\( ! -user ${user%:*} -o ! -group ${user#*:} \\) -exec chown -h $user {} +" ||
        fail "what is in $path could not all be given to the user EiN runs as, $user (in the container)"
    done
  fi
  set_env EIN_USER "$user"
  export EIN_USER=$user
}

# Whether the engine runs as this user rather than as root: rootless podman, or Docker in rootless
# mode.
rootless() {
  if [ "$engine" = podman ]; then
    [ "$(podman info --format '{{.Host.Security.Rootless}}')" = true ]
  else
    [[ $(docker info --format '{{.SecurityOptions}}') == *rootless* ]]
  fi
}

# The data folder with every folder in it, and the renditions' where that is another, their owner's
# alone: those EiN and the sidecar write are EIN_USER's, which they are already but where root runs
# setup.sh.
data_folders() {
  local folder path
  mkdir -p "$EIN_DATA"/{files,old,llm,modules} "$(volatile_dir)"
  [ "$EIN_DEVICES" != 1 ] || mkdir -p "$EIN_DATA/mqtt"
  if [ "$EIN_NOMINATIM" = 1 ] && [ ! -d "$(nominatim_dir)" ]; then
    mkdir -p "$(nominatim_dir)"
    nominatim_imports=1
  fi
  chmod 700 "$EIN_DATA"
  [ -z "${EIN_VOLATILE_DIR:-}" ] || chmod 700 "$EIN_VOLATILE_DIR"
  [ "$(id -u)" = 0 ] && [ "$EIN_USER" != 0:0 ] || return 0
  for folder in "${OWNED_FOLDERS[@]}"; do
    path=$(folder_in "$EIN_DATA" "$folder")
    [ ! -d "$path" ] || chown "$EIN_USER" "$path"
  done
}

# The address lookup server with a region's map, or left out with none. A region Geofabrik has no
# extract of is refused here, where it is read, rather than in the container's log.
set_nominatim() {
  if [ "$1" = none ]; then
    set_env EIN_NOMINATIM 0
    return
  fi
  curl -fsSIL -o /dev/null --max-time 30 "https://download.geofabrik.de/$1-latest.osm.pbf" ||
    fail "https://download.geofabrik.de has no extract of $1, or does not answer: its pages name the regions, such as europe/sweden or north-america/us/california"
  nominatim_was=$(sed -n 's/^EIN_NOMINATIM_REGION=//p' .env)
  [ "$nominatim_was" != "$1" ] || nominatim_was=
  set_env EIN_NOMINATIM 1
  set_env EIN_NOMINATIM_REGION "$1"
}

# The folder of the database of a region's map, EIN_NOMINATIM_REGION's or the one named: each region is
# imported into a folder of its own.
nominatim_dir() {
  local region=${1:-$EIN_NOMINATIM_REGION}
  echo "${EIN_NOMINATIM_DIR:-$EIN_DATA/nominatim}/${region//\//-}"
}

# What Nominatim does after this run, when the folder of its region is new, and the map of the region
# it had before this run, which it no longer uses.
nominatim_report() {
  [ "$EIN_NOMINATIM" = 1 ] || return 0
  [ -z "${nominatim_imports:-}" ] ||
    echo "Nominatim imports the map of $EIN_NOMINATIM_REGION now, which takes an hour or more for a country, and EiN's address lookups wait until it is done: $engine compose logs -f nominatim. Another ./setup.sh before then starts the import again."
  [ -z "${nominatim_was:-}" ] || [ ! -d "$(nominatim_dir "$nominatim_was")" ] ||
    echo "The map of $nominatim_was is not used any more; remove it with: $(remove_dir_command) $(nominatim_dir "$nominatim_was")"
}

# This machine's name without its domain.
machine_name() { local name; name=$(uname -n); echo "${name%%.*}"; }

# The sidecar's passwords and ports, kept in .env, made the first time where an older .env lacks
# them, and its data folder EIN_DATA/mqtt. The sidecar hashes the broker's passwords itself, into
# that folder, which keeps the broker's retained messages too.
devices_secrets() {
  local name value
  for name in MQTT_EIN_PASSWORD MQTT_DEVICE_PASSWORD STREAMS_PASSWORD; do
    [ -z "${!name:-}" ] || continue
    if [ "$name" = MQTT_DEVICE_PASSWORD ]; then value=$(secret 12); else value=$(secret); fi
    set_env "$name" "$value"
    printf -v "$name" %s "$value"
  done
  for name in MQTT_PORT=1883 STREAMS_PORT=1984; do
    value=${name#*=}
    name=${name%%=*}
    [ -z "${!name:-}" ] || continue
    set_env "$name" "$value"
    printf -v "$name" %s "$value"
  done
  data_folders
}

# The sidecar is on this machine's own network, and EiN on the compose network reaches it at this
# machine's address on that network, never at its loopback: listening on 127.0.0.1 alone, it would be
# out of EiN's reach there.
check_devices_bind() {
  [ "$EIN_DEVICES" = 1 ] && [ -z "$ein_network" ] && [ "${EIN_BIND:-0.0.0.0}" = 127.0.0.1 ] || return 0
  fail "--devices listens on EIN_BIND, 127.0.0.1 here, where EiN's container cannot reach it under $engine: set EIN_BIND=0.0.0.0, or leave the sidecar out with --no-devices"
}

# One run in this folder at a time: this script runs again under flock, which holds a lock on the
# folder until that run ends, and a second run waits for the first. A run goes on when the ssh that
# started it is cut, and two at once would fetch the same sources together. -o keeps the lock out
# of what the run starts, so a container's monitor does not hold it after the run. Without flock a
# run goes on unlocked.
one_at_a_time() {
  [ -z "${EIN_SETUP_LOCKED:-}" ] && command -v flock >/dev/null || return 0
  flock -n "$here" true || echo "Another setup.sh is running in $here; waiting for it to end"
  export EIN_SETUP_LOCKED=1
  exec flock -o "$here" "$here/setup.sh" "$@"
}

# This folder, a clone of the source's deploy, brought up to date before anything else, and this
# script run again with the same options when that changed it: an update takes the compose files and
# setup.sh as they are now, not as they were installed. From GitHub's einhq it is moved to deploy's
# newest release (a tag v<x.y.z>) whose supervisor image GitHub has built, when that is this folder's
# release or newer; from another source, to the newest commit of its main. The source is --source
# when given, else the one in .env; the token is EIN_SOURCE_KEY from the environment, else from .env
# when the source is on .env's host. A folder that is not a git clone is left as it is.
update_self() {
  local source=$1 installed= before after release
  shift
  [ -e .git ] || return 0
  [ ! -f .env ] || installed=$(sed -n 's/^EIN_SOURCE=//p' .env)
  source=${source:-$installed}
  local EIN_SOURCE_KEY=${EIN_SOURCE_KEY:-}
  [ -n "$EIN_SOURCE_KEY" ] || [ -z "$installed" ] || [ "$(host_of "$source")" != "$(host_of "$installed")" ] ||
    EIN_SOURCE_KEY=$(sed -n 's/^EIN_SOURCE_KEY=//p' .env)
  [ -z "$source" ] || git remote set-url origin "$source/deploy.git"
  before=$(git rev-parse HEAD)
  if published "${source:-https://github.com/einhq}"; then
    git_source fetch --quiet --tags origin ||
      fail "$here could not fetch deploy's releases from $(git remote get-url origin)"
    release=$(newest_deploy)
    if [ -n "$release" ] && version_at_most "$(deploy_version)" "${release#v}"; then
      git checkout --quiet --detach "$release" ||
        fail "$here could not be moved to deploy $release: git status there says why"
    fi
  else
    # A folder at a release, from GitHub before, follows main from here on.
    git symbolic-ref --quiet HEAD >/dev/null || git checkout --quiet main
    git_source pull --ff-only --quiet ||
      fail "$here could not be brought up to date from $(git remote get-url origin): git status there says why"
  fi
  after=$(git rev-parse HEAD)
  [ "$after" != "$before" ] || return 0
  echo "Updated $here to $(git describe --tags --exact-match 2>/dev/null || git log -1 --format='%h %cs'); running its setup.sh"
  exec "$here/setup.sh" "$@"
}

# deploy's newest release here whose supervisor image GitHub's registry has, as its tag; nothing
# when the registry does not answer.
newest_deploy() {
  local built tag
  built=$(published_versions supervisor) || return 0
  for tag in $(git tag --list 'v[0-9]*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -rV); do
    ! grep -qxF "${tag#v}" <<<"$built" || { echo "$tag"; return 0; }
  done
}

# An organisation's address, https://host/owner, as the source of the sources and the modules. Back
# on GitHub, the module settings a Forgejo or a Gitea source wrote go again, and EiN's default holds.
# On another host the token goes too, which that host would refuse, and the leave to use plain http:
# main sets the ones given with --source after this.
set_source() {
  local url=$1 installed
  installed=$(sed -n 's/^EIN_SOURCE=//p' .env)
  if is_github "$url" && ! is_github "$installed"; then
    unset_env CFG_MODULE_SOURCES
    unset_env CFG_MODULE_SOURCES_KEY
    unset_env CFG_MODULE_SOURCES_INSECURE
  fi
  if [ "$(host_of "$url")" != "$(host_of "$installed")" ]; then
    set_env EIN_SOURCE_KEY ""
    unset_env EIN_SOURCE_INSECURE
  fi
  set_env EIN_SOURCE "$url"
}

# The source this run fetches from, --source or the one in .env, refused when it is plain http on
# another machine without --insecure-source, given now or kept in .env for that host. It runs before
# anything is fetched: this folder's update is the first fetch, and it runs what it fetched.
check_source() {
  local source=$1 insecure=$2 installed=
  if [ -f .env ]; then
    installed=$(sed -n 's/^EIN_SOURCE=//p' .env)
    if [ -z "$insecure" ] && { [ -z "$source" ] || [ "$(host_of "$source")" = "$(host_of "$installed")" ]; }; then
      insecure=$(sed -n 's/^EIN_SOURCE_INSECURE=//p' .env)
    fi
  fi
  source=${source:-$installed}
  [[ $source == http://* ]] || return 0
  ! loopback "$source" || return 0
  [ "$insecure" != 1 ] || return 0
  fail "the source $source is plain http, over which anyone on the network between could read its token and send code of their own for this machine to run: give its https address with --source, or add --insecure-source if the network is yours alone"
}

loopback() { [[ $(host_of "$1") =~ ^(localhost|127(\.[0-9]+){3})(:[0-9]+)?$ ]]; }

host_of() {
  local host=${1#*://}
  host=${host%%/*}
  echo "${host,,}"
}
is_github() { [[ $(host_of "$1") =~ ^(www\.)?github\.com$ ]]; }

# The images of EiN, the database and the media service are pulled when the sources are GitHub's
# einhq, which publishes them, and built here from the sources when they come from anywhere else,
# whose commits those images do not have.
built() { ! published "$EIN_SOURCE"; }

# The image a service runs, core, db, ems, devices or supervisor: the release GitHub publishes from
# the repository of that name (module-devices's sidecar for devices, deploy's supervisor/ for the
# supervisor) that .env pins, or the one built here.
image_of() {
  if built; then echo "localhost/ein-$1"; else echo "ghcr.io/einhq/$1:$(pinned "$1")"; fi
}

# A Forgejo or a Gitea source is where EiN installs its modules from too, with its token: core's
# CFG_MODULE_SOURCES and CFG_MODULE_SOURCES_KEY (host[:port]=token, http://host[:port]=token over
# plain http), kept in step with the source, and CFG_MODULE_SOURCES_INSECURE naming its host when it
# is plain http, which EiN otherwise refuses.
module_sources() {
  ! is_github "$EIN_SOURCE" || return 0
  local origin=
  [[ $EIN_SOURCE != http://* ]] || origin=http://
  set_env CFG_MODULE_SOURCES "$EIN_SOURCE"
  if [ -n "$origin" ]; then
    set_env CFG_MODULE_SOURCES_INSECURE "$(host_of "$EIN_SOURCE")"
  else
    unset_env CFG_MODULE_SOURCES_INSECURE
  fi
  if [ -n "$EIN_SOURCE_KEY" ]; then
    set_env CFG_MODULE_SOURCES_KEY "$origin$(host_of "$EIN_SOURCE")=$EIN_SOURCE_KEY"
  else
    unset_env CFG_MODULE_SOURCES_KEY
  fi
}

# The renditions kept in another folder, one of their own: a restore removes what else is in it. Those
# made already are not left behind: the folder holds them all, or this says how to copy them. The
# data folder's own files-volatile is the default again.
set_volatile_dir() {
  local data was new=$1
  data=$(sed -n 's/^EIN_DATA=//p' .env | tail -1)
  was=$(sed -n 's/^EIN_VOLATILE_DIR=//p' .env | tail -1)
  was=${was:-$data/files-volatile}
  if [ "$new" != "$was" ]; then
    own_volatile_dir "$new" "$data" "$(sed -n 's/^EIN_DB_DIR=//p' .env | tail -1)"
    mkdir -p "$new"
    [ -w "$new" ] || fail "$new is not yours to write, and EiN keeps the renditions there: give the folder to the user who runs ./setup.sh first"
    [ -z "$(comm -23 <(names_in "$was") <(names_in "$new"))" ] ||
      fail "the renditions are in $was, and not all of them in $new. Copy them there first:
  $engine compose stop core
  cp -a $was/. $new/
then run ./setup.sh --volatile-dir $new again, and remove $was once EiN shows your pictures"
    [ -z "$(comm -13 <(names_in "$was") <(names_in "$new"))" ] ||
      fail "$new holds other files than the renditions: --volatile-dir takes a folder of their own, empty or with a copy of them"
  fi
  [ "$new" != "$data/files-volatile" ] || new=
  set_env EIN_VOLATILE_DIR "$new"
}

# Refuses a folder for the renditions that is in the data folder, but for files-volatile there, or in
# the database's, or that either is in.
own_volatile_dir() {
  local new=$1 other
  [ "$new" != "$2/files-volatile" ] || return 0
  shift
  for other in "$@"; do
    [ -z "$other" ] || { [[ $new/ != "$other"/* ]] && [[ $other/ != "$new"/* ]]; } ||
      fail "--volatile-dir takes a folder apart from the data folder and the database's, neither in $other nor around it: $new"
  done
}

# The names in a folder, sorted; none when it is not there.
names_in() { [ ! -d "$1" ] || ls -A "$1" | sort; }

# A command in the database's image as its root, with a folder or a volume mounted at /d with the
# mount's options: the folder's owner and contents as the database sees them, which under rootless
# podman this user cannot read itself.
db_sh() { "$engine" run --rm --user 0 --entrypoint sh -v "$1:/d:$2" "$(image_of db)" -c "$3"; }

# The database's folder given to the image's postgres user, before the database starts. Mounting it
# with :z here labels it for the containers under SELinux once, so compose.yaml mounts it plainly
# and the same on every engine (ein/core#729).
prepare_db_dir() {
  [ -n "${EIN_DB_DIR:-}" ] || return 0
  mkdir -p "$EIN_DB_DIR"
  if db_sh "$EIN_DB_DIR" z '[ -z "$(ls -A /d)" ]'; then
    if "$engine" volume inspect "${project}_db" >/dev/null 2>&1 && db_sh "${project}_db" ro '[ -e /d/PG_VERSION ]'; then
      fail "the database is in the volume ${project}_db, and $EIN_DB_DIR is empty. Move it there first:
  $engine compose stop db
  $engine run --rm --user 0 --entrypoint sh -v ${project}_db:/from:ro -v $EIN_DB_DIR:/to:z $(image_of db) -c 'cp -a /from/. /to/'
then run ./setup.sh again, and remove the volume once EiN shows your files: $engine volume rm ${project}_db"
    fi
  elif ! db_sh "$EIN_DB_DIR" z '[ -e /d/PG_VERSION ]'; then
    fail "$EIN_DB_DIR holds files but no database: --db-dir takes an empty folder, or one a database is in"
  fi
  db_sh "$EIN_DB_DIR" z '[ "$(stat -c %U /d)" = postgres ] || chown -R postgres:postgres /d; chmod 700 /d'
}

# The database runs on what was chosen for it: a database that starts on another folder, or on none,
# is a new empty one, and the old one would look lost (ein/db's run.sh once mounted a path the image
# does not use, and the data lived in the container until it was replaced).
check_db_mount() {
  local id source want=${EIN_DB_DIR:-}
  id=$("$engine" ps -q --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=db | head -1)
  [ -n "$id" ] || fail "the database did not start: $engine compose logs db"
  source=$("$engine" inspect --format '{{range .Mounts}}{{if eq .Destination "/home/postgres/pgdata/data"}}{{.Source}}{{end}}{{end}}' "$id")
  [ -n "$source" ] || fail "the database's folder is not mounted into its container: $engine inspect $id"
  if [ -n "$want" ] && [ "$(realpath "$source")" != "$(realpath "$want")" ]; then
    fail "the database runs on $source, not on $want: $engine compose down, then ./setup.sh again"
  fi
}

# EiN's ports, each moved to the next free one when something else on this machine listens on it,
# such as another web server on 8080; one that EiN's containers publish is EiN's own. With a network
# of its own, the loopback ports too. The sidecar's, which it listens on itself on this machine's
# network, are its own while it runs.
free_ports() {
  local name port was ours names=(EIN_HTTP_PORT EIN_SSH_PORT)
  if [ "$EIN_DEVICES" = 1 ] &&
    [ -z "$("$engine" ps -q --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=devices)" ]; then
    names+=(MQTT_PORT STREAMS_PORT)
  fi
  [ -z "$ein_network" ] || names+=("${!loopback_ports[@]}")
  ours=$("$engine" ps --filter "label=com.docker.compose.project=$project" --format '{{.Ports}}')
  for name in "${names[@]}"; do
    was=${!name:-${loopback_ports[$name]}}
    port=$was
    while [[ $ours != *":$port->"* ]] && port_taken "$port"; do port=$((port + 1)); done
    [ "$port" != "$was" ] || continue
    echo "Port $was is taken on this machine: EiN uses $port instead ($name in .env)"
    set_env "$name" "$port"
    printf -v "$name" %s "$port"
  done
}

port_taken() {
  if command -v ss >/dev/null; then
    [ -n "$(ss -ltnH "sport = :$1")" ]
  else
    (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null
  fi
}

# What the options and the engine add to compose.yaml. Every compose reads compose.override.yaml
# beside it, so a plain `compose up -d` starts the same services as this script does.
#
# Under podman every service restarts always: at boot podman-restart.service starts only the
# containers with that policy, and leaves unless-stopped ones down. Docker's daemon starts those too.
#
# With a network of its own (pick_ein_network), EiN finds the database, the media service, the model
# and Nominatim by their names at this machine's loopback, on the loopback ports, which they are
# published on: pasta forwards those ports from EiN's loopback to this machine's, and slirp4netns
# lets EiN reach this machine's loopback, every port of it, at 10.0.2.2. A proxy on this machine
# reaches EiN from there too under slirp4netns, so EiN believes its forwarding headers
# (TRUSTED_PROXIES), and those of any proxy .env names in TRUSTED_PROXIES.
#
# The supervisor (compose.supervisor.yaml) is given the socket's group under Docker, and EiN its
# address and key.
#
# The devices sidecar is on this machine's own network, listening on its ports itself. EiN with a
# network of its own reaches it at this machine's loopback as it reaches the others; on the compose
# network, at this machine's address there: host.containers.internal under podman, the name
# devices as host-gateway under Docker. The media service reads the cameras' streams from EiN,
# through ems-files, as it reads the files of its requests.
write_override() {
  local service option lines env devices name bind ports written=0 reached=() hosts=() forwards=() files_address files_published= page_address=
  local devices_host=devices
  local -A port_in=([db]=5432 [ems]=8181 [llm]=8190 [nominatim]=8080 [supervisor]=8199)
  # The media service reaches the files of its requests at EiN's ems-files port: by EiN's name on
  # the compose network, or, with EiN on a network of its own, at this machine's address, where the
  # port is published. One that .env names, a media service elsewhere, reaches it published too.
  files_address=${CFG_EMS_FILES_ADDRESS:-}
  if [ -n "$files_address" ]; then
    files_published=1
  elif [ "$EIN_EMS" = 1 ] && [ -n "$ein_network" ]; then
    files_address=host.containers.internal:${CFG_EMS_FILES_PORT:-2224}
    files_published=1
  elif [ "$EIN_EMS" = 1 ]; then
    files_address=core:${CFG_EMS_FILES_PORT:-2224}
  fi
  # It opens EiN's pages at the same host, where EiN's port is the one published, not the 8080 EiN
  # listens on itself, which on this machine may be another installation's.
  if [ -n "$files_published" ] && [ -z "${CFG_EMS_PAGE_ADDRESS:-}" ]; then
    page_address=${files_address%:*}:${EIN_HTTP_PORT:-8080}
  fi
  if [ -n "$ein_network" ]; then
    reached=(db)
    [ "$EIN_EMS" != 1 ] || reached+=(ems)
    [ "$EIN_LLM" != 1 ] || reached+=(llm)
    [ "$EIN_NOMINATIM" != 1 ] || reached+=(nominatim)
    [ "$EIN_DEVICES" != 1 ] || reached+=(devices)
    [ "${EIN_SUPERVISOR:-0}" != 1 ] || reached+=(supervisor)
    for service in "${reached[@]}"; do
      hosts+=("\"$service:$([ "$ein_network" = pasta ] && echo 127.0.0.1 || echo 10.0.2.2)\"")
      if [ "$service" = devices ]; then
        forwards+=("-T,\${MQTT_PORT:-1883}" "-T,\${STREAMS_PORT:-1984}")
      else
        forwards+=("-T,$(loopback_port "$service")")
      fi
    done
  elif [ "$EIN_DEVICES" = 1 ] && [ "$engine" = docker ]; then
    hosts+=("\"devices:host-gateway\"")
  elif [ "$EIN_DEVICES" = 1 ]; then
    devices_host=host.containers.internal
  fi
  {
    echo "# Written by setup.sh from the options in .env and the container engine; edit those and run"
    echo "# setup.sh again."
    echo "services:"
    for service in db devices core ems llm nominatim supervisor; do
      lines=()
      case $service in
        supervisor)
          [ "${EIN_SUPERVISOR:-0}" = 1 ] || continue
          lines+=("extends: { file: compose.supervisor.yaml, service: supervisor }")
          [ -z "${EIN_SOCKET_GID:-}" ] || lines+=("group_add: [\"$EIN_SOCKET_GID\"]")
          ;;
        devices)
          [ "$EIN_DEVICES" = 1 ] || continue
          lines+=("extends: { file: compose.devices.yaml, service: devices }")
          ! built || lines+=("image: $(image_of devices)" "build: { context: src/module-devices/sidecar, dockerfile: Containerfile }")
          ;;
        ems | llm)
          option=EIN_${service^^}
          [ "${!option}" = 1 ] || continue
          lines+=("extends: { file: compose.$service.yaml, service: $service }")
          [ "$service" = llm ] || ! built || lines+=("image: $(image_of ems)" "build: { context: src/ems, dockerfile: Containerfile }")
          [ "$service" != ems ] || [ "$EIN_DEVICES" != 1 ] || [ "$engine" != docker ] || lines+=("extra_hosts: [\"devices:host-gateway\"]")
          devices=()
          [ "$EIN_GPU" != 1 ] || devices+=(nvidia.com/gpu=all)
          # The media service mounts the files of a request with sshfs (ems-files).
          [ "$service" != ems ] || devices+=(/dev/fuse)
          [ ${#devices[@]} = 0 ] || lines+=("devices: [$(IFS=,; echo "${devices[*]}")]")
          # Of .env, the media service gets its EMS_ lines and TZ, none of the passwords. EMS_KEY and
          # EMS_PORT are compose.ems.yaml's, and EMS_MEMORY its memory limit.
          if [ "$service" = ems ]; then
            env=()
            for name in $(sed -n 's/^\(EMS_[A-Za-z0-9_]*\|TZ\)=.*/\1/p' .env | sort -u); do
              case $name in EMS_KEY | EMS_PORT | EMS_MEMORY) ;; *) env+=("$name: \${$name}") ;; esac
            done
            [ ${#env[@]} = 0 ] || lines+=("environment:" "${env[@]/#/  }")
          fi
          ;;
        nominatim)
          [ "$EIN_NOMINATIM" = 1 ] || continue
          lines+=("extends: { file: compose.nominatim.yaml, service: nominatim }")
          lines+=("volumes: [\"$(nominatim_dir):/var/lib/postgresql/16/main:z\"]")
          ;;
        core)
          ! built || lines+=("image: $(image_of core)" "build: { context: src/core, dockerfile: src/Containerfile }")
          # EiN on the compose network joins the database's too; on a network of its own it reaches
          # the database at its loopback port.
          [ -n "$ein_network" ] || lines+=("networks: [default, db]")
          env=()
          [ "$EIN_LLM" != 1 ] || env+=("CFG_LLM_CARD: $([ "$EIN_GPU" = 1 ] && echo card || echo cpu)")
          # The model's key, unless .env names a hosted model, whose key is its own CFG_LLM_KEY there.
          [ "$EIN_LLM" != 1 ] || [ -n "${CFG_LLM_URL:-}" ] || env+=("CFG_LLM_KEY: \${LLM_KEY}")
          if [ -n "$ein_network" ]; then
            if [ "$ein_network" = pasta ]; then
              lines+=("network_mode: \"pasta:$(IFS=,; echo "${forwards[*]}")\"")
            else
              lines+=("network_mode: \"slirp4netns:port_handler=slirp4netns,allow_host_loopback=true\"")
              # A proxy on this machine reaches EiN from 10.0.2.2, not from loopback.
              env+=("TRUSTED_PROXIES: \"10.0.2.2,\${TRUSTED_PROXIES:-}\"")
            fi
            env+=("POSTGRES_URL: postgres://ein:\${POSTGRES_PASSWORD}@db:$(loopback_port db)/ein")
            [ "$EIN_EMS" != 1 ] || [ -n "${CFG_EMS_URL:-}" ] || env+=("CFG_EMS_URL: http://ems:$(loopback_port ems)")
            [ "$EIN_LLM" != 1 ] || [ -n "${CFG_LLM_URL:-}" ] || env+=("CFG_LLM_URL: http://llm:$(loopback_port llm)")
          fi
          [ ${#hosts[@]} = 0 ] || lines+=("extra_hosts: [$(IFS=,; echo "${hosts[*]}")]")
          # The server of its own first, then the public one for what is outside its region.
          [ "$EIN_NOMINATIM" != 1 ] || [ -n "${CFG_NOMINATIM_URL:-}" ] ||
            env+=("CFG_NOMINATIM_URL: \"http://nominatim:$(if [ -n "$ein_network" ]; then loopback_port nominatim; else echo 8080; fi) https://nominatim.openstreetmap.org\"")
          if [ "$EIN_DEVICES" = 1 ] && [ -z "${CFG_DEVICES_MQTT_URL:-}" ]; then
            env+=("CFG_DEVICES_MQTT_URL: mqtt://$devices_host:\${MQTT_PORT:-1883}")
            env+=("CFG_DEVICES_MQTT_USER: ein" "CFG_DEVICES_MQTT_KEY: \${MQTT_EIN_PASSWORD}")
            # What a device added from the network signs in with.
            env+=("CFG_DEVICES_DEVICE_USER: device" "CFG_DEVICES_DEVICE_KEY: \${MQTT_DEVICE_PASSWORD}")
          fi
          if [ "$EIN_DEVICES" = 1 ] && [ -z "${CFG_DEVICES_STREAMS_URL:-}" ]; then
            env+=("CFG_DEVICES_STREAMS_URL: http://$devices_host:\${STREAMS_PORT:-1984}")
            env+=("CFG_DEVICES_STREAMS_KEY: \${STREAMS_PASSWORD}")
          fi
          [ -z "$files_address" ] || [ -n "${CFG_EMS_FILES_ADDRESS:-}" ] || env+=("CFG_EMS_FILES_ADDRESS: $files_address")
          [ -z "$page_address" ] || env+=("CFG_EMS_PAGE_ADDRESS: $page_address")
          if [ "${EIN_SUPERVISOR:-0}" = 1 ]; then
            env+=("CFG_SUPERVISOR_URL: http://supervisor:$(if [ -n "$ein_network" ]; then loopback_port supervisor; else echo 8199; fi)")
            env+=("CFG_SUPERVISOR_KEY: \${SUPERVISOR_KEY}")
          fi
          [ ${#env[@]} = 0 ] || lines+=("environment:" "${env[@]/#/  }")
          # In place of compose.yaml's, which has the same target and options.
          [ -z "${EIN_VOLATILE_DIR:-}" ] || lines+=("volumes: [\"\${EIN_VOLATILE_DIR}:/files-volatile:z\"]")
          [ -z "$files_published" ] ||
            lines+=("ports: [\"\${EIN_BIND:-0.0.0.0}:\${CFG_EMS_FILES_PORT:-2224}:\${CFG_EMS_FILES_PORT:-2224}\"]")
          ;;
        db) ! built || lines+=("image: $(image_of db)" "build: { context: src/db, dockerfile: Containerfile }") ;;
      esac
      # The media service's port and Nominatim's are on loopback for EiN on a network of its own, and
      # on EIN_EMS_BIND and EIN_NOMINATIM_BIND as well for a caller on another machine: 0.0.0.0 is
      # both, and a port cannot be bound on it and on 127.0.0.1 together. The media service's callers'
      # keys beside EMS_KEY are in ems.keys.
      bind=
      case $service in ems | nominatim) option=EIN_${service^^}_BIND; bind=${!option:-} ;; esac
      if [ -n "$bind" ]; then
        ports=()
        { [ -n "$ein_network" ] || [ "$bind" = 127.0.0.1 ]; } && [ "$bind" != 0.0.0.0 ] &&
          ports+=("\"127.0.0.1:$(loopback_port "$service"):${port_in[$service]}\"")
        [ "$bind" = 127.0.0.1 ] ||
          ports+=("\"\${EIN_${service^^}_BIND}:$(loopback_port "$service"):${port_in[$service]}\"")
        lines+=("ports: [$(IFS=,; echo "${ports[*]}")]")
      elif [ -n "$ein_network" ] && [ -n "${port_in[$service]:-}" ]; then
        lines+=("ports: [\"127.0.0.1:$(loopback_port "$service"):${port_in[$service]}\"]")
      fi
      [ "$service" != ems ] || [ "$EIN_EMS" != 1 ] || [ ! -f ems.keys ] || lines+=("volumes: [\"./ems.keys:/etc/ems.keys:ro\"]")
      [ "$engine" != podman ] || lines+=("restart: always")
      [ ${#lines[@]} != 0 ] || continue
      echo "  $service:"
      printf '    %s\n' "${lines[@]}"
      written=1
    done
    # Never an empty services: docker-compose 1.x takes such a file for its old version 1 format.
    [ "$written" = 1 ] || echo "  core: {}"
    if isolates_networks; then
      echo "networks:"
      echo "  default: { driver_opts: { isolate: \"true\" } }"
      echo "  db: { driver_opts: { isolate: \"true\" } }"
    fi
    # podman-compose from 1.1 puts the services in a pod unless told not to, and 1.0 never does.
    [ "$compose_tool" != podman-compose ] || podman_compose_1_0 || echo "x-podman: { in_pod: false }"
  } >compose.override.yaml
}

# A repository cloned the first time and moved to its newest commit after, so a run is an update.
# Its origin follows the source, so a new --source takes effect at the next pull. Core with
# --core-version is moved to that release's tag instead, and the next run takes it back to its
# branch.
fetch() {
  if [ -d "$2/.git" ]; then
    git -C "$2" remote set-url origin "$EIN_SOURCE/$1.git"
    git_source -C "$2" fetch --quiet --tags origin
    if [ "$1" = core ] && [ -n "$core_version" ]; then
      release_tag "$2"
      git -C "$2" merge-base --is-ancestor HEAD "v$core_version" ||
        fail "EiN here is newer than its release $core_version: an update goes forward, and going back is restoring the backup from before it (./setup.sh --restore)"
    else
      git -C "$2" symbolic-ref -q HEAD >/dev/null ||
        git -C "$2" checkout --quiet "$(git -C "$2" symbolic-ref --short refs/remotes/origin/HEAD | sed 's|^origin/||')"
      git -C "$2" merge --ff-only --quiet '@{upstream}'
    fi
  else
    git_source clone --quiet "$EIN_SOURCE/$1.git" "$2"
    [ "$1" != core ] || [ -z "$core_version" ] || release_tag "$2"
  fi
  [ "$1" != core ] || [ -z "$core_version" ] || git -C "$2" checkout --quiet --detach "v$core_version"
  echo "  $1 $(git -C "$2" log -1 --format='%h %cs')"
}

# Whether the clone of core in $1 has the tag of --core-version's release.
release_tag() {
  git -C "$1" rev-parse -q --verify "refs/tags/v$core_version^{commit}" >/dev/null ||
    fail "EiN has no release $core_version at $EIN_SOURCE/core: its releases are its tags v<x.y.z>"
}

# git with the source's token as a header, given in the environment of this call alone: it is not
# written into .git/config, nor shown on a command line.
git_source() {
  if [ -n "${EIN_SOURCE_KEY:-}" ]; then
    GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=http.extraHeader GIT_CONFIG_VALUE_0="Authorization: token $EIN_SOURCE_KEY" git "$@"
  else
    git "$@"
  fi
}

# Modules added to EIN_MODULES, each once. EiN installs them, and what they need, at its next start.
add_modules() {
  local name names
  read -ra names <<<"$(sed -n 's/^EIN_MODULES=//p' .env | tr -d '"')"
  for name in "$@"; do
    [[ $name =~ ^[a-z][a-z0-9-]*$ ]] || fail "--module takes a module's name, such as archive: $name"
    [[ " ${names[*]} " == *" $name "* ]] || names+=("$name")
  done
  set_env EIN_MODULES "\"${names[*]}\""
}

# Every image, or the one service's when one is named: EiN's, the database's, the media service's,
# the devices sidecar's and the supervisor's pulled, or the first four built from their sources
# (built), where there is no supervisor. The model's is neither: compose up pulls it.
build() {
  local service services=()
  for service in core db ems devices supervisor; do
    [ $# = 0 ] || [[ " $* " == *" $service "* ]] || continue
    [ "$service" != ems ] || [ "$EIN_EMS" = 1 ] || continue
    [ "$service" != devices ] || [ "$EIN_DEVICES" = 1 ] || continue
    [ "$service" != supervisor ] || [ "${EIN_SUPERVISOR:-0}" = 1 ] || continue
    services+=("$service")
  done
  [ ${#services[@]} != 0 ] || return 0
  # Under podman a pull's and a build's scratch files go next to its storage: /tmp is often too
  # small for the media service's layers. Docker keeps them in its own storage already, and so does
  # podman for its remote client, in the supervisor's image.
  if [ "$engine" = podman ] && [ -z "${EIN_SUPERVISOR_JOB:-}" ]; then
    TMPDIR="$(podman info --format '{{.Store.GraphRoot}}')/tmp"
    mkdir -p "$TMPDIR"
    export TMPDIR
  fi
  # A restore keeps the database at the release the backup pins: its dump loads only into the
  # TimescaleDB version it was made with (restore_db), and the next run updates it.
  if ! built; then
    for service in "${services[@]}"; do
      if [ "$service" = db ] && restoring && [ -n "$(pinned db)" ]; then pull_pinned db; else pin_newest "$service"; fi
    done
    return
  fi
  local cached=()
  for service in "${services[@]}"; do
    case $service in
      # What core's system-info says it runs, as a tree without its .git says it: the commit and its date.
      core) git -C src/core log -1 --format='{"commit":"%h","date":"%cI"}' >src/core/src/build.json ;;
      # What the media service's health reports as its build, as its own Makefile writes it.
      ems) echo "$(git -C src/ems describe --always --dirty) $(git -C src/ems log -1 --format=%cI)" >src/ems/ems/BUILD ;;
    esac
    [ "$service" = db ] || cached+=("$service")
  done
  [ ${#cached[@]} = 0 ] || build_images "${cached[@]}"
  # The database's PostgreSQL and extensions come at the newest release their apt repositories have,
  # which a cached layer would keep from the build that made it.
  [ ${#cached[@]} = ${#services[@]} ] || build_images --no-cache db
}

# The services' images built, tried twice: a download a build needs, such as the guide's archive
# from GitHub, fails now and then. A build that fails twice stops the update, and the containers
# keep running on the images they have.
build_images() {
  local try
  for try in 1 2; do
    if [ "$compose_tool" = podman-compose ]; then podman_compose_build "$@" && return; else compose build "$@" && return; fi
    [ "$try" = 2 ] || echo "The build failed; it is tried once more"
  done
  fail "the images did not build, so EiN runs on as it was; the build's output is above"
}

# podman-compose 1.0 goes on past a build that fails and exits 0, the old image keeping the name.
# So the name is taken off the old image first: a build that leaves no image under it failed, and
# the old image gets its name back.
podman_compose_build() {
  local arg service image failed=0
  local -A old=()
  for arg in "$@"; do
    [[ $arg == -* ]] && continue
    image=$(image_of "$arg")
    old[$arg]=$(podman image inspect --format '{{.Id}}' "$image" 2>/dev/null || true)
    [ -z "${old[$arg]}" ] || podman untag "${old[$arg]}" "$image"
  done
  compose build "$@" || failed=1
  for service in "${!old[@]}"; do
    image=$(image_of "$service")
    podman image exists "$image" && continue
    failed=1
    [ -z "${old[$service]}" ] || podman tag "${old[$service]}" "$image"
  done
  [ "$failed" = 0 ]
}

# The ids of the images build tags or pull, each release's among them.
built_images() {
  local repo name
  for repo in core db ems devices supervisor; do
    for name in "localhost/ein-$repo" "ghcr.io/einhq/$repo"; do
      "$engine" images -q --no-trunc "$name" 2>/dev/null || true
    done
  done
}

# The images named that lost their name to a new build, removed, and the space that freed said: each
# update would otherwise leave its old images behind, the media service's about 30 GB. One still
# named, or that a container uses, is kept.
remove_replaced() {
  local id store before after removed=0
  store=$(if [ "$engine" = podman ]; then podman info --format '{{.Store.GraphRoot}}'; else docker info --format '{{.DockerRootDir}}'; fi) || true
  before=$(free_bytes "$store")
  for id in "$@"; do
    [ "$("$engine" image inspect --format '{{len .RepoTags}}' "$id" 2>/dev/null)" = 0 ] || continue
    if "$engine" rmi "$id" >/dev/null 2>&1; then removed=$((removed + 1)); fi
  done
  [ "$removed" -gt 0 ] || return 0
  after=$(free_bytes "$store")
  if [ -n "$before" ] && [ -n "$after" ] && [ "$after" -gt "$before" ]; then
    echo "Removed the images this update replaced, which freed $(numfmt --to=iec --suffix=B $((after - before)))"
  else
    echo "Removed the images this update replaced"
  fi
}

# The bytes free on the file system of a folder, or nothing where df cannot see it (Docker Desktop's
# storage is inside its virtual machine).
free_bytes() { df -B1 --output=avail "$1" 2>/dev/null | tail -1 || true; }

# The address EiN's ports are reached at from this machine: the one EIN_BIND names, or the loopback
# when they listen on every address.
ein_address() {
  case ${EIN_BIND:-0.0.0.0} in
    0.0.0.0 | ::) echo 127.0.0.1 ;;
    *:*) echo "[$EIN_BIND]" ;;
    *) echo "$EIN_BIND" ;;
  esac
}

# EiN answers once its database is up and its boot is through; false, saying why, when it does not.
wait_for_ein() {
  local url="http://$(ein_address):$EIN_HTTP_PORT/" id line last= down=0
  echo "Waiting for EiN to answer at $url; its first start takes a minute or more"
  for i in $(seq 300); do
    if curl -fs -o /dev/null --max-time 5 "$url"; then
      echo
      echo "EiN is up at http://$(hostname):$EIN_HTTP_PORT/"
      if grep -qxF "$CHOSEN_PASSWORD" .env; then
        sed -i "/^$CHOSEN_PASSWORD\$/,/^INITIAL_ADMIN_PASSWORD=/d" .env
        echo "Sign in as admin with the password you chose."
      elif [ -n "${INITIAL_ADMIN_PASSWORD:-}" ]; then
        echo "Sign in as admin with the password $INITIAL_ADMIN_PASSWORD and change it, then delete the line INITIAL_ADMIN_PASSWORD from $here/.env."
      fi
      return
    fi
    # A container that stopped, or that its engine restarts again and again, does not come up by
    # waiting longer.
    id=$("$engine" ps -aq --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=core | head -1)
    if [ -z "$id" ] || [ "$("$engine" inspect --format '{{.State.Running}}' "$id")" != true ]; then
      down=$((down + 1))
    else
      down=0
    fi
    if [ "$down" -ge 3 ] || { [ -n "$id" ] && [ "$("$engine" inspect --format '{{.RestartCount}}' "$id")" -ge 3 ]; }; then
      [ -z "$id" ] || "$engine" logs --tail 30 "$id" >&2 || true
      echo "setup.sh: EiN stopped before it answered; its log is above: $engine compose logs core" >&2
      return 1
    fi
    # Every 10 seconds, what EiN last logged, when it is new.
    if [ -n "$id" ] && [ $((i % 5)) = 0 ]; then
      line=$("$engine" logs --tail 1 "$id" 2>&1 | tail -1 | cut -c1-150)
      [ -z "$line" ] || [ "$line" = "$last" ] || echo "  $line"
      last=$line
    fi
    sleep 2
  done
  echo "setup.sh: EiN did not answer at $url in 10 minutes: $engine compose logs core" >&2
  return 1
}

# Has podman-restart.service wait at boot for a way out of the machine, a minute at most, before it
# starts the containers. Rootless podman's bridge networks share one pasta, which takes the
# machine's address as it is when the first container on them starts, and keeps to that: started
# before there is one, host.containers.internal leads nowhere, so the media service reads no file of
# EiN's, and a port bound to the machine's address cannot be opened. Systemd cannot order a user's
# unit after the system's network-online.target, and that may wait for nothing.
# A container that does not start makes podman exit with 125, which must not fail the unit: systemd
# would end what watches every other container with it, and under rootless podman their ports.
# ein-boot.service then sees to what is left. When the minute ran out, it waits for the network, and
# ends that pasta, which podman starts again without stopping a container. A container with a pasta of
# its own, as EiN has (pick_ein_network), it restarts when that has no default route: pasta then took
# another bridge's address, such as docker0's, and answers on this machine's loopback alone. One that
# found no address at all makes up a network with a default route, and is reached like any other.
# It tries the containers that did not start again for some ten minutes: a graphics card's CDI spec,
# a disk or a port may be late too. Only those, so one stopped by hand meanwhile stays down. What it
# starts runs in scopes of its own, since the rest of a service ends with it, and logs as ein-boot
# from there.
# ein-restart.service then goes on for as long as the machine runs, with ein-restart.sh beside it. When a
# container dies, podman makes its network again and tries once: under rootless podman the pasta it had
# may still hold its port, which fails that, and podman leaves the container down. It does not try at all
# when a container that one depends on is down. The script finds what podman left so by its events.
# Sets restart, boot, crash and script, the caller's, to the text of the four. Takes what systemctl needs
# to reach the units: --user, or nothing for root's.
boot_unit_texts() {
  local scope=("$@")
  restart="# Written by EiN's setup.sh: the containers start once the machine has its network address, and
# one that does not start leaves the others' ports alone.
[Unit]
Wants=ein-boot.service

[Service]
ExecStartPre=/bin/sh -c 'rm -f %t/ein-no-network; for i in \$\$(seq 60); do ip -4 route show default | grep -q . && exit 0; sleep 1; done; touch %t/ein-no-network; echo \"no network address after a minute, starting without one\" >&2'
SuccessExitStatus=125"
  boot="# Written by EiN's setup.sh: sees to the containers that podman-restart.service left without the
# machine's network address, or could not start.
[Unit]
Description=Give the containers a network address that came late, and start those that did not start
After=podman-restart.service

[Service]
SyslogIdentifier=ein-boot
ExecStart=/bin/sh -c 'if [ -e %t/ein-no-network ]; then \\
  until ip -4 route show default | grep -q .; do sleep 2; done; \\
  echo \"the network address is there, giving it to the containers\"; \\
  shared=%t/containers/networks/rootless-netns/rootless-netns-conn.pid; \\
  [ -e \$\$shared ] && pkill -F \$\$shared pasta && while pgrep -F \$\$shared pasta >/dev/null 2>&1; do sleep 0.1; done && \\
    systemd-run ${scope[*]} --scope --quiet podman unshare --rootless-netns true; \\
  late=; \\
  for name in \$\$(podman ps --format \"{{.Names}}\" --filter restart-policy=always); do \\
    case \$\$(podman inspect --format \"{{.HostConfig.NetworkMode}}\" \$\$name) in pasta*) ;; *) continue ;; esac; \\
    podman unshare nsenter -n -t \$\$(podman inspect --format \"{{.State.Pid}}\" \$\$name) ip -4 route show default | grep -q . || late=\"\$\$late \$\$name\"; \\
  done; \\
  [ -z \"\$\$late\" ] || { echo \"restarting what started on another network than the machine:\$\$late\"; \\
    systemd-run ${scope[*]} --scope --quiet podman restart \$\$late; }; \\
  rm -f %t/ein-no-network; \\
fi; \\
down=\$\$(podman ps -aq --filter restart-policy=always --filter status=created --filter status=exited | sed \"s/^/--filter id=/\"); \\
[ -n \"\$\$down\" ] || exit 0; \\
for wait in 5 10 20 40 80 160 300 0; do \\
  systemd-run ${scope[*]} --scope --quiet podman start --all \$\$down && echo \"every container has started\" && exit 0; \\
  sleep \$\$wait; \\
done; \\
echo \"gave up on the containers that do not start; podman ps -a shows them\" >&2; exit 1'"
  crash="# Written by EiN's setup.sh: starts a container that died and that podman could not restart.
[Unit]
Description=Start the containers that podman could not restart after they died
After=podman-restart.service

[Service]
SyslogIdentifier=ein-restart
Restart=always
RestartSec=15
ExecStart=/usr/bin/env bash \"%E/systemd/$([ $# != 0 ] && echo user || echo system)/ein-restart.sh\" ${scope[*]}

[Install]
WantedBy=podman-restart.service"
  script=$(cat <<'EOF'
# Written by EiN's setup.sh, for ein-restart.service: starts a container that died and that podman could
# not restart. Takes what systemd-run needs to reach the user's systemd: --user, or nothing for root.
#
# Podman's last event of such a container, in the ten minutes it is tried for, is a restart without a
# start after it, or its death, when podman did not try. One stopped by hand has a cleanup after its
# death, which may take a moment, so a death counts at the second look. Stopped by hand when it was down
# already it has no new event, but podman 4.8 and later say so. While setup.sh runs in the
# installation's folder, which it locks, the container is left to it, and the ten minutes begin after.
# A container that depends on another waits until that one runs: stopped by hand, it is not started.
declare -A last until
while sleep 15; do
  for id in $(podman ps -aq --filter restart-policy=always --filter status=created --filter status=exited); do
    before=${last[$id]:-}
    last[$id]=$(podman events --stream=false --since 10m --filter "container=$id" --filter event=restart \
      --filter event=start --filter event=died --filter event=cleanup --format '{{.Status}}' | tail -n 1)
    case ${last[$id]} in
      restart) ;;
      died) [ "$before" = died ] || continue ;;
      '') [ "$SECONDS" -lt "${until[$id]:-0}" ] || continue ;;
      *) unset "until[$id]"; continue ;;
    esac
    # A restart by hand that failed ends in a death too, and podman says stopped by hand of it.
    [ "${last[$id]}" = died ] || [ "$(podman inspect --format '{{.State.StoppedByUser}}' "$id" 2>/dev/null)" != true ] || continue
    folder=$(podman inspect --format '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$id") || continue
    if [ -d "$folder" ] && ! flock -n "$folder" true; then
      until[$id]=$((SECONDS + 600))
      continue
    fi
    needs=$(podman inspect --format '{{range .Dependencies}}{{.}} {{end}}' "$id") || continue
    for needed in $needs; do
      [ "$(podman inspect --format '{{.State.Running}}' "$needed")" = true ] || continue 2
    done
    echo "starting what podman could not restart: $(podman inspect --format '{{.Name}}' "$id")"
    # In a scope of its own, since the container's port forwarding would end with this service, and
    # under the lock, which -o keeps from the container's monitor.
    start=(systemd-run "$@" --scope --quiet podman start "$id")
    if [ -d "$folder" ]; then flock -n -o "$folder" "${start[@]}"; else "${start[@]}"; fi
  done
done
EOF
)
}

# Which text of the four this setup.sh writes, whoever's units they are.
boot_units_version() {
  local restart boot crash script
  boot_unit_texts --user
  printf '%s\n' "$restart" "$boot" "$crash" "$script" | sha256sum | cut -c1-16
}

# Writes the four where they are missing or another setup.sh's, has ein-restart.service run from now
# on and at boot, and keeps in .boot-units, in this folder, which text they have: the supervisor's runs, in a
# container, see nothing else of them.
boot_units() {
  local units=${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user restart boot crash script
  [ $# != 0 ] || units=/etc/systemd/system
  boot_unit_texts "$@"
  if [ "$(cat "$units/podman-restart.service.d/ein.conf" 2>/dev/null)" != "$restart" ] ||
    [ "$(cat "$units/ein-boot.service" 2>/dev/null)" != "$boot" ] ||
    [ "$(cat "$units/ein-restart.service" 2>/dev/null)" != "$crash" ] ||
    [ "$(cat "$units/ein-restart.sh" 2>/dev/null)" != "$script" ]; then
    if ! { mkdir -p "$units/podman-restart.service.d" 2>/dev/null &&
      echo "$boot" 2>/dev/null >"$units/ein-boot.service" &&
      echo "$crash" 2>/dev/null >"$units/ein-restart.service" &&
      echo "$script" 2>/dev/null >"$units/ein-restart.sh" &&
      echo "$restart" 2>/dev/null >"$units/podman-restart.service.d/ein.conf"; }; then
      echo "podman-restart.service does not wait at boot for the machine's network address, nor is a container that does not start, or that podman cannot restart after a crash, tried again: $units could not be written" >&2
      return 0
    fi
    systemctl "$@" daemon-reload 2>/dev/null || true
    systemctl "$@" stop ein-restart.service 2>/dev/null || true
    echo "podman-restart.service waits at boot for the machine's network address, and ein-boot.service retries a container that does not start"
    echo "ein-restart.service starts a container that podman could not restart after a crash"
  fi
  if ! systemctl "$@" enable --now ein-restart.service >/dev/null 2>&1; then
    echo "ein-restart.service does not run, and EiN may stay down after a crash: systemctl${*:+ $*} status ein-restart.service says why" >&2
    echo old >.boot-units
    return 0
  fi
  boot_units_version >.boot-units
}

# In a run the supervisor started, which cannot write them: whether the last run on this machine
# itself wrote the units as this setup.sh has them. Where it did not, .boot-units says old until one
# does, and the supervisor's status tells EiN.
check_boot_units() {
  [ "$engine" = podman ] && [ "$(cat .boot-units 2>/dev/null)" != "$(boot_units_version)" ] || return 0
  echo old >.boot-units
  echo "The files that start EiN at boot and after a crash may be missing or old: run $here/setup.sh once on the machine itself"
}

# Whether EiN starts again when the machine does, made so where this user may, and what it takes
# where not. Docker's daemon starts EiN when it starts itself. Under podman, podman-restart.service
# does; rootless, it is a user unit, which runs at boot only for a user who lingers.
after_reboot() {
  local todo=() scope=(--user) user
  user=$(id -un)
  if [ "$engine" = docker ]; then
    systemctl is-enabled --quiet docker.service 2>/dev/null || systemctl --user is-enabled --quiet docker.service 2>/dev/null ||
      todo+=("sudo systemctl enable docker")
  else
    [ "$(id -u)" != 0 ] || scope=()
    # Without systemd there are no units to write.
    [ -d /run/systemd/system ] || boot_units_version >.boot-units
    if ! systemctl "${scope[@]}" is-enabled --quiet podman-restart.service 2>/dev/null; then
      if systemctl "${scope[@]}" enable podman-restart.service >/dev/null 2>&1; then
        echo "Enabled podman-restart.service, which starts EiN's containers at boot"
      else
        todo+=("systemctl ${scope[*]} enable podman-restart.service")
      fi
    fi
    if [ "$(id -u)" != 0 ] && [ "$(loginctl show-user "$user" -p Linger --value 2>/dev/null)" != yes ]; then
      if loginctl --no-ask-password enable-linger 2>/dev/null; then
        echo "Enabled lingering for $user, so podman-restart.service runs at boot without a login"
      else
        todo+=("sudo loginctl enable-linger $user")
      fi
    fi
    [ ! -d /run/systemd/system ] || ! systemctl "${scope[@]}" is-enabled --quiet podman-restart.service 2>/dev/null || boot_units "${scope[@]}"
  fi
  if [ ${#todo[@]} = 0 ]; then
    echo "EiN starts again when the machine does."
  else
    echo "EiN does not start again when the machine does until this has run:"
    printf '  %s\n' "${todo[@]}"
    echo "Until then, start it after a reboot with: cd $here && $engine compose up -d"
  fi
}

# The folders of the data folder a backup can hold: the originals, the renditions, the originals of an
# older installation that files links to, and the modules, whose folder is the list of what is
# installed. The renditions are in one only when asked for, or when the EiN here does not make lost
# ones again (renditions_needed). The database's folder is in it as a dump; the model is downloaded again, Nominatim's map
# imported again, and the rest made again. In files, albums is the Album folders module's, second
# names for the originals that it makes again, and in modules what an install left half done.
BACKED_UP=(files files-volatile old modules)
backed_up_rsync() { rsync -a --numeric-ids --exclude=/albums --exclude='/.staging-*' --exclude='/.replaced-*' "$@"; }

# Why the EiN here could not make the renditions again after a restore, and nothing when it could:
# it needs a media service to make them, a core whose service volatile-check finds those whose bytes
# are gone, modules that make them again, each by a file of its own, and nothing else in their folder.
# Takes the containers of the core and of the database.
renditions_needed() {
  local core=$1 db=$2 module strays
  # The media service makes them, here or on another machine.
  [ "${EIN_EMS:-0}" = 1 ] || [ -n "${CFG_EMS_URL:-}" ] || { echo "there is no media service here to make them"; return; }
  [ -n "$core" ] || { echo "EiN is not running, so whether it could is not known"; return; }
  "$engine" exec "$core" test -d /app/src/builtin/core/services/volatile-check >/dev/null 2>&1 || { echo "this release of EiN does not make lost ones again"; return; }
  for module in media/lib/restored-version.ts archive/bin/face-crops-scan documents/pipelines/document-searchable-lost.yaml; do
    [ ! -d "$EIN_DATA/modules/${module%%/*}" ] || [ -f "$EIN_DATA/modules/$module" ] || { echo "this release of the module ${module%%/*} does not make lost ones again"; return; }
  done
  strays=$(stray_renditions "$db") || { echo "what else is in their folder could not be asked of the database"; return; }
  [ "$strays" = 0 ] || {
    echo -n "their folder has files that nothing makes again, $strays copied or moved away from the file they were made from"
    ! "$engine" exec "$core" test -f /app/src/managers/exec/commands/vfs/tier-repair.ts >/dev/null 2>&1 || echo -n "; tier-repair --apply in EiN's terminal puts them with your originals"
    echo
  }
}

# How many files made from another are not below it, as a rendition is: one a user moved, or a copy
# from before copies were put with the originals. A file's tier says where it is, and without one it
# is with the renditions, or may be, as a copied version's bytes.
stray_renditions() {
  db_query "$1" ein "SELECT count(*) FROM root_nodes n JOIN root_nodes_attr a ON a.node_id = n.id
    WHERE n.type = 'file' AND n.tier IS NULL AND a.attributes ? 'sourceId' AND NOT EXISTS (
      WITH RECURSIVE above(id, depth) AS (
        SELECT parent_id, 1 FROM root_nodes_lnk WHERE child_id = n.id
        UNION SELECT l.parent_id, depth + 1 FROM above JOIN root_nodes_lnk l ON l.child_id = above.id
          WHERE depth < 16 AND above.id <> a.attributes->>'sourceId'
      ) SELECT 1 FROM above WHERE id = a.attributes->>'sourceId')"
}

# The folders named of those a backup holds copied from one folder to another, a folder of each name
# in both (folder_in), with rsync's options given; a file the same in the folder of that name in the
# third, an earlier backup, is a hard link to it there. A file that went while it was copied is left
# out, and said: rsync's 24.
copy_backed_up() {
  local source=$1 target=$2 base=$3 names=$4 name from to status link
  shift 4
  for name in $names; do
    from=$(folder_in "$source" "$name")
    to=$(folder_in "$target" "$name")
    [ -d "$from" ] || continue
    mkdir -p "$to"
    link=()
    [ -z "$base" ] || [ ! -d "$base/$name" ] || link=(--link-dest="$base/$name")
    status=0
    backed_up_rsync "$@" "${link[@]}" "$from/" "$to/" || status=$?
    [ "$status" = 0 ] || [ "$status" = 24 ] || fail "$from could not be copied to $to: rsync's output above says why"
  done
}

# EiN into a folder of its own in DIR, named by the time it began, with DIR/latest pointing at it:
#
#   ein.dump    the database, pg_dump's custom format, with the content EiN keeps in it
#   env         .env, with the passwords nothing else keeps, and ems.keys beside it when there is one
#   about       when, the moment its files and database are of (asof), from where, the TimescaleDB
#               version the dump loads into, and without=files when the files were left out
#   files …     the data folder's folders in BACKED_UP; the renditions, wherever they are, only when a
#               third argument asks for them or the EiN here would not make them again
#
# A file the backup before it holds unchanged is a hard link to it there, so each backup takes the
# room of what changed, while each is whole by itself; --keep N removes all but the newest N. A
# backup is in .<time>.partial until it is complete.
#
# The database and the files are of one moment. The files are copied while EiN runs; then EiN is
# held still, paused, while what changed is copied again and the dump begins, and goes on as soon as
# the dump holds its snapshot. The pause is as long as rsync takes to look through the files once
# more: seconds for a household's, minutes for a million on a spinning disk under load. It is not stopped and started again: EiN changes its tables as it
# starts, which waits for a dump in progress. Where the engine cannot pause it, EiN is stopped for
# the whole dump. EiN writes its files in place and removes those it deleted, so the files are no
# use with a database from another moment.
#
# With a fourth argument, the backup is without the files: the dump, .env and the modules, which may all
# be on another disk than the originals. EiN runs on meanwhile, since the dump has a snapshot of its
# own. The files are then of another moment than the dump, once it is restored onto them, which EiN's
# restore-check looks through. Such backups are in a folder of their own: a whole one after them would
# find no files to link to, and --keep would count them as whole.
backup() {
  local dir=$1 keep=$2 with_renditions=$3 without_files=$4 stamp partial base db status=0 dump timescale asof needed names="${BACKED_UP[*]}"
  [ -f .env ] || fail "there is no installation here to back up: $here has no .env"
  command -v rsync >/dev/null || fail "--backup copies the files with rsync, which is not installed here"
  pick_engine
  set -a && . ./.env && set +a
  # The backup is often beside them, and would be on the system's disk while theirs is not mounted.
  [ -z "$without_files" ] || stored_files_in "$EIN_DATA" || fail "there are no files in $EIN_DATA/files: is its disk mounted?"
  mkdir -p "$dir"
  dir=$(cd "$dir" && pwd)
  [[ $dir/ != "$EIN_DATA"/* ]] || fail "the backup goes outside the data folder, $EIN_DATA: $dir is in it"
  [[ $dir/ != "$(volatile_dir)"/* ]] || fail "the backup goes outside the renditions' folder, $(volatile_dir): $dir is in it"
  db=$("$engine" ps -q --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=db | head -1)
  [ -n "$db" ] || fail "the database is not running, and a backup dumps it: start EiN first, $engine compose up -d"
  timescale=$(db_query "$db" ein "SELECT extversion FROM pg_extension WHERE extname = 'timescaledb'")
  base=$(newest_backup "$dir" || true)
  if [ -n "$base" ]; then
    if [ -n "$without_files" ]; then
      ! holds_files "$base" || fail "the backups in $dir have the files: give those --without-files a folder of their own"
    else
      holds_files "$base" || fail "the backups in $dir are without the files: give whole ones a folder of their own"
    fi
  fi
  # A run cut short leaves its folder, which is no backup.
  rm -rf "$dir"/.*.partial
  umask 077
  stamp=$(date +%Y-%m-%d-%H%M%S)
  partial=$dir/.$stamp.partial
  mkdir -m 700 "$partial"
  if [ -n "$without_files" ]; then
    if [ "$(stat -c %d "$(volatile_dir)" 2>/dev/null)" != "$(stat -c %d "$EIN_DATA/files")" ]; then
      needed=$(renditions_needed "$(service_container core)" "$db")
      [ -z "$needed" ] || echo "WARNING: the renditions are not in this backup, and would not all be made again if their disk is lost: $needed" >&2
    fi
    step "Dumping the database, while EiN runs"
    asof=$(date -Iseconds)
    dump_db "$db" "$partial/ein.dump" || fail "the database's dump failed, and $partial is no backup: the output above says why"
    copy_backed_up "$EIN_DATA" "$partial" "$base" modules
    # Again, for a module installed or updated while it was copied.
    copy_backed_up "$EIN_DATA" "$partial" "$base" modules --delete
  else
    held_core=$("$engine" ps -q --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=core | head -1)
    if [ -n "$with_renditions" ]; then
      [ -d "$(volatile_dir)" ] || fail "there are no renditions to take along: $(volatile_dir) is not there; is its disk mounted?"
    else
      needed=$(renditions_needed "$held_core" "$db")
      if [ -z "$needed" ]; then
        names=${names/files-volatile /}
        echo "The renditions are left out: EiN makes them again after a restore (--with-renditions takes them along)"
      else
        if [ -d "$(volatile_dir)" ]; then echo "The renditions are taken along: $needed"
        else echo "WARNING: the renditions are not in this backup, and could not be made again after a restore: $(volatile_dir) is not there, and $needed" >&2; fi
      fi
    fi

    step "Copying the files, while EiN runs"
    copy_backed_up "$EIN_DATA" "$partial" "$base" "$names"
    held=
    # Another, or one at all, by now: the first copy may take hours.
    held_core=$("$engine" ps -q --filter "label=com.docker.compose.project=$project" --filter label=com.docker.compose.service=core | head -1)
    trap release_core EXIT
    if [ -n "$held_core" ]; then
      held_since=$SECONDS
      if "$engine" pause "$held_core" >/dev/null 2>&1; then
        held=paused
        step "EiN is paused while what changed is copied and the database's dump begins"
      else
        step "EiN is stopped while what changed is copied and the database is dumped: $engine cannot pause it"
        "$engine" stop -t 60 "$held_core" >/dev/null
        held=stopped
      fi
    fi
    asof=$(date -Iseconds)
    # old, which EiN only reads, is not looked through again.
    copy_backed_up "$EIN_DATA" "$partial" "$base" "${names/old /}" --delete
    dump_db "$db" "$partial/ein.dump" &
    dump=$!
    if [ "$held" = paused ]; then
      dump_begun "$db" "$dump"
      release_core
      echo "EiN goes on after $((SECONDS - held_since)) seconds; the dump goes on beside it"
    fi
    wait "$dump" || status=$?
    [ "$status" = 0 ] || fail "the database's dump failed, and $partial is no backup: the output above says why"
    [ "$held" != stopped ] || echo "EiN starts again after $((SECONDS - held_since)) seconds"
    release_core
    trap - EXIT
  fi

  install -m 600 .env "$partial/env"
  [ ! -f ems.keys ] || install -m 600 ems.keys "$partial/ems.keys"
  {
    echo "date=$(date -Iseconds)"
    echo "asof=$asof"
    echo "host=$(machine_name)"
    echo "deploy=$here"
    echo "data=$EIN_DATA"
    echo "core=${EIN_CORE_VERSION:-$(git -C src/core log -1 --format=%h 2>/dev/null || true)}"
    echo "db=${EIN_DB_VERSION:-$(git -C src/db log -1 --format=%h 2>/dev/null || true)}"
    echo "timescaledb=$timescale"
    [ -z "$without_files" ] || echo "without=files"
  } >"$partial/about"
  mv "$partial" "$dir/$stamp"
  ln -sfn "$stamp" "$dir/latest"
  echo "Backed up to $dir/$stamp, with a dump of $(numfmt --to=iec --suffix=B "$(stat -c %s "$dir/$stamp/ein.dump")")"
  [ -z "$keep" ] || prune_backups "$dir" "$keep"
}

# The database dumped into a file. A lock EiN holds while it is paused would keep the dump waiting for
# good. TimescaleDB's own catalog has the circular foreign keys pg_dump warns of, which its restore
# steps take care of (restore_db).
dump_db() {
  "$engine" exec "$1" pg_dump -U ein -d ein -Fc --lock-wait-timeout=60s >"$2" \
    2> >(grep -v -e 'circular foreign-key constraints' -e '^pg_dump: \(detail: continuous_agg\|hint: \)' >&2)
}

# Whether a backup has the originals, which one made --without-files says it has not.
holds_files() { ! grep -qx 'without=files' "$1/about"; }

# EiN going on after a backup held it: unpaused, or started and answering again.
release_core() {
  case ${held:-} in
    paused) "$engine" unpause "$held_core" >/dev/null || echo "EiN could not be unpaused: $engine unpause $held_core" >&2 ;;
    stopped) "$engine" start "$held_core" >/dev/null && wait_for_ein >/dev/null || echo "EiN did not start again: $engine compose up -d" >&2 ;;
  esac
  held=
}

# Waits until pg_dump, the process given, holds its snapshot and its locks, which it takes before it
# copies the first table, or has ended.
dump_begun() {
  while kill -0 "$2" 2>/dev/null; do
    [ "$(db_query "$1" postgres "SELECT count(*) FROM pg_stat_activity WHERE application_name = 'pg_dump' AND query LIKE 'COPY %'")" = 0 ] || return 0
    sleep 1
  done
}

# A query's rows, unaligned, in the database's container as its superuser.
db_query() { "$engine" exec "$1" psql -X -At -v ON_ERROR_STOP=1 -U ein -d "$2" -c "$3"; }

# The newest complete backup in a folder, or the folder itself when it is one; false when there is none.
newest_backup() {
  local backup
  if [ -f "$1/ein.dump" ]; then backup=$1; else backup=$(readlink -f "$1/latest" 2>/dev/null) || return 1; fi
  [ -f "$backup/ein.dump" ] && [ -f "$backup/env" ] && [ -f "$backup/about" ] || return 1
  echo "$backup"
}

# All but the newest of the backups in a folder removed. Their files are read-only where EiN made
# them so, which removing them needs no more than their folders' write bits for: a file's own bits
# are those of every backup that links it.
prune_backups() {
  local backup
  for backup in $(find "$1" -mindepth 1 -maxdepth 1 -type d -name '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]-[0-9]*' | sort -r | tail -n +$(($2 + 1))); do
    find "$backup" -type d ! -perm -u+w -exec chmod u+w {} +
    rm -rf "$backup"
    echo "Removed the backup $(basename "$backup")"
  done
}

# A backup put back: its .env here, with this machine's own settings, and its files in the data
# folder, replacing what an installation here holds. Then setup.sh runs as an update would, and loads
# the dump into the database before EiN starts on it (restore_db); a run cut short is finished by the
# next. On a new machine, --data, --db-dir and --volatile-dir name the folders, as at an install; an
# installation here keeps its own, and its engine. The backup's database password does not matter: the
# database gets the one of .env.
#
# A backup without the files leaves those in the data folder as they are, and is refused where there
# are none: the database alone would show every picture and open none.
restore() {
  local backup data db_dir=$2 volatile=$3 name id kept=()
  backup=$(newest_backup "$1") || fail "$1 holds no backup made by setup.sh --backup: no ein.dump, env and about in it or in its latest"
  command -v rsync >/dev/null || fail "--restore copies the files with rsync, which is not installed here"
  pick_engine
  if [ -f .env ]; then
    [ -z "$data_dir$db_dir$volatile" ] ||
      fail "--data, --db-dir and --volatile-dir are for a new machine: the installation here keeps its folders, $(sed -n 's/^EIN_DATA=//p' .env)"
    needs_files "$backup" "$(sed -n 's/^EIN_DATA=//p' .env | tail -1)"
    for name in EIN_DATA EIN_DB_DIR EIN_VOLATILE_DIR EIN_NOMINATIM_DIR EIN_ENGINE EIN_HOSTNAME EIN_USER EIN_GPU; do
      ! grep -q "^$name=" .env || kept+=("$(grep -m1 "^$name=" .env)")
    done
    # Removed, so that neither a boot nor ein-restart.service starts EiN on what a restore cut short left.
    id=$(service_container core)
    [ -z "$id" ] || { echo "Stopping EiN"; "$engine" stop -t 60 "$id" >/dev/null; "$engine" rm "$id" >/dev/null; }
  else
    data=${data_dir:-$here/data}
    needs_files "$backup" "$data"
    mkdir -p "$data"
    data=$(cd "$data" && pwd)
    db_dir=${db_dir:-$data/db}
    no_earlier_db "$db_dir"
    if [ -n "$volatile" ]; then
      own_volatile_dir "$volatile" "$data" "$db_dir"
      [ -z "$(names_in "$volatile")" ] || fail "$volatile is not empty: --volatile-dir takes an empty folder for the backup's renditions"
      [ "$volatile" != "$data/files-volatile" ] || volatile=
    fi
    kept=("EIN_DATA=$data" "EIN_DB_DIR=$db_dir" "EIN_VOLATILE_DIR=$volatile" "EIN_ENGINE=$engine" "EIN_GPU=$(gpu_here && echo 1 || echo 0)")
  fi
  step "Putting back the backup of $(sed -n 's/^date=//p' "$backup/about") from $(sed -n 's/^host=//p' "$backup/about")"
  install -m 600 "$backup/env" .env
  # This machine's own: the user EiN runs as and its name are chosen again where they are new, and
  # the supervisor's socket and user by supervise.
  for name in EIN_DATA EIN_DB_DIR EIN_VOLATILE_DIR EIN_NOMINATIM_DIR EIN_ENGINE EIN_HOSTNAME EIN_USER EIN_GPU EIN_SOCKET EIN_SOCKET_GID EIN_SUPERVISOR_USER EIN_DEPLOY; do
    unset_env "$name"
  done
  for name in "${kept[@]}"; do set_env "${name%%=*}" "${name#*=}"; done
  if [ -f "$backup/ems.keys" ]; then install -m 600 "$backup/ems.keys" ems.keys; else rm -f ems.keys; fi
  load_env
  data_folders
  if holds_files "$backup"; then
    echo "Copying the files into $EIN_DATA"
    copy_backed_up "$backup" "$EIN_DATA" "" "${BACKED_UP[*]}" --delete
  else
    echo "The backup is without the files: those in $EIN_DATA stay as they are, and only the modules are copied there"
    copy_backed_up "$backup" "$EIN_DATA" "" modules --delete
  fi
  renditions_as_of "$backup"
  if [ "$(id -u)" = 0 ] && [ "$EIN_USER" != 0:0 ]; then
    for name in "${BACKED_UP[@]}"; do chown -R "$EIN_USER" "$(folder_in "$EIN_DATA" "$name")/"; done
  fi
  mkdir -p "$EIN_DATA/restore"
  cp "$backup/ein.dump" "$backup/about" "$EIN_DATA/restore/"
  echo "setup.sh now starts EiN on the backup's database$(holds_files "$backup" || echo "; once it runs, restore-check in its terminal compares the files with it")"
  exec "$here/setup.sh"
}

# Refuses a backup without the files for a data folder that has none, such as one whose disk is not
# mounted.
needs_files() {
  holds_files "$1" && return
  stored_files_in "$2" ||
    fail "this backup is without the files, and goes onto a data folder that still has them: there are none in $2/files. Is its disk mounted? $(
      if [ -f .env ]; then echo "EIN_DATA in $here/.env names the folder"; else echo "--data names the folder"; fi)"
}

# Whether a data folder has a stored file: each is in a folder named by the last two characters of its name.
stored_files_in() { [ -n "$(cd "$1/files" 2>/dev/null && find . -mindepth 2 -maxdepth 2 -path './??/*' ! -type d -print -quit)" ]; }

# What is left to do after a restore onto files that are not of the database's moment.
files_left_note() {
  local core
  core=$(service_container core)
  echo
  echo "The files are as they were, and the database is of $files_left. What was in the trash then is there again, its days counted from now."
  echo "What came or went in between does not agree:"
  if "$engine" exec "$core" test -f /app/src/managers/exec/commands/vfs/restore-check.ts >/dev/null 2>&1; then
    echo "restore-check, in EiN's terminal as an administrator, lists it, and with --apply --to FOLDER puts the files that came later there"
  else
    echo "update EiN with ./setup.sh, then restore-check, in EiN's terminal as an administrator, lists it"
  fi
}

# The renditions here made to go with a backup's database. A backup without them leaves those from
# before it, which are its own or, on another installation, only take room, and removes the later ones,
# which its database does not know of. Without the record of its last check, EiN looks for the lost ones
# as it starts, and makes them again: the record goes first, so that it also does after a run cut short.
renditions_as_of() {
  local backup=$1 asof folder bucket
  folder=$(volatile_dir)
  rm -f "$folder/.ein-checked"
  [ ! -d "$backup/files-volatile" ] || return 0
  asof=$(sed -n 's/^asof=//p' "$backup/about")
  [ -n "$asof" ] || asof=$(sed -n 's/^date=//p' "$backup/about")
  if [ -n "$asof" ]; then
    # In their folders by the last two characters of the name, so nothing else of a disk whose root this is.
    for bucket in "$folder"/??/; do
      [ ! -d "$bucket" ] || find "$bucket" ! -type d -newermt "$asof" -delete
    done
  fi
  echo "The backup holds no renditions: those here from before it stay, and EiN makes the rest again once it runs, which can take as long as the first time"
}

# Whether a restore waits for its database to be loaded: the dump restore put in the data folder.
restoring() { [ -f "${EIN_DATA:-/nonexistent}/restore/ein.dump" ]; }

# The dump restore put in the data folder loaded into the database, which has started, in place of
# its database ein, with TimescaleDB's steps around it; EiN is not running. The TimescaleDB version
# the dump was made with must be in the database's image, which it is at the release the backup pins
# (build). The role ein gets the password of .env, which an installation here made its own. Once the
# dump is in, it goes.
restore_db() {
  local db timescale status=0
  step "Loading the backup's database"
  container_up db 300 || fail "the database did not come up: $engine compose logs db"
  db=$(service_container db)
  timescale=$(sed -n 's/^timescaledb=//p' "$EIN_DATA/restore/about")
  [[ $timescale =~ ^[0-9][0-9.]*$ ]] || fail "$EIN_DATA/restore/about names no TimescaleDB version: the backup is not whole"
  [ "$(db_query "$db" postgres "SELECT count(*) FROM pg_available_extension_versions WHERE name = 'timescaledb' AND version = '$timescale'")" = 1 ] ||
    fail "the backup's database is of TimescaleDB $timescale, which this database image does not have ($(db_query "$db" postgres "SELECT default_version FROM pg_available_extensions WHERE name = 'timescaledb'")): restore it with the release of ein/db the backup's env names, EIN_DB_VERSION"
  db_query "$db" postgres "DROP DATABASE IF EXISTS ein WITH (FORCE)" >/dev/null
  db_query "$db" postgres "CREATE DATABASE ein OWNER ein" >/dev/null
  db_query "$db" ein "CREATE EXTENSION timescaledb VERSION '$timescale'" >/dev/null
  db_query "$db" ein "SELECT timescaledb_pre_restore()" >/dev/null
  "$engine" exec -i "$db" pg_restore -U ein -d ein --exit-on-error <"$EIN_DATA/restore/ein.dump" || status=$?
  db_query "$db" ein "SELECT timescaledb_post_restore()" >/dev/null
  [ "$status" = 0 ] || fail "the backup's database did not load: pg_restore's output above says why. ./setup.sh tries again"
  printf '%s\n' "ALTER ROLE ein PASSWORD :'password';" |
    "$engine" exec -i "$db" psql -X -q -v ON_ERROR_STOP=1 -v "password=$POSTGRES_PASSWORD" -U ein -d postgres
  if ! holds_files "$EIN_DATA/restore"; then
    files_left=$(sed -n 's/^asof=//p' "$EIN_DATA/restore/about")
    # EiN empties the trash of what has been there for a month as it starts, and what was taken out of it
    # after the dump is in it again, with its only bytes: its time there begins anew.
    db_query "$db" ein "UPDATE root_nodes_attr SET attributes = jsonb_set(attributes, '{trashedAt}', to_jsonb(to_char(now() AT TIME ZONE 'UTC', 'YYYY-MM-DD\"T\"HH24:MI:SS.MS\"Z\"'))) WHERE attributes ? 'trashedAt'" >/dev/null
  fi
  rm -rf "$EIN_DATA/restore"
  # A dump has no planner statistics, and autovacuum may have analyzed a table before the restore made
  # its indexes and statistics objects: it would come round for those only when a tenth of it changed.
  echo "Analyzing it, so that EiN's queries find their indexes"
  db_query "$db" ein "ANALYZE" >/dev/null || echo "ANALYZE failed: EiN works, slowly until the database has analyzed itself" >&2
  echo "The database is the backup's"
}

step() { printf '\n== %s\n' "$1"; }
fail() {
  echo "setup.sh: $1" >&2
  exit 1
}

main "$@"
