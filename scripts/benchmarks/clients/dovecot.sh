#!/bin/bash
# A local IMAP server for the mail client comparison (docs/performance.md,
# "Other mail clients"), on a throwaway runner only.
#   dovecot.sh build <prefix>                 pinned source, checked, installed in <prefix>
#   dovecot.sh start <prefix> <maildir> <dir> ports $IMAP_PORT (1143) and, with TLS, $IMAPS_PORT (1993)
#   dovecot.sh stop  <prefix> <dir>
# Listens on 127.0.0.1 with one made-up account: testuser@localhost, password "bench".
# Built from source because CI may not `brew install` (it cannot pin a version).
set -euo pipefail
VERSION=2.4.5
SHA256=868c2686a61b5f8e00a3e4721789b1ab46e6528fd773a5fbed07a6ecba7731e6
action=$1 prefix=$2
case "$action" in
build)
    work=$(mktemp -d)
    curl --fail --silent --show-error --location --retry 5 --retry-all-errors --max-time 120 \
        --proto '=https' --proto-redir '=https' -o "$work/dovecot.tar.gz" \
        "https://dovecot.org/releases/${VERSION%.*}/dovecot-$VERSION.tar.gz"
    echo "$SHA256  $work/dovecot.tar.gz" | shasum -a 256 -c -
    tar xzf "$work/dovecot.tar.gz" -C "$work"
    cd "$work/dovecot-$VERSION"
    if [[ $(uname) == Darwin ]]; then
        ssl=/opt/homebrew/opt/openssl@3
        export PKG_CONFIG_PATH="$ssl/lib/pkgconfig" CPPFLAGS="-I$ssl/include" LDFLAGS="-L$ssl/lib" LIBS=-liconv
        # As Homebrew's formula does: the shipped list of settings is for
        # Linux, and this plug-in names none of the libraries it needs.
        rm src/config/all-settings.c
        sed -i '' 's|^var_expand_crypt_la_LIBADD =$|var_expand_crypt_la_LIBADD = ../lib/liblib.la ../lib-json/libjson.la ../lib-dcrypt/libdcrypt.la ../lib-var-expand/libvar_expand.la|' \
            src/lib-var-expand-crypt/Makefile.in
    fi
    ./configure --prefix="$prefix" --disable-static --without-ldap --without-lua --without-zstd \
        --without-lz4 --without-bzlib --without-icu --without-pam > configure.log 2>&1 || { tail -40 configure.log; exit 1; }
    make -k -j4 > make.log 2>&1 || { grep -nE 'error:|Undefined|ld: ' make.log | head -40; tail -40 make.log; exit 1; }
    make install > install.log 2>&1 || { tail -40 install.log; exit 1; }
    rm -rf "$work"
    ;;
start)
    maildir=$3 dir=$4
    mkdir -p "$dir"
    # As root (ports below 1024) the mail is still read as $MAIL_USER.
    user=${MAIL_USER:-$(id -un)}
    group=$(id -gn "$user")
    openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=localhost" \
        -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
        -keyout "$dir/key.pem" -out "$dir/cert.pem" 2> /dev/null
    if [[ ! -x "$prefix/sbin/dovecot" ]]; then
        echo "No Dovecot here: GreenMail serves the mailbox instead."
        exec bash "$(dirname "$0")/greenmail.sh" "$maildir" "$dir"
    fi
    cat > "$dir/dovecot.conf" <<CONF
dovecot_config_version = $VERSION
dovecot_storage_version = $VERSION
base_dir = $dir/run
state_dir = $dir/state
log_path = $dir/dovecot.log
protocols = imap
listen = 127.0.0.1
default_internal_user = $user
default_internal_group = $group
default_login_user = $user
auth_allow_cleartext = yes
mail_driver = maildir
mail_path = $maildir
mail_uid = $(id -u "$user")
mail_gid = $(id -g "$user")
first_valid_uid = 1
first_valid_gid = 1
ssl = yes
ssl_server_cert_file = $dir/cert.pem
ssl_server_key_file = $dir/key.pem
mail_max_userip_connections = 100
passdb static {
  password = bench
}
userdb static {
  fields {
    uid = $(id -u "$user")
    gid = $(id -g "$user")
    home = $dir/home
  }
}
namespace inbox {
  inbox = yes
  separator = /
  mailbox Drafts {
    special_use = \\Drafts
    auto = subscribe
  }
  mailbox Sent {
    special_use = \\Sent
    auto = subscribe
  }
  mailbox Archive {
    special_use = \\Archive
    auto = subscribe
  }
  mailbox Trash {
    special_use = \\Trash
    auto = subscribe
  }
  mailbox Junk {
    special_use = \\Junk
    auto = subscribe
  }
}
service imap-login {
  chroot =
  inet_listener imap {
    port = ${IMAP_PORT:-1143}
  }
  inet_listener imaps {
    port = ${IMAPS_PORT:-1993}
    ssl = yes
  }
}
service anvil {
  chroot =
}
CONF
    "$prefix/sbin/dovecot" -c "$dir/dovecot.conf"
    ;;
stop)
    "$prefix/sbin/dovecot" -c "$3/dovecot.conf" stop
    ;;
esac
