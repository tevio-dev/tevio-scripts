#!/bin/bash
# check-el.sh — confere um CLONE do template AlmaLinux, Rocky ou Oracle Linux (8, 9 e 10)
#
# Rodar DENTRO do clone, como root, duas vezes: antes e depois de reiniciar.
# Não deixa nada na VM. Sai com 0 se tudo passou e com 1 se algo falhou.

[ "$(id -u)" = 0 ] || { echo "ERRO: rode como root"; exit 1; }
. /etc/os-release
case "$ID" in
  almalinux|rocky) EPEL=epel-release; KERNEL=kernel-core ;;
  ol) EPEL="oracle-epel-release-el${VERSION_ID%%.*}"; KERNEL=kernel-uek-core ;;
  *) echo "ERRO: isto não é AlmaLinux, Rocky nem Oracle Linux"; exit 1 ;;
esac
export LC_ALL=C.UTF-8
REDE="/etc/sysconfig/network-scripts /etc/NetworkManager/system-connections"

# IPs que as VMs usaram antes de virar template (não podem aparecer no clone)
IP_ANTIGO='31\.57\.1\.2(0[1-9]|1[0-6])([^0-9]|$)'

PLACA="$(ip -o route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).*/\1/p')"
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
t "pacotes do vendor"              'rpm -q $EPEL qemu-guest-agent fail2ban-server nftables python3-systemd figlet'
t "arquivos do vendor"             '[ -s /etc/ssh/sshd_config.d/00-template.conf ] && [ -s /etc/fail2ban/jail.d/00-template.local ]'
t "só o MOTD da Tevio"             '[ -s /etc/profile.d/00-template.sh ] && [ ! -s /etc/motd ] && [ -z "$(ls /etc/motd.d 2>/dev/null)" ]'
t "MOTD funciona"                  'SSH_TTY=teste bash -c ". /etc/profile.d/00-template.sh" | grep -q "Datacenter no Brasil"'

echo; echo "-- sistema"
t "nenhum serviço falhou"          '[ -z "$(systemctl --failed --no-legend)" ]'
t "boot UEFI"                      '[ -d /sys/firmware/efi ]'
t "SELinux ligado"                 '[ "$(getenforce)" = Enforcing ] && grep -q "^SELINUX=enforcing" /etc/selinux/config'
t "etiquetas do SELinux"           'x=$(restorecon -Rnv /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/machine-id /etc/ssh /usr/bin /usr/sbin /usr/lib/systemd /boot) && [ -z "$x" ]'
t "guest agent"                    'systemctl is-active qemu-guest-agent'
t "VirtIO RNG"                     'grep -q virtio /sys/class/misc/hw_random/rng_available'
t "rodando o último kernel"        'rpm -q $KERNEL --last | head -1 | grep -qF "$KERNEL-$(uname -r) "'
t "próximo boot no mesmo kernel"   '[ "$(grubby --default-kernel)" = "/boot/vmlinuz-$(uname -r)" ]'
t "sem reboot pendente"            'dnf -q needs-restarting -r'

echo; echo "-- hardware"
t "2 vCPU com AVX2"                '[ "$(nproc)" = 2 ] && grep -qw avx2 /proc/cpuinfo'
t "RAM 2 GB"                       '[ "$(free -m | awk "/Mem:/{print \$2}")" -ge 1600 ]'
t "disco cresceu +10G"             '[ "$(df --output=size -BG / | tail -1 | tr -dc 0-9)" -ge 17 ]'
t "TRIM"                           'fstrim /'

echo; echo "-- rede"
t "só um IPv4"                     '[ "$(ip -4 -o addr show scope global | wc -l)" = 1 ]'
t "IP é o do cloud-init"           'grep -rqswF "$(ip -4 -o addr show scope global | awk "{print \$4}" | cut -d/ -f1)" $REDE'
t "só uma rede do cloud-init"      '[ "$(find $REDE \( -name "ifcfg-*" -o -name "*.nmconnection" \) ! -name ifcfg-lo 2>/dev/null | wc -l)" = 1 ]'
t "sem MAC antigo"                 '! grep -rhosiE "([0-9a-f]{2}:){5}[0-9a-f]{2}" $REDE /etc/udev/rules.d | grep -viF "$(cat /sys/class/net/$PLACA/address)" | grep -q .'
t "internet"                       'ping -c2 -W2 1.1.1.1'
t "DNS"                            'getent hosts google.com'
t "resolve o próprio nome"         'getent hosts "$(hostname)"'
t "relógio sincronizado"           'timedatectl | grep -q "synchronized: yes"'

echo; echo "-- pacotes"
t "repositórios"                   'dnf -q makecache --refresh'
t "baixa pacote de verdade"        'd=$(mktemp -d) && dnf -q download --destdir "$d" figlet && ls "$d"/figlet-*.rpm; r=$?; rm -f "$d"/figlet-*.rpm; rmdir "$d"; [ $r = 0 ]'
t "sem updates pendentes"          'dnf -q check-update'
t "nenhum pacote quebrado"         'dnf -q check --dependencies'

echo; echo "-- acesso e segurança"
t "SSH escutando na 22"            'ss -ltn | grep -qE "[:.]22 "'
t "SSH root com senha"             '[ "$(sshd -T | grep -ciE "^(permitrootlogin|passwordauthentication) yes")" = 2 ]'
t "root tem senha própria"         'passwd -S root | grep -q "^root P"'
t "só o root tem senha"            '[ "$(awk -F: "\$2 !~ /^[!*]/ {print \$1}" /etc/shadow)" = root ]'
t "nenhum usuário extra"           '[ -z "$(awk -F: "\$3 >= 1000 && \$3 < 65534" /etc/passwd)" ]'
fail2ban-client set sshd banip 192.0.2.1 >/dev/null 2>&1; sleep 2
t "fail2ban bloqueia"              'nft list ruleset | grep -q 192.0.2.1'
fail2ban-client set sshd unbanip 192.0.2.1 >/dev/null 2>&1; sleep 2
t "fail2ban desbloqueia"           '! nft list ruleset | grep -q 192.0.2.1'

echo; echo "-- limpeza do template"
t "nome é o do clone"              '! hostname | grep -qE "^(almalinux|rocky|oracle)-[0-9]+$"'
t "machine-id válido"              'grep -qE "^[0-9a-f]{32}$" /etc/machine-id'
t "machine-id igual no dbus"       '[ ! -e /var/lib/dbus/machine-id ] || cmp /etc/machine-id /var/lib/dbus/machine-id'
t "chaves SSH criadas no clone"    '[ "$(idade /etc/ssh/ssh_host_ed25519_key)" -ge -600 ] && [ "$(idade /etc/ssh/ssh_host_rsa_key)" -ge -600 ]'
t "chave do NetworkManager nova"   'f=/var/lib/NetworkManager/secret_key; [ ! -e $f ] || [ "$(idade $f)" -ge -600 ]'
t "nenhuma chave autorizada"       '[ ! -s /root/.ssh/authorized_keys ]'
t "sem histórico de comandos"      '! grep -qsE "clean-el|dnf -y upgrade" /root/.bash_history'
t "sem IP antigo na configuração"  '! grep -rqsE "$IP_ANTIGO" /etc'
t "sem IP antigo nos logs"         '! grep -raqsE "$IP_ANTIGO" /var/log /var/lib/cloud'

echo
echo "== $OK/$TOTAL"
for f in "${FALHAS[@]}"; do echo "   FALHA: $f"; done
if [ "${#FALHAS[@]}" -gt 0 ]; then
  systemctl --failed --no-legend
  cloud-init status --long 2>/dev/null | sed -n '/errors/,$p'
  restorecon -Rnv /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/machine-id /etc/ssh /usr/bin /usr/sbin /usr/lib/systemd /boot 2>/dev/null | head
fi

# Compare esta linha entre os clones: nada pode se repetir
echo "ID | $(hostname) | $(cat /etc/machine-id) | $(ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub 2>/dev/null | awk '{print $2}')"
[ "${#FALHAS[@]}" = 0 ]
