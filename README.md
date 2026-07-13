# Bundler

Egyszerű Windows-os PowerShell alkalmazás, amely több fájlból és mappából egyetlen `bundle.txt` fájlt készít.

Kifejezetten webfejlesztők számára készült, hogy egy teljes projekt vagy annak egy része egyszerűen megosztható legyen AI eszközökkel (pl. ChatGPT).

## Funkciók

- Fájlok és mappák hozzáadása
- Automatikusan kihagyja a gyakori felesleges fájlokat és mappákat
- Csak a beállított forráskód fájlokat gyűjti össze
- Az összes fájlt egyetlen UTF-8 bundle fájlba menti
- Megjegyzi a korábbi beállításokat

## Használat

1. Indítsd el a `Bundler.bat` fájlt.
2. Adj hozzá fájlokat vagy mappákat.
3. (Opcionális) Válaszd ki a kimeneti mappát.
4. (Opcionális) Adj nevet a bundle fájlnak.
5. Kattints a **Bundle készítése** gombra.
6. A létrejött bundle fájlt töltsd fel ChatGPT-be vagy más AI eszközbe.

## Követelmények

- Windows
- PowerShell 5.1 vagy újabb
