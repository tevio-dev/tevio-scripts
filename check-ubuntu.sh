#!/bin/bash
# check-ubuntu.sh — confere um CLONE do template Ubuntu (20.04, 22.04, 24.04 e 26.04)
#
# Rodar DENTRO do clone, como root, duas vezes: antes e depois de reiniciar.
# Não deixa nada na VM. Sai com 0 se tudo passou e com 1 se algo falhou.

[ "$(id -u)" = 0 ] || { echo "ERRO: rode como root"; exit 1; }
. /etc/os-release
[ "$ID" = ubuntu ] || { echo "ERRO: isto não é Ubuntu"; exit 1; }
export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8

# IPs que as VMs usaram antes de virar template (não podem aparecer no clone)
IP_ANTIGO='31\.57\.1\.2(0[1-9]|1[0-3])([^0-9]|$)'

OK=0; TOTAL=0; FALHAS=()
t() {
  TOTAL=$((TOTAL + 1))
  if eval "$2" >/dev/null 2>&1; then OK=$((OK + 1)); echo "OK      $1"
  else FALHAS+=("$1"); echo "FALHA   $1"; fi
}
# Diferença em segundos entre o arquivo e o primeiro boot deste clone
idade() { echo $(( $(stat -c %Y "$1") - $(stat -c %Y /etc/machine-id) )); }

echo "== $(hostname) | $PRETTY_NAME | $(uname -r) | ligada há $(uptime -p | sed 's/^up //')"

# Espera o primeiro boot acabar e o relógio acertar
cloud-init status --wait >/dev/null 2>&1
for _ in $(seq 30); do timedatectl | grep -q "synchronized: yes" && break; sleep 2; done

echo; echo "-- cloud-init e vendor"
t "cloud-init terminou"            'cloud-init status | grep -q "status: done"'
t "cloud-init sem erro"            'python3 -c "import json,sys; sys.exit(bool(json.load(open(\"/var/lib/cloud/data/result.json\"))[\"v1\"][\"errors\"]))"'
t "pacotes do vendor"              'dpkg -s qemu-guest-agent fail2ban nftables python3-systemd figlet'
t "arquivos do vendor"             '[ -s /etc/ssh/sshd_config.d/00-template.conf ] && [ -s /etc/fail2ban/jail.d/00-template.local ]'
t "só o MOTD da Tevio"             '[ "$(ls /etc/update-motd.d)" = 00-template ] && [ ! -s /etc/motd ]'
t "MOTD funciona"                  '/etc/update-motd.d/00-template | grep -q "Datacenter no Brasil"'
t "propaganda do Ubuntu desligada" '! systemctl is-enabled motd-news.timer'

echo; echo "-- sistema"
t "nenhum serviço falhou"          '[ -z "$(systemctl --failed --no-legend)" ]'
t "boot UEFI"                      '[ -d /sys/firmware/efi ]'
t "AppArmor ligado"                'aa-enabled'
t "guest agent"                    'systemctl is-active qemu-guest-agent'
t "VirtIO RNG"                     'grep -q virtio /sys/class/misc/hw_random/rng_available'
t "rodando o último kernel"        '[ "$(ls /boot/vmlinuz-* | sort -V | tail -1)" = "/boot/vmlinuz-$(uname -r)" ]'
t "sem reboot pendente"            '[ ! -e /run/reboot-required ]'

echo; echo "-- hardware"
t "2 vCPU com AVX2"                '[ "$(nproc)" = 2 ] && grep -qw avx2 /proc/cpuinfo'
t "RAM 2 GB"                       '[ "$(free -m | awk "/Mem:/{print \$2}")" -ge 1800 ]'
t "disco cresceu +10G"             '[ "$(df --output=size -BG / | tail -1 | tr -dc 0-9)" -ge 12 ]'
t "TRIM"                           'fstrim /'

echo; echo "-- rede"
t "só um IPv4"                     '[ "$(ip -4 -o addr show scope global | wc -l)" = 1 ]'
t "IP é o do cloud-init"           'grep -rqF "$(ip -4 -o addr show scope global | awk "{print \$4}")" /etc/netplan'
t "só um arquivo no netplan"       '[ "$(ls /etc/netplan)" = 50-cloud-init.yaml ]'
t "internet"                       'ping -c2 -W2 1.1.1.1'
t "DNS"                            'getent hosts google.com'
t "resolve o próprio nome"         'getent hosts "$(hostname)"'
t "relógio sincronizado"           'timedatectl | grep -q "synchronized: yes"'

echo; echo "-- pacotes"
t "repositórios"                   '! apt-get -o DPkg::Lock::Timeout=300 update 2>&1 | grep -qE "^(E|W|Err):"'
t "baixa pacote de verdade"        'd=$(mktemp -d) && (cd "$d" && apt-get download figlet && ls figlet_*.deb); r=$?; rm -f "$d"/figlet_*.deb; rmdir "$d"; [ $r = 0 ]'
t "sem updates pendentes"          '[ "$(apt-get -s dist-upgrade | grep -c ^Inst)" = 0 ]'
t "nenhum pacote quebrado"         '[ -z "$(dpkg --audit)" ] && apt-get check'

echo; echo "-- acesso e segurança"
t "SSH escutando na 22"            'ss -ltn | grep -qE "[:.]22 "'
t "SSH root com senha"             '[ "$(sshd -T | grep -ciE "^(permitrootlogin|passwordauthentication) yes")" = 2 ]'
t "root tem senha própria"         'passwd -S root | grep -q "^root P"'
t "só o root tem senha"            '[ "$(awk -F: "\$2 !~ /^[!*]/ {print \$1}" /etc/shadow)" = root ]'
t "nenhum usuário extra"           '[ -z "$(awk -F: "\$3 >= 1000 && \$3 < 65534" /etc/passwd)" ]'
fail2ban-client set sshd banip 192.0.2.1 >/dev/null 2>&1; sleep 2
t "fail2ban bloqueia"              '{ nft list ruleset; iptables-save; } 2>/dev/null | grep -q 192.0.2.1'
fail2ban-client set sshd unbanip 192.0.2.1 >/dev/null 2>&1; sleep 2
t "fail2ban desbloqueia"           '! { nft list ruleset; iptables-save; } 2>/dev/null | grep -q 192.0.2.1'

echo; echo "-- limpeza do template"
t "nome é o do clone"              '! hostname | grep -qE "^ubuntu-[0-9]+$"'
t "machine-id válido"              'grep -qE "^[0-9a-f]{32}$" /etc/machine-id'
t "machine-id igual no dbus"       '[ ! -e /var/lib/dbus/machine-id ] || cmp /etc/machine-id /var/lib/dbus/machine-id'
t "chaves SSH criadas no clone"    '[ "$(idade /etc/ssh/ssh_host_ed25519_key)" -ge -600 ] && [ "$(idade /etc/ssh/ssh_host_rsa_key)" -ge -600 ]'
t "nenhuma chave autorizada"       '[ ! -s /root/.ssh/authorized_keys ]'
t "nome iSCSI não veio copiado"    'f=/etc/iscsi/initiatorname.iscsi; [ ! -e $f ] || grep -q "^GenerateName=yes" $f || [ "$(idade $f)" -ge -600 ]'
t "sem snap de fábrica"            '[ ! -e /var/lib/snapd/seed/seed.yaml ] && [ -z "$(ls /var/lib/snapd/snaps/*.snap 2>/dev/null)" ]'
t "snap funciona"                  'timeout 60 snap wait system seed.loaded && snap version'
t "snap sem identidade copiada"    '[ -z "$(snap known serial)" ]'
t "sem histórico de comandos"      '! grep -qsE "clean-ubuntu|dist-upgrade" /root/.bash_history'
t "sem IP antigo na configuração"  '! grep -rqsE "$IP_ANTIGO" /etc'
t "sem IP antigo nos logs"         '! grep -raqsE "$IP_ANTIGO" /var/log /var/lib/cloud'

echo
echo "== $OK/$TOTAL"
for f in "${FALHAS[@]}"; do echo "   FALHA: $f"; done
if [ "${#FALHAS[@]}" -gt 0 ]; then
  systemctl --failed --no-legend
  cloud-init status --long 2>/dev/null | sed -n '/errors/,$p'
fi

# Compare esta linha entre os clones: nada pode se repetir
echo "ID | $(hostname) | $(cat /etc/machine-id) | $(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub 2>/dev/null | awk '{print $2}')"
[ "${#FALHAS[@]}" = 0 ]
