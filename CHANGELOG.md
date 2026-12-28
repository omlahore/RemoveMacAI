# Changelog

## Unreleased

- New page: Saved About You counts the names, topics and places macOS picked out of your apps for suggestions, and shows which apps they came from. Names stay hidden until you click Show Names. It is free, changes nothing and sends nothing. In Terminal: `removemacai saved`.

## 1.7.0

- Check for Updates can now install the new version and open it again (#132). It only installs a copy signed by the same developer and notarized by Apple. If you installed the app with Homebrew, it shows the Homebrew command instead. To get 1.7.0 itself, you still have to download it by hand once.
- The app now uses the accent color you chose in System Settings (#144). With Multicolor, it stays rose.
- New command: `removemacai scan` shows leftover model files and whether their downloads are blocked. It changes nothing (#143).
- The app is now available in Traditional Chinese (#135).
- The Apple Intelligence page now says when everything is about to be turned off, and how to turn off only some of it (#145).
- Stopping the knowledge graph now also stops the process that may be rebuilding it at that moment (#146).

## 1.6.0

- New command for managed Macs: `removemacai fleet`. An MDM runs it as root, and it deletes the Apple Intelligence models that the profile blocks. It opens no windows and asks nothing, and its exit code tells the MDM what happened. Someone has to be logged in at the Mac, because macOS only deletes models while someone is.
- [A guide for Mac admins](https://omlahore.github.io/RemoveMacAI/remove-apple-intelligence-mdm.html) with a script and a profile for Jamf Pro, Intune and other MDMs.

## 1.5.3

- Reinstalling RemoveMacAI on the same Mac no longer uses up another Pro activation. Open this version once before you uninstall, so it can save the one you have (#147).
- If a Pro key has no activations left, the app says so and links to the page on Polar where you can remove old ones (#147).
- Before you turn Apple Intelligence off, the app and `removemacai off` tell you that other apps lose Apple's on-device model too, and how to keep it (#145).
- The text under the Siri switch was wrong. If you keep Siri, Apple's large on-device model stays on your Mac too, and the app now says that.

## 1.5.2

- On macOS 27, System Settings opens on Privacy & Security instead of the Full Disk Access list. The button is now called Open Privacy & Security and tells you to click Full Disk Access there (#133).

## 1.5.1

- System Settings lists RemoveMacAI's background items under its own name and icon again, not "Om Lahore" with a blank icon (#136).
- `removemacai status` says counting the knowledge graph is free and stopping it is part of Pro (#133).
- The Full Disk Access button opens the right page in System Settings on macOS 27.

## 1.5.0

- The whole app has a new design, in light and dark.
- Overview shows how many conversations macOS has logged and which apps they came from. Bigger blocks mean more conversations.
- The knowledge graph has its own page in the sidebar.
- If RemoveMacAI can't read part of the knowledge graph, it says so.
- You can cancel while RemoveMacAI is making changes. It finishes the step it's on first.
- The first screen is shorter. It says Apple Intelligence is on and has one button to turn it off.
- RemoveMacAI Pro shows the prices next to the Buy button.
- Checking your settings and scanning storage now happen in the background, so the window doesn't freeze.
- New for companies: a [monthly check of up to 25 Macs](https://omlahore.github.io/RemoveMacAI/teams.html).

## 1.4.2

- If a setting can't be put back, Undo now keeps it in the list so you can try again.
- A change that failed or that you cancelled no longer shows up in Undo.
- RemoveMacAI won't change anything if it can't save its undo history first.
- If Pro can't put a setting back after a macOS update, it tries again at the next login.
- The installer checks the new app before it replaces the old one, and keeps the old one if something goes wrong.
- Storage only counts what it really moved to the Trash.
- If your Pro subscription is paused, the app now shows a button to confirm it instead of asking you to buy it again.
- The knowledge graph numbers update when you come back to the app.
- Error messages about updates are now translated.

## 1.4.1

- RemoveMacAI is now signed with an Apple Developer ID and notarized by Apple, so macOS doesn't stop you the first time you open it. If you're updating, macOS may ask for Full Disk Access one more time.
- On the Apple Intelligence page, a warning shows when half or more of the features are switched on under "Keep anything you use". A switch that's on there keeps the feature, which is the opposite of the rest of the app (#127).

## 1.4.0

- Stop the personal knowledge graph, a new switch under Privacy (#122). macOS keeps a database of the people, places and messages in your life, even with Apple Intelligence off. The switch sets the personal parts of it to the off state macOS already has, and empties them. Undo lets macOS build it again.
- See what macOS has collected about you, for free. Overview and `removemacai status` count the people, messages and facts in the knowledge graph, and name the apps most of it came from. Counting changes nothing and sends nothing. Stopping it is part of Pro.
- The switch needs Full Disk Access, and the app says so. Apart from the list of people it keeps there, the activity logs that apps and Siri keep in `~/Library/Biome` are not touched.
- Pro checks the knowledge graph at every login and turns it off again if macOS rebuilt it. RemoveMacAI isn't signed with an Apple developer certificate, so macOS may ask for Full Disk Access again after you update it.
- The app can check for updates every week and tell you when there's a new version. It's off until you turn it on. Overview asks once, and you can also turn it on at the end of a run or in the RemoveMacAI menu. It asks GitHub for the latest version number and sends nothing about your Mac.
- If you kept some Apple Intelligence features, Overview now says it's partly off and how much space their models take. The button to delete leftover models only shows when there are models no kept feature needs (#127).
- Pro's login check and Sunday clean-up keep working after a Homebrew upgrade. If yours stopped after an earlier one, open the app or run any `removemacai` command once.
- Overview, Privacy and the Pro page have a new look. Overview draws what the knowledge graph holds on your Mac, and the Pro page shows the three plans next to one button.
- When the output isn't a Terminal window, such as in a setup script, `removemacai` mentions the Team plan and leaves out the other messages.

## 1.3.6

- The RemoveMacAI Pro page shows what Pro costs, and how much the Sunday clean-up would move to the Trash on your Mac right now. It measures that on your Mac and sends nothing.
- Links to the Pro checkout say where they were opened, such as the app or the website, so I can see which ones people use. They carry nothing about you or your Mac.

## 1.3.5

- Two files with the same name no longer overwrite each other in the Trash when RemoveMacAI moves them with your administrator password (#121, by yuvi2118). Names that differ only in capitals are kept apart too.
- The one-line installer leaves nothing on your Mac, so when it finishes it now shows the command that installs the free app. The app shows what a macOS update switched back on.
- `removemacai status` shows the full macOS version, such as 27.2.1 (#124).

## 1.3.4

- Blocked model downloads now fail within seconds. Before this, macOS kept retrying them, which could hold up a macOS update for about 2 hours (#109). The profile used to point them at a closed port on your Mac, and now it points them at a folder that doesn't exist on Apple's own download server.
- If your profile is from 1.3.3 or earlier, the app and `removemacai status` ask you to install the new one at least 3 hours before you update macOS. A download that already started keeps retrying the old address until it times out, even after a restart.
- `removemacai off` no longer says no models remain when a model folder still holds files. It names the folder and says only macOS can remove them (#45).
- The Simplified Chinese app uses the names macOS uses in Chinese, such as 描述文件, 访达 and 程序坞, and there is a Chinese README.

## 1.3.3

- RemoveMacAI Pro now also comes monthly, for $2.99. A monthly key asks you to press Confirm once a month, in the app or with `removemacai pro confirm`, and that is the only time it checks with Polar. Until you confirm, Pro pauses. When the subscription has ended, Pro turns off. Yearly and one-time keys work as before.
- Pro is $2.99 a month, $19 a year or $39 once for up to three Macs, or $99 a year for a team of up to ten Macs. Keys bought at earlier prices keep working.
- After a macOS update, the app says how many of your settings the update reset and offers to put them back, and `removemacai status` says the same. It happens once per update and makes no network request.
- The Pro page has a line about sponsoring on GitHub, under the license box.

## 1.3.2

- After a finished run or a clean-up, the command line shows the sponsor line again, under the Pro line. Pro now also comes as a one-time $24 key next to $15 a year. Pro users still see neither line.
- When a run finishes in the app, it says what Pro does and has a button that opens the Pro page. Pro users don't see it.

## 1.3.1

- After a finished run or a clean-up, the command line says what Pro does and links to it, in place of the sponsor line. Nothing is printed once Pro is on.

## 1.3.0

- RemoveMacAI Pro. After a macOS update it puts back the per-user settings the update reset and says when the profile needs approving again, and every Sunday it moves files that rebuild themselves to the Trash. It runs from two launch agents in `~/Library/LaunchAgents`, which Background Items leaves out of its list. The key is checked with Polar only when you activate it. Pro is $15 a year from https://buy.polar.sh/polar_cl_Z54NOJc9JPvxDO9zsGYEZIzKMtxZ4jj2YU1KO1126Dd, and everything that was free stays free.

## 1.2.2

- Model removal works on macOS 27.3 again. Apple's asset service now only takes requests from apps Apple signed, so when it refuses, RemoveMacAI sends the same request through siriknowledged, which passes it on (#123). Found by pdfux.

## 1.2.1

- The Storage page and `removemacai clean` mention sponsoring after a clean-up that got space back, the way a finished run already did, and the Help menu has a Sponsor RemoveMacAI item.

## 1.2.0

This release includes everything from 1.2.0-beta.1, so RemoveMacAI now runs on macOS 15.1 (Sequoia) and later, not just 26 and 27 (#45).

- The app is translated into Simplified Chinese (#54). Contributed by tc54188 in #92. The strings Hindi, Italian, Japanese and Urdu were missing are filled in too.
- The app starts on Apple Intelligence alone. The Overview and the sidebar show just that until you choose Show More Tools, and the first-run guide offers Just Apple Intelligence first. Anyone who already changed other settings still sees everything. The command line doesn't change.
- When macOS keeps files out of reach during a Storage clean-up, the app offers to open the Full Disk Access settings (#66).
- Background items are scanned off the main thread, so a slow scan can't hold up the window (#70).
- Removal no longer reports an error from Apple's asset service when the models it was deleting are gone anyway (#104).
- When a macOS update is waiting and the profile blocks model downloads, `removemacai status`, `off` and the Overview say that its download can stop for about 2 hours of awake time, and how to skip the wait (#109). The README's FAQ covers it too. It reads what Software Update already found, so it makes no network request.
- The app is translated into Turkish. Contributed by yigitbuyukeren in #113.
- `removemacai status` says when a model set's folder still holds files, instead of showing none because Apple's asset service reports the set as gone (#45).
- Background Items marks items left over from a deleted app, whose program is no longer on the Mac, and has a minus button to stop one and move it to the Trash, from where it can be dragged back. `removemacai background` marks them as left over too (#66).
- The app has a Check for Updates… item in the RemoveMacAI menu. It asks GitHub for the latest release and offers to open its download page. It only checks when you choose it, so RemoveMacAI still makes no network requests on its own (#44).
- The app has an Install Command Line Tool… item in the RemoveMacAI menu. It asks first, then links `/usr/local/bin/removemacai` to the app, so the app from the zip gets the `removemacai` command too. It never replaces a file there that isn't a link (#60).
- `removemacai background` with an action other than `off` or `on`, such as the typo `of`, now fails and says which actions it takes, instead of listing the items and exiting 0 (#82).
- The app is translated into Hindi and Urdu (#101). Urdu keeps the names of macOS screens and buttons in English, since macOS has no Urdu interface.
- Block Music launches is now called Stop Music from opening, even by hand, and its warning says Music won't open at all until you undo it. The old name read as if only AirPods were blocked (#67).

## 1.2.0-beta.1

A beta for macOS 15 (Sequoia). The one-line installer and Homebrew stay on 1.1.4 until it's out of beta.

- RemoveMacAI runs on macOS 15.1 and later, not just 26 and 27 (#45). Apple Intelligence features that a macOS version doesn't have are left out, so Sequoia doesn't list Spatial Photos. Contributed by mojila in #47.
- After a macOS upgrade that adds Apple Intelligence features the profile doesn't cover yet, RemoveMacAI asks you to approve the profile again the next time you run it, instead of saying everything is already off.
- If something goes wrong on Sequoia, open an issue with the output of `removemacai status` and `sw_vers`.

## 1.1.4

- `removemacai undo` with no tweak names now asks you to name them, the way `apply` does, instead of saying nothing needs changing (#57). Contributed by cosmicsid004 in #64.
- Commands no longer accept words and options they don't use, and `--keep` with nothing after it says it needs feature names (#58). Contributed by sean0407 in #62.
- Remove unused Apple apps from the Dock now also takes Image Playground and Journal off the Dock (#63).

## 1.1.3

- After a run finishes with no problems, the app and the command line mention that you can sponsor RemoveMacAI on GitHub. It shows only then, once per run.

## 1.1.2

- When macOS is still using a model set, removal waits and tries again twice before giving up. If it still can't, it says so in plain words and tells you to restart and run RemoveMacAI again, instead of printing the raw lock error (#56, #38).
- Other removal errors show Apple's message instead of the whole error dump.

## 1.1.1

- RemoveMacAI > About RemoveMacAI opens the About window again (#49).
- `removemacai app` opens the app window when you start it from Terminal, which includes the Homebrew install (#51).

## 1.1.0

- A welcome guide opens the first time you run the app. It covers what the app changes and what it leaves alone, shows where to approve the profile in System Settings, and starts you from a preset or from nothing. Help > How RemoveMacAI Works opens it again.
- Every setting describes what it does in plain words. The info buttons explain the profile, the models and the locked settings.
- The review screen lists every change before anything happens and says what Apply does next. Show exact settings lists the commands.
- While you approve the profile, the app shows where to click in System Settings and can show the profile file in Finder so you can read it first.
- The sidebar shows how many settings are on in each section, and Settings changed on the Overview opens the first section that has one (#39, #41).
- The play key setting now says it turns off every media key, so VLC and Spotify lose them too, and it's no longer part of Recommended. Block Music launches stops Music from opening and leaves the keys working (#42).
- The app now targets macOS 26 and uses the system's Liquid Glass controls.

## 1.0.3

- New opt-in tweak, Block Music launches. It stops AirPods and the play key from opening Music, closes Music if it's running, and blocks opening it by hand. Undo puts everything back. Apply it again after a macOS update replaces Music.

Contributed by vadika in #37.

## 1.0.2

- `off` no longer asks Apple's asset service to remove model sets that are already gone. It now tells an empty asset folder from a full one using what macOS reports without root, instead of treating any folder it can't list as full.

Contributed by tully-8888 in #6.

## 1.0.1

- Applying or undoing one tweak no longer resets a partly applied one, such as smart quotes off with dashes still on. A partly applied tweak only changes when you switch it yourself or name it in `undo`.
- App caches leaves alone the macOS caches whose names don't start with `com.apple.`, such as CloudKit, FamilyCircle and GeoServices.
- Removing GarageBand keeps its sound library when Logic Pro or MainStage is installed.
- Unavailable simulators and Time Machine local snapshots now say they are deleted right away instead of moved to the Trash, and the button reads Remove when either is selected.
- Background Items marks each item as an updater or a helper, and warns before a helper such as a VPN or Docker is turned off.
- When one administrator step fails, the steps after it still run.
- An undo journal that can't be read is kept aside instead of being overwritten.
- The app only reports model space it measured.
- Command-line columns no longer run together, and `off --dry-run` lists only models that are on disk.
- The README says where to find Photos Clean Up.

Contributed by Roland Kaibull in #22 to #30, and by kuishou68 in #21.

## 1.0.0

RemoveMacAI is now a debloater for macOS, with a native app. Apple Intelligence works as before and is one part of it.

- The app: an overview of the Mac, every setting with what it does, a review of each change before it happens, and Undo Everything. It opens from Applications, or with `removemacai app`. The app and the command line are the same program and share one undo history.
- 40 tweaks in six sections: Privacy (Mac Analytics, personalized ads, Improve Siri and Dictation, Improve Search, Spotlight internet results, Look Up and Safari suggestions, Game Center), Annoyances, Apple Apps, Finder, Dock and Windows, and Typing.
- Two presets: Recommended and Maximum privacy.
- Background items: other apps' launch agents and daemons, each switched off and back on.
- Storage: old macOS installers, aerial wallpaper videos, iPhone and iPad update files, Xcode leftovers, unavailable simulators, app caches, Time Machine local snapshots and Apple's optional apps, moved to the Trash.
- Locked settings share the Apple Intelligence profile, which records what it holds. Other settings are written with their previous value saved, and undo restores exactly that value.
- New commands: `tweaks`, `apply`, `undo`, `background`, `clean`, `export` and `app`. `on` turns Apple Intelligence back on and keeps the other changes; `revert` undoes everything.
- `export` writes the profile for an MDM.
- `install.sh app` installs the app in Applications.

## 0.2.5

- `off` no longer counts a model set the asset service can't size as 0. Those sizes show as unknown, and when removal fails or can't be confirmed, `off` says the run is incomplete, leaves the profile in place and exits with status 1. Contributed by Daniel Traynor in #1.
- `off --keep` says when a kept feature is switched off. `--keep` stops the profile from locking a feature, but it doesn't turn the feature back on. Reported by J-Liu in #8.

## 0.2.4

- `off` no longer gives up on every model when one set doesn't match what RemoveMacAI expects. On macOS 26.5 the Spatial Photos set failed the check, so nothing was removed. That set is now left alone and named, and the rest are removed. Reported by halilmertogut in #4.
- `--dry-run` names any set it would leave alone.

## 0.2.3

- Model sizes now come from the asset service's inventory. On some Macs, including macOS 27.0.1, the per-set status reported 0 for installed models, so `off` removed nothing. Diagnosed by Vlad Tulitu in #2.
- When `off` removes models, it also asks the asset service to remove sets whose asset folders still hold files.
- Releases are built from their tag by GitHub Actions and carry a build provenance attestation.

## 0.2.2

- Homebrew installs the prebuilt binary, so it no longer needs Xcode or the Command Line Tools.
- The release download includes `LICENSE` and `THIRD-PARTY-NOTICES.md`, with the MIT license of [pared](https://github.com/4evy/pared).

## 0.2.1

- RemoveMacAI no longer says the space is free straight after deleting the models. macOS deletes the files on its own schedule, and `off`, `status` and the README now say so.
- It says so when Apple's asset service doesn't answer, instead of reporting the models as gone.

## 0.2.0

- First public release.
