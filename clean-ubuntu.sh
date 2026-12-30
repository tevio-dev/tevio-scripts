#!/bin/bash
# clean-ubuntu.sh — limpa a VM Ubuntu e desliga, pronta para virar template
# Rodar DENTRO da VM (20.04, 22.04, 24.04 e 26.04), como root, pelo console.
# Se qualquer etapa falhar, para e NÃO desliga.

set -euo pipefail
trap 'echo; echo "ERRO na linha $LINENO: a VM NÃO foi desligada"' ERR
export DEBIAN_FRONTEND=noninteractive
grep -q '^ID=ubuntu' /etc/os-release || { echo "ERRO: isto não é Ubuntu"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "ERRO: rode como root"; exit 1; }

# 1. Pacotes: tira o kernel antigo (só dá para tirar depois do reboot)
apt-get -o DPkg::Lock::Timeout=600 -y autoremove --purge

# 2. snapd: zera se a imagem trouxe snaps ou se já tem identidade na loja
if [ -f /var/lib/snapd/seed/seed.yaml ] || snap known serial 2>/dev/null | grep -q .; then
  snap wait system seed.loaded
  dpkg --purge --force-depends snapd
  apt-get -o DPkg::Lock::Timeout=600 -y install snapd
fi
apt-get clean

# 3. iSCSI: volta ao padrão da imagem oficial (cada VM gera o próprio nome)
if [ -f /etc/iscsi/initiatorname.iscsi ]; then
  echo "GenerateName=yes" > /etc/iscsi/initiatorname.iscsi
fi

# 4. cloud-init e rede temporária
cloud-init clean --logs --seed
rm -f /etc/netplan/50-cloud-init.yaml

# 5. SSH: chaves do servidor, chaves autorizadas e o login por senha temporário
rm -f /etc/ssh/ssh_host_* /etc/ssh/sshd_config.d/00-template.conf
rm -f /root/.ssh/authorized_keys /root/.ssh/known_hosts

# 6. Usuário padrão da imagem (criado se a VM ligou sem ciuser), senha do root
#    e as cópias antigas dos arquivos de senha
if id ubuntu >/dev/null 2>&1; then userdel -r ubuntu; fi
rm -f /etc/sudoers.d/90-cloud-init-users   # o cloud-init recria no clone
usermod -p '*' root
rm -f /etc/passwd- /etc/shadow- /etc/group- /etc/gshadow-

# 7. Identidade do systemd
#    Para o serviço antes: ele regrava a semente ao desligar
systemctl stop systemd-random-seed.service
rm -f /var/lib/systemd/random-seed /var/lib/systemd/credential.secret
rm -f /var/lib/dbus/machine-id
truncate -s 0 /etc/machine-id

# 8. Logs, temporários e histórico
rm -rf /var/log/journal/*
find /var/log -type f -exec truncate -s 0 {} +
rm -f /var/lib/lastlog/lastlog2.db /var/lib/wtmpdb/wtmp.db   # logins no formato novo
rm -f /root/.bash_history /root/.viminfo /root/.lesshst

# 9. Confere antes de desligar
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
