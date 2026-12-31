#!/bin/bash
# clean-el.sh — limpa a VM AlmaLinux, Rocky ou Oracle Linux e desliga, pronta para virar template
# Rodar DENTRO da VM (8, 9 e 10), como root, pelo console.
# Se qualquer etapa falhar, para e NÃO desliga.

set -euo pipefail
trap 'echo; echo "ERRO na linha $LINENO: a VM NÃO foi desligada"' ERR
. /etc/os-release
case "$ID" in
  almalinux|rocky) USUARIO="$ID" ;;
  ol) USUARIO=cloud-user ;;
  *) echo "ERRO: isto não é AlmaLinux, Rocky nem Oracle Linux"; exit 1 ;;
esac
[ "$(id -u)" = 0 ] || { echo "ERRO: rode como root"; exit 1; }
[ "$(getenforce)" = Enforcing ] || { echo "ERRO: o SELinux não está em Enforcing"; exit 1; }

# 1. Pacotes (o kernel anterior fica, como reserva de boot)
dnf clean all
# O Rocky 9/10 vem com a etiqueta do SELinux errada na imagem de resgate
restorecon /boot/initramfs-0-rescue-*.img 2>/dev/null || true

# 2. cloud-init e rede temporária (ifcfg no 8, perfil do NetworkManager no 9/10)
cloud-init clean --logs --seed
find /etc/sysconfig/network-scripts -name 'ifcfg-*' ! -name ifcfg-lo -delete 2>/dev/null || true
rm -f /etc/NetworkManager/system-connections/*.nmconnection
rm -f /etc/NetworkManager/conf.d/99-cloud-init.conf
rm -f /etc/udev/rules.d/70-persistent-net.rules   # guarda o MAC antigo
# O cloud-init do 8 SOMA o DNS novo ao que já está aqui: tem que ir vazio
if [ -f /etc/resolv.conf ] && [ ! -L /etc/resolv.conf ]; then truncate -s 0 /etc/resolv.conf; fi
# Chave que o NetworkManager usa para identificar a máquina, e leases DHCP
if [ -d /var/lib/NetworkManager ]; then find /var/lib/NetworkManager -type f -delete; fi

# 3. SSH: chaves do servidor, chaves autorizadas e o login por senha temporário
rm -f /etc/ssh/ssh_host_* /etc/ssh/sshd_config.d/00-template.conf
rm -f /root/.ssh/authorized_keys /root/.ssh/known_hosts

# 4. Usuário padrão da imagem (criado se a VM ligou sem ciuser), senha do root
#    e as cópias antigas dos arquivos de senha
if id "$USUARIO" >/dev/null 2>&1; then userdel -r "$USUARIO"; fi
rm -f /etc/sudoers.d/90-cloud-init-users   # o cloud-init recria no clone
usermod -p '*' root
rm -f /etc/passwd- /etc/shadow- /etc/group- /etc/gshadow- /etc/subuid- /etc/subgid-

# 5. Identidade do systemd
#    Para o serviço antes: ele regrava a semente ao desligar
systemctl stop systemd-random-seed.service
rm -f /var/lib/systemd/random-seed /var/lib/systemd/credential.secret
[ -L /var/lib/dbus/machine-id ] || rm -f /var/lib/dbus/machine-id
truncate -s 0 /etc/machine-id
# Identidade NVMe: o AlmaLinux 9/10 já vem com uma gravada na imagem
rm -f /etc/nvme/hostnqn /etc/nvme/hostid

# 6. Logs, temporários e histórico
#    Para o rsyslog antes, senão ele continua escrevendo até desligar
if systemctl is-active -q rsyslog.service; then systemctl stop rsyslog.service; fi
rm -f /var/lib/rsyslog/imjournal.state
rm -rf /var/log/journal/*
find /var/log -type f -exec truncate -s 0 {} +
rm -f /var/lib/lastlog/lastlog2.db /var/lib/wtmpdb/wtmp.db   # logins no formato novo
rm -f /root/.bash_history /root/.viminfo /root/.lesshst
rm -f /root/anaconda-ks.cfg /root/original-ks.cfg /root/ks-post.log   # instalação pela ISO (têm o IP)

# 7. Confere antes de desligar
[ ! -s /etc/machine-id ]
[ ! -e /var/lib/systemd/random-seed ]
[ ! -e /var/lib/cloud/instance ]
[ ! -e /var/lib/NetworkManager/secret_key ]
[ -z "$(ls /etc/ssh/ssh_host_* 2>/dev/null || true)" ]
[ -z "$(ls /etc/NetworkManager/system-connections/*.nmconnection 2>/dev/null || true)" ]
[ ! -e /etc/sysconfig/network-scripts/ifcfg-eth0 ]
[ "$(getent shadow root | cut -d: -f2)" = '*' ]
[ -z "$(awk -F: '$3 >= 1000 && $3 < 65534' /etc/passwd)" ]
# Identidades que não podem se repetir, caso a imagem um dia venha com elas
[ ! -e /etc/iscsi/initiatorname.iscsi ]
[ ! -e /etc/nvme/hostnqn ]
[ ! -e /etc/nvme/hostid ]
# Etiquetas do SELinux nos arquivos mexidos: errado aqui, o clone não aceita login
MAL="$(restorecon -nv /etc/passwd /etc/shadow /etc/group /etc/gshadow /etc/machine-id)"
if [ -n "$MAL" ]; then echo "$MAL"; false; fi

fstrim -av || true
sync
echo "LIMPA: desligando. Não ligue mais esta VM."
systemctl poweroff
