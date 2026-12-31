# tevio-scripts

## Preparação

O que é feito na VM **antes** do `clean-*`. Os `preinstall-*` são só registro: não existem como arquivo no repositório.

A VM é criada com UEFI, sem snippet, com 4 vCPU, 4 GB de RAM e IP temporário. Depois do reboot, confere o kernel, os serviços e os pacotes pendentes, e cria o snapshot `antes-limpeza`.

### preinstall-ubuntu.sh

Ubuntu 20.04, 22.04, 24.04 e 26.04. Imagem oficial, com o disco aumentado para 5 GB.

```bash
#!/bin/bash
set -e
export DEBIAN_FRONTEND=noninteractive
cloud-init status --wait

# Atualiza tudo e remove o que sobrou
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 -y dist-upgrade
apt-get -y autoremove --purge
reboot
```

### preinstall-debian.sh

Debian 11, 12 e 13. Imagem oficial `generic`, com o disco aumentado para 5 GB.

```bash
#!/bin/bash
set -e
export DEBIAN_FRONTEND=noninteractive
cloud-init status --wait

# Só no 11: o suporte acabou e os pacotes foram para o archive.debian.org
if grep -q bullseye /etc/os-release; then
  sed -i '/bullseye/s#http://\(deb\|security\)\.debian\.org/#http://archive.debian.org/#' /etc/apt/sources.list
fi

# Atualiza tudo e remove o que sobrou
apt-get -o DPkg::Lock::Timeout=600 update
apt-get -o DPkg::Lock::Timeout=600 -y dist-upgrade
apt-get -y autoremove --purge
reboot
```

### preinstall-el.sh

AlmaLinux e Rocky 8, 9 e 10. Imagem oficial, com o disco original de 10 GB.

```bash
#!/bin/bash
set -e

# Atualiza tudo
dnf -y upgrade --refresh
reboot
```

### preinstall-ol.sh

Oracle Linux 8, 9 e 10. A imagem oficial tem 37 GB e usa LVM, que não cresce sozinho. Por isso, o sistema é instalado pela ISO oficial de boot, com kickstart:

- Disco de 10 GB: EFI (200 MB), `/boot` (1 GB) e raiz em XFS por último, sem LVM e sem swap
- Instalação mínima, com `kernel-uek`, `cloud-init`, `cloud-utils-growpart`, `qemu-guest-agent`, `dracut-config-generic`, `chrony`, `rsyslog` e `tar`
- `firewalld` e kdump de fora, SELinux ligado
- Placa de rede como `eth0` e console serial ligado
- Pacotes já atualizados, direto dos repositórios da Oracle

No fim da instalação (`%post` do kickstart):

```bash
#!/bin/bash
set -e

# Mesmo ajuste que a Oracle usa nas imagens dela (Orabug 34821447)
cat > /etc/cloud/cloud.cfg.d/90_ol.cfg <<'CFG'
system_info:
  default_user:
    name: cloud-user
    lock_passwd: true
    gecos: Cloud User
    groups: [adm, systemd-journal]
    sudo: ["ALL=(ALL) NOPASSWD:ALL"]
    shell: /bin/bash
  distro: rhel
  paths:
    cloud_dir: /var/lib/cloud
    templates_dir: /etc/cloud/templates
  ssh_svcname: sshd
CFG

# UEK como kernel padrão (o do Red Hat também fica instalado)
if [ -f /etc/sysconfig/kernel ]; then sed -i 's/^DEFAULTKERNEL=.*/DEFAULTKERNEL=kernel-uek-core/' /etc/sysconfig/kernel; fi
grubby --set-default="$(ls /boot/vmlinuz-*uek* | sort -V | tail -1)"

# Tira a imagem de resgate, como a Oracle faz
if rpm -q dracut-config-rescue >/dev/null; then rpm -e dracut-config-rescue; fi
rm -f /boot/*-0-rescue-* /boot/.vmlinuz-0-rescue-* /boot/loader/entries/*-0-rescue.conf

# Só no 8: as duas versões mais novas do cloud-init chamam uma função que não
# existe (util.load_text_file) e deixam a VM sem DNS. Usa a última boa e bloqueia
# só as ruins; quando sair uma mais nova, ela instala normalmente
if [ "$(rpm -E %rhel)" = 8 ]; then
  dnf -y downgrade cloud-init-23.4-7.0.3.el8_10.11
  echo 'excludepkgs=cloud-init-23.4-7.0.3.el8_10.12*,cloud-init-23.4-7.0.4.el8_10.12*' >> /etc/dnf/dnf.conf
fi

# Apaga a rede da instalação: quem configura é o cloud-init
find /etc/sysconfig/network-scripts -name 'ifcfg-*' ! -name ifcfg-lo -delete 2>/dev/null || true
rm -f /etc/NetworkManager/system-connections/*.nmconnection
```

## Limpeza

### clean-ubuntu.sh

Ubuntu 20.04, 22.04, 24.04 e 26.04.

- Remove pacotes sem uso e limpa o cache do apt
- Reinstala o snapd sem os snaps de fábrica
- Zera o nome iSCSI
- Limpa o cloud-init e a rede do netplan
- Apaga as chaves SSH do servidor e as autorizadas do root
- Apaga o usuário `ubuntu` e bloqueia a senha do root
- Zera o machine-id e a semente aleatória
- Apaga logs e histórico
- Confere tudo e desliga; se algo falhar, para e não desliga

### clean-debian.sh

Debian 11, 12 e 13.

- Remove pacotes sem uso e limpa o cache do apt
- Limpa o cloud-init, a rede (netplan ou ifupdown), o MAC antigo e os leases DHCP
- Apaga as chaves SSH do servidor e as autorizadas do root
- Apaga o usuário `debian` e bloqueia a senha do root
- Zera o machine-id e a semente aleatória
- Apaga logs e histórico
- Confere tudo e desliga; se algo falhar, para e não desliga

### clean-el.sh

AlmaLinux, Rocky e Oracle Linux 8, 9 e 10. Descobre sozinho em qual está.

- Limpa o cache do dnf
- Corrige a etiqueta do SELinux na imagem de resgate do `/boot`
- Limpa o cloud-init, a rede (ifcfg ou NetworkManager), o MAC antigo e o DNS
- Apaga a chave do NetworkManager e a identidade NVMe
- Apaga as chaves SSH do servidor e as autorizadas do root
- Apaga o usuário padrão (`almalinux`, `rocky` ou `cloud-user`) e bloqueia a senha do root
- Zera o machine-id e a semente aleatória
- Apaga logs, histórico e, no Oracle, os arquivos do instalador em `/root`
- Confere tudo, inclusive o SELinux, e desliga; se algo falhar, para e não desliga

## Snippets

Ficam no storage do Proxmox, não neste repositório. Rodam no primeiro boot da VM.

### debian-base.yaml

Ubuntu 20.04, 22.04, 24.04 e 26.04. Debian 11, 12 e 13.

- Atualiza o sistema e reinicia se a atualização pedir
- Instala `qemu-guest-agent`, `fail2ban`, `nftables`, `python3-systemd` e `figlet`
- Libera o login do root por SSH com senha
- Liga o guest agent
- Liga o fail2ban no SSH, lendo os logs pelo systemd
- Troca o MOTD pelo da Tevio: IP, CPU, memória, disco e tempo ligado
- Apaga os outros avisos de login, inclusive o aviso legal do Ubuntu
- Desliga as notícias do Ubuntu (`motd-news`)

### el-base.yaml

AlmaLinux e Rocky 8, 9 e 10.

- Atualiza o sistema e reinicia se a atualização pedir
- Instala `epel-release`, `qemu-guest-agent`, `nftables` e `python3-systemd`
- Atualiza o EPEL e instala dele o `fail2ban-server` e o `figlet`
- Libera o login do root por SSH com senha
- No 8, faz o SSH ler a pasta `sshd_config.d`, que ele ignora por padrão
- Confere a configuração do SSH antes de recarregar
- Liga o guest agent
- Liga o fail2ban no SSH, lendo os logs pelo systemd e bloqueando pelo nftables
- Troca o MOTD pelo da Tevio: IP, CPU, memória, disco e tempo ligado (só em login por SSH)
- Apaga os outros avisos de login

### ol-base.yaml

Oracle Linux 8, 9 e 10.

- Atualiza o sistema e reinicia se a atualização pedir
- Instala `qemu-guest-agent`, `nftables` e `python3-systemd`
- Instala o EPEL da Oracle (`oracle-epel-release-el8`, `el9` ou `el10`)
- Atualiza de novo, porque esse EPEL traz versões mais novas de pacotes que já vêm no sistema
- Instala do EPEL o `fail2ban-server` e o `figlet`
- Libera o login do root por SSH com senha
- No 8, faz o SSH ler a pasta `sshd_config.d`, que ele ignora por padrão
- Confere a configuração do SSH antes de recarregar
- Liga o guest agent
- Liga o fail2ban no SSH, lendo os logs pelo systemd e bloqueando pelo nftables
- Troca o MOTD pelo da Tevio: IP, CPU, memória, disco e tempo ligado (só em login por SSH)
- Apaga os outros avisos de login

## Verificação

### check-ubuntu.sh

48 testes em um clone do Ubuntu:

- **cloud-init:** terminou sem erro, pacotes e arquivos do snippet, MOTD da Tevio, propaganda do Ubuntu desligada
- **Sistema:** serviços, UEFI, AppArmor, guest agent, VirtIO RNG, último kernel, reboot pendente
- **Hardware:** 2 vCPU com AVX2, 2 GB de RAM, disco expandido, TRIM
- **Rede:** um só IP e um só arquivo no netplan, internet, DNS, relógio
- **Pacotes:** repositórios, download, updates pendentes, pacotes quebrados
- **Acesso:** SSH do root com senha, nenhum usuário extra, fail2ban
- **Limpeza:** machine-id, chaves SSH, iSCSI e snap novos; sem histórico nem IP antigo

### check-debian.sh

45 testes em um clone do Debian:

- **cloud-init:** terminou sem erro, pacotes e arquivos do snippet, MOTD da Tevio
- **Sistema:** serviços, UEFI, AppArmor, guest agent, VirtIO RNG, último kernel, reboot pendente
- **Hardware:** 2 vCPU com AVX2, 2 GB de RAM, disco expandido, TRIM
- **Rede:** um só IP e uma só configuração, sem MAC antigo, internet, DNS, relógio
- **Pacotes:** repositórios (Debian 11 no archive), download, updates pendentes, pacotes quebrados
- **Acesso:** SSH do root com senha, nenhum usuário extra, fail2ban
- **Limpeza:** machine-id e chaves SSH novos; sem histórico nem IP antigo

### check-el.sh

47 testes em um clone do AlmaLinux, Rocky ou Oracle Linux:

- **cloud-init:** terminou sem erro, pacotes e arquivos do snippet, MOTD da Tevio
- **Sistema:** serviços, UEFI, SELinux e etiquetas, guest agent, VirtIO RNG, último kernel, kernel do próximo boot, reboot pendente
- **Hardware:** 2 vCPU com AVX2, 2 GB de RAM, disco expandido, TRIM
- **Rede:** um só IP e uma só configuração, sem MAC antigo, internet, DNS, relógio
- **Pacotes:** repositórios, download, updates pendentes, pacotes quebrados
- **Acesso:** SSH do root com senha, nenhum usuário extra, fail2ban
- **Limpeza:** machine-id, chaves SSH e chave do NetworkManager novos; sem histórico nem IP antigo
