# Changelog

## [0.1.8](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.7...v0.1.8) (2026-12-03)


### Features

* **auth:** add the Clerk iOS SDK and start it at launch ([8075727](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8075727c5b3a78308636c0f43a1dc7b6e916a12f))
* **auth:** claim the Clerk web credentials domain ([897f4aa](https://github.com/AnyRouterHQ/AnyRouterApp/commit/897f4aae856ca3c0e40d2ef08e25024099893607))
* **auth:** sign in with Clerk and mint the device key with its session ([baf190b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/baf190b89e69697d7aff8495ca2c8271ea6321c4))
* **ui:** one quiet line for a model switch, thinking and mode change ([f471ee5](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f471ee589de1757c23c349f9c66a7088346c9821))


### Bug Fixes

* **auth:** start Clerk on the main actor ([9922e73](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9922e735f534407954268f3c2bf015c6e7cad1b2))
* **ci:** drop associated-domains from the ad-hoc copy with PlistBuddy ([95b2bf2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/95b2bf25d3d98b77cca2b1c3391bb091b93f0693))
* **ci:** TestFlight signing turns on the App ID capabilities the app claims ([577b099](https://github.com/AnyRouterHQ/AnyRouterApp/commit/577b099b907ab5559f1fa6e2bdd6583443dd0403))
* **ui:** launcher rows wrap, large text keeps the greeting, tests skip the Chat/Task switch ([10355c6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/10355c62305f1bcf63643c794446be5355e98278))

## [0.1.7](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.6...v0.1.7) (2026-12-03)


### Features

* **ui:** larger, cleaner icons on the reply footer ([8d573e4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8d573e43af34ad39aa66a9a492d76d8baf8584f9))
* **ui:** the empty chat lists suggestions over a Chat and Task switch ([6c507b8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6c507b885dea7309e73e46447cbfb5cf9c806864))


### Bug Fixes

* **app:** App Store review fixes for purchases, account deletion and cloud consent ([290478d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/290478dd58aa0c60759206d0e5d32e376ea7470c))
* **app:** drop the Get credits link and show Delete Account in Settings ([ac65b01](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ac65b01491f114ac3e24245f9a33e0b4868d28b1))
* **local:** keep the uncensored Gemma build in the development catalog ([4d1d36f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4d1d36f8ca3d4daf8cd2a11e55c91f81761bdb66))
* **ui:** bold next to curly quotes and colons renders, streamed text flows at a steady pace ([c395e9c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c395e9c5966b2994e39f3d2b15e5f527b30153b5))
* **ui:** show the whole chat title and plain words in follow-up chips ([51d0879](https://github.com/AnyRouterHQ/AnyRouterApp/commit/51d08795b179ab1154218abdaaca8fd7c22d6a7b))
* **ui:** the chat title and model name fill the bar up to the right buttons ([15ed448](https://github.com/AnyRouterHQ/AnyRouterApp/commit/15ed448a387b46f426d3ee308d28d678cd9112c1))


### Refactoring

* **ui:** the reply footer uses the shared Copy button ([e28141f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e28141f2356a0023ba4bda4db1b50d08794737af))

## [0.1.6](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.5...v0.1.6) (2026-12-02)


### Bug Fixes

* **ui:** keep the welcome model mark next to its name ([#71](https://github.com/AnyRouterHQ/AnyRouterApp/issues/71)) ([33d8e7c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/33d8e7cc839c62891c7c03282688e20146293bdd))
* **ui:** size the chat title from the gap before More ([#70](https://github.com/AnyRouterHQ/AnyRouterApp/issues/70)) ([5911d10](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5911d10fad605039c01b1381ae132100ceada687))

## [0.1.5](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.4...v0.1.5) (2026-12-01)


### Bug Fixes

* **ui:** truncate the chat title before the More button ([2e71d20](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2e71d203e9e3bfd2d1279db381d21889eb0a08af))

## [0.1.4](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.3...v0.1.4) (2026-12-01)


### Features

* **app:** follow-ups, an Apple mark, and the download bar under the nav bar ([909770a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/909770a1d4edccc81397d08b8d27f0d67246d425))


### Performance

* **apple:** an Apple chat keeps its session and prewarms it (agent v2 U15) ([#54](https://github.com/AnyRouterHQ/AnyRouterApp/issues/54)) ([8ad0592](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8ad0592818c9b810d00a42a5b24228f794a52606))

## [0.1.3](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.2...v0.1.3) (2026-11-30)


### Features

* **local:** offer the 2-bit Inkling file beside the 1-bit one ([d971631](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d971631e1e5b9e49595833f630cfad49e1d5e8b6))


### Bug Fixes

* **app:** decode once, refresh on return, wrap large text ([f391d95](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f391d950f06eb21856f7b7e319207e1347f9248a))

## [0.1.2](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.1...v0.1.2) (2026-11-30)


### Features

* **hub:** keep the app usable while a model downloads ([7b2d80f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7b2d80fc93b12254c6429e5e6373a77eda29354a))
* **local:** fit models on iPads and Macs past 16 GB ([0317092](https://github.com/AnyRouterHQ/AnyRouterApp/commit/03170924f78b344757da9b1ded8dade527c9c8d8))
* **local:** size tools to the model and add a workspace ([6ead554](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6ead554eb9d5bf59c3b7f7b2b755190ef7e7723a))

## [0.1.1](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.0...v0.1.1) (2026-11-30)


### Features

* **settings:** Diagnostics says whether the install has the large address space ([#56](https://github.com/AnyRouterHQ/AnyRouterApp/issues/56)) ([06b6dcf](https://github.com/AnyRouterHQ/AnyRouterApp/commit/06b6dcf0d31f9b6d63738f06d970248503abd444))
