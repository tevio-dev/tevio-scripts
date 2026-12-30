#!/bin/bash
# clean-debian.sh — limpa a VM Debian e desliga, pronta para virar template
# Rodar DENTRO da VM (11, 12 e 13), como root, pelo console.
# Se qualquer etapa falhar, para e NÃO desliga.

set -euo pipefail
trap 'echo; echo "ERRO na linha $LINENO: a VM NÃO foi desligada"' ERR
export DEBIAN_FRONTEND=noninteractive
grep -q '^ID=debian' /etc/os-release || { echo "ERRO: isto não é Debian"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "ERRO: rode como root"; exit 1; }

# 1. Pacotes: tira o kernel antigo (só dá para tirar depois do reboot)
apt-get -o DPkg::Lock::Timeout=600 -y autoremove --purge

apt-get clean

# 2. cloud-init e rede temporária (netplan no 12/13, ifupdown no 11)
cloud-init clean --logs --seed
rm -f /etc/netplan/50-cloud-init.yaml /etc/network/interfaces.d/50-cloud-init
rm -f /etc/udev/rules.d/70-persistent-net.rules   # guarda o MAC antigo
rm -f /var/lib/dhcp/*.leases

# 3. SSH: chaves do servidor, chaves autorizadas e o login por senha temporário
rm -f /etc/ssh/ssh_host_* /etc/ssh/sshd_config.d/00-template.conf
rm -f /root/.ssh/authorized_keys /root/.ssh/known_hosts

# 4. Usuário padrão da imagem (criado se a VM ligou sem ciuser), senha do root
#    e as cópias antigas dos arquivos de senha
if id debian >/dev/null 2>&1; then userdel -r debian; fi
rm -f /etc/sudoers.d/90-cloud-init-users   # o cloud-init recria no clone
usermod -p '*' root
rm -f /etc/passwd- /etc/shadow- /etc/group- /etc/gshadow-

# 5. Identidade do systemd
#    Para o serviço antes: ele regrava a semente ao desligar
systemctl stop systemd-random-seed.service
rm -f /var/lib/systemd/random-seed /var/lib/systemd/credential.secret
rm -f /var/lib/dbus/machine-id
truncate -s 0 /etc/machine-id

# 6. Logs, temporários e histórico
rm -rf /var/log/journal/*
find /var/log -type f -exec truncate -s 0 {} +
rm -f /var/lib/lastlog/lastlog2.db /var/lib/wtmpdb/wtmp.db   # logins no formato novo
rm -f /root/.bash_history /root/.viminfo /root/.lesshst

# 7. Confere antes de desligar
[ ! -s /etc/machine-id ]
[ ! -e /var/lib/systemd/random-seed ]
[ ! -e /var/lib/cloud/instance ]
[ -z "$(ls /etc/ssh/ssh_host_* 2>/dev/null || true)" ]
[ "$(getent shadow root | cut -d: -f2)" = '*' ]
[ -z "$(awk -F: '$3 >= 1000 && $3 < 65534' /etc/passwd)" ]

fstrim -av || true
sync
echo "LIMPA: desligando. Não ligue mais esta VM."
systemctl poweroff
