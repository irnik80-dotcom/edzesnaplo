# Edzésnapló

Telepíthető edzésnapló-webapp (PWA) Androidra. Napok külön füleken (Mónika A/B/C felsőtest-terve kezdő tartalomként), sorozatonkénti pipálás, pihenőidő-számláló rezgéssel, napló, grafikonok, kg/font váltás, gyakorlatok és napok szerkesztése. Bejelentkezve az adatok a felhőbe mentődnek (Firebase, ugyanaz a projekt, mint a Presente!-é).

- `edzesnaplo.html`: a forrás (Claude artifactként is fut, ott csak böngészős mentéssel).
- `docs/`: a nyilvános weboldal (GitHub Pages). A `docs/index.html` generált fájl: ha az `edzesnaplo.html` változik, futtasd: `node tools/build-site.mjs` (ez a service worker verzióját is lépteti, így a telefonok megkapják az új változatot).
- `docs/auth.js`: bejelentkezés és felhős mentés (`gym/{uid}` dokumentum + `gym/{uid}/sessions` napló).
- `docs/sw.js`, `docs/manifest.webmanifest`, ikonok: telepíthetőség és offline működés.
- `firestore-gym.rules`: a Firestore-szabályokhoz hozzáfűzendő rész.

## Beüzemelés

### 1. Firestore-szabályok (egyszer)
1. https://console.firebase.google.com → **coniuga80** projekt → **Build → Firestore Database → Rules**.
2. A meglévő szabályokat **ne töröld**. A `firestore-gym.rules` tartalmát másold be közvetlenül a `match /databases/{database}/documents {` blokk záró `}` jele elé (vagyis az utolsó két `}` elé).
3. **Publish**.

A bejelentkezéshez nem kell más: az `irnik80-dotcom.github.io` domain már engedélyezve van a Presente! miatt.

### 2. GitHub Pages
1. **Settings → Pages** → Source: **Deploy from a branch** → Branch: `main`, mappa: **`/docs`** → Save.
2. 1–2 perc múlva: **https://irnik80-dotcom.github.io/edzesnaplo/**

### 3. Telepítés a telefonra
1. Nyisd meg a fenti címet Chrome-ban.
2. Menü (⋮) → **Hozzáadás a kezdőképernyőhöz** / **Alkalmazás telepítése**.
3. Az appban: ⚙ → **Belépés Google-fiókkal** (vagy e-maillel). Mindenki a saját fiókjával lép be, így mindenkinek külön terve és naplója van.

## Használat
- **Edzés:** a nap fülén írd be a súlyt és az ismétlést, majd pipáld ki a sorozatot. A pihenőidő magától indul. A végén **Edzés befejezése**: bekerül a naplóba.
- **Súly frissítése:** ha más súllyal csináltad, az utolsó sorozat súlya lesz a következő alkalom kiinduló súlya. Ha minden sorozatban elérted a tartomány tetejét, megjelenik az **⬆ emelhetsz** jelzés.
- **Szerkesztés:** a nap fülén **✎ Szerkesztés** → gyakorlat módosítása, törlése, sorrend, új gyakorlat. Napokat a ⚙ fülön lehet hozzáadni, átnevezni, törölni.
- **Szülő mód:** ⚙ → **Szülő mód** (csak az adminnál látszik): jelöld be a gyereket, és felül egy koppintással válthatsz a saját és az ő naplója között. Egyszer be kell másolni a Firestore-szabályt, amelyet az app a **Szabály** gombnál megad.
- **Mentés fájlba:** ⚙ → Letöltés / Visszatöltés (JSON).

## Garmin óra (Venu 4 41 mm)
A `watch/` mappa az óra appja (Connect IQ, Monkey C). Letölti a tervet, sorozatonként vezet, számolja az ismétlést (a végén rákérdez, −/+ gombbal javítható), méri a pihenőt, és a kész edzést visszaküldi a naplóba.

1. **Szabályok:** a `firestore-gym.rules` „Garmin óra” részét is másold be a Firestore-szabályokhoz, majd Publish.
2. **Fordítás:** Connect IQ SDK Manager (friss SDK + **Venu 4 41mm** eszköz), VS Code + **Monkey C** bővítmény. Nyisd meg a `watch` mappát, Ctrl+Shift+P: `Monkey C: Build for Device`.
3. **Telepítés:** a kapott `.prg` fájlt USB-n másold az óra `GARMIN/Apps` mappájába.
4. **Párosítás:** napló → ⚙ → **Garmin óra** → Óra összekapcsolása, és a 8 jegyű kódot írd be az órán. Annak a fióknak a tervét kapja, amelyikkel a naplóban be vagy lépve.

A befejezett edzést az óra a telefonon át tölti fel; net nélkül eltárolja és később újrapróbálja. A naplóba akkor kerül be (és a súlyok akkor frissülnek), amikor a naplót legközelebb megnyitod. Az edzés erősítő edzésként a Garmin Connectbe is bekerül.

Az óra nem lép be a fiókba: egy véletlen kulccsal csak a terv másolatát olvassa és a kész edzéseket küldi be. A **Leválasztás** ezt megszünteti.
