# QuickBreak for Windows and Android

**[Open & install](https://kaigu2024.github.io/QuickBreak/)** · [Download standalone HTML](https://github.com/KaiGu2024/QuickBreak/releases/latest/download/QuickBreak.html) · [中文](README.zh-CN.md)

1. Open in Edge or Chrome on Windows, or Chrome on Android. Choose **Install** or use the browser's Install app / Add to Home screen menu. Wait for the first load to finish before going offline.
2. Select **Start focus**. Water reminders and the break timer run during timed work. **Take a break** previews a routine immediately. Choose English or 中文 in the header.
3. Keep one window open. The browser can delay notifications while suspended. Closing the app stops alerts. On reopening, an active timer counts elapsed time up to its next break.

This fork adapts the MIT-licensed [Mac app](https://github.com/poliscinotdatasci/QuickBreak). The web version uses your timer for scoring and stores history in this browser. It cannot track active apps, detect calls, enforce a screen lock or subtract idle time. Changing the daily goal also recalculates past scores.

**Camera is optional.** Choose Check with camera during a break to load [MediaPipe](https://ai.google.dev/edge/mediapipe/solutions/vision/pose_landmarker/web_js) from jsDelivr and Google. Video stays on device. Detection can miss or miscount poses. You can always finish manually. Skip uncomfortable exercises. Use the hosted version for permissions and installation. The downloaded HTML opens directly on Windows, with separate browser storage.

For development serve `docs/` on localhost. Run `node pack.cjs` to build the single file in `dist/`. Increment the cache version in `docs/sw.js` for updates.

## Original macOS documentation

# QuickBreak

<p align="center">
  <a href="https://github.com/poliscinotdatasci/QuickBreak/releases/latest"><img src=".github/download-dmg.svg" alt="⬇ 下载 DMG · Download for Mac" width="250"></a>
  <br>
  <sub>macOS 11 or later · Apple silicon and Intel · English and Chinese</sub>
</p>

English | [中文](README.zh-CN.md)

A Mac menu-bar app for people who sit at a computer all day. It makes you get up and move, and uses the camera to check that you really did. It also reminds you to drink water and scores each work day.

![The work report, with made-up sample data](docs/report-en.jpg)

<sub>The work report window, showing made-up sample data.</sub>

## Features

**Stretch breaks**
- After 50 minutes of work, a full-screen break page opens. Time counts only while you are using the computer, and being away for 5 minutes counts as a break.
- Each break has four moves, for the neck, shoulders, lower back and legs, and the moves rotate. Lines drawn on your body show whether you are being tracked.
- The screen unlocks as soon as you finish. If you'd rather not do the moves, it unlocks by itself after 5 minutes, with no effect on your score.
- It leaves you alone while the camera or microphone is in use (in a meeting, for example), and during its own Do Not Disturb or a macOS Focus mode.

**Water**
- It estimates from your body weight how much to drink while at the computer, and shows a small reminder in the corner. One click logs a cup.

**Work report**
- Every 10 seconds it records the app in use. From that it works out effective hours, efficiency, focus blocks and a score out of 100, with a history of every day.
- You decide which apps and sites count as work.

## Install

1. Download the DMG, open it, and drag QuickBreak into Applications.
2. Open it from Applications. **macOS will block it the first time**, because the app has no paid Apple developer signature. If you trust it:
   1. Click Done in the message.
   2. Open System Settings → Privacy & Security, scroll down to QuickBreak, click Open Anyway, and enter your Mac password.
3. Choose your language, fill in your weight in the settings window, and click Save. You can change the language later in Settings….
4. Click 🧍 in the menu bar → Take a Break Now to try it. Tracking works better when you stand far enough back for the camera to see your knees.

If you can't find the menu-bar icon (it may be hidden behind the notch), open QuickBreak again and its settings window appears.

If you would rather not run a downloaded app, you can [build it yourself](#build-it-yourself).

## Permissions

| Permission | Used for | If you decline |
|---|---|---|
| Camera | Recognizing the moves while a break page is open | Break pages still open, and unlock after 5 minutes |
| Controlling the browser (Edge, Chrome, Safari) | Reading the domain of the current tab | The report can't tell sites apart, and browser time counts as neutral |

## Privacy

- No account, no server, and the app makes no network connections. All records stay on your Mac in `~/Library/Application Support/QuickBreak/`.
- The camera is used only while a break page is open, and no images are saved.
- For browsers, only the domain is recorded (such as `github.com`), never the full address or page title. In Settings you can turn off site recording, or work recording altogether.

## Customize

Common options are under Settings… in the menu. The rest are in two files in the data folder (menu → Open Data Folder):

- **`config.json`**: number of squats, hold times, auto-unlock time, cup size and so on. Click Reload Settings File after editing.
- **`rules.json`**: which apps and sites count as deep work, shallow work, neutral or distraction. Reopen the report after editing.
  - `videoPenalty`: the discount for work done with a video playing, 0.6 by default. Set it to 1.0 if you like having a video on and don't want to lose points for it.
  - `companionHosts`: video sites you keep beside your work, such as `["youtube.com"]`. Clicking into one counts as work if you were working within 5 minutes of it.

<details><summary>How the score works</summary>

- **Effective time** = time × weight. Deep work 1.0, shallow work (email, chat, meetings) 0.6, neutral 0.2, distraction 0.
- A minute with more than 4 switches between apps or sites counts for 80%. Time stops after 3 minutes without input, or 8 minutes in a PDF reader.
- **Time points (70)**: effective time ÷ daily goal (5 hours by default).
- **Focus points (30)**: 6 points for each block of at least 25 minutes of deep work, up to 5 blocks.

</details>

## Uninstall

1. In Settings…, untick Start at login and save, then quit from the menu.
2. Delete QuickBreak from Applications.
3. To remove your records too, delete `~/Library/Application Support/QuickBreak`.

## Build it yourself

You only need the Xcode command line tools (`xcode-select --install`). There are no third-party dependencies:

```bash
git clone https://github.com/poliscinotdatasci/QuickBreak.git
cd QuickBreak
./build.sh
```

The app and DMG are written to `dist/`. macOS asks for camera access again after each rebuild.

## Notes

- Moves are estimated from an ordinary camera, so some will be missed or misread. When that happens, use the skip button on the break page.
- The moves and water amounts are general suggestions, not medical advice. If you have an injury, or a move hurts, stop and ask a doctor.

- QuickBreak was called DeskGuard before version 0.3. The new version takes over your old records and settings; afterwards you can delete DeskGuard from Applications.
- It is not related to the iPhone app of the same name on the App Store.

[MIT License](LICENSE)
