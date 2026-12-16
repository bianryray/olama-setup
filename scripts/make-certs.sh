#!/usr/bin/env bash
# Create (or renew) a local CA and a server certificate for the portal.
#
# Usage: make-certs.sh OUT_DIR "name1,name2" "ip1,ip2"
#
# The CA is name-constrained: it can only vouch for localhost, private IPs,
# local-network suffixes (.local .lan .home .internal .home.arpa) and the bare
# host names given when it was created. Even if its key leaked, it could not be
# used to impersonate public websites.
#
# The CA is created once and kept (devices only need to trust it once). The
# server certificate is re-issued when it is missing, expires within 30 days,
# or the requested names/IPs change.

set -euo pipefail

OUT="$1"
NAMES="${2:-localhost}"
IPS="${3:-127.0.0.1}"

CA_KEY="$OUT/local-ca.key"
CA_CRT="$OUT/local-ca.crt"
CA_NAMES="$OUT/local-ca.names"
SRV_KEY="$OUT/server.key"
SRV_CRT="$OUT/server.crt"
SRV_SANS="$OUT/server.sans"
SUFFIXES="local lan home internal home.arpa"

mkdir -p "$OUT"
chmod 700 "$OUT" 2>/dev/null || true
umask 077

is_private_ipv4() {
    [[ "$1" =~ ^(127\.|10\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.) ]] \
        && [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
}

# Split and de-duplicate inputs.
IFS=',' read -ra NAME_LIST <<< "$NAMES"
IFS=',' read -ra IP_LIST <<< "$IPS"
mapfile -t NAME_LIST < <(printf '%s\n' "${NAME_LIST[@]}" | tr 'A-Z' 'a-z' | sed 's/[[:space:]]//g' | grep -v '^$' | awk '!seen[$0]++')
mapfile -t IP_LIST < <(printf '%s\n' "${IP_LIST[@]}" | sed 's/[[:space:]]//g' | grep -v '^$' | awk '!seen[$0]++')

# Bare names (no dot, not localhost) must be listed in the CA's constraints.
bare_names() {
    for n in "${NAME_LIST[@]}"; do
        if [[ "$n" != *.* && "$n" != "localhost" ]]; then echo "$n"; fi
    done
}

# --- CA ---
if [[ ! -f "$CA_KEY" || ! -f "$CA_CRT" ]]; then
    echo "[HTTPS] Creating local certificate authority..."
    {
        echo "[req]"
        echo "distinguished_name = dn"
        echo "prompt = no"
        echo "x509_extensions = v3_ca"
        echo "[dn]"
        echo "CN = Ollama Portal Local CA ($(hostname))"
        echo "O = olama-setup"
        echo "[v3_ca]"
        echo "basicConstraints = critical, CA:TRUE, pathlen:0"
        echo "keyUsage = critical, keyCertSign, cRLSign"
        echo "subjectKeyIdentifier = hash"
        echo "nameConstraints = critical, @nc"
        echo "[nc]"
        i=1
        for d in localhost $SUFFIXES $(bare_names); do
            echo "permitted;DNS.$i = $d"; i=$((i + 1))
        done
        echo "permitted;IP.1 = 127.0.0.0/255.0.0.0"
        echo "permitted;IP.2 = 10.0.0.0/255.0.0.0"
        echo "permitted;IP.3 = 172.16.0.0/255.240.0.0"
        echo "permitted;IP.4 = 192.168.0.0/255.255.0.0"
        echo "permitted;IP.5 = 100.64.0.0/255.192.0.0"
    } > "$OUT/ca.cnf"
    openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$CA_KEY" 2>/dev/null
    openssl req -x509 -new -key "$CA_KEY" -days 3650 -sha256 -config "$OUT/ca.cnf" -out "$CA_CRT"
    bare_names > "$CA_NAMES"
    rm -f "$OUT/ca.cnf" "$SRV_CRT"   # force a new server cert signed by the new CA
fi
touch "$CA_NAMES"

# Keep only names and IPs the CA is allowed to sign.
SAN_DNS=()
for n in "${NAME_LIST[@]}"; do
    ok=false
    [[ "$n" == "localhost" ]] && ok=true
    for s in $SUFFIXES; do [[ "$n" == *".$s" ]] && ok=true; done
    grep -qxF "$n" "$CA_NAMES" && ok=true
    if $ok; then SAN_DNS+=("$n"); else
        echo "[HTTPS] Skipping '$n': not covered by the local CA (use a .lan/.local name, or delete certs/ to recreate the CA)."
    fi
done
SAN_IP=()
for ip in "${IP_LIST[@]}"; do
    if is_private_ipv4 "$ip"; then SAN_IP+=("$ip"); else
        echo "[HTTPS] Skipping '$ip': only private IPv4 addresses can be used."
    fi
done

SANS="$(printf 'DNS:%s\n' "${SAN_DNS[@]}"; printf 'IP:%s\n' "${SAN_IP[@]}")"

# --- Server certificate ---
need_new=false
if [[ ! -f "$SRV_KEY" || ! -f "$SRV_CRT" ]]; then
    need_new=true
elif ! openssl x509 -checkend 2592000 -noout -in "$SRV_CRT" >/dev/null; then
    echo "[HTTPS] Server certificate expires within 30 days; renewing."
    need_new=true
elif [[ "$SANS" != "$(cat "$SRV_SANS" 2>/dev/null)" ]]; then
    echo "[HTTPS] Host names or IPs changed; re-issuing server certificate."
    need_new=true
fi

if $need_new; then
    {
        echo "[req]"
        echo "distinguished_name = dn"
        echo "prompt = no"
        echo "[dn]"
        echo "CN = ${SAN_DNS[0]:-localhost}"
        echo "[v3]"
        echo "basicConstraints = critical, CA:FALSE"
        echo "keyUsage = critical, digitalSignature"
        echo "extendedKeyUsage = serverAuth"
        echo "subjectKeyIdentifier = hash"
        echo "authorityKeyIdentifier = keyid, issuer"
        echo "subjectAltName = @alt"
        echo "[alt]"
        i=1; for n in "${SAN_DNS[@]}"; do echo "DNS.$i = $n"; i=$((i + 1)); done
        i=1; for ip in "${SAN_IP[@]}"; do echo "IP.$i = $ip"; i=$((i + 1)); done
    } > "$OUT/server.cnf"
    [[ -f "$SRV_KEY" ]] || openssl genpkey -algorithm EC -pkeyopt ec_paramgen_curve:P-256 -out "$SRV_KEY" 2>/dev/null
    openssl req -new -key "$SRV_KEY" -config "$OUT/server.cnf" -out "$OUT/server.csr"
    # 825 days is the longest validity Apple devices accept.
    openssl x509 -req -in "$OUT/server.csr" -CA "$CA_CRT" -CAkey "$CA_KEY" -CAcreateserial \
        -days 825 -sha256 -extfile "$OUT/server.cnf" -extensions v3 -out "$SRV_CRT" 2>/dev/null
    rm -f "$OUT/server.cnf" "$OUT/server.csr"
    echo "$SANS" > "$SRV_SANS"
    echo "[HTTPS] Issued server certificate for: $(echo "$SANS" | sed 's/^DNS://;s/^IP://' | paste -sd' ' -)"
fi

# Traefik (non-root reads are fine; the key never leaves this machine).
chmod 644 "$CA_CRT" "$SRV_CRT"
chmod 600 "$CA_KEY"
chmod 644 "$SRV_KEY"
echo "[HTTPS] Certificate valid until: $(openssl x509 -enddate -noout -in "$SRV_CRT" | cut -d= -f2)"
