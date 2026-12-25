# Waitspan

[English](README.md) · **Svenska** · [Українська](README.uk.md)

Ett tillägg till Koha som visar låntagarna hur länge de troligen får vänta på en
reservation, som ett intervall, till exempel "3-5 veckor". Under utveckling: det
finns ingen utgåva, och tillägget är bara provat på påhittade data.

## Vad låntagarna ser

- **Postsidan:** väntetiden för en reservation som görs nu, under länken för att reservera.
- **När man reserverar:** samma sak för varje titel. Raden försvinner när
  låntagaren väljer ett visst exemplar, en exemplartyp, en exemplargrupp eller ett senare startdatum.
- **De egna reservationerna:** återstoden av väntetiden, räknad från i dag.

Texten följer katalogsidans språk.

## Språk

Engelska, svenska och ukrainska är huvudspråken. Tyska, spanska, franska,
nederländska, polska, portugisiska (Brasilien och Portugal), finska, arabiska,
persiska, hindi och traditionell kinesiska är utkast som ingen modersmålstalare
har granskat ännu. Arabiska och persiska visas från höger till vänster. Alla
andra språk får engelska.

## Inställningar

Inställningssidan öppnas på personalgränssnittets språk. Man kan välja ett annat
på sidan, och valet sparas i en kaka i den webbläsaren. Biblioteket väljer:

- på vilka av de tre sidorna låntagarna ser uppskattningen;
- om de ser den där `OPACShowHoldQueueDetails` döljer kön (ja som standard);
- hur många tidigare fall varje steg kräver, från 30 (standard) till 1000;
- exemplartyper som aldrig får någon uppskattning.

Där det inte finns något ärligt att säga visas ingenting: för lite historik,
inget exemplar som kan lånas ut, en pausad reservation eller en nattlig körning
som inte har fungerat på 30 dagar.

## Så fungerar det

Varje natt anropar Kohas `plugins_nightly.pl` tillägget, som lär sig av
bibliotekets egen historik. En sida frågar sedan tilläggets API, som förenar det
inlärda med kön och exemplaren som de är just då.

1. `History` läser lån, reservationer och exemplar. Den hämtar aldrig låntagar- eller personalnummer.
2. `Timeline` återskapar kön och varje exemplars status för vilken dag som helst.
3. `Model` samlar hur lång tid varje steg tog det senaste året, per exemplartyp:
   lånet, vägen tillbaka till reservationshyllan (transport inräknad), tiden på
   reservationshyllan och att hämta fram ett ledigt exemplar.
4. `Estimator` spelar upp kön framåt många gånger med de tiderna. Intervallet
   går från den 10:e till den 90:e percentilen.
5. `Backtest` uppskattar tidigare reservationer som om det vore dagen då de gjordes, och
   `Calibration` vidgar de nya intervallen efter de fel som hittades.
6. `Storage` sparar resultatet i tilläggets egna tabeller, och `Forecast`
   svarar sidan.

Med färre än 30 tidigare fall för ett steg (biblioteket kan kräva fler) blir det
ingen uppskattning. Bara `History` känner till Kohas cirkulationstabeller; steg 2
till 5 arbetar med rena dagnummer.

## Integritet

- Tilläggets tabeller innehåller antal per exemplartyp ("ett lån på 23 dagar: 14 gånger")
  och inga låntagare, ingen personal, inga titlar, exemplar eller datum för enskilda händelser.
- Listan över egna reservationer lämnas bara ut till den som är inloggad.
- API:et ger hela veckor och aldrig köns längd. Ändå kan ett långt intervall låta
  låntagarna ana att kön är lång, även där `OPACShowHoldQueueDetails` döljer den.
- Besökare som inte är inloggade får svar bara där `RESTPublicAPI` och
  `RESTPublicAnonymousRequests` är på.
- Inga anrop till andra servrar, och ingenting skrivs i Kohas egna tabeller.

## Installation

Det finns ingen utgåva att ladda ner ännu. Den som vill prova tillägget bygger
paketet från detta kodförråd med Node.js 22 eller senare:

    cd frontend && npm ci && npm run build
    scripts/build-kpz.sh  # körs från översta katalogen, skriver dist/waitspan-v0.0.1.kpz

1. Kohaservern behöver Koha 24.11 eller senare och `enable_plugins` satt till 1 i
   `koha-conf.xml`.
2. Ladda upp `.kpz`-filen på sidan för tillägg i Kohas administration.
3. Starta om Plack, så att Koha hittar tilläggets API.
4. Låt `plugins_nightly.pl` köras en gång. Fram till dess ser låntagarna ingenting.

## Utveckling

Kräver Node.js 22 eller senare och koha-testing-docker med den här katalogen
bland sina tillägg.

    cd frontend && npm ci && npm run lint && npm test && npm run build

Inne i containern:

    dev/check.sh          # perltidy, perlcritic, enhetstester
    cd /kohadevbox/koha && perl misc/devel/install_plugins.pl
    prove -I<this directory> <this directory>/t/db_dependent
    perl misc/cronjobs/plugins_nightly.pl

Generatorn skriver en påhittad historik till databasen och vägrar köra på en
databas med fler än 200 riktiga låntagare.

    perl dev/generate_history.pl --test-database --seed 2
    dev/backtest.sh       # hur ofta låg den verkliga väntetiden i intervallet?
    dev/scenarios.sh      # alla scenarier, rapporter i results/

GitHub Actions gör samma kontroller, bygger `.kpz`-filen och testar den i Koha:
utvecklingsversionen, de två nyaste stabila serierna och den äldsta som stöds.

## Kända begränsningar

- Historiken är syntetisk. Dess beteende (tidiga, sena och förlängda lån, extra
  exemplar, förlorade exemplar, transport, avbeställda, pausade och ej hämtade
  reservationer) är påhittat, så träffsäkerheten säger ingenting om ett verkligt bibliotek.
- Koha sparar inte när en tidigare reservation var pausad.
- Reservationer som lånats ut utan att passera reservationshyllan saknar
  `waitingdate` och räknas inte med i kontrollen.
- Med flera exemplartyper på en titel räknas bara den vanligaste.
- Cirkulationsregler, stängda dagar, reservationsgrupper och `decreaseLoanHighHolds`
  ingår inte i modellen.
