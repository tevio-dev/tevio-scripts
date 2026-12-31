# tevio-scripts

Scripts para preparar e testar os templates de VM (cloud-init) no Proxmox.

- `clean-*`: rodam na VM que vai virar template. **Apagam os acessos e desligam a VM.**
- `check-*`: rodam no clone, antes e depois de reiniciar. Mostram `OK` ou `FALHA`.

## clean-ubuntu.sh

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

## clean-debian.sh

Debian 11, 12 e 13.

- Remove pacotes sem uso e limpa o cache do apt
- Limpa o cloud-init, a rede (netplan ou ifupdown), o MAC antigo e os leases DHCP
- Apaga as chaves SSH do servidor e as autorizadas do root
- Apaga o usuário `debian` e bloqueia a senha do root
- Zera o machine-id e a semente aleatória
- Apaga logs e histórico
- Confere tudo e desliga; se algo falhar, para e não desliga

## clean-el.sh

AlmaLinux e Rocky 8, 9 e 10.

- Limpa o cache do dnf
- Corrige a etiqueta do SELinux na imagem de resgate do `/boot`
- Limpa o cloud-init, a rede (ifcfg ou NetworkManager), o MAC antigo e o DNS
- Apaga a chave do NetworkManager e a identidade NVMe
- Apaga as chaves SSH do servidor e as autorizadas do root
- Apaga o usuário `almalinux` ou `rocky` e bloqueia a senha do root
- Zera o machine-id e a semente aleatória
- Apaga logs e histórico
- Confere tudo, inclusive o SELinux, e desliga; se algo falhar, para e não desliga

## check-ubuntu.sh

48 testes em um clone do Ubuntu:

- **cloud-init:** terminou sem erro, pacotes e arquivos do snippet, MOTD da Tevio, propaganda do Ubuntu desligada
- **Sistema:** serviços, UEFI, AppArmor, guest agent, VirtIO RNG, último kernel, reboot pendente
- **Hardware:** 2 vCPU com AVX2, 2 GB de RAM, disco expandido, TRIM
- **Rede:** um só IP e um só arquivo no netplan, internet, DNS, relógio
- **Pacotes:** repositórios, download, updates pendentes, pacotes quebrados
- **Acesso:** SSH do root com senha, nenhum usuário extra, fail2ban
- **Limpeza:** machine-id, chaves SSH, iSCSI e snap novos; sem histórico nem IP antigo

## check-debian.sh

45 testes em um clone do Debian:

- **cloud-init:** terminou sem erro, pacotes e arquivos do snippet, MOTD da Tevio
- **Sistema:** serviços, UEFI, AppArmor, guest agent, VirtIO RNG, último kernel, reboot pendente
- **Hardware:** 2 vCPU com AVX2, 2 GB de RAM, disco expandido, TRIM
- **Rede:** um só IP e uma só configuração, sem MAC antigo, internet, DNS, relógio
- **Pacotes:** repositórios (Debian 11 no archive), download, updates pendentes, pacotes quebrados
- **Acesso:** SSH do root com senha, nenhum usuário extra, fail2ban
- **Limpeza:** machine-id e chaves SSH novos; sem histórico nem IP antigo

## check-el.sh

47 testes em um clone do AlmaLinux ou Rocky:

- **cloud-init:** terminou sem erro, pacotes e arquivos do snippet, MOTD da Tevio
- **Sistema:** serviços, UEFI, SELinux e etiquetas, guest agent, VirtIO RNG, último kernel, kernel do próximo boot, reboot pendente
- **Hardware:** 2 vCPU com AVX2, 2 GB de RAM, disco expandido, TRIM
- **Rede:** um só IP e uma só configuração, sem MAC antigo, internet, DNS, relógio
- **Pacotes:** repositórios, download, updates pendentes, pacotes quebrados
- **Acesso:** SSH do root com senha, nenhum usuário extra, fail2ban
- **Limpeza:** machine-id, chaves SSH e chave do NetworkManager novos; sem histórico nem IP antigo
