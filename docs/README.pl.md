# Afinia Label na Macu · L801 Studio

[Strona projektu](https://afinia-label-mac.pages.dev) · [English](../README.md)

Na co dzień pracuję na Macu z procesorem Apple Silicon. Tylko do drukowania etykiet na Afinia L801 musiałem uruchamiać drugi laptop z Windowsem. Nie znalazłem sterownika dla mojego Maca, więc powstało L801 Studio.

Aplikacja otwiera PDF, pokazuje podgląd i wysyła wydruk bezpośrednio do drukarki przez Ethernet. W bibliotece można zapisać sam format, zestaw ustawień albo etykietę z kopią PDF-u. Przy następnym zamówieniu wystarczy wybrać ją z listy. Drukowanie odbywa się w aplikacji. Program nie dodaje drukarki do systemowego okna drukowania.

![Podgląd wydruku próbnego w L801 Studio](proof-pl.png)

## Zgodność

- Obsługiwany jest oryginalny model **Afinia L801** w sieci lokalnej. Można zapisać kilka drukarek.
- Wymagany jest **macOS 14 lub nowszy**. Aplikacja zawiera wersje dla Apple Silicon i Intela. Testy wykonano na Apple Silicon.
- Prędkość wynosi 6 IPS. Dostępne są formaty 100 × 150 mm, 110 × 365 mm i własne rozmiary, pięć profili, druk bez marginesów, przesunięcia obrazu, korekty noża i formularza oraz tryby Roll to Roll i Print and Present. Ten ostatni działa dla długości do 203,2 mm.
- Interfejs jest dostępny po polsku i angielsku. Język można zmienić w ustawieniach.

Projekt jest eksperymentalny. Wcześniejsza wersja silnika drukowała na fizycznej L801. Wersję z publicznego repozytorium porównano z nią w testach offline.

## Uruchomienie

Jeśli brakuje narzędzi programistycznych Apple, uruchom w Terminalu `xcode-select --install`. Po instalacji wykonaj poniższe polecenia.

```sh
git clone https://github.com/bojar90/afinia-label-mac.git
cd afinia-label-mac
./Mac/build.sh
open "Mac/L801 Studio 0.7.app"
```

Gotową aplikację można przeciągnąć do folderu Aplikacje. Do kompilacji i testów nie potrzeba plików producenta, Windowsa ani Pythona.

## Pierwsza etykieta

1. Podłącz L801 przez Ethernet. Mac i drukarka powinny być w tej samej zaufanej sieci. Sprawdź w przeglądarce, czy pod lokalnym adresem IP urządzenia otwiera się panel drukarki.
2. Przeczytaj [informacje o licencji](#licencja). Pobierz [pakiet L801 Driver & Firmware — All files v16.2.2](https://afinialabel.com/product-support/l801-support/). Wybierz **Importuj ZIP lub folder** i wskaż pobrane archiwum albo rozpakowany katalog. Import jest jednorazowy. Nie trzeba uruchamiać instalatora Windows ani aktualizować firmware.
3. Podaj adres IPv4 drukarki i kliknij **Sprawdź**. Jeśli system zapyta, zezwól aplikacji na dostęp do sieci lokalnej. Zweryfikuj identyfikator, podaj nazwę i wybierz **Dodaj i wybierz**.
4. Ustaw format i profil zgodnie z założoną rolką. Zacznij od jednej etykiety próbnej. Sprawdź kolory, skalę i krawędzie. Na nowym Macu wszystkie korekty zaczynają się od zera.
5. Otwórz PDF w docelowym rozmiarze. Pierwsza liczba to szerokość rolki. Dla projektu poziomego 365 × 110 mm na rolce o szerokości 110 mm wybierz 110 × 365 mm. Aplikacja automatycznie obróci pasującą stronę.

![Konfiguracja profili druku i dodawanie urządzenia](setup-pl.png)

Program odczytuje angielską stronę statusu drukarki przez HTTP i wysyła zadania na port TCP 9100. Oba połączenia są nieszyfrowane. Jeśli wysyłka zostanie przerwana, sprawdź stan drukarki przed ponowieniem zadania.

## Inne modele i rozwój

Zgodność L801 Plus, L801 Pro, L701 i L901 pozostaje niepotwierdzona. Aplikacja odrzuca inne modele. Jeśli chcesz zgłosić nowy model, [utwórz zgłoszenie](https://github.com/bojar90/afinia-label-mac/issues). Podaj model, wersję firmware, sposób połączenia i rozmiar etykiety. Pomiń adres IP, identyfikatory, numery seryjne, projekty klientów i pliki producenta.

Polecenie `./Mac/test.sh` sprawdza aplikację offline na wygenerowanych danych. Nie wysyła zadań do drukarki. Po kompilacji `./Mac/package.sh` tworzy DMG w folderze `output/`. Domyślny podpis jest lokalny, bez notaryzacji Apple. [Informacje Apple o otwieraniu aplikacji](https://support.apple.com/pl-pl/102445).

## Licencja

Kod projektu udostępniam na [licencji MIT](../LICENSE). Projekt jest niezależny od Afinia Label, Microboards i Memjet.

Repozytorium nie zawiera instalatora, firmware, profili ICM ani próbek PRN. Aplikacja odczytuje pięć plików ICM z własnego pakietu użytkownika. Przekształca tablice kolorów i rastra do formatu drukarki, po czym zapisuje wynik lokalnie. Oryginały pozostają bez zmian. Dane aplikacji znajdują się w `~/Library/Application Support/L801 Studio/`.

Licencja MIT nie obejmuje plików producenta. Samodzielne pobranie pakietu nie rozstrzyga, czy wolno przetwarzać jego zawartość. Sprawdź warunki licencji dołączonej do pakietu, zwłaszcza punkty 3 i 6. Korzystaj z importu w zakresie swoich uprawnień. W razie wątpliwości zapytaj właściciela praw. Nie publikuj profili, wygenerowanych tablic ani plików PRN.
