# yigitzra1n v2.2

**iOS 16.7.16 for iPhone 6s — Real SEP, AppleD2255PMU, Baseband, and Official Apple Activation**

> [English](#what-works) · [Türkçe](#türkçe)

yigitzra1n v2.2 is an open-source tool that installs and tethered-boots iOS 16.7.16 on the 4.7-inch iPhone 6s, which Apple officially dropped after iOS 15.

It has come a long way since the SEP-less activation bypass days of v1.xx. In v2, you get real SEP, real `AppleD2255PMU`, real baseband, and official Apple activation. All patches are baked straight into the RootFS and kernelcache during image preparation, so you don't need to run any post-install patch scripts. You just set it up like a regular iPhone.

## What works

- **Real Secure Enclave (SEP):** Passcode, Keychain, App Store, iCloud, and official Apple services run on real SEP.
- **Real PMU & Hardware RTC (`AppleD2255PMU`):** ~3x faster boot, clean shutdown without `Halt/Restart Timed Out` panics, and accurate hardware clock from boot.
- **Baseband:** You can insert a SIM card and get cellular signal. Mobile data works fine; calls and SMS have known issues.
- **Hardware:** Wi-Fi, Bluetooth, camera, display, touch, speaker, mic, Taptic Engine, battery percentage/charging, and location services all work.
- **Pre-installed offline:** Sileo, OpenSSH, and all system patches are embedded during setup.

## What doesn't work & known issues

- **No untethered boot:** yigitzra1n is tethered. Every time the phone fully powers off, you need to boot it from your Mac using `yigitzra1n boot`.
- **4.7-inch iPhone 6s only:** iPhone 6s Plus and iPhone SE (1st gen) are not supported.
- **Touch ID does not work.**
- **No guarantees on Samsung A9:** It definitely works on v1.25, but the Samsung A9 patches in v2.0 haven't been verified on real hardware yet.

## Requirements

- **Mac:** Any Apple Silicon or Intel Mac with Xcode Command Line Tools (`xcode-select --install`) and Homebrew (or install the required CLI tools manually).
- **Cable:** Use a USB-A to Lightning cable. Direct USB-C to Lightning cables often cause issues during A9 DFU.
- **Device version:** Your iPhone 6s must be on **stock iOS 15.8.8** before installing. If you're currently on yigitzra1n 1.25, restore back to 15.8.8 first.
- **Storage:** At least 30 GB of free disk space.
- **Backup:** Installation wipes all data on the device. Back up anything important — you can restore your backup once you're on iOS 16.

## Installation Guide

### 1. Prepare your environment

Clone the `v2` branch, open the folder in Terminal, clear macOS quarantine, and check dependencies:

```bash
git clone -b v2 https://github.com/yigitocak0-sys/yigitzra1n.git
cd yigitzra1n
xattr -dr com.apple.quarantine .
./yigitzra1n.sh doctor
```

Install any missing Homebrew packages:

```bash
brew install libirecovery libimobiledevice libusbmuxd zstd
brew install hudochenkov/sshpass/sshpass
```

> On first run, `./yigitzra1n.sh` also installs a global `yigitzra1n` command, so you can run `yigitzra1n boot` from anywhere later.

### 2. Build the system image (`prepare`)

```bash
./yigitzra1n.sh prepare
```

This downloads the 3 stock Apple IPSWs (or reuses them if you already placed them in `ipsw/`), compiles the helper binaries, and builds the patched iOS 16.7.16 RootFS. It will ask for your Mac password (`sudo`) once for RootFS staging.

### 3. Install to the device (`install`)

Make sure your phone is on iOS 15.8.8, plug it in, and run:

```bash
./yigitzra1n.sh install
```

The script walks you through 3 short guided DFU steps:
1. **STEP 1/3:** Captures your device-specific SHC block.
2. **STEP 2/3:** Flashes hybrid iOS 16.7.16, real SEP, and baseband to NAND.
3. **STEP 3/3:** Saves your device-specific `pteblock` for future boots.

> If DFU gets stuck on `Checkmate?` or `Sending pongo image` for more than 5 seconds, unplug the Lightning cable for 1 second and plug it back in.

When installation finishes, hit `Enter` at **"Boot into iOS 16.7.16 now?"**. Once it boots, go through the normal iOS setup screen and activate with Apple like any regular iPhone.

### 4. Booting after a shutdown (`boot`)

Whenever the phone powers off completely, put it into DFU mode and run:

```bash
./yigitzra1n.sh boot
```

- Clean logo boot (no verbose kernel text) is now the default.
- Show verbose kernel boot text: `./yigitzra1n.sh boot --verbose`
- Boot with a read-only sealed SSV snapshot: `./yigitzra1n.sh boot --sealed-ssv`

### Upgrading an existing v2.0 / v2.1 device (`patch-pmu`)

If you already installed yigitzra1n v2.0 or v2.1, you don't need to wipe or reinstall to get `AppleD2255PMU` (~3x faster boot & clean shutdown). Update the tool, plug in your booted iOS 16 iPhone 6s over USB, and run:

```bash
./yigitzra1n.sh update
./yigitzra1n.sh patch-pmu
```

This builds the v2.2 kernelcache and DeviceTree, backs up your existing Preboot images, preserves your device `IM4M` tickets, installs over USB SSH, and resets the RTC/clock cache. Pass `--restore` to revert to the backup or `--rebuild` to force a fresh rebuild.

## Other Commands

- `./yigitzra1n.sh patch-pmu` — Apply the v2.2 `AppleD2255PMU` upgrade to an existing v2.0/v2.1 device over USB SSH (`--restore`, `--rebuild`).
- `./yigitzra1n.sh export-block` — Back up your device-specific boot block *(recommended)*.
- `./yigitzra1n.sh import-block <file.bin>` — Restore a backed-up boot block.
- `./yigitzra1n.sh sideload <app.ipa>` — Sideload `.ipa` files directly over USB (`--list`, `--uninstall <id>`).
- `./yigitzra1n.sh panic-check` / `panic-send` — Pull device panic logs to your Mac or send them to the developer.
- `./yigitzra1n.sh ssh-ramdisk` — Boot the maintenance SSH RamDisk (`root@127.0.0.1 -p 2222`, password: `alpine`).
- `./yigitzra1n.sh message "your message"` — Send a bug report or feedback directly to the developer (`messages` checks replies).
- `./yigitzra1n.sh clean` — Deletes `build/` on your Mac (keeps your IPSWs and doesn't touch the phone).

## Returning to Stock iOS 15.8.8

Restoring straight to 15.8.8 in Finder/iTunes while iOS 16 is installed will fail with **Error 9**. Reset the APFS container first:

```bash
./yigitzra1n.sh uninstall
```

Once it finishes and reboots into Recovery mode, restore stock iOS 15.8.8 cleanly using Finder/iTunes (`Option + Restore`) or `idevicerestore`.

## Disclaimer & Contact

Use at your own risk — always back up your data first.

- **Instagram:** `@ygtxzra1n`
- **X (Twitter):** `@springboard_app`

## Credits & Special Thanks

This project didn't happen in isolation — huge thanks to the researchers, developers, and testers behind the exploits, tools, and testing work:

- **Yusuf Aker** ([TikTok: @yusuftech.ipsw](https://www.tiktok.com/@yusuftech.ipsw)) — Thanks for testing on a real Samsung A9 device, dumping logs/keys, and directly pushing Samsung A9 support forward.
- **drift0x / plusra1n** ([GitHub: drift0x/plusra1n](https://github.com/drift0x/plusra1n)) — Thanks for the `AppleD2255PMU` kernel transplant reference.
- **checkm8 BootROM Exploit:** [axi0mX](https://github.com/axi0mX)
- **blackbird SEPROM Exploit:** Pangu Team & [littlelailo](https://github.com/littlelailo)
- **PongoOS & checkra1n:** checkra1n team
- **turdus_merula / SEP racer / KPF:** `sep.lol` (`kok3shidoll`, `Clarity`, `Mineek`, and contributors)
- **Device & Patch Tools:** `libimobiledevice` (`idevicerestore`, `libirecovery`, `libtatsu`), `img4`, `iBootpatch2`, `Kernel64Patcher`
- **Bootstrap & Package Manager:** Procursus & Sileo

---

<a id="türkçe"></a>
# Türkçe

**iPhone 6s için iOS 16.7.16 — Gerçek SEP, AppleD2255PMU, Baseband ve Apple Aktivasyonu**

yigitzra1n v2.2, resmi olarak iOS 15'te kalan 4.7 inç iPhone 6s cihazınıza iOS 16.7.16 kurup tethered şekilde açmanızı sağlayan açık kaynaklı bir araçtır.

v1.xx sürümlerindeki SEP'siz activation bypass döneminden bu yana çok yol katetti. Artık v2'de gerçek SEP, gerçek `AppleD2255PMU`, gerçek baseband ve resmi Apple aktivasyonu çalışıyor. Tüm yamalar daha imaj hazırlanırken RootFS ve çekirdeğe baştan gömülü şekilde geliyor; kurulumdan sonra ayrıca yama veya aktivasyon yapmanız gerekmiyor. Telefonu sıradan bir iPhone gibi kuruyorsunuz.

## Ne çalışıyor?

- **Gerçek Secure Enclave (SEP):** Parola, Keychain, App Store, iCloud ve resmi Apple servisleri gerçek SEP ile çalışıyor.
- **Gerçek PMU ve Donanımsal RTC (`AppleD2255PMU`):** ~3 kat daha hızlı açılış, `Halt/Restart Timed Out` paniği olmadan temiz kapanma ve açılıştan itibaren doğru donanım saati.
- **Baseband:** SIM kart takılıp şebeke alınabiliyor, mobil internet sorunsuz çalışıyor. Arama ve SMS tarafında bilinen sorunlar var.
- **Donanım:** Wi-Fi, Bluetooth, kamera, ekran, dokunmatik, hoparlör, mikrofon, Taptic Engine, pil yüzdesi/şarj ve konum servisleri çalışıyor.
- **Offline gömülü gelenler:** Sileo, OpenSSH ve tüm sistem yamaları kurulum imajına baştan işleniyor.

## Çalışmayanlar ve bilinen sorunlar

- **Bilgisayarsız boot yok:** yigitzra1n tethered çalışır. Telefon tamamen kapanıp açıldığında bilgisayardan `yigitzra1n boot` ile açmanız gerekir.
- **Sadece 4.7 inç iPhone 6s:** iPhone 6s Plus ve iPhone SE (1. nesil) desteklenmiyor.
- **Touch ID çalışmıyor.**
- **Samsung A9 için garanti yok:** 1.25 sürümünde kesin çalışıyor, ancak v2.0'daki Samsung yamaları henüz gerçek cihazda doğrulanmadı.

## Gereksinimler

- **Mac:** Apple Silicon veya Intel bir Mac, Xcode Command Line Tools (`xcode-select --install`) ve Homebrew (veya gerekli paketleri elle kurabilirsiniz).
- **Kablo:** USB-A → Lightning kablo kullanın. Doğrudan USB-C → Lightning kablolar A9 DFU aşamasında sıkça sorun çıkarıyor.
- **Cihaz sürümü:** iPhone 6s kurulumdan önce mutlaka **stok iOS 15.8.8** sürümünde olmalı. Eğer yigitzra1n 1.25 kullanıyorsanız önce cihazı 15.8.8'e geri düşürün.
- **Disk:** En az 30 GB boş alan.
- **Yedek:** Kurulum sırasında cihazdaki tüm veriler silinir. Önemli verilerinizi yedekleyin; iOS 16 açıldıktan sonra yedeğinizi geri kurabilirsiniz.

## Kurulum Rehberi

### 1. Ortamı hazırlayın

`v2` dalını klonlayın, klasöre girin, macOS karantinasını kaldırın ve eksik paketleri kontrol edin:

```bash
git clone -b v2 https://github.com/yigitocak0-sys/yigitzra1n.git
cd yigitzra1n
xattr -dr com.apple.quarantine .
./yigitzra1n.sh doctor
```

Eksik Homebrew aracı varsa kurun:

```bash
brew install libirecovery libimobiledevice libusbmuxd zstd
brew install hudochenkov/sshpass/sshpass
```

> `./yigitzra1n.sh` ilk çalıştırmada sisteme global `yigitzra1n` komutunu da ekler. Sonrasında istediğiniz klasörden doğrudan `yigitzra1n boot` yazabilirsiniz.

### 2. Sistem imajını hazırlayın (`prepare`)

```bash
./yigitzra1n.sh prepare
```

Bu adım 3 stok Apple IPSW dosyasını indirir (önceden `ipsw/` içine koyduysanız tekrar indirmez), gerekli araçları derler ve iOS 16.7.16 RootFS'ini tüm yamalarla birlikte hazırlar. RootFS işlemi için bir kez Mac şifrenizi (`sudo`) ister.

### 3. Cihaza kurun (`install`)

Telefonun iOS 15.8.8'de olduğundan emin olun, kablo ile bağlayın ve başlatın:

```bash
./yigitzra1n.sh install
```

Betik sizi ekrandaki geri sayımla 3 kısa DFU adımından geçirir:
1. **STEP 1/3:** Cihazınıza özel SHC bloğunu alır.
2. **STEP 2/3:** Yamalı iOS 16.7.16'yı, gerçek SEP'i ve baseband'ı NAND'a yazar.
3. **STEP 3/3:** Sonraki açılışlar için cihazınıza özel `pteblock` dosyasını kaydeder.

> DFU aşamasında `Checkmate?` veya `Sending pongo image` yazısında 5 saniyeden fazla takılırsa kabloyu 1 saniyeliğine çıkarıp geri takın.

Kurulum bitince **"Boot into iOS 16.7.16 now?"** sorusuna `Enter` deyin. Telefon açıldığında normal bir iPhone gibi kurulum ekranını geçip Apple aktivasyonunu yapın.

### 4. Telefon kapanınca tekrar açma (`boot`)

Telefon tamamen kapandığında DFU moduna alıp şu komutu çalıştırın:

```bash
./yigitzra1n.sh boot
```

- Varsayılan açılış artık temiz logolu / sessiz moddadır (kernel yazıları gizli).
- Açılıştaki sistem yazılarını görmek için: `./yigitzra1n.sh boot --verbose`
- Salt-okunur mühürlü SSV ile açmak için: `./yigitzra1n.sh boot --sealed-ssv`

### Mevcut v2.0 / v2.1 kurulumunu yükseltme (`patch-pmu`)

Telefonunuzda zaten yigitzra1n v2.0 veya v2.1 kuruluysa `AppleD2255PMU` (~3 kat daha hızlı boot ve temiz kapanma) için sıfırdan kurulum yapmanıza gerek yok. Aracı güncelleyip açık iOS 16 cihazınızı USB ile bağlayın ve çalıştırın:

```bash
./yigitzra1n.sh update
./yigitzra1n.sh patch-pmu
```

Bu komut v2.2 çekirdeğini ve DeviceTree'yi hazırlar, mevcut Preboot dosyalarınızı yedekler, cihazınızın `IM4M` biletlerini koruyarak USB SSH üzerinden yazar ve RTC/saat önbelleğini sıfırlar. Geri dönmek için `--restore`, yeniden derlemek için `--rebuild` kullanabilirsiniz.

## Diğer Komutlar

- `./yigitzra1n.sh patch-pmu` — Mevcut v2.0/v2.1 kurulumuna USB SSH üzerinden v2.2 `AppleD2255PMU` yükseltmesi uygular (`--restore`, `--rebuild`).
- `./yigitzra1n.sh export-block` — Cihazınıza özel boot bloğunu yedekler *(yedeğini almanız iyi olur)*.
- `./yigitzra1n.sh import-block <dosya.bin>` — Yedeklediğiniz boot bloğunu geri yükler.
- `./yigitzra1n.sh sideload <uygulama.ipa>` — USB üzerinden doğrudan `.ipa` kurar (`--list`, `--uninstall <id>`).
- `./yigitzra1n.sh panic-check` / `panic-send` — Cihazdaki panic loglarını Mac'e çeker veya geliştiriciye gönderir.
- `./yigitzra1n.sh ssh-ramdisk` — Kurtarma amaçlı SSH RamDisk açar (`root@127.0.0.1 -p 2222`, şifre: `alpine`).
- `./yigitzra1n.sh message "mesajınız"` — Doğrudan geliştiriciye mesaj / hata bildirimi yollar (`messages` ile cevapları görürsünüz).
- `./yigitzra1n.sh clean` — Mac'teki `build/` klasörünü temizler (IPSW'lere ve telefona dokunmaz).

## iOS 15.8.8'e Geri Dönüş

iOS 16 kurulu haldeyken doğrudan Finder/iTunes ile 15.8.8 yüklemeye çalışırsanız **Error 9** alırsınız. Önce APFS konteynerini sıfırlamanız gerekir:

```bash
./yigitzra1n.sh uninstall
```

İşlem bitip telefon Recovery moduna düştüğünde Finder/iTunes (`Option + Restore`) veya `idevicerestore` ile stok iOS 15.8.8 IPSW'sini temizce geri yükleyebilirsiniz.

## Sorumluluk Reddi & İletişim

Tüm sorumluluk kullanıcıya aittir; işleme başlamadan önce verilerinizi yedekleyin.

- **Instagram:** `@ygtxzra1n`
- **X (Twitter):** `@springboard_app`

## Teşekkürler

Bu proje tek başına çıkmadı; arka plandaki açıkları, araçları ve test yükünü sırtlayan insanlara kocaman teşekkürler:

- **Yusuf Aker** ([TikTok: @yusuftech.ipsw](https://www.tiktok.com/@yusuftech.ipsw)) — Sabırla gerçek Samsung A9 cihazında test yaptığı, log/anahtar çıkarıp Samsung desteğinin ilerlemesine doğrudan omuz verdiği için teşekkürler.
- **drift0x / plusra1n** ([GitHub: drift0x/plusra1n](https://github.com/drift0x/plusra1n)) — `AppleD2255PMU` çekirdek nakli referansı için teşekkürler.
- **checkm8 BootROM Açığı:** [axi0mX](https://github.com/axi0mX)
- **blackbird SEPROM Açığı:** Pangu Team & [littlelailo](https://github.com/littlelailo)
- **PongoOS & checkra1n:** checkra1n ekibi
- **turdus_merula / SEP racer / KPF:** `sep.lol` (`kok3shidoll`, `Clarity`, `Mineek` ve emeği geçenler)
- **Cihaz ve Yama Araçları:** `libimobiledevice` (`idevicerestore`, `libirecovery`, `libtatsu`), `img4`, `iBootpatch2`, `Kernel64Patcher`
- **Bootstrap & Paket Yöneticisi:** Procursus & Sileo
