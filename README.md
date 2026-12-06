# FKND Navi

Free truck navigation for iOS. Routes use the TomTom free tier. Traffic incidents come from NDW. Speed cameras, truck parkings and low-emission zones come from OpenStreetMap. The map is Apple MapKit.

Set your own TomTom key in **Instellingen**. Nothing in this repository contains a key.

```bash
bash scripts/package-unsigned-ipa.sh
```

The unsigned IPA is written to `build/unsigned/TruckNav-unsigned.ipa`. The bundle id is `nl.foxylouise.trucknav`.
