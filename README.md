# Arch Linux — Alienware (Noctalia V5 + Umbriel + Greeter + Luciole)

Script de instalação automatizada a partir do **ISO Live do Arch Linux**, pensado para
reinstalar o sistema sem depender de pendrive com arquivos de configuração: tudo vem
do GitHub (script) e dos repositórios oficiais do Arch (pacotes — **sem AUR**).

## Hardware e decisões

| Item | Definição |
|---|---|
| CPU / GPU / RAM | Intel Core 7 240H + RTX 3050 (Optimus) + 32 GB |
| Disco | NVMe único de 1 TB, `DISK=/dev/nvme0n1`, formatado por completo, sem dual-boot |
| Partições | ESP FAT32 2 GiB em `/boot` + BTRFS no restante |
| Subvolumes | `@` (root), `@home` — layout exigido pelo Timeshift |
| Bootloader | **systemd-boot** (UEFI, sem Secure Boot), entradas `arch.conf`, `arch-lts.conf` e `arch-fallback.conf` |
| Snapshots | **Timeshift** em modo BTRFS + `cronie` (diário/7, semanal/4, mensal/6) |
| Memória | **Zram 4 GiB** (`zstd`), sem swap em disco |
| Usuários | `root` bloqueado; `wlubke` em `wheel` (sudo com senha); `olubke` sem privilégios |
| Identidade | Hostname `Alienware`, `pt_BR.UTF-8`, `br-abnt2`, `America/Sao_Paulo` |
| Desktop | `noctalia` 5.x + `umbriel` + `noctalia-greeter`/`greetd` + `luciole` + `xdg-desktop-portal-umbriel` |
| GPU | `nvidia-open-dkms` compilado para `linux` e `linux-lts`, `nvidia-prime`, `libva-nvidia-driver`; jogos via `prime-run` |
| Apps | Firefox, Kitty, Steam, MangoHud, Gamemode |
| Criptografia / dotfiles | Nenhuma |

> **Atenção:** o script apaga todo o conteúdo de `/dev/nvme0n1` e pede `FORMAT` antes de começar.

## Como usar

1. Dê boot no **ISO Live do Arch** em modo **UEFI** e conecte-se à internet
   (`iwctl` ou `nmcli dev wifi connect <SSID> password <senha>`).
2. Baixe e execute direto do seu repositório privado:

```bash
curl -fsSL https://raw.githubusercontent.com/<SEU-USUARIO>/<SEU-REPO>/main/arch-install.sh | bash
```

Ou, se preferir revisar antes:

```bash
curl -fsSL https://raw.githubusercontent.com/<SEU-USUARIO>/<SEU-REPO>/main/arch-install.sh -o /tmp/install.sh
less /tmp/install.sh
bash /tmp/install.sh
```

> O **script** não depende de pendrive, mas você ainda precisa de um meio para dar boot
> no ISO uma vez: pendrive só com o ISO, iPXE/httpboot na rede, ou boot do ISO a partir
> de uma partição via GRUB.

## Depois de reiniciar

**1. Crie o primeiro snapshot do Timeshift:**

```bash
sudo timeshift --create --comments "Instalação limpa"
```

**2. Jogos sempre na RTX 3050 (PRIME offload):**

No Steam → *Propriedades → Opções de lançamento*:

```
MANGOHUD=1 prime-run gamemoderun %command%
```

Se quiser que o próprio compositor e todos os apps usem somente a dGPU (desligando a
iGPU para economizar bateria), isso exige um utilitário de AUR (`envycontrol` ou
`supergfxctl` em modo *dedicated*) — não incluído para manter o script 100% oficial.

**3. Ajustes opcionais:**

- Sudo sem senha para `wlubke`: crie `/etc/sudoers.d/99-wlubke` com
  `wlubke ALL=(ALL:ALL) NOPASSWD: ALL` (modo `440`).
- Temas integrados do Noctalia (Umbriel, Luciole, GTK, Qt, Kitty) estão disponíveis em
  *Noctalia → Configurações → Temas → Templates*, sem precisar de dotfiles externos.
- As entradas de boot ficam em `/boot/loader/entries/` (`arch.conf`, `arch-lts.conf` e
  `arch-fallback.conf`); `systemd-boot-update.service` mantém o boot manager atualizado.
  `arch-lts.conf` é mantida como rede de segurança para restauração de snapshots.

## Restauração de snapshot

Ao restaurar um snapshot do Timeshift mais antigo que o kernel instalado na ESP, o
procedimento recomendado pela ArchWiki é montar o subvolume restaurado e rodar
`mkinitcpio -P` antes de reiniciar (`vfat` já está no initramfs para evitar emergency
mode, mas os módulos do kernel podem divergir).
