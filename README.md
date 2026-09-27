# Focus Timer

A tiny always-on-top focus timer for macOS. It sits at the top right of your screen and in the menu bar, and tracks how long you work, take breaks, go on side quests, and take time off.

```
● 12:34  [☕ 02:10]          [🗺] [▶] [✓] [⏭] [↺]
Worked: 1:20:05  Breaks: 12:00  Side: 05:00  Off: 03:00  Done: 3
```

## Install

1. Download **Focus-Timer.zip** from the [latest release](../../releases/latest) and unzip it.
2. Drag **Focus Timer** into your **Applications** folder.
3. Open it. The first time, macOS will say it can't verify the developer (the app isn't notarized by Apple):
   - Go to **System Settings → Privacy & Security**, scroll down, and click **Open Anyway** next to Focus Timer.
   - Open it again and click **Open**.
4. Optional: right-click the bar and tick **Open at Login**.

Works on macOS 13 (Ventura) or newer, on both Apple Silicon and Intel Macs.

## How to use it

| Button | What it does |
|---|---|
| 🗺 **Side quest** | Starts a side quest timer (for work that isn't a real task). If a task is running, it's finished and counted first. Press again to end the side quest. |
| ▶ / ⏸ **Start / Pause** | Starts a task or pauses it. Paused time counts as a **break**. |
| ✓ **Finish task** | Counts the task as done and starts **Off time**. |
| ⏭ **Next task** | Counts the current task as done and starts timing the next one. |
| ↺ **Reset** | Ends the day: saves it to your Google Sheet (if connected) and zeroes everything. |

- **Swipe right** on the bar to collapse it to just the timer. Swipe right again to hide it; swipe left or click to expand.
- **Click** the timer in the menu bar to show or hide the bar. **Right-click** the bar or the menu bar icon for the menu.
- Your day survives quitting the app or restarting your Mac.

## Optional: log each day to a Google Sheet

Every time you press ↺, one row is added: day, date, time worked, tasks done, breaks, break time, side quest time, off time.

1. Create a Google Sheet, then choose **Extensions → Apps Script**.
2. Replace everything with the contents of [`GoogleSheet.gs`](GoogleSheet.gs) and click **Save**.
3. **Deploy → New deployment** → type **Web app**. Execute as **Me**, Who has access **Anyone**. Click **Deploy** and allow access (if Google says the app isn't verified: **Advanced → Go to … (unsafe)**; it's your own script).
4. Copy the **Web app URL** (ends in `/exec`).
5. Right-click the bar → **Connect Google Sheet…** → paste it.

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`).

```bash
./build.sh install   # build, copy to /Applications, launch
./build.sh zip       # build Focus-Timer.zip for sharing
```
