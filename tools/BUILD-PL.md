# Budowanie Milestone 7 na Windows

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

Pelny build:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "C:\Users\pawel\Developer\Supra-iDrive6-Android-Auto\tools\build-all.ps1"
```

Domyslny katalog wynikowy to `build` w katalogu repozytorium:

```text
build/
  install.sh
  nbt-aad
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
  legacy/
    libhmiaad.so
    plugin_check
    NbtAadPlugin.xml
```

Do aktualnej instalacji potrzebne jest szesc plikow aplikacji i install.sh.
Skopiuj caly katalog build na USB i na hu-omap jako root wykonaj:

```sh
sh /mnt/umass00100t12/build/install.sh
```

Podstaw rzeczywisty punkt montowania pendrive. Install.sh moze tez lezec
obok katalogu build i sam go znajdzie. Opcjonalny argument wskazuje inny
katalog z plikami; wzgledne sciezki sa wzgledem katalogu install.sh.
Instalator zachowuje kopie *.old-<PID>, wymaga restartu po DONE i zachowuje
istniejaca konfiguracje. Uzywa mount, mkdir, cp, chmod, mv i polecen powloki.
Nie sprawdza sum ani nie wycofuje calej instalacji po bledzie pozniejszego pliku.

Alternatywne XML sa kopiowane pod wlasnymi nazwami, bez ich aktywowania.
Pliki home-label.txt (jesli jest w danej rewizji zrodel) i home-icon.png sa
zasobami skrotu. Instalator je kopiuje i automatycznie tworzy
/opt/aa/home-shortcut.enable przy instalacji i aktualizacji.
Na develop skrot zachowuje fabryczna grafike i napis Apple CarPlay.
Instalator nie zmienia plikow fabrycznych widgetow.
Narzedzia mozna opcjonalnie zainstalowac do /opt/aa/tools:

```sh
sh /mnt/umass00100t12/build/install.sh --with-tools
```

Starszy plugin z legacy/ oraz metadane buildu i sumy kontrolne pozostaja na USB.
Skrypt nie uruchamia narzedzi testowych.
Build nie wykonuje zadnych operacji na samochodzie.

Wysylanie i instalacja przez SSH z Windows (bez pendrive):

```powershell
.\build\deploy-evo.ps1
# Inny adres lub klucz SSH:
.\build\deploy-evo.ps1 -EvoHost 169.254.199.119 -IdentityFile C:\sciezka\id_rsa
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
