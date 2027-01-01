# mac-sharing-helper

![Swift 6](https://img.shields.io/badge/Swift-6-orange) ![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue) ![Tests: swift test](https://img.shields.io/badge/tests-swift%20test-green)

A small menu bar app for people who use one keyboard and mouse on two Macs with Apple's Universal Control. It tries to keep the two Macs connected, and it counts the times they drop. Setup takes about five minutes on each Mac.

It is an experiment. Nobody has proven yet that the Bluetooth signal prevents drops, which is why the app counts them.

## What it does

| You want to | Do this |
|---|---|
| See if the Macs are connected | Look at the menu bar icon. A keyboard means yes, a triangle means they dropped or something needs fixing. Click it to see which |
| See when they dropped | Click the icon, then **Show All Drops** |
| Stop a plugged-in Mac going to sleep | Click **Keep This Mac Awake** |
| Light this screen when the other one comes on | Turn on **Light This Screen With the Other Mac** here. It starts off |
| Get a new version | Click **Check for Updates** |
| Stop the signal and the alerts for a while | Click **Pause** |

> [!WARNING]
> **Keep This Mac Awake** does not lock the Mac. The screen still goes dark, and whether it then asks for a password is up to your own Lock Screen settings. The switch is off until you turn it on, and it only works while the Mac is plugged in.

## Quick start

1. Download `Mac.Sharing.Helper.zip` from the [latest release](../../releases/latest) and open it.
2. Drag the app into **Applications**, then open it.
3. If macOS blocks it, go to **System Settings**, **Privacy & Security**, and click **Open Anyway**. Apple has not checked this app. If the button is missing, ask whoever manages the Mac.
4. Click **Allow** when it asks about Bluetooth and notifications.
5. Do the same on the other Mac.

<details>
<summary><b>What you need</b></summary>

| Where | Needs |
|---|---|
| Both Macs | macOS 14 or later, Apple silicon, Universal Control turned on |
| A managed Mac | Permission from whoever manages it |

</details>

<details>
<summary><b>How it works</b></summary>

| Part | How |
|---|---|
| Bluetooth signal | Sends a half-second signal about every 8 seconds, hoping macOS then restarts its own "I'm nearby" signal. The idea comes from [Beacon](https://github.com/dhirnitish/beacon) |
| Screen lighting | When a screen comes on, the helper sends a second Bluetooth signal for about five seconds. Only Macs with the switch on listen, and only while awake with a dark screen. Pause stops both sending and listening. Each screen keeps its usual timer |
| Counting drops | Reads the Mac's own Universal Control log. It never changes it |
| Updates | Contacts GitHub only when you click. A new copy is used only if it was signed with the same key as the one you have |
| Privacy | No account and no tracking. The drop list stays on your Mac |

Anyone nearby could imitate the signal. The most it can do is light a dark screen. If the screen just went dark, the Mac may still be unlocked.

It cannot wake a Mac that is already asleep, unlock one, or keep one awake with the lid closed and no monitor.

</details>

<details>
<summary><b>Build it yourself</b></summary>

```bash
# run the tests
swift test
```

```bash
# make the app in the build folder
./build.sh
```

A copy you build yourself cannot update from the releases here, because it is signed differently.

</details>

<details>
<summary><b>Fix a problem</b></summary>

| Symptom | Cause | Fix |
|---|---|---|
| "Bluetooth is not allowed for this app" | Permission was refused | Allow it in System Settings, Privacy & Security, Bluetooth |
| "Nudging, but cannot see drops on this Mac" | This account cannot read the log | Nothing to fix. The signal still runs, but drops are not counted |
| "Could not update" | No internet, a damaged download, or the app is somewhere it cannot be replaced | Try again, and keep the app in Applications |

</details>

<details>
<summary><b>Remove it</b></summary>

1. Click the icon and turn off **Open at Login**.
2. Choose **Quit**, then drag the app from Applications to the Trash.

</details>
