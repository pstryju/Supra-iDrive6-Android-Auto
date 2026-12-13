# Milestone 7: kompilacja, testy i instalacja

Instrukcja dla brancha `develop` i Windows PowerShell. Komendy instalacji
oznaczone jako QNX wykonuj jako root na `hu-omap`.

Lokalne rozszerzenia buildu sa w `milestone-7/local.mk`, a dodatkowe testy
w `milestone-7/tests/local.mk`. Dotychczasowe komendy `make all`, `make check`
i skrypty ponizej nadal obejmuja nasze dodatki. Przy merge zachowuj linie
`include local.mk` i `$(LOCAL_RHMI_SRCS)` w regule linkowania pluginu;
nie dopisuj lokalnych celow do zmieniajacych sie list upstream.

Definicje wersji w `main.cpp` i `nbt_aad_app.cpp` pozostaja zgodne z upstream.
`src/local_build.hpp` dodaje `-develop` do identyfikatora w binarce i logach
(w pluginie po dacie kompilacji). Aktualizacja upstream nie wymaga recznego
przepisywania tego sufiksu. Archiwum tekstow nadal regeneruje pelny build
z aktualnego `make_db.py`; konflikt ZIP-a rozwiazuj po polaczeniu zrodel.

## Katalog projektu i Docker

Na poczatku sesji PowerShell:

```powershell
Set-Location 'C:\Users\pawel\Developer\Supra-iDrive6-Android-Auto'
$repoPath = (Get-Location).Path
$dockerExe = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\resources\bin\docker.exe'
& $dockerExe info --format '{{.OSType}}'
```

Oczekiwany typ kontenerow to `linux`. Dalsze komendy zakladaja ten katalog
roboczy; testy kontenerowe korzystaja z powyzszych zmiennych.

## Srodowisko QNX

Wymagane: dzialajacy Docker Desktop (Linux containers), obraz `qnx650-sdk`
i licencja w `../qnx650-docker/.local-qnx/config/license/licenses`.

SDK, narzedzia QNX, licencja i cache sa poza repo aplikacji:
`C:\Users\pawel\Developer\qnx650-docker\.local-qnx`.
Obraz `qnx650-sdk` pozostaje w Docker Desktop; nie wymaga ponownego budowania.
Skrypty przygotowania srodowiska sa w repo QNX:

```powershell
..\qnx650-docker\tools\build-qnx650-image.ps1 -SdkSource D:\
..\qnx650-docker\tools\set-qnx650-license.ps1 -SdkSource D:\
```

Istniejaca licencja jest przenoszona razem ze srodowiskiem; nie rejestruj jej
ponownie. Skrypty budowania aplikacji domyslnie szukaja repo QNX obok tego
repozytorium. Inna lokalizacje podasz przez `-QnxDirectory`.

## Pelna kompilacja i paczka instalacyjna

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Users\pawel\Developer\Supra-iDrive6-Android-Auto\tools\build-all.ps1"
```

Skrypt buduje daemon, plugin HMI i narzedzia oraz regeneruje teksty i obrazy.
Uzywaj go po zmianach interfejsu, zasobow i przed instalacja kompletnej wersji.
Sam build nie uruchamia testow ani nie instaluje niczego w aucie.

Domyslny katalog wynikowy to `build` w katalogu repozytorium:

```text
build/
  deploy-evo.ps1
  install.sh
  nbt-aad
  kombi-player
  libNbtAad.so
  NbtAad.manifest
  NbtAad.xml
  NbtAad_ALL_Texts.zip
  NbtAad_ALL_Images.zip
  NbtAad_Direct.xml
  NbtAad_Multimedia.xml
  home-label.txt
  home-icon.png
  SHA256SUMS.txt
  build-info.json
  tools/
    test_display
    test_controls
    test_lm_layer
    wfd_probe
    pf_aa
  legacy/
    libhmiaad.so
    plugin_check
    NbtAadPlugin.xml
```

## Kompilacja samego daemona

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\build-nbt-aad.ps1
```

Aktualizuje tylko `build/nbt-aad`. Pozostale pliki, w tym `SHA256SUMS.txt`
i `build-info.json`, pozostaja z poprzedniego pelnego buildu. Po zmianie
pluginu, XML, tekstow lub grafik oraz przed przygotowaniem kompletnej paczki
wykonaj pelny build.

## Pelne testy C++ i protokolu na Linuxie w Dockerze

Pelny zestaw uzywa obrazu `nbt-host-tests-video`, rozszerzajacego
`nbt-host-tests-full` o FFmpeg (z libx264) i pkg-config dla testow mapy licznika.
Nie wymaga licencji QNX ani auta. Bazowy obraz zawiera g++, OpenSSL, Pythona,
protoc, toolchain 32-bit i ThreadSanitizer. Jednorazowe zbudowanie rozszerzenia:

```powershell
@'
FROM nbt-host-tests-full
RUN apt-get update -qq && apt-get install -y -qq --no-install-recommends ffmpeg pkg-config && rm -rf /var/lib/apt/lists/*
'@ | & $dockerExe build -t nbt-host-tests-video -
```

```powershell
& $dockerExe image inspect nbt-host-tests-video --format '{{.Id}}'
& $dockerExe run --rm --network none --security-opt seccomp=unconfined `
    --mount "type=bind,source=$repoPath,target=/repo,readonly" `
    nbt-host-tests-video sh -c 'cp -R /repo/milestone-7 /tmp/tests && cd /tmp/tests && sh /repo/tools/test-host.sh -j4'
if ($LASTEXITCODE -ne 0) { throw 'Testy regresji nie przeszly.' }
```

Poprawny koniec to `[CHECK] all host tests passed`. Sprawdz takze linie
`[SKIP]`: brak protoc albo toolchaina 32-bit moze pominac odpowiednie kontrole.
Kontener kopiuje zrodla na swoj dysk; repo jest tylko do odczytu. Siec jest
wylaczona, a testy uzywaja lokalnych atrap uslug. `seccomp=unconfined` jest
potrzebne dla uzywanego przez ThreadSanitizer `setarch -R`.

Jeden wybrany test, np. skladanie fragmentow AA:

```powershell
& $dockerExe run --rm --network none `
    --mount "type=bind,source=$repoPath,target=/repo,readonly" `
    nbt-host-tests-full sh -c 'cp -R /repo/milestone-7 /tmp/tests && cd /tmp/tests && make -C tests run-test_session_fragments'
if ($LASTEXITCODE -ne 0) { throw 'Test nie przeszedl.' }
```

Nazwa targetu to `run-` + nazwa testu z `milestone-7/tests/Makefile`.

### Odtworzenie obrazu testowego, gdy go brakuje

Jednorazowo; wymaga internetu. Przygotowuje obraz Linux amd64 dla obecnego
Windows/Docker Desktop, niezalezny od obrazu SDK QNX:

```powershell
@'
FROM debian:trixie-slim
RUN apt-get update && apt-get install -y --no-install-recommends g++ g++-multilib make libssl-dev python3 protobuf-compiler util-linux && rm -rf /var/lib/apt/lists/*
'@ | & $dockerExe build --platform linux/amd64 -t nbt-host-tests-full -
if ($LASTEXITCODE -ne 0) { throw 'Budowa obrazu testowego nie powiodla sie.' }
```

## Testy narzedzi HMI w Node.js

```powershell
$env:NBT_HMI_DIR = 'C:/Users/pawel/evo/opt/hmi/ID5'
$env:NBT_HMI_DATA = 'C:/Users/pawel/evo/opt/hmi/ID5/data/ro'
node --test tools/tests/*.test.mjs
if ($LASTEXITCODE -ne 0) { throw 'Testy narzedzi HMI nie przeszly.' }
```

Zmienne wskazuja lokalna kopie plikow Evo. Bez nich testy zalezne od firmware
sa pomijane. Te testy nie lacza sie z autem.

## Instalacja z pendrive

Do aktualnej instalacji potrzebne jest siedem plikow aplikacji i install.sh,
w tym `kombi-player` obok `nbt-aad` (mapa i karta multimediow na liczniku).
Skopiuj caly katalog build na USB i na hu-omap jako root wykonaj:

```sh
sh /mnt/umass00100t12/build/install.sh
mount -o remount ro /fs/sda0
```

Podstaw rzeczywisty punkt montowania pendrive. Install.sh moze tez lezec
obok katalogu build i sam go znajdzie. Opcjonalny argument wskazuje inny
katalog z plikami; wzgledne sciezki sa wzgledem katalogu install.sh.
Instalator zachowuje kopie *.old-<PID>, wymaga restartu po DONE i zachowuje
istniejaca konfiguracje. Uzywa mount, mkdir, cp, chmod, mv i polecen powloki.
Nie sprawdza sum ani nie wycofuje calej instalacji po bledzie pozniejszego pliku.
Sam install.sh przelacza partycje na rw; w instalacji USB przywroc ro powyzsza
komenda, rowniez po bledzie. Po udanej instalacji zrestartuj Evo przed
uruchomieniem Android Auto.

Alternatywne XML sa kopiowane pod wlasnymi nazwami, bez ich aktywowania.
Pliki home-label.txt (jesli jest w danej rewizji zrodel) i home-icon.png sa
zasobami skrotu. Instalator je kopiuje i automatycznie tworzy
/opt/aa/home-shortcut.enable przy instalacji i aktualizacji.
Na develop skrot zachowuje fabryczna grafike i napis Apple CarPlay.
Instalator nie zmienia plikow fabrycznych widgetow.
Narzedzia mozna opcjonalnie zainstalowac do /opt/aa/tools:

```sh
sh /mnt/umass00100t12/build/install.sh --with-tools
mount -o remount ro /fs/sda0
```

`--with-tools` instaluje `test_display` i `test_controls`. Pozostale narzedzia
w `build/tools` sa artefaktami do osobnych prob i nie sa automatycznie instalowane.

Starszy plugin z legacy/ oraz metadane buildu i sumy kontrolne pozostaja na USB.
Skrypt nie uruchamia narzedzi testowych.
Build nie wykonuje zadnych operacji na samochodzie.

## Wysylanie i instalacja przez SSH z Windows

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\deploy-evo.ps1
# Inny adres lub klucz SSH:
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\deploy-evo.ps1 -EvoHost 169.254.199.119 -IdentityFile C:\sciezka\id_rsa
# Z podstawowymi narzedziami diagnostycznymi:
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\build\deploy-evo.ps1 -WithTools
```

Domyslny cel to root@169.254.199.119:22. Skrypt zawiera domyslne haslo Evo
i podaje je automatycznie przez tymczasowy helper SSH_ASKPASS (bez hasla w
argumentach SSH/SCP i logu). -InteractivePassword przywraca reczne monity;
-Password pozwala podac inne haslo. Przy -IdentityFile domyslna automatyka
hasla jest wylaczona. Pierwsze zaakceptowanie klucza hosta nadal wykonaj
w zwyklej sesji SSH, po sprawdzeniu fingerprintu.
Parametry: -EvoHost, -Port, -User, -IdentityFile,
-PayloadDirectory, -WithTools. Instalator wymaga uprawnien root.
SSH zachowuje weryfikacje klucza hosta; SCP uzywa trybu legacy (-O).
Jesli `scp` jest juz w PATH na HU, skrypt uzywa go bez zmian. Gdy go brakuje,
przesyla `tools/scp` surowym strumieniem SSH do katalogu staging i uruchamia
tam `scp -t` na czas kopiowania paczki. Nie zmienia `/usr/bin` ani PATH.
Tymczasowa binarka jest usuwana przed remount ro, takze przy bledzie instalacji;
po bledzie transferu skrypt probuje usunac ja przez osobne SSH.
Pelny build dolacza dostarczona binarke ARM z `tools/scp` do `build/tools/scp`.
QNX na Evo nie obsluguje katalogow w /dev/shmem. Skrypt przelacza /fs/sda0
na rw, wysyla pliki do unikalnego katalogu /fs/sda0/var/tmp/nbt-aad-upload-*
i uruchamia install.sh. Pulapka powloki przywraca ro po instalacji, takze
po bledzie lub obslugiwanym sygnale. Jesli transfer lub instalacja zawioda,
skrypt Windows dodatkowo probuje przywrocic ro osobnym polaczeniem SSH.
Przy niedostepnym SSH wypisuje polecenie do wykonania recznie. Nie moze
zagwarantowac remount po utracie lacznosci, zaniku zasilania lub SIGKILL.
Etapy i wyjscie polecen sa zapisywane lokalnie w build/deploy-evo.log.
Po sukcesie usuwa przeslane pliki tymczasowe; po bledzie zostawia je do analizy.
Nie restartuje Evo automatycznie. Po sukcesie wykonaj restart recznie.
Kazdy pelny build dolacza aktualny deploy-evo.ps1 do build i listy SHA256.

Podglad ostatnich linii logu instalacji:

```powershell
Get-Content .\build\deploy-evo.log -Tail 60
```

Zwykla sesja SSH, np. do pierwszej akceptacji klucza hosta:

```powershell
ssh -o HostKeyAlgorithms=+ssh-rsa -o MACs=+hmac-sha1 root@169.254.199.119
```

## Szczegoly i parametry buildu

Skrypt zawsze wykonuje `make -B all`, a zasoby regeneruje przez
`milestone-7/rhmiapp/make_db.py` w osobnym obrazie `python:3.12-slim`.
Docker moze potrzebowac internetu do pierwszego pobrania tego obrazu.
Zasoby graficzne sa brane z `milestone-7/plugin/res`, nie z wczesniejszych
paczek USB ani z plikow w katalogu glownym repo.

Zrodla i licencja sa kopiowane do kontenera (bez montowania Windows).
Licencja nie trafia do wynikow ani obrazu; kontenery sa usuwane po zakonczeniu.
Wyjsciowe binaria sa sprawdzane pod katem ELF32 ARM little-endian.
Archiwa sa sprawdzane pod katem obecnosci zasobow; powstaje lista SHA256.
Katalog build jest ignorowany przez Git. Pozostale milestones nie sa budowane.
Testy regresyjne z `tests/` nie sa uruchamiane przez `make all` ani ten skrypt.

Parametry opcjonalne: `-ImageName`, `-PythonImage`, `-OutputDirectory`,
`-QnxDirectory`.
Eksperymentalny wyglad widgetu jest tylko na branchu experiment/aa-home-branding.
Przy bledzie kompilacji lub generowania zasobow poprzednie wyniki pozostaja;
nieudana proba moze zostawic katalog `build/.staging-...` do analizy.
