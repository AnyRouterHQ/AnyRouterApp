# Changelog

## [0.1.29](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.28...v0.1.29) (2027-01-02)


### Features

* **auth:** add Sign in with Apple entitlement and App Store release tooling ([#130](https://github.com/AnyRouterHQ/AnyRouterApp/issues/130)) ([33ad44a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/33ad44a6ae75b976838c41673eb45b79576adfc4))
* **chat:** show a rocket going round a dial while a model gets ready ([#128](https://github.com/AnyRouterHQ/AnyRouterApp/issues/128)) ([c6ba18f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c6ba18ffb74bc817c5a46039321364898c9c5a6f))

## [0.1.28](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.27...v0.1.28) (2027-01-02)


### Bug Fixes

* **ui:** keep every prompt that nobody sent out of the user's messages ([#120](https://github.com/AnyRouterHQ/AnyRouterApp/issues/120)) ([#125](https://github.com/AnyRouterHQ/AnyRouterApp/issues/125)) ([b96156d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b96156db1740f4bd34d20f20bff8833c2a39a8bd))

## [0.1.27](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.26...v0.1.27) (2027-01-02)


### Bug Fixes

* **ui:** show the catalog's logo for a provider without a bundled one ([4f17e78](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4f17e78e662f4bc4407d9fe9cf6d5e4d50a0fe80))


### Performance

* **remote:** ask for the catalog fields the app reads, and only when they changed ([c701945](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c7019458c8716173c3d58df96262d90059e75516))

## [0.1.26](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.25...v0.1.26) (2027-01-02)


### Bug Fixes

* **ui:** keep tasks that wait for you in Today, and a readable task header at large text ([0021df5](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0021df53addf0e6d5ba3091dd471137ef575ae2e))
* **ui:** keep the pages of an area off the chat on iPad ([ee810ab](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ee810ab78783927dbce64904e3880ab1ee451dfa))
* **ui:** open the chat of a bot's run and the artifact itself from Search ([87d2c14](https://github.com/AnyRouterHQ/AnyRouterApp/commit/87d2c14d52d89932ee8b8dd1c8321d2346b7880b))


### Performance

* **core:** load the cloud catalog once per refresh ([4885999](https://github.com/AnyRouterHQ/AnyRouterApp/commit/48859990c5956d80bb1c29845679a0671fcd70fe))

## [0.1.25](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.24...v0.1.25) (2027-01-01)


### Bug Fixes

* **remote:** show no purchase link in server error messages ([357828a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/357828a0d38736be967b1e7bc8d825f2043b0142))
* **ui:** search the speech language packs, your languages first ([#121](https://github.com/AnyRouterHQ/AnyRouterApp/issues/121)) ([86bef35](https://github.com/AnyRouterHQ/AnyRouterApp/commit/86bef352f4f0ef8afcd9b14f231d35584a68bad8))
* **ui:** show a bot's scheduled run as one quiet line ([#120](https://github.com/AnyRouterHQ/AnyRouterApp/issues/120)) ([17a842e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/17a842e1d97e05ee843e18df6b1f14dfe528132e))

## [0.1.24](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.23...v0.1.24) (2026-12-31)


### Features

* **ui:** add Everything and recent chats to the root menu ([#109](https://github.com/AnyRouterHQ/AnyRouterApp/issues/109)) ([8d145b8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8d145b8d5394c708dc176d74ca32f04fafcaed64))
* **ui:** give Tasks and Make the status groups, search and sort of a proactive agent app ([#109](https://github.com/AnyRouterHQ/AnyRouterApp/issues/109)) ([9a0a2d4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9a0a2d4c44e86b78b244d11c6c832c13416cd5be))


### Bug Fixes

* **ui:** align shell state with the new tabs, menu and search ([34a269a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/34a269ac9cecedac9865cab7232bd02d5130f38f))
* **ui:** defer sheets after the root menu closes and wire Search tab focus ([d9c3911](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d9c3911cc18a0413820584729bc08e2689a57cbd))
* **ui:** use a typed closure for unified search matching ([5f95663](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5f956637b3e41f650e8722da1f560850918bceae))


### Refactoring

* **ui:** reshape the compact root into Chat, Tasks, Make and Search ([#109](https://github.com/AnyRouterHQ/AnyRouterApp/issues/109), [#117](https://github.com/AnyRouterHQ/AnyRouterApp/issues/117)) ([d4571d3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d4571d3e104e4fbd1eb8303c2a82eb40983d09c4))

## [0.1.23](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.22...v0.1.23) (2026-12-31)


### Features

* **local:** add TinyASR as an optional dictation engine ([#118](https://github.com/AnyRouterHQ/AnyRouterApp/issues/118)) ([ee5a178](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ee5a178885d702bc5a441e867476a6f472ee443b))
* **ui:** a face for Bots instead of the magic wand ([#112](https://github.com/AnyRouterHQ/AnyRouterApp/issues/112)) ([4cc97bb](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4cc97bbe3af69891aa0a3bd35a014692ead6dad4))
* **ui:** choose models as Cloud or On Device ([#114](https://github.com/AnyRouterHQ/AnyRouterApp/issues/114)) ([6c1c5a4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6c1c5a4354a9d902a33632c59efe56a1ca25f307))
* **ui:** press and hold the Bots tab to open a bot ([#112](https://github.com/AnyRouterHQ/AnyRouterApp/issues/112)) ([4a174f4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4a174f4230481cc923fc50a8caf2658777d9fe1a))
* **ui:** see one calm line while tools work, details on a tap ([#113](https://github.com/AnyRouterHQ/AnyRouterApp/issues/113)) ([9db19a2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9db19a292016cde5b5ba3f372815823459160578))


### Bug Fixes

* **app:** keep Find Chats when the system Find menu is removed ([00e67a4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/00e67a46b66ab85fb560e8a79545a1a2386d8388))
* **chat:** close the duration function ([8283808](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8283808f5203c9a93446c1d66f9427ea912e62c7))
* **mcp:** search the web instead of guessing addresses ([#113](https://github.com/AnyRouterHQ/AnyRouterApp/issues/113)) ([440d18f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/440d18f2e4403ef28965340f4711145bf6c8ca65))
* **ui:** the permission card stays above the message field ([#113](https://github.com/AnyRouterHQ/AnyRouterApp/issues/113)) ([d93226e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d93226e6782642774b1d8baa1809a21de5375b5a))

## [0.1.22](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.21...v0.1.22) (2026-12-25)


### Features

* **app:** keep a scheduled bot quiet when there is nothing new ([b335594](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b335594f9d6e707339139697e575535ef7bd76df))
* **app:** let a bot plan its own one-time follow-ups ([b335594](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b335594f9d6e707339139697e575535ef7bd76df))
* **app:** let a task you started make its artifacts without asking ([b335594](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b335594f9d6e707339139697e575535ef7bd76df))
* **app:** make bots shorter, more direct and aware of the open work ([b335594](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b335594f9d6e707339139697e575535ef7bd76df))
* **tasks:** add a Tasks tab, where bots work on tasks and show their results ([b335594](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b335594f9d6e707339139697e575535ef7bd76df))


### Bug Fixes

* **app:** give the iPad detail stacks one path type so a switch does not crash ([a1fce8d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a1fce8d68de6e166a947f2285639712509011831))
* **app:** let Command F open Find Chats on iPad ([5d255dc](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5d255dc6e848e3184e368478515f690277b8f7f9))
* **app:** show a row's whole second line above the default text size ([03a5946](https://github.com/AnyRouterHQ/AnyRouterApp/commit/03a5946607ac58b355c7442a42eed7bcc29d0b11))

## [0.1.21](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.20...v0.1.21) (2026-12-25)


### Features

* **app:** ask before the first message to Apple's cloud model ([0d34a76](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0d34a7658f5994db3e84d2474d3e6fb46d63a97d))
* **app:** bots answer short and know their schedules ([a9126ef](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a9126efdce4129bae75e034a4eb28078e9731e21))
* **app:** move Models from the tab bar into Settings ([58fe342](https://github.com/AnyRouterHQ/AnyRouterApp/commit/58fe342f93b234cba12735796f768f47ca68fadf))
* **app:** say when a bot has finished a run in the background ([fac6a0d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fac6a0de2badfe91721e9605ae5042ac05416b6d))
* **app:** show the account on the Settings tab ([29ea0d0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/29ea0d02e89a375bc760efd5e72f975ee7335d18))
* **ui:** iPad sidebar with the areas, every chat, search and the account ([8ad0c82](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8ad0c82f7e99b517c1fd74f6177390f86632ca4e))
* **ui:** lists beside the iPad sidebar are a 640 pt column ([7d487b0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7d487b05fcf54d9174ecd99c7c4f58398a495224))
* **ui:** one activity line for the thought and the tools of a reply ([d0f11d9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d0f11d9a98a55c034efa327fe13b82a58bcf457e))
* **ui:** one sign-in card on the signed-out pages ([f93ad16](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f93ad164293cb252dbf987b52e525d47821b2dfe))
* **ui:** search the chat list in the list itself ([c486311](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c48631135c1fed218cbba5fecc5e566ca1b7a4cb))
* **ui:** Settings in three short groups, with an account page and a Haptics switch ([fa45492](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fa45492a3c702929a433387addc74ebfabd84f00))
* **ui:** the + menu is Photos, Camera, Files, Tools and More ([519691a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/519691afebe022d3dc43b029385e1534d08abfb9))
* **ui:** the first launch opens straight into a chat ([790fb09](https://github.com/AnyRouterHQ/AnyRouterApp/commit/790fb09479d2b1ae3d5125b1e0385e74f2a9c7b6))
* **ui:** the model picker has three scopes, Cloud, On-device and Local ([1dba2be](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1dba2be863ea537436cd1017f23d363ca9a4478f))
* **ui:** the Models tab shows this device, downloads with pause, then Hugging Face ([639a0e5](https://github.com/AnyRouterHQ/AnyRouterApp/commit/639a0e5d0e0bfacb2b6c4ffeffcb046dccf793ac))
* **ui:** the pointer highlights the rows of a reply that open ([34de85f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/34de85f99301d77574a16fa99b08ffd83dd74b87))


### Bug Fixes

* **app:** ask before every first send to a cloud model ([5965f0a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5965f0a6b571a5603f468f77c256b1595772cf18))
* **app:** ask before the first decision goes to AnyRouter ([a448340](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a448340e3210b8c16d76709b18a5695e54936aa7))
* **app:** keep the account picture out of the web cache ([37d3583](https://github.com/AnyRouterHQ/AnyRouterApp/commit/37d35833294f5c162060d1b684c7f1a73c28e4ac))
* **app:** keep the finished-run note passive and clear it when the app opens ([f273b2e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f273b2ed820fea90bbec795a537e9c26b4a89496))
* **app:** make a warning the button that fixes it ([1520a9d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1520a9dcd4558719f06aa35646c2126a11e8cedb))
* **auth:** keep no new session beside an old key ([8033156](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8033156348a6dc679d8647fccd19bad3a4b20c40))
* **auth:** let a sign-out win over a late key ([a922402](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a922402a914b330388324e0ba2fdcd81f5b52ebb))
* **auth:** let a sign-out win over a silent renewal ([1a53bba](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1a53bbaf9118cbfaa99836aa51c8e3dae45a7600))
* **ui:** Cmd K over an iPad area, and the keyboard in an upright window ([e083d76](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e083d7640c0c89202fcc6daf83a2cd56011004fb))
* **ui:** keep an unfinished Extract or Paper on iPad ([a5d343b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a5d343bae6d9beb01d15c68caa1926aa63dd85eb))
* **ui:** keep the system margin where a list is only just wider ([ec217ec](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ec217ecbd1855fc8c27c165a8fb865b33850a112))
* **ui:** Private Cloud Compute is a cloud model everywhere ([f5b79e3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f5b79e303691a328e7a7e5cbaa48bc268f63b93e))
* **ui:** the start buttons stay at the largest text sizes ([b6878b9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b6878b9e1ab2162fcd3d16aff8e9cf3d6dec124f))
* **ui:** the start buttons wait for every model list ([126a62d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/126a62dcb01cfcb71743ae79e4e6eaec2bd89ba0))


### Refactoring

* **ui:** the shell no longer tracks a sidebar drawer ([3806895](https://github.com/AnyRouterHQ/AnyRouterApp/commit/38068954ce761073af6bad160f30f4a60b9bcd35))

## [0.1.20](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.19...v0.1.20) (2026-12-25)


### Features

* **chat:** change the app by asking, behind a switch that is off ([09e5d4b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/09e5d4bee0340b1feb29c10d8d1473debfe99037))
* **chat:** choose the mode, thinking and tools in one Mode menu ([173dc5b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/173dc5ba7f59eb5b248dbd99c157f7ebb5135351))
* **chat:** make the Thinking switch change how the model answers ([de72b11](https://github.com/AnyRouterHQ/AnyRouterApp/commit/de72b11934692853eef5ed01eccbab7068d08cb6))
* **chat:** run slash commands from the message field ([d0323df](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d0323df97aa4e7a34476624c8e8eb360a3c83e96))
* **chat:** save who wrote a message ([13250c8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/13250c8cd7bbece833a6527677d766332eee9b3d))
* **chat:** show a compaction as a note with Undo, and say when one comes next ([16b2329](https://github.com/AnyRouterHQ/AnyRouterApp/commit/16b232987f821a07dba0ab75c7752b379638517f))
* **chat:** show what fills the context and take parts out ([cf6ed18](https://github.com/AnyRouterHQ/AnyRouterApp/commit/cf6ed1836a3ae7796363d9a3a9c5d500f682b510))
* **ui:** show changes of the app in the reply, with Undo ([97f91f2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/97f91f2bdd1dac4eef4799be6534e535bed54238))


### Bug Fixes

* **app:** a tap keeps the keyboard that it opened ([4758d8b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4758d8baf5dff33c954e57d27bc1cc919d87b7bd))
* **app:** one tap is enough for Save in an alert and for a row under the keyboard ([4a134e5](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4a134e5fbc9f74062febb4ce250e9420ed064132))
* **chat:** ask again for a change that waited when its chat is opened anew ([4cf3cb3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4cf3cb322a285eeab1df79f18e6929b344c96b65))
* **chat:** ask before a change when a memory, a note or a skill holds words of others ([b20afe1](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b20afe1c4ae3b30002230e512c8a2b9a45707eab))
* **chat:** dictated words are never a command, and a new chat saves its model at once ([9682bcc](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9682bcc652c50fecd76e33270a0766f69975e658))
* **chat:** hold the space before a tool call for the next round ([c69da15](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c69da15da6c443238e91b41532af5b787a789c75))
* **chat:** keep a no through the second try after a compaction ([ff629e4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ff629e4287107917802d7e45ed222a4449990737))
* **chat:** keep a tool call that a device model wrote inside its thinking ([689ba3d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/689ba3d90e3ca7a1cdffb771ad4ffbc786ebb1cc))
* **chat:** keep the default model when one chat changes its own ([0a35c66](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0a35c66d82dd9bdb90aa11adfbc206cd05e66825))
* **chat:** say so when thinking used the whole reply ([2dfd8d4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2dfd8d490e3605ab76a20199c1b2560e1c974fe3))
* **chat:** scroll to the note by its id and name the pick of the command list ([a4703e6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a4703e6e7eae08ab15c68893c60df3121eae7f46))
* **chat:** show Context once the models of a restored chat are listed ([a40a6bf](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a40a6bf539585f1149123445429df0475f138998))
* **ci:** hold a release while a TestFlight upload is still queued ([15553a6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/15553a6086a76e519603c0bd236c790b583a6b84))
* **ci:** point the UX owners map at the current bot screens ([3d7b82d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3d7b82dae48ae1aef76f2a94751f0ef7dd69c048))
* **core:** count the hidden code points of a paste ([549cd30](https://github.com/AnyRouterHQ/AnyRouterApp/commit/549cd3080b8414f2b0d3edef7f85c6e69a8f3e43))
* **design:** make Settings icons, trace rows and row arrows easier to see ([7139f8f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7139f8f31fb6938be671cc4f7f0cb83fe36b7e4e))
* **design:** show all of a row's second line at large text sizes ([bd9dd42](https://github.com/AnyRouterHQ/AnyRouterApp/commit/bd9dd4247c73c97b874f1bb28f9f49fa46ec0018))
* **ui:** show all six commands of the / list at once ([61f30bb](https://github.com/AnyRouterHQ/AnyRouterApp/commit/61f30bb2d30a1fb7c2384c02b911ad137b80c2ab))
* **ui:** the language name of a code block is not a tap target ([82615b3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/82615b31b27d81f9be77d56713a35cf902f2b7c8))
* **ui:** the language name of a code block is one element of 44 points ([76cf9ba](https://github.com/AnyRouterHQ/AnyRouterApp/commit/76cf9ba437e3580a6f95267ee045c491c0c41067))
* **voice:** allowing speech recognition no longer crashes the app ([4899f9e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4899f9e4b10935d13d159fe5ad912e7e781ff4e8)), refs [#104](https://github.com/AnyRouterHQ/AnyRouterApp/issues/104)


### Refactoring

* **ui:** voice engine rows keep their own identifier ([d919559](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d919559cdd856ff18610431bd9171ea46fdf43fe))

## [0.1.19](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.18...v0.1.19) (2026-12-23)


### Bug Fixes

* **app:** a message to one bot shows its text as written ([ddd1d55](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ddd1d55f91b8180910b76154ba94e09756226a60))
* **app:** follow-up chips read a card as its words and skip a failed reply ([5731476](https://github.com/AnyRouterHQ/AnyRouterApp/commit/57314763f8b938851253aeec26f98ff763912d41))
* **app:** the bot whose name was typed exactly answers ([3d7813b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3d7813b151d9b567e370bf936d9969ba7103d291))
* **app:** the sheets of a channel keep what they were opened for ([d6f8021](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d6f8021200f160db7d2659723fca315e49ea0282))
* **ui:** name the switch for the device's tools in plain words ([0b12fb6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0b12fb6aa5b288da6dd1b3abea8b74471423c350))
* **ui:** preset rows never overlap and the start screen fits the largest text ([e092c9a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e092c9a7c05a697f69e7e684e2ed22196f51e4e0))
* **ui:** the download banner wraps instead of cutting its title ([423b78c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/423b78c87c21a947f212971587034d9a906fd58f))
* **ui:** trace rows, the iPad sidebar and the bottom bar hold large text ([eeeddeb](https://github.com/AnyRouterHQ/AnyRouterApp/commit/eeeddebe50a54bd3ee16c427b1d9606a7becbea0))


### Refactoring

* **app:** a question from a channel says which channel it is ([ce6916b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ce6916b1bb90a9ecb9e82d1c620f907adc8a1cba))
* **app:** a shared chat can name who wrote an answer ([e8454b5](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e8454b59f71ffd32fdae669a383c71a0916c7a80))
* **app:** the screens of channels, still hidden ([bcdf22c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/bcdf22c2e43642f066e9e85fdd2ca2994aadc4db))

## [0.1.18](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.17...v0.1.18) (2026-12-22)


### Features

* **app:** a bot's chat shows the bot, and a tap on it opens its page ([b0e6af7](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b0e6af7d7aef57da94c436e83fed711460f5a8b2))
* **app:** a card for news, with only pages the reply's search found ([3fee326](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3fee326f3b4780cb0013b9671373e84cc05b99d3))
* **app:** a chat that waits for your answer says so in the list ([30a92ef](https://github.com/AnyRouterHQ/AnyRouterApp/commit/30a92ef4bd06b5b0e5dcd2ea464234b49e493334))
* **app:** a quiet row under a reply, one line of steps, and no swipes on chats ([e139825](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e13982566355d7bcb296b6870c80199c838e754b))
* **app:** a tab for bots, with the number that need you ([49cf9cc](https://github.com/AnyRouterHQ/AnyRouterApp/commit/49cf9cc4f038c9b8da1a88868c95c3debdb0d65b))
* **app:** ask before a form with unsaved text closes ([d7a82d2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d7a82d2299cf953226a583d11a0fe9a33e81c780))
* **app:** ask before a notification or a link closes unsaved text ([d9ed929](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d9ed9299991fdcb78e67167dc72b2beb12a96381))
* **app:** cards for a chart, key figures, a draft and a timeline ([1f5022b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1f5022ba9c29588a9d46488acce2ee82cb5eadae))
* **app:** cards in replies: a list to tick, a question to tap, a table ([c8fa954](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c8fa954b71e31e8e7538bd07dcfa99a94ea82264))
* **app:** cloud models know the cards, and a card reads as its words elsewhere ([cfb1935](https://github.com/AnyRouterHQ/AnyRouterApp/commit/cfb1935354a3cb3677d438e855dccc4a666e3254))
* **app:** keep what you wrote in each chat until you send it ([24dfde3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/24dfde33c574dc719abf86f06664f6f8f22368d1))
* **app:** let a reply go on when you leave its chat ([02b9963](https://github.com/AnyRouterHQ/AnyRouterApp/commit/02b9963ee99eb2e389a36f04b47920acf91184f7))
* **app:** long press menus and Undo for memories, presets and skills ([2df1b9e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2df1b9ec7600fdad9e8eab7b3ce87496a9256357))
* **app:** long press menus for apps, artifacts, servers and form rows ([e2eea18](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e2eea18ac4a67efd27b1ef27574ef38e6abc51ee))
* **app:** long press menus for models, and one sheet for the picker ([5e52052](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5e520526c1cb17f4a2a7059c2a62d8aa0c25de01))
* **app:** the chat of a bot is in Bots, not in the list of chats ([4f02888](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4f02888906da2f82a10d44b49cc5d7195e5c6eab))
* **ui:** bots made from one sentence, and simple screens for them ([33ba070](https://github.com/AnyRouterHQ/AnyRouterApp/commit/33ba0708b0ae4646231112e153fd0450c708d739))
* **ui:** choose a face for each bot ([cd9abf9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/cd9abf92a49d59ec0aad4408c694600f0f4bda5e))
* **ui:** faces for bots, drawn by us ([76338d3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/76338d39b746aaf5121b87166881610a6d7fabb0))


### Bug Fixes

* **app:** "every night at 12" is midnight ([315e82e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/315e82e569c392009011b293f8f1d50471d9be81))
* **app:** a card keeps no characters that nobody can see ([6395842](https://github.com/AnyRouterHQ/AnyRouterApp/commit/63958429859976e0f6a3012d4dfe302bb6c0b81b))
* **app:** a channel task gets no more tools once its money or tokens are used ([c01c46d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c01c46d203251d5ed4267fbf44db4bbe345fddb3))
* **app:** a chat deleted while its web search or summary runs asks no model ([eab89b2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/eab89b2bad290f153ff7c7bd2ee1356f074493f5))
* **app:** a left chat does not start to ask, and its text is no paste on return ([13d76db](https://github.com/AnyRouterHQ/AnyRouterApp/commit/13d76db86d6adf4fd3cc557a899c8fcedaf222f5))
* **app:** a model's words in the composer or the queue give no address ([53ca056](https://github.com/AnyRouterHQ/AnyRouterApp/commit/53ca056fd12fb199a5f048aac42cc67b93171f3d))
* **app:** a preset around a tapped choice does not make it the person's own words ([66d9660](https://github.com/AnyRouterHQ/AnyRouterApp/commit/66d96603ec9c55167d078d78e80647613d433a86))
* **app:** a single run whose time has passed cannot be turned on, and says why ([67ab179](https://github.com/AnyRouterHQ/AnyRouterApp/commit/67ab179310da83f0dd3b43815b836864c1d4c4f6))
* **app:** a voice that reads along says a card's words, not its code ([409697e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/409697e685af0ea3b4d10f337c91bbe7c6175323))
* **app:** a yes on a channel's card is for one call only ([0029e9a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0029e9a4656a20d4710acf8450635054b4bc7b1d))
* **app:** an address in a tapped choice still needs approval ([f1c5536](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f1c553685034e695ed23dc8c7b2b8ded8a22ab72))
* **app:** copy, read and share a card as its words, and no swipe left to allow ([f4ce500](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f4ce50080fb501ef9c829f33be9b833920a8c148))
* **app:** copy, share, read aloud and Run Bot give a card's words ([c933804](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c933804f782639da3864f0d21ec80f7006c73f34))
* **app:** delete all chats while replies are being written ([ce59011](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ce59011369efc8b06c6ba1c88e3141ede4243eac))
* **app:** deleting a bot's open chat leaves no empty chat in Bots ([f523741](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f5237415076d07fca6c0ce94805f72c416d43e28))
* **app:** deleting one chat ends its bot's wait for an answer too ([1667485](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1667485d414a856ee0701e2cd846ba39ceefe6f0))
* **app:** do not double a skill when Undo comes after a sync ([3de46f3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3de46f3edd08bb134ced5fe74083d292b558524e))
* **app:** do not hold the first launch on the network ([1c87a4e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1c87a4e3a375153bdfd611040937605fd56e660f))
* **app:** do not write to a reply whose chat was deleted ([8ef98b6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8ef98b6a467a1ad0342628a1703d134c00c01988))
* **app:** drop the Undo of one memory when all are deleted ([75bc9bb](https://github.com/AnyRouterHQ/AnyRouterApp/commit/75bc9bbec8f8ad4cc06b5d68e26a793322659080))
* **app:** each bot keeps its files to itself, and a request says which bot asks ([a289e50](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a289e505207cab636545e0bab06b7df215db6215))
* **app:** end hanging channel tasks and check again who may still work ([24376a7](https://github.com/AnyRouterHQ/AnyRouterApp/commit/24376a768c3f2f8a8b612ace5fc6457dac997166))
* **app:** give the chats' file tools the folder of their registry ([e4d89ee](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e4d89ee6266aad8323e5301a75263449f3846767))
* **app:** keep another preset's answers when a removed field comes back ([52c8357](https://github.com/AnyRouterHQ/AnyRouterApp/commit/52c83570959c2f07b1188ee2175ed33d743d22d9))
* **app:** leave no unreachable line in the draft store ([04a575d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/04a575d9d90bb5649bbb055bc291f9b330d31f8e))
* **app:** read a channel plan line with the letter in square brackets ([67222c2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/67222c2ffee255b68840b8f094eb0cb866dc2466))
* **app:** respect Reduce Motion in the chat and jump far without the ride ([b66eb0b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b66eb0b2b0429ff31a57b46b4fbd94bceb39e54d))
* **app:** say when a deleted model cannot be downloaded again ([812f47d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/812f47d0c50c746015e3448d8cf208a3b1ba210a))
* **app:** search, titles and summaries use a card's words, and a copied cell is no formula ([5f9fe09](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5f9fe096147d0962719abbcc81c2b5e67e38e7c4))
* **app:** spell out a type the Swift compiler found ambiguous ([b276d8b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b276d8b3e3d48429c12027a817541ed7f2927414))
* **app:** stop reading a reply aloud when another chat takes its place ([31e8722](https://github.com/AnyRouterHQ/AnyRouterApp/commit/31e872298454a628d1182ae7274e58d78236a722))
* **app:** stop what a bot writes when another device deletes or pauses it ([ae5227f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ae5227f1aa55082473b646d7df693df81e96f532))
* **app:** the summary of a long chat is no longer read as your own words ([b557204](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b557204af8fb5771686b61e62cc86d0270a7ba02))
* **app:** what a model saved is no longer shown to the next chat as told by you ([f62dd22](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f62dd2278b8252da3b48951392becb28e9c9fb65))
* **ui:** a bot with the plus shape is never red or orange ([17bb3c1](https://github.com/AnyRouterHQ/AnyRouterApp/commit/17bb3c14ae6c3f231a233102f2b45d0c54dc7d98))
* **ui:** respect Reduce Motion in rows, previews and the voice banner ([b8898b7](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b8898b79b13937fcbf70340bd9f196bf3853d33a))
* **ui:** the list of bots is not drawn again with every token ([6598cc6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6598cc6fc10f271f93c8bb4d704b0aaaabb81fb0))


### Performance

* **app:** a reply without a card is not split to look for one ([02daa50](https://github.com/AnyRouterHQ/AnyRouterApp/commit/02daa50e932cb12ee8add622548fbe5cda562dda))
* **app:** open a long chat with its newest messages first ([f278779](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f278779d30f2e8c7abf3511e9311e8a58d78b02c))
* **app:** redraw only the reply that is being written ([2c631f7](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2c631f7826394493e43b5a417c52aae73e4c2a19))


### Refactoring

* **app:** the work of a channel from message to answer, still hidden ([b48fb94](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b48fb94d2509886b560ca82d33d9cc68de0fb545))
* **core:** records and rules for channels of a few bots, still hidden ([9f652c2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9f652c28aace67155c2388fc85f7aca24df9b4fa))

## [0.1.17](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.16...v0.1.17) (2026-12-22)


### Features

* **app:** bots that work toward your goal, on a schedule or when you ask ([6e7c8a0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6e7c8a09db1e6df20940e1dc3f836d1c9659b17c))


### Bug Fixes

* **app:** a schedule that waits says bot, not agent ([c8b0bb2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c8b0bb2a42c12a3dad543ebc1aa68ee5dab81941))
* **chat:** a question from before a relaunch keeps its place while its tool server connects ([82fab50](https://github.com/AnyRouterHQ/AnyRouterApp/commit/82fab506c3240740d18665db20ac0941885e53bd))
* **chat:** a reply that goes on after you answer its question shows all the tokens and cost it used ([9aa6db8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9aa6db887c5ba13b618184b9e68a2e82f4ea714f))
* **chat:** a reply you stop still shows the tokens and cost of the steps it finished ([c5968d3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c5968d3e0d65fa1b6f3c1ed0a2e21d9d2e2c6e3b))
* **chat:** a tool call you allow after opening the app again no longer answers "Unknown tool" ([8abb1fb](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8abb1fb87cea1c15dfba88be4be8c13630ce4ca1))


### Refactoring

* **agents:** a backlog of old runs no longer fills today's limit ([e331c02](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e331c02b41ea89b17df44e9ee6712a6046d32f46))
* **agents:** a schedule that needs a sign-in says so ([045ebe6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/045ebe6322b610fb85c4063a13524c09819100d2))
* **app:** call persistent agents bots in every text ([3fb4766](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3fb47667a960e3f8006b20475f6056d47cdb50ef))
* **app:** due agents start by themselves, with notifications and a Run Agent action ([63c80d9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/63c80d9df0af3aeb08824bff002f5ee226a83034))
* **app:** nothing of agents wakes, notifies or shows in Shortcuts while they are hidden ([28a3cd9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/28a3cd951963bffaac1816f1905b08030ca0a907))
* **chat:** a run keeps its rules when its chat is shortened after an answer ([3a95bb3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3a95bb36ce41016fe4c11a2e631320d1b1462bfe))
* **chat:** a schedule waits when AnyRouter takes no more changes, or nobody is signed in ([10a2241](https://github.com/AnyRouterHQ/AnyRouterApp/commit/10a2241c9bfa0dc75c08741af080323e080751d5))
* **chat:** a scheduled run waits for a tool or a model that only this device lacks ([1f378e3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1f378e346ddb47ca6c946613d7c6ca7c30f2eab0))
* **chat:** a tidy of an agent's memory can be undone, and drops less ([c288262](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c288262c3adad5c5b0909161217b66859420ae86))
* **chat:** an agent that is saved later keeps its runs of the day ([804c83d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/804c83d8da729061aa480e454d2c132ec8072e24))
* **core:** agents tidy what they remember, and never change what you wrote ([f018316](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f018316a0596c98c784ffb4b14541b21421deb11))
* **core:** an agent never runs with the key of another account ([4bc3248](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4bc324808faad8284f7f4876b89c07b00bb2197c))
* **core:** an agent working alone asks before it changes or sends out what is yours ([058b503](https://github.com/AnyRouterHQ/AnyRouterApp/commit/058b50382422401e3d43a1470d6ea152dcf8decb))
* **core:** an agent's run that iOS cuts short is tried once more, then says why it failed ([cfa26e9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/cfa26e9703c34b48875233aead0a697b0ea7832c))
* **core:** an agent's run waits for its tool servers, and Run Agent for an unlocked device ([63e0ff0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/63e0ff0e6610f709ce07b868288461b74ede6381))
* **core:** an agent's sync resumes after a limit and compares after a long absence ([a7c511d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a7c511d783b6cd206e95842470b6d744b42fdffb))

## [0.1.16](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.15...v0.1.16) (2026-12-22)


### Features

* **core:** add agent instance record, client and sync layer ([36d12c6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/36d12c6a0a9a18de1a1dfcb140b0fa29f4f70fb2))
* **local:** add Minico M2 1.7B to the model catalog ([3d03699](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3d03699c66c5026cf1e678e8e9bbe033ece6fee0))
* **ui:** chat list shows a preview, the model's logo and date groups ([fd92cfd](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fd92cfda690fdff5aa5fa12a6a3c56f1d570d086)), refs [#95](https://github.com/AnyRouterHQ/AnyRouterApp/issues/95)


### Bug Fixes

* **core:** keep an agent's goal and setup when agents sync ([c4dcbc8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c4dcbc88c015de96df22c1052f0a6de737fabebb))
* **local:** read a prompt's open think tag as reasoning and keep the reply prefix ([773056b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/773056b6f6c6f629c0c16eaafd8ef29905e8d88e))
* **local:** start Minico M2 in the dev catalog until model-smoke passes ([86d67c0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/86d67c09ffaa7954616e4a9a6c55b81dc64a0d17))
* **tests:** read the streamed request body in AgentInstanceStoreTests ([6a5a82e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6a5a82e05b687eee55fc58b435dcd3d79dc573f6))
* **tests:** restore the Qwen test doc comment cut by the Minico test ([c5dc72e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c5dc72e5f29a26929b69d080003c76057a721279))
* **ui:** a short chat opens on its last reply, not on empty space ([9e57c81](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9e57c81ee39d0139df54085956014e00237a7fc7)), refs [#95](https://github.com/AnyRouterHQ/AnyRouterApp/issues/95)
* **ui:** Browse models shows its search field without pulling the list down ([2c9ddc0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2c9ddc022e5ca67cff6354017da29090f3fb6810)), refs [#95](https://github.com/AnyRouterHQ/AnyRouterApp/issues/95)


### Refactoring

* **core:** add the agent records and the store that the agent screens call ([b7e22aa](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b7e22aa0e58552470b38b25526f50866b5fa2a9f))
* **core:** agents can run in their chat, with their memory, tools and limits ([4991f64](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4991f641c8bc03a9bce8614c08d110320fa14c20))
* **core:** an agent is saved to one account, and agents sync by themselves ([7e3bd29](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7e3bd29fcebcd9a4665821540b1cfe075e03c0a6))
* **core:** an agent leaves the device only when it is surely gone ([3dbdafb](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3dbdafb2853ab52b91f6fb37f72a34a36ba4fc4b))
* **core:** an agent's memory, schedules and runs sync with it ([8d5c92b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8d5c92b8be6f7440fd86cde84316b0c16fe4f5a9))
* **ui:** build the agent screens, without a way to open them yet ([508ddc6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/508ddc647a9ba20991b0a1ee7b514752019382a1))
* **ui:** open the agent screens from demo data and the UI tests ([20dfe4a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/20dfe4ac34238f6bee21019f37d518fb30338be0)), refs [#95](https://github.com/AnyRouterHQ/AnyRouterApp/issues/95)
* **ui:** the words and rules the agent screens will use ([b61fc50](https://github.com/AnyRouterHQ/AnyRouterApp/commit/b61fc50c66491d9a8e0b3c1db57b3073722b35aa))

## [0.1.15](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.14...v0.1.15) (2026-12-12)


### Features

* **app-store:** keep the app out of territories listed in app.json ([d3b094e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d3b094ee078e8695b812106b4d66e765212a544e))
* **catalog:** add Granite 4.2, Nanbeige 4.3, Gemma 4 12B, LFM2.5 8B-A1B and three MLX builds to the dev catalog ([daafbdd](https://github.com/AnyRouterHQ/AnyRouterApp/commit/daafbddfc946d53d62ab911a7ced218212817d9e))
* **local:** promote Granite 4.2 3B to the shipped catalog ([5ac091f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5ac091f77e7db0683bd6075043aac6bfd1f9aedc))
* **local:** promote Granite 4.2 8B and LFM2.5 8B-A1B to the shipped catalog ([fab4c3e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fab4c3ed2647411599aba5207cf7f4de5f581f90))


### Bug Fixes

* **app-store:** treat a price schedule with no price as unset ([d0f8533](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d0f8533b5e1dff7187077aef8aa425c66573ead5))
* **ci:** let App Store submission go without a demo account ([2eba935](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2eba9358394fa08dd6073cd14b23eb085cdd9c53))
* **ci:** the journeys target builds again ([2c2fec8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2c2fec8b8ee5b235de909b8fd69835e1f4820081))
* **ui:** count the chat row date from the given now, not the system clock ([41dc1a6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/41dc1a648c4446672504ae9716cd72a110cbc851))

## [0.1.14](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.13...v0.1.14) (2026-12-10)


### Features

* **account:** delete the account and report a reply inside the app ([2834515](https://github.com/AnyRouterHQ/AnyRouterApp/commit/283451581500547a50b54f90d2888eb3c3608320))
* **portal:** download tester screenshots as a run artifact and note them on the issue ([a8c9f10](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a8c9f103d79385449557fc85f1cc187256fc5949))
* **ui:** add the root tabs and the chat row date to the shell model ([9c3f4bf](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9c3f4bff1a48f293d1fe7b6d4f7d951df767b8ff))
* **ui:** onboarding is a welcome page and an optional sign-in page ([c8fc578](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c8fc57867f039362ee7f9aa3ebc67b90e2bd470e))
* **ui:** the iPhone root is a tab bar with Chats, Apps, Models and Settings ([07cfaf1](https://github.com/AnyRouterHQ/AnyRouterApp/commit/07cfaf1733cca16e11eec32ae4536007cc0b6297))


### Bug Fixes

* **account:** delete the account and report a reply with the Clerk session ([027f372](https://github.com/AnyRouterHQ/AnyRouterApp/commit/027f3727d45e9622e21deb6a1356678b62ab4f25))
* **auth:** load the Clerk session before handing out its token ([73c8131](https://github.com/AnyRouterHQ/AnyRouterApp/commit/73c81311cc8fc71b9ae6f8ca81e33372effb03de))
* **chat:** build the report action outside the ReplyMenuActions call ([fb14752](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fb14752efcd8cb53232f7176e84552ab34279a95))
* **portal:** encrypt tester screenshots before upload so the public repo never serves them ([fafaf46](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fafaf46c40174e548bacd17d1aad46b8f93c486c))
* **ui:** Paper names the model once, a guardrail refusal reads as declined, the footer Apple logo matches the icons ([2eab082](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2eab082643d1a75a8d9f428385354ad77963a92e))
* **ui:** Settings opens the tab on iPhone, and leaving a chat clears the streaming flag ([24b0905](https://github.com/AnyRouterHQ/AnyRouterApp/commit/24b0905861d95fb772d3bd118254866e117ae6ae))
* **ui:** the Apple logo in a reply footer and the empty chat is larger ([865a5dd](https://github.com/AnyRouterHQ/AnyRouterApp/commit/865a5dd5581a6a98b1720d917a836f9b9fc8839a))
* **ui:** the model is named once on a new chat, the picker gets a Free section, inline logos are 20 pt ([f7d6390](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f7d6390c1e105c6e3b7cc28d2fbec135ce5bba86))

## [0.1.13](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.12...v0.1.13) (2026-12-10)


### Features

* **anyrouter:** the cloud token estimate follows the provider's count (agent v2 U19) ([8f703dc](https://github.com/AnyRouterHQ/AnyRouterApp/commit/8f703dc6d468b661247b10af72af627b236978e5))
* **core:** identical read calls are answered from the earlier result (agent v2 U21) ([65d8294](https://github.com/AnyRouterHQ/AnyRouterApp/commit/65d8294433129d9097e9d1eb58b9c23bddbd3bb0))
* **tools:** find photos by date and kind, and find saved files, behind a card (device tools D4, D5) ([15f1fb5](https://github.com/AnyRouterHQ/AnyRouterApp/commit/15f1fb53ddefceb917c123f17f8f9783e2f43ed7))
* **tools:** set, list and cancel alarms on the phone (device tools D3) ([537a337](https://github.com/AnyRouterHQ/AnyRouterApp/commit/537a337100cd69658ded24da307c5d48a7f7fefe))


### Bug Fixes

* **ci:** point the UX owners map at the moved Apps screen ([e24f1a8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e24f1a86d7c39b5bb7a12d804a9707afb28b1ee3))
* **local:** a local reply goes back to its model as the model wrote it (agent v2 K3b4) ([9b202da](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9b202dafa931b3921b3d8bd967cc09077900a561))
* **ui:** table cells in chat replies have padding and a 44 point row ([fe640f2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/fe640f29101073385fec0673521c8ac7de8972d0))
* **ui:** text in chat table cells stays selectable ([f01ba3d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/f01ba3dbf386aa37c77ef59bda4c235154800797))

## [0.1.12](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.11...v0.1.12) (2026-12-04)


### Bug Fixes

* **auth:** a refused key also removes saved artifact pages ([9fdd96f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9fdd96fb2b8a59bf834c5ba0224a2b793922fd5c))
* **core:** remove saved artifact preview pages on sign-out and Delete All ([7d440a6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7d440a61e591f7c56945ed152b9028fe1b58b3a2))
* **ui:** a Paper table cell is 44 points and keeps its padding ([320ceab](https://github.com/AnyRouterHQ/AnyRouterApp/commit/320ceab7494ccd92f999b43b8c1f41f2567866a9))

## [0.1.11](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.10...v0.1.11) (2026-12-04)


### Features

* **ui:** Delete Account moves into the account options menu ([25e715f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/25e715f9630b8de7d7d4ef6cd7bdfdf433892346))
* **ui:** one tap draws any artifact in the app ([531bd34](https://github.com/AnyRouterHQ/AnyRouterApp/commit/531bd34cdaeab000cd7ba6e4d8a23807df9e3ee3))


### Bug Fixes

* **ui:** Paper table cells have room, and its rows read whole to the audit ([31de0f3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/31de0f3a5e68e19e2ab06f4988c9e99f751de1e0))

## [0.1.10](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.9...v0.1.10) (2026-12-03)


### Features

* **app:** Paper finds the page live, saves it as an artifact and exports a PDF ([1f1f86c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1f1f86c1092c9fd8f26284efa55fc1a6b2489902))
* **ui:** an artifact card under the reply, and Publish to AnyRouter in the viewer ([d201585](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d2015854851ede6ed9e9f8fa01c1a29a4ebea55e))


### Bug Fixes

* **ui:** focus the composer in the tap that picks a launcher row ([ef326e0](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ef326e01ae2cd2f7b44a8be4b276785fb960fc04))


### Refactoring

* **auth:** one failure value for sign-in, and report a renewed key the Keychain refuses ([a81b72f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a81b72f248bb44281acbb0e15fb4793a8ade4c37))
* **core:** delete AgentGraph, the agent sets its next node itself ([487371a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/487371a9f06093e241655a460a749309a8678202))
* **core:** move TokenCountLogic to Core, where its callers are ([ec95767](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ec95767958317133b0e167bde3f0854835ff7793))
* **core:** one helper runs a round and joins its text ([33868ca](https://github.com/AnyRouterHQ/AnyRouterApp/commit/33868ca754dd8228b243871cf421dfd8c47a9207))
* **local:** decide the chat template style once at load ([20cf437](https://github.com/AnyRouterHQ/AnyRouterApp/commit/20cf437feba5a7bcfaa2fc39493ee2c839f806b8))
* **local:** delete the catalog field minRAMBytes that nothing read ([3c10daf](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3c10dafe5a0efacfec4703224aa799d406459e77))
* **mcp:** one deadline and error mapping for the three tool call sites ([6bfd153](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6bfd153f2bc26f4d16c78a02fd32b3c8b7368db7))
* **remote:** one check for a failed response at the four sites that agree ([a7dba00](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a7dba00fe445605fb9b42f79eef66c9d3d6d109e))
* **ui:** a decision draft becomes a request through the app question ([77dcf5d](https://github.com/AnyRouterHQ/AnyRouterApp/commit/77dcf5df064c8b1e563bf7968d0ac18508dc6b6f))
* **ui:** move the memory, title and run-note jobs out of ChatViewModel.swift ([a0c6ad4](https://github.com/AnyRouterHQ/AnyRouterApp/commit/a0c6ad4986e5aeed738c32cc46d67511d89eedc3))
* **ui:** move the reply request and the tool pick out of startStream ([7ab07d8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7ab07d8a6b1f43940487018935470d629fbaee82))
* **ui:** one binding for the built-in tool toggles ([0d08ee1](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0d08ee1fc57813b5b9c5d8f5cd924eefe3f94c38))
* **ui:** one model row for the hub and the Local Models screen ([7a37e41](https://github.com/AnyRouterHQ/AnyRouterApp/commit/7a37e4146dc0faefc7ab85c89864f8cf60aeae6b))
* **ui:** one rule says which cloud models are listed ([0990b66](https://github.com/AnyRouterHQ/AnyRouterApp/commit/0990b6632000e6bc810f060fbb5269abd71d698a))
* **ui:** one table says how the chat words each tool ([e74e45e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e74e45ec69359280517e6c987532c38ae019af95))
* **ui:** one value says which route sheet is up ([72371dd](https://github.com/AnyRouterHQ/AnyRouterApp/commit/72371ddbef91db5176e955bc2aa8c71711594d69))

## [0.1.9](https://github.com/AnyRouterHQ/AnyRouterApp/compare/v0.1.8...v0.1.9) (2026-12-03)


### Features

* **app:** cut the incident and policy apps ([34524ed](https://github.com/AnyRouterHQ/AnyRouterApp/commit/34524ed56ca79509185289de3d9a6613bd94f38f))
* **app:** Paper app scans a page into Markdown with typeset formulas ([78aa940](https://github.com/AnyRouterHQ/AnyRouterApp/commit/78aa94017d750e96881d9c4111d82f5e76c4bd60))
* **app:** Read text opens Paper, and one reader for every photo ([59e2e51](https://github.com/AnyRouterHQ/AnyRouterApp/commit/59e2e518814a26ec7e15e378af0a6c499f6b7cce))
* **app:** save a custom decision as an app, and say Sign in to run when signed out ([21512a2](https://github.com/AnyRouterHQ/AnyRouterApp/commit/21512a21bea3db64c51238994c33708f8f839489))
* **remote:** classify image, speech and transcription models ([45c652e](https://github.com/AnyRouterHQ/AnyRouterApp/commit/45c652e2394fbc3a46cacae9edc823c868fe3fa5))
* **remote:** list the signed-in user's AnyRouter artifacts ([4e3ced6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4e3ced6844d5b291c5f0ff56b4915e3b88015f74))
* **ui:** add camera rules and their tests ([490e31f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/490e31fa05be530975fb1b4b403eb3a8f6ac56d1))
* **ui:** add one shared full-screen camera ([6ef93df](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6ef93df8d553af8086642cac347802ff8bc38976))
* **ui:** Apps is one native, sectioned list ([320ea56](https://github.com/AnyRouterHQ/AnyRouterApp/commit/320ea568cfd27f950117d22f901a15069764cde1))
* **ui:** Artifacts list in the sidebar, with a viewer ([bdaeb44](https://github.com/AnyRouterHQ/AnyRouterApp/commit/bdaeb4407c21367b0b60f49547af98c6202d6e74))
* **ui:** filter the model picker by kind when a requirement allows several ([54f0b06](https://github.com/AnyRouterHQ/AnyRouterApp/commit/54f0b06bfbb6171fd1783d8aaa79e3e75cb8f4de))
* **ui:** left-aligned chat header, model name and a more button in the reply footer row ([c139158](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c139158d7ccb84f86bfb4b72c41823574dbdd5d5)), closes [#79](https://github.com/AnyRouterHQ/AnyRouterApp/issues/79)
* **ui:** say what Chat and Task do, add Apps journey and Settings large-text pass ([812d844](https://github.com/AnyRouterHQ/AnyRouterApp/commit/812d844559d59fb351f7e8398eda0cc709bbfcdb))
* **ui:** show what a paste is in the composer, drop the Paste app ([6691a0f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/6691a0fe633d5ea172b10a3445ed81e8e669262a))
* **ui:** task starters on an empty chat when Task mode is on ([1f26b07](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1f26b07426755352135b1f3a855508621129758a))
* **ui:** three suggested fills for a preset's selected blank ([89d96c6](https://github.com/AnyRouterHQ/AnyRouterApp/commit/89d96c6368536faf7e64a109aa5c241e046515c7)), closes [#78](https://github.com/AnyRouterHQ/AnyRouterApp/issues/78)


### Bug Fixes

* **ci:** add the crash log and build to TestFlight crash issues ([2f5647a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2f5647a11a461261f6f9a155bbc2f0c6a7aa84cc))
* **ci:** comment of a test expectation is a string literal ([3ecd776](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3ecd776631e55c1ae9af4ddb0fe1bc557561811d))
* **ci:** composer suggestion state takes every field, so no default is left uncovered ([06a0e66](https://github.com/AnyRouterHQ/AnyRouterApp/commit/06a0e66fe19948784e78d4281fce654f73065b36))
* **ci:** read bundle capabilities without a limit parameter ([47c564b](https://github.com/AnyRouterHQ/AnyRouterApp/commit/47c564ba2db2c49c8e9d3b9aecf57579680bdcdf))
* **ci:** run the placeholder fills test on the main actor ([801a30f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/801a30f8dc64188ab6138f7d82d76f0006c9b607))
* **ci:** run the task preset tests on the main actor ([faed6aa](https://github.com/AnyRouterHQ/AnyRouterApp/commit/faed6aaf923801145ff1b68672ff33e6543f2d88))
* **local:** trim a photo chat to the context it will really get, read the bundled catalog once ([7476513](https://github.com/AnyRouterHQ/AnyRouterApp/commit/747651354913b7a2bd2baa9a70c982d255f69827))
* **mcp:** a tool that does not decode no longer empties the tool list ([4a80eaa](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4a80eaabc6b4a48c5da289fa33d3e7680a616a95))
* **ui:** a custom preset with a bundled id is listed once on the launcher ([e54261f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/e54261ff9ea8c28c912976844d1c64fb99ffbb31))
* **ui:** a decision run saves the form that ran, and Extract ignores a document loaded mid-run ([25b5507](https://github.com/AnyRouterHQ/AnyRouterApp/commit/25b5507ed2a23650f51503d3ce0f1548cfab9fed))
* **ui:** a reply ends when its chat is left, Stop works before the stream starts, queued messages keep their mentions ([3a2ff26](https://github.com/AnyRouterHQ/AnyRouterApp/commit/3a2ff263f3f20edce2b4d68f4f6f1505bdd046a1))
* **ui:** dim the chat beside the open drawer and drop the edge hairline ([822aced](https://github.com/AnyRouterHQ/AnyRouterApp/commit/822aced5662f7b01c8eed5132e676f6b70d1b0fb)), closes [#74](https://github.com/AnyRouterHQ/AnyRouterApp/issues/74) [#75](https://github.com/AnyRouterHQ/AnyRouterApp/issues/75)
* **ui:** hub search of spaces, the installed count in Settings, and a stuck read-aloud row ([0781847](https://github.com/AnyRouterHQ/AnyRouterApp/commit/07818477042572779f304191bbcbbae3032abec8))
* **ui:** one Open on AnyRouter link per artifact screen ([abb3ade](https://github.com/AnyRouterHQ/AnyRouterApp/commit/abb3ade3f9d9f0f9a57be898ebdee4d4a0b54adc))
* **ui:** restore import SwiftUI in ReplyFooterView ([5794d92](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5794d929158822b973a27db0a77e6479494c40cc))
* **ui:** system padding above the Chat / Task switch (fixes [#76](https://github.com/AnyRouterHQ/AnyRouterApp/issues/76)) ([691065f](https://github.com/AnyRouterHQ/AnyRouterApp/commit/691065f5b84cab67fb4229aee55cfc82403bfe23))
* **ui:** use the compose symbol and an icon-only drawer button at large text ([44a7aaf](https://github.com/AnyRouterHQ/AnyRouterApp/commit/44a7aaf181e96a6858488347678cff396864015e))


### Refactoring

* **app:** delete comments that restate the code in App, Core and Design ([77f7c0a](https://github.com/AnyRouterHQ/AnyRouterApp/commit/77f7c0a95e5d9eafb8bc9a32c3a3ed03a9b40742))
* **core:** delete comments that restate the code in Engines ([c0223c3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/c0223c358e3f912b6494bd7d3d6372685a64024d))
* **core:** delete Usage.reasoning, the mcp telemetry category and ModelRegistry.allModels ([2183c3c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/2183c3c154bdb2b22f8b0e7ad7304e49eb5c9f13))
* **core:** list catalog models by kind from one fetch ([d1076d8](https://github.com/AnyRouterHQ/AnyRouterApp/commit/d1076d8a97fb1891beb751b6dba5802313ecca6b))
* **design:** one card surface for inline cards ([573e32c](https://github.com/AnyRouterHQ/AnyRouterApp/commit/573e32c7f1f6aa0512dd59ff755f1835dd3624bf))
* **local:** move device memory fixtures to tests, delete members only tests called ([1d67d07](https://github.com/AnyRouterHQ/AnyRouterApp/commit/1d67d07da4bbab3e497da386a24778ba114edd52))
* **remote:** headers come from the config, delete members only tests read ([cacefc9](https://github.com/AnyRouterHQ/AnyRouterApp/commit/cacefc97eeaab926442de164f8eac18eb60ff085))
* **ui:** composer and Decisions use the shared camera ([9d5f527](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9d5f5274d9b21048a9cc696ea67d0db6e67029ed))
* **ui:** delete comments that restate the code in Features ([dc04c34](https://github.com/AnyRouterHQ/AnyRouterApp/commit/dc04c344a419319a7c2010f1dd7f944f7d73a8c3))
* **ui:** delete the dead clipboard send path and footer fields only tests read ([9abf6e3](https://github.com/AnyRouterHQ/AnyRouterApp/commit/9abf6e33b06ed93301541695a4b1466561700b48))
* **ui:** delete the old picker sections, the sign-in reducer and services nothing used ([5b47135](https://github.com/AnyRouterHQ/AnyRouterApp/commit/5b47135617260ed175e94e0cb3c0cdaaac182e7c))
* **ui:** delete unused palette entries, dead parameters and members only tests called ([ed77caf](https://github.com/AnyRouterHQ/AnyRouterApp/commit/ed77caf12c500fbe6539f4675738c57528cd19d4))
* **ui:** scale fixed sizes with Dynamic Type ([4ab2359](https://github.com/AnyRouterHQ/AnyRouterApp/commit/4ab23595d49a1257fe2175d80a9558df0c4f349d))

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
